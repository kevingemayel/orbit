// Cloudflare Pages Function  ->  /api/mail-sync
// Rung hourly by the database (pg_cron + pg_net). Reads each enabled mailbox
// folder in public.email_sources through Microsoft Graph (app-only, client
// credentials), and hands the new messages to public.email_ingest(), which
// stores, classifies and links them. Resumes from the saved delta / next link,
// so every run picks up where the last stopped and nothing is read twice.
//
// Needs, in the Cloudflare environment (never in this file):
//   MS_TENANT_ID, MS_CLIENT_ID, MS_CLIENT_SECRET  - an Entra ID app.
// Two ways to read a mailbox:
//   1. The mailbox owner pressed "Connect Outlook" in Orbit (delegated Mail.Read
//      on their own mailbox, /api/ms-connect + /api/ms-callback): the source
//      carries a refresh_token, exchanged here each run; Microsoft's rotated
//      token is saved back with public.email_token_rotate().
//   2. Otherwise app-only (client credentials), which needs the application
//      permission Mail.Read with admin consent.
// The shared x-cron-secret is checked inside the Postgres RPCs.
// Body {"mode":"files"} runs only the attachment copy (its own cron job), so mail
// reading and file copying never share the 50-subrequest cap of one run. Since 321
// only offer PDFs still to be read are copied; people open files from Outlook (mail-file.js).
// Body {"mode":"verify"} looks up in Outlook the files Orbit holds a copy of (321).
// Once a day per connected mailbox the folder list is read and every folder
// (except Junk, Deleted, Drafts...) becomes a source (290), so mail filed by
// Outlook rules is read too. Sources are read least recently read first and a
// run stops when its subrequest budget is near, so the rest follow next run.
// Always returns JSON with status 200 (Cloudflare replaces 5xx with HTML).
const SUPA = "https://hlkwzbkgkwywomuvilwe.supabase.co";
const ANON = "sb_publishable_lp-wGR9RM2Ws-BvA-Z5XpQ_F_YZk1SW";
const VERSION = "mail-sync-v7";
const GRAPH = "https://graph.microsoft.com/v1.0";
const PAGES_PER_SOURCE = 2;      // 2 x 50 messages per folder per run
const LISTS_MS = 25000;         // and no new batch after this long: the caller waits 60 seconds
const LISTS_PER_RUN = 100;      // files-only run: emails whose file list is fetched (20 per subrequest)
const FILES_PER_RUN = 10;        // files-only run: attachment files stored (3 subrequests each)
const BUDGET = 44;               // Cloudflare free plan allows 50 subrequests per run; keep a margin
const SELECT = "internetMessageId,conversationId,subject,from,sender,toRecipients,ccRecipients,sentDateTime,receivedDateTime,bodyPreview,body,hasAttachments,webLink";

export async function onRequestGet(context) {
  const { env } = context;
  return json({ ok: true, version: VERSION, configured: configured(env) });
}

