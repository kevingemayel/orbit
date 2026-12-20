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
// Always returns JSON with status 200 (Cloudflare replaces 5xx with HTML).
const SUPA = "https://hlkwzbkgkwywomuvilwe.supabase.co";
const ANON = "sb_publishable_lp-wGR9RM2Ws-BvA-Z5XpQ_F_YZk1SW";
const VERSION = "mail-sync-v3";
const GRAPH = "https://graph.microsoft.com/v1.0";
const PAGES_PER_SOURCE = 2;      // 2 x 50 messages per folder per run
const ATTACH_LOOKUPS = 20;       // attachment lists fetched per run (subrequest budget)
const FILES_PER_RUN = 6;         // attachment files stored per run (4 subrequests each)
const SELECT = "internetMessageId,conversationId,subject,from,sender,toRecipients,ccRecipients,sentDateTime,receivedDateTime,bodyPreview,body,hasAttachments,webLink";

export async function onRequestGet(context) {
  const { env } = context;
  return json({ ok: true, version: VERSION, configured: configured(env) });
}

export async function onRequestPost(context) {
  const { request, env } = context;
  try {
    const secret = (request.headers.get("x-cron-secret") || "").trim();
    if (!secret) return json({ error: "missing secret" });
    if (!configured(env)) return json({ ok: false, error: "Microsoft 365 app not configured (MS_TENANT_ID, MS_CLIENT_ID, MS_CLIENT_SECRET)" });
    const supaUrl = env.SUPABASE_URL || SUPA, anon = env.SUPABASE_ANON_KEY || ANON;
    const rpc = async (fn, args) => {
      const r = await tfetch(supaUrl + "/rest/v1/rpc/" + fn, { method: "POST", headers: { apikey: anon, Authorization: "Bearer " + anon, "Content-Type": "application/json" }, body: JSON.stringify(args) }, 25000);
      const j = await r.json().catch(() => null);
      if (!r.ok) throw new Error(fn + ": " + ((j && (j.message || j.error)) || r.status));
      return j;
    };
    const sources = await rpc("email_sources_for_sync", { p_secret: secret });
    if (!Array.isArray(sources) || !sources.length) return json({ ok: true, sources: 0 });
    let appToken = null;
    const userTokens = {};
    let attachBudget = ATTACH_LOOKUPS;
    const report = [];
    for (const s of sources) {
      let url = s.delta_link || (GRAPH + "/users/" + encodeURIComponent(s.mailbox) + "/mailFolders/" + s.folder +
        "/messages/delta?$select=" + SELECT + "&$filter=" + encodeURIComponent("receivedDateTime ge " + s.since + "T00:00:00Z"));
      let pages = 0, saved = 0, err = "";
      try {
        let token;
        if (s.refresh_token) {
          const mb = String(s.mailbox).toLowerCase();
          if (!userTokens[mb]) {
            const t = await refreshToken(env, s.refresh_token);
            userTokens[mb] = t.access_token;
            if (t.refresh_token && t.refresh_token !== s.refresh_token) await rpc("email_token_rotate", { p_secret: secret, p_mailbox: mb, p_refresh: t.refresh_token });
          }
          token = userTokens[mb];
        } else {
          if (!appToken) appToken = await graphToken(env);
          token = appToken;
        }
        while (url && pages < PAGES_PER_SOURCE) {
          const r = await tfetch(url, { headers: { Authorization: "Bearer " + token, Prefer: 'outlook.body-content-type="text", odata.maxpagesize=50' } }, 25000);
          const j = await r.json().catch(() => ({}));
          if (!r.ok) { err = "Graph " + r.status + ": " + ((j.error && j.error.message) || ""); break; }
          const rows = [];
          for (const m of (j.value || [])) {
            if (m["@removed"] || !m.internetMessageId) continue;
            const row = Object.assign({}, m, { body_text: clip((m.body && m.body.content) || "", 60000) });
            delete row.body;
            if (m.hasAttachments && attachBudget > 0) {
              attachBudget--;
              const ar = await tfetch(GRAPH + "/users/" + encodeURIComponent(s.mailbox) + "/messages/" + m.id + "/attachments?$select=id,name,contentType,size,isInline", { headers: { Authorization: "Bearer " + token } }, 15000);
              const aj = await ar.json().catch(() => ({}));
              if (ar.ok) row.attachments = aj.value || [];
            }
            rows.push(row);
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
    // Files (289): fetch a few attachments per run and keep them in Orbit's storage.
    // The upload URL comes from the Supabase function email-attachment-url, which
    // checks the same secret; the bytes go straight from Microsoft to Storage.
    const files = { stored: 0, failed: 0 };
    try {
      const pend = await rpc("email_attachments_pending", { p_secret: secret, p_limit: FILES_PER_RUN });
      for (const a of (Array.isArray(pend) ? pend : [])) {
        let err = "", path = "", size = 0;
        try {
          const src = sources.find(x => String(x.mailbox).toLowerCase() === a.mailbox);
          let token = userTokens[a.mailbox];
          if (!token && src && src.refresh_token) { const t = await refreshToken(env, src.refresh_token); token = userTokens[a.mailbox] = t.access_token; }
          if (!token) { if (!appToken) appToken = await graphToken(env); token = appToken; }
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
    return json({ ok: true, version: VERSION, report, files });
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

async function tfetch(url, opts, ms) {
  const c = new AbortController(); const t = setTimeout(() => c.abort(), ms || 12000);
  try { return await fetch(url, Object.assign({}, opts, { signal: c.signal })); }
  finally { clearTimeout(t); }
}
function clip(s, n) { s = String(s || ""); return s.length > n ? s.slice(0, n) : s; }
function json(o) { return new Response(JSON.stringify(o), { status: 200, headers: { "Content-Type": "application/json" } }); }
