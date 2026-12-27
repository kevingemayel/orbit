// Cloudflare Pages Function  ->  POST /api/mail-file  { "att": "<email_attachments.id>" }
// Opens one email attachment straight from Outlook, so Orbit keeps no copy of it.
// The person's own sign-in (Authorization header) goes to the database, which checks
// that they may see the email (321, email_attachment_source) and answers with where the
// file is. WEB_INTAKE_SECRET proves to the database that the question comes from this
// server; the mailbox key in the answer is used here and never leaves.
// Answer: the file itself with X-Orbit-File: 1, or 200 { ok:false, error } (Cloudflare
// replaces 5xx answers with a page of its own).
const SUPA = "https://hlkwzbkgkwywomuvilwe.supabase.co";
const ANON = "sb_publishable_lp-wGR9RM2Ws-BvA-Z5XpQ_F_YZk1SW";
const GRAPH = "https://graph.microsoft.com/v1.0";
const keys = {};   // mailbox -> { token, until }: one Microsoft sign-in serves about an hour of files

export async function onRequestPost(context) {
  const { request, env } = context;
  try {
    const auth = request.headers.get("Authorization") || "";
    const { att } = (await request.json().catch(() => null)) || {};
    if (!/^Bearer .+/.test(auth)) return fail("Sign in to open this file.");
    if (!/^[0-9a-f-]{36}$/i.test(String(att || ""))) return fail("This file link is not valid.");
    if (!env.WEB_INTAKE_SECRET || !env.MS_CLIENT_ID || !env.MS_CLIENT_SECRET || !env.MS_TENANT_ID) return fail("Outlook is not set up on this server.");
    const r = await tfetch((env.SUPABASE_URL || SUPA) + "/rest/v1/rpc/email_attachment_source", {
      method: "POST", headers: { apikey: env.SUPABASE_ANON_KEY || ANON, Authorization: auth, "Content-Type": "application/json" },
      body: JSON.stringify({ p_secret: env.WEB_INTAKE_SECRET, p_att: att })
    }, 15000);
    const s = await r.json().catch(() => null);
    if (r.status === 401) return fail("Your session has ended. Sign in again.");
    if (!r.ok || !s) return fail("Orbit could not look up this file. Try again.");
    if (s.error) return fail(s.error);
    if (!s.refresh_token) return fail("The mailbox " + s.mailbox + " is not connected. Open the Mail app and press Connect Outlook.");

    const token = await mailboxToken(env, s);
    const box = GRAPH + "/users/" + encodeURIComponent(s.mailbox) + "/messages";
    let f = s.message && s.att ? await graph(box + "/" + encodeURIComponent(s.message) + "/attachments/" + encodeURIComponent(s.att) + "/$value", token) : null;
    if (!f || f.status === 404 || f.status === 400) {
      // the email was filed in another folder, which changes its id: find it by its own number
      const moved = await find(box, token, s);
      f = moved ? await graph(moved, token) : null;
      if (!f || f.status === 404) return fail("This email or its file is no longer in Outlook.");
    }
    if (f.status === 429 || f.status === 503) return fail("Outlook is busy. Try again in a minute.");
    if (!f.ok) { console.error("mail-file graph", f.status); return fail("Outlook could not send this file. Try again."); }
    const h = new Headers({
      "Content-Type": "application/octet-stream", "Cache-Control": "private, no-store", "X-Orbit-File": "1",
      "Content-Disposition": "attachment", "Content-Security-Policy": "sandbox"
    });
    if (f.headers.get("content-length")) h.set("Content-Length", f.headers.get("content-length"));
    return new Response(f.body, { status: 200, headers: h });
  } catch (e) {
    console.error("mail-file", String((e && e.message) || e));
    return fail(e && e.say ? e.message : "This file could not be opened just now. Try again.");
  }
}

async function find(box, token, s) {
  if (!s.internet_id) return "";
  const q = "?$select=id&$top=5&$filter=" + encodeURIComponent("internetMessageId eq '" + String(s.internet_id).replace(/'/g, "''") + "'");
  const r = await graph(box + q, token);
  const list = r.ok ? ((await r.json().catch(() => null)) || {}).value || [] : [];
  for (const m of list) {
    const u = box + "/" + encodeURIComponent(m.id) + "/attachments";
    const a = await graph(u + "?$select=id,name,size", token);
    const files = a.ok ? ((await a.json().catch(() => null)) || {}).value || [] : [];
    const hit = files.find((x) => x.name === s.name && x.size === s.bytes) || files.find((x) => x.name === s.name);
    if (hit) return u + "/" + encodeURIComponent(hit.id) + "/$value";
  }
  return "";
}

async function mailboxToken(env, s) {
  const k = keys[s.mailbox];
  if (k && k.until > Date.now()) return k.token;
  const body = new URLSearchParams({ client_id: env.MS_CLIENT_ID, client_secret: env.MS_CLIENT_SECRET, grant_type: "refresh_token", refresh_token: s.refresh_token,
    scope: "offline_access https://graph.microsoft.com/Mail.Read https://graph.microsoft.com/User.Read" });
  const r = await tfetch("https://login.microsoftonline.com/" + encodeURIComponent(env.MS_TENANT_ID) + "/oauth2/v2.0/token", { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body }, 15000);
  const j = await r.json().catch(() => ({}));
  if (!r.ok || !j.access_token) {
    console.error("mail-file sign-in", r.status, j.error || "");
    throw Object.assign(new Error("Outlook's connection has expired. Open the Mail app and press Reconnect."), { say: true });
  }
  keys[s.mailbox] = { token: j.access_token, until: Date.now() + Math.max(60, (Number(j.expires_in) || 3600) - 300) * 1000 };
  return j.access_token;
}

function graph(url, token) { return tfetch(url, { headers: { Authorization: "Bearer " + token } }, 30000); }
function fail(error) { return new Response(JSON.stringify({ ok: false, error }), { status: 200, headers: { "Content-Type": "application/json", "Cache-Control": "no-store" } }); }
// the time limit covers the wait for an answer, not the download that follows
async function tfetch(url, opts, ms) {
  const c = new AbortController(), t = setTimeout(() => c.abort(), ms);
  try { return await fetch(url, Object.assign({}, opts, { signal: c.signal })); } finally { clearTimeout(t); }
}