export async function onRequestPost(context) {
  const { request, env } = context;
  try {
    SUBREQ = 0;
    const secret = (request.headers.get("x-cron-secret") || "").trim();
    const body = await request.json().catch(() => ({}));
    const mode = ["files", "verify"].includes(body && body.mode) ? body.mode : "mail";
    if (!secret) return json({ error: "missing secret" });
    if (!configured(env)) return json({ ok: false, error: "Microsoft 365 app not configured (MS_TENANT_ID, MS_CLIENT_ID, MS_CLIENT_SECRET)" });
    const supaUrl = env.SUPABASE_URL || SUPA, anon = env.SUPABASE_ANON_KEY || ANON;
    const rpc = async (fn, args) => {
      const r = await tfetch(supaUrl + "/rest/v1/rpc/" + fn, { method: "POST", headers: { apikey: anon, Authorization: "Bearer " + anon, "Content-Type": "application/json" }, body: JSON.stringify(args) }, 25000);
      const j = await r.json().catch(() => null);
      if (!r.ok) throw new Error(fn + ": " + ((j && (j.message || j.error)) || r.status));
      return j;
    };
    let sources = await rpc("email_sources_for_sync", { p_secret: secret });
    if (!Array.isArray(sources) || !sources.length) return json({ ok: true, sources: 0 });
    let appToken = null;
    const userTokens = {};
    const userToken = async (mailbox, rt) => {
      const mb = String(mailbox).toLowerCase();
      if (!userTokens[mb]) {
        const t = await refreshToken(env, rt);
        userTokens[mb] = t.access_token;
        if (t.refresh_token && t.refresh_token !== rt) {
          await rpc("email_token_rotate", { p_secret: secret, p_mailbox: mb, p_refresh: t.refresh_token });
          sources.forEach(x => { if (String(x.mailbox).toLowerCase() === mb) x.refresh_token = t.refresh_token; });
        }
      }
      return userTokens[mb];
    };
    if (mode === "files") {
      const lists = await listFiles();
      return json({ ok: true, version: VERSION, mode, lists, files: await copyFiles(), subrequests: SUBREQ });
    }

    if (mode === "verify") return json({ ok: true, version: VERSION, mode, verify: await verifyFiles(), subrequests: SUBREQ });

    // Folders (290): once a day per connected mailbox, register every folder.
    const folders = [];
    try {
      const due = await rpc("email_folders_due", { p_secret: secret });
      for (const mb of (Array.isArray(due) ? due : [])) {
        const src = sources.find(x => String(x.mailbox).toLowerCase() === String(mb).toLowerCase() && x.refresh_token);
        if (!src) continue;
        const token = await userToken(mb, src.refresh_token);
        const list = [];
        let ok = true;
        const top = await graphGet(GRAPH + "/users/" + encodeURIComponent(mb) + "/mailFolders?$top=250&$select=id,displayName,childFolderCount", token);
        if (!top) ok = false;
        for (const f of ((top && top.value) || [])) {
          list.push({ id: f.id, name: f.displayName, path: f.displayName });
          if (f.childFolderCount > 0 && ok) {
            const kids = await graphGet(GRAPH + "/users/" + encodeURIComponent(mb) + "/mailFolders/" + f.id + "/childFolders?$top=250&$select=id,displayName", token);
            if (!kids) { ok = false; break; }
            for (const k of (kids.value || [])) list.push({ id: k.id, name: k.displayName, path: f.displayName + " / " + k.displayName });
          }
        }
        // only a complete list may switch folders off
        if (ok) folders.push(Object.assign({ mailbox: mb }, await rpc("email_folders_register", { p_secret: secret, p_mailbox: mb, p_folders: list })));
        else folders.push({ mailbox: mb, error: "folder list incomplete, retried next run" });
      }
      if (folders.some(f => f.folders)) sources = await rpc("email_sources_for_sync", { p_secret: secret });
    } catch (e) { folders.push({ error: String((e && e.message) || e) }); }

    const report = [];
    for (const s of sources) {
      if (SUBREQ > BUDGET - 4) { report.push({ left_for_next_run: sources.length - report.length }); break; }
      let url = s.delta_link || (GRAPH + "/users/" + encodeURIComponent(s.mailbox) + "/mailFolders/" + s.folder +
        "/messages/delta?$select=" + SELECT + "&$filter=" + encodeURIComponent("receivedDateTime ge " + s.since + "T00:00:00Z"));
      let pages = 0, saved = 0, err = "";
      try {
        let token;
        if (s.refresh_token) {
          token = await userToken(s.mailbox, s.refresh_token);
        } else {
          if (!appToken) appToken = await graphToken(env);
          token = appToken;
        }
        while (url && pages < PAGES_PER_SOURCE && SUBREQ < BUDGET - 3) {
          const r = await tfetch(url, { headers: { Authorization: "Bearer " + token, Prefer: 'outlook.body-content-type="text", odata.maxpagesize=50' } }, 25000);
          const j = await r.json().catch(() => ({}));
          if (!r.ok) { err = "Graph " + r.status + ": " + ((j.error && j.error.message) || ""); break; }
          const rows = [];
          for (const m of (j.value || [])) {
            if (m["@removed"] || !m.internetMessageId) continue;
            const row = Object.assign({}, m, { body_text: clip((m.body && m.body.content) || "", 60000) });
            delete row.body;
            rows.push(row);
          }
          // file lists, 20 emails per request; one that is missed is asked again by the files job (315)
          const withFiles = rows.filter(m => m.hasAttachments);
          for (let i = 0; i < withFiles.length && SUBREQ < BUDGET - 3; i += 20) {
            const part = withFiles.slice(i, i + 20);
            const lists = await fileLists(token, part.map(m => ({ mailbox: s.mailbox, message: m.id })));
            part.forEach((m, k) => { if (lists[k].files) m.attachments = lists[k].files; });
          }
          const next = j["@odata.nextLink"] || j["@odata.deltaLink"] || "";
          const res = await rpc("email_ingest", { p_secret: secret, p_source: s.id, p_rows: rows, p_delta_link: next, p_error: "" });
          saved += (res && res.inserted) || 0;
          pages++;
          url = j["@odata.nextLink"] || "";
        }
      } catch (e) { err = String((e && e.message) || e); }
      if (err) await rpc("email_ingest", { p_secret: secret, p_source: s.id, p_rows: null, p_delta_link: "", p_error: err }).catch(() => null);
      report.push({ mailbox: s.mailbox, folder: s.folder, pages, saved, error: err || undefined });
    }
    return json({ ok: true, version: VERSION, mode, folders, report, subrequests: SUBREQ });

    async function tokenFor(mailbox) {
      const src = sources.find(x => String(x.mailbox).toLowerCase() === mailbox);
      if (src && src.refresh_token) return userToken(mailbox, src.refresh_token);
      if (!appToken) appToken = await graphToken(env);
      return appToken;
    }

    // File lists (315): emails saved without the list of their files.
    async function listFiles() {
      const out = { listed: 0, files: 0, failed: 0 }, t0 = Date.now();
      try {
        const miss = await rpc("email_files_missing", { p_secret: secret, p_limit: LISTS_PER_RUN });
        const byBox = {};
        for (const m of (Array.isArray(miss) ? miss : [])) (byBox[m.mailbox] = byBox[m.mailbox] || []).push(m);
        for (const mb of Object.keys(byBox)) {
          const token = await tokenFor(mb);
          for (let i = 0; i < byBox[mb].length && SUBREQ < BUDGET - 3 && Date.now() - t0 < LISTS_MS; i += 20) {
            const part = byBox[mb].slice(i, i + 20);
            const lists = await fileLists(token, part);
            const rows = [];
            const held = lists.filter(x => x.wait);
            if (held.length) { out.waiting = (out.waiting || 0) + held.length; out.why = out.why || held[0].why; }
            // a busy mailbox (wait) is not a failure: the email is asked again next run
            part.forEach((m, k) => { if (lists[k].files) rows.push({ id: m.id, files: lists[k].files }); else if (!lists[k].wait) rows.push({ id: m.id, failed: true }); });
            const r = rows.length ? await rpc("email_files_listed", { p_secret: secret, p_rows: rows }) : null;
            if (r) { out.listed += r.listed; out.files += r.files; out.failed += r.failed; }
          }
        }
      } catch (e) { out.error = String((e && e.message) || e); }
      return out;
    }

    // Copies (321): is each stored file still on its email in Outlook? An email whose id no
    // longer answers was filed in another folder, so it is searched by its own number. An
    // email Outlook did not answer for is left for the next run, never counted as missing.
    async function verifyFiles() {
      const out = { emails: 0, found: 0, missing: 0, waiting: 0 };
      try {
        const next = await rpc("email_files_verify_next", { p_secret: secret, p_limit: 160 });
        const byBox = {};
        for (const m of (Array.isArray(next) ? next : [])) (byBox[m.mailbox] = byBox[m.mailbox] || []).push(m);
        for (const mb of Object.keys(byBox)) {
          const token = await tokenFor(mb);
          for (let i = 0; i < byBox[mb].length && SUBREQ < BUDGET - 4; i += 20) {
            const part = byBox[mb].slice(i, i + 20), rows = [];
            const lists = await fileLists(token, part);
            const lost = part.filter((m, k) => !lists[k].files && !lists[k].wait);
            const where = lost.length ? await findMoved(token, lost) : [];
            const again = lost.map((m, k) => ({ m, w: where[k] })).filter(x => x.w.id);
            const relists = again.length ? await fileLists(token, again.map(x => ({ mailbox: mb, message: x.w.id }))) : [];
            part.forEach((m, k) => { if (lists[k].files) rows.push({ id: m.id, files: lists[k].files }); else if (lists[k].wait) { out.waiting++; out.why = out.why || lists[k].why; } });
            lost.forEach((m, k) => { if (where[k].gone) rows.push({ id: m.id, files: [] }); else if (where[k].wait) out.waiting++; });
            again.forEach((x, k) => { if (relists[k].files) rows.push({ id: x.m.id, message: x.w.id, files: relists[k].files }); else out.waiting++; });
            if (rows.length) {
              const r = await rpc("email_files_verified", { p_secret: secret, p_rows: rows.map(x => ({ id: x.id, message: x.message, files: x.files.map(f => ({ id: f.id, name: f.name, size: f.size })) })) });
              out.emails += rows.length; out.found += r.found; out.missing += r.missing;
            }
          }
        }
      } catch (e) { out.error = String((e && e.message) || e); }
      return out;
    }

    // Files (289): fetch a few attachments per run and keep them in Orbit's storage.
    // The upload URL comes from the Supabase function email-attachment-url, which
    // checks the same secret; the bytes go straight from Microsoft to Storage.
    async function copyFiles() {
      const files = { stored: 0, failed: 0 };
      try {
        const pend = await rpc("email_attachments_pending", { p_secret: secret, p_limit: FILES_PER_RUN });
        for (const a of (Array.isArray(pend) ? pend : [])) {
          if (SUBREQ > BUDGET - 4) break;   // stop before the cap so no file fails half way
          let err = "", path = "", size = 0;
          try {
            const token = await tokenFor(a.mailbox);
            const g = await tfetch(GRAPH + "/users/" + encodeURIComponent(a.mailbox) + "/messages/" + encodeURIComponent(a.message) + "/attachments/" + encodeURIComponent(a.att) + "/$value", { headers: { Authorization: "Bearer " + token } }, 30000);
            if (!g.ok) throw new Error("Graph " + g.status);
            const buf = await g.arrayBuffer(); size = buf.byteLength;
            const u = await tfetch(supaUrl + "/functions/v1/email-attachment-url", { method: "POST", headers: { "Content-Type": "application/json", "x-cron-secret": secret, apikey: anon }, body: JSON.stringify({ att: a.id }) }, 20000);
            if (u.status === 404) { files.waiting = "upload function not deployed yet"; break; }
            const uj = await u.json().catch(() => ({}));
            if (!uj.ok) throw new Error("upload url: " + (uj.error || u.status));
            const put = await tfetch(uj.upload_url, { method: "PUT", headers: { "Content-Type": uj.mime || a.mime || "application/octet-stream", "x-upsert": "true" }, body: buf }, 45000);
            if (!put.ok) throw new Error("upload " + put.status + " " + (await put.text().catch(() => "")).slice(0, 120));
            path = uj.path;
          } catch (e) { err = String((e && e.message) || e); }
          await rpc("email_attachment_stored", { p_secret: secret, p_att: a.id, p_path: path, p_bytes: size || null, p_error: err || null }).catch(() => null);
          if (err) files.failed++; else files.stored++;
        }
      } catch (e) { files.error = String((e && e.message) || e); }
      return files;
    }

  } catch (e) {
    return json({ ok: false, error: String((e && e.message) || e) });
  }
}

