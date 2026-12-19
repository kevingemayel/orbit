// Cloudflare Pages Function  ->  /api/mail-sync
// Rung hourly by the database (pg_cron + pg_net). Reads each enabled mailbox
// folder in public.email_sources through Microsoft Graph (app-only, client
// credentials), and hands the new messages to public.email_ingest(), which
// stores, classifies and links them. Resumes from the saved delta / next link,
// so every run picks up where the last stopped and nothing is read twice.
//
// Needs, in the Cloudflare environment (never in this file):
//   MS_TENANT_ID, MS_CLIENT_ID, MS_CLIENT_SECRET  - an Entra ID app with the
//   Microsoft Graph application permission Mail.Read (admin consent), ideally
//   limited to the chosen mailboxes with an Exchange application access policy.
// The shared x-cron-secret is checked inside the Postgres RPCs.
// Always returns JSON with status 200 (Cloudflare replaces 5xx with HTML).
const SUPA = "https://hlkwzbkgkwywomuvilwe.supabase.co";
const ANON = "sb_publishable_lp-wGR9RM2Ws-BvA-Z5XpQ_F_YZk1SW";
const VERSION = "mail-sync-v1";
const GRAPH = "https://graph.microsoft.com/v1.0";
const PAGES_PER_SOURCE = 2;      // 2 x 50 messages per folder per run
const ATTACH_LOOKUPS = 20;       // attachment lists fetched per run (subrequest budget)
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
    const token = await graphToken(env);
    let attachBudget = ATTACH_LOOKUPS;
    const report = [];
    for (const s of sources) {
      let url = s.delta_link || (GRAPH + "/users/" + encodeURIComponent(s.mailbox) + "/mailFolders/" + s.folder +
        "/messages/delta?$select=" + SELECT + "&$filter=" + encodeURIComponent("receivedDateTime ge " + s.since + "T00:00:00Z"));
      let pages = 0, saved = 0, err = "";
      try {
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
    return json({ ok: true, version: VERSION, report });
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

async function tfetch(url, opts, ms) {
  const c = new AbortController(); const t = setTimeout(() => c.abort(), ms || 12000);
  try { return await fetch(url, Object.assign({}, opts, { signal: c.signal })); }
  finally { clearTimeout(t); }
}
function clip(s, n) { s = String(s || ""); return s.length > n ? s.slice(0, n) : s; }
function json(o) { return new Response(JSON.stringify(o), { status: 200, headers: { "Content-Type": "application/json" } }); }