function configured(env) { return !!(env.MS_TENANT_ID && env.MS_CLIENT_ID && env.MS_CLIENT_SECRET); }

async function graphToken(env) {
  const body = new URLSearchParams({ client_id: env.MS_CLIENT_ID, client_secret: env.MS_CLIENT_SECRET, scope: "https://graph.microsoft.com/.default", grant_type: "client_credentials" });
  const r = await tfetch("https://login.microsoftonline.com/" + encodeURIComponent(env.MS_TENANT_ID) + "/oauth2/v2.0/token", { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body }, 15000);
  const j = await r.json().catch(() => ({}));
  if (!r.ok || !j.access_token) throw new Error("Microsoft sign-in failed: " + (j.error_description || j.error || r.status));
  return j.access_token;
}

async function refreshToken(env, rt) {
  const body = new URLSearchParams({ client_id: env.MS_CLIENT_ID, client_secret: env.MS_CLIENT_SECRET, grant_type: "refresh_token", refresh_token: rt,
    scope: "offline_access https://graph.microsoft.com/Mail.Read https://graph.microsoft.com/User.Read" });
  const r = await tfetch("https://login.microsoftonline.com/" + encodeURIComponent(env.MS_TENANT_ID) + "/oauth2/v2.0/token", { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body }, 15000);
  const j = await r.json().catch(() => ({}));
  if (!r.ok || !j.access_token) throw new Error("Mailbox sign-in expired, press Reconnect in Orbit: " + String(j.error_description || j.error || r.status).split("\n")[0]);
  return j;
}

let SUBREQ = 0;
async function tfetch(url, opts, ms) {
  SUBREQ++;
  const c = new AbortController(); const t = setTimeout(() => c.abort(), ms || 12000);
  try { return await fetch(url, Object.assign({}, opts, { signal: c.signal })); }
  finally { clearTimeout(t); }
}
async function graphGet(url, token) {
  const r = await tfetch(url, { headers: { Authorization: "Bearer " + token } }, 20000);
  if (!r.ok) return null;
  return r.json().catch(() => null);
}
// The file lists of up to 20 emails in one request. Outlook reads only a few
// emails of a mailbox at a time, and a batch must be one chain (Microsoft refuses
// the whole batch when several chains run side by side), so each request waits
// for the one before it. Returns, in the same order, { files } or { wait, why }
// (busy, or the chain stopped before it) or {} (the email is gone).
async function fileLists(token, items) {
  const requests = items.map((m, i) => Object.assign({ id: String(i), method: "GET",
    url: "/users/" + encodeURIComponent(m.mailbox) + "/messages/" + encodeURIComponent(m.message) + "/attachments?$select=id,name,contentType,size,isInline" },
    i ? { dependsOn: [String(i - 1)] } : {}));
  const r = await tfetch(GRAPH + "/$batch", { method: "POST", headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" }, body: JSON.stringify({ requests }) }, 25000);
  const j = await r.json().catch(() => null);
  const refused = r.ok ? "" : "batch " + r.status + " " + clip((j && j.error && (j.error.code + ": " + j.error.message)) || "", 200);
  const by = {};
  ((j && j.responses) || []).forEach(x => { by[x.id] = x; });
  return items.map((m, i) => {
    const x = by[String(i)];
    if (x && x.status === 200 && x.body && Array.isArray(x.body.value)) return { files: x.body.value.map(a => ({ id: a.id, name: a.name, contentType: a.contentType, size: a.size, isInline: a.isInline })) };
    if (x && (x.status === 404 || x.status === 400)) return {};
    return { wait: true, why: refused || (x ? "Graph " + x.status + " " + clip((x.body && x.body.error && x.body.error.code) || "", 80) : "no answer") };
  });
}
// Where up to 20 emails are now, by internetMessageId: { id }, { gone } or { wait }.
async function findMoved(token, items) {
  const requests = items.map((m, i) => Object.assign({ id: String(i), method: "GET",
    url: "/users/" + encodeURIComponent(m.mailbox) + "/messages?$select=id,hasAttachments&$top=5&$filter=" + encodeURIComponent("internetMessageId eq '" + String(m.internet_id || "").replace(/'/g, "''") + "'") },
    i ? { dependsOn: [String(i - 1)] } : {}));
  const r = await tfetch(GRAPH + "/$batch", { method: "POST", headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" }, body: JSON.stringify({ requests }) }, 25000);
  const j = await r.json().catch(() => null), by = {};
  ((j && j.responses) || []).forEach(x => { by[x.id] = x; });
  return items.map((m, i) => {
    const x = by[String(i)], v = x && x.status === 200 && x.body && x.body.value;
    if (!Array.isArray(v)) return { wait: true };
    const hit = v.find(y => y.hasAttachments) || v[0];
    return hit ? { id: hit.id } : { gone: true };
  });
}
function clip(s, n) { s = String(s || ""); return s.length > n ? s.slice(0, n) : s; }
function json(o) { return new Response(JSON.stringify(o), { status: 200, headers: { "Content-Type": "application/json" } }); }
