// Cloudflare Pages Function  ->  /api/send-ask-alerts
// Rung by the database (pg_net) the moment someone posts in the Ask inbox, and
// by a one-minute cron that retries anything still waiting. It asks Supabase
// for the pending alerts, emails the people who opted in via Resend, then marks
// them sent. The shared x-cron-secret is checked inside the Postgres RPCs (it
// never lives in this file); the Resend key lives only in the Cloudflare
// environment. Always returns JSON.
const SUPA = "https://hlkwzbkgkwywomuvilwe.supabase.co";
const ANON = "sb_publishable_lp-wGR9RM2Ws-BvA-Z5XpQ_F_YZk1SW";
const VERSION = "ask-alerts-v1";

export async function onRequestGet(context) {
  const { env } = context;
  return new Response(JSON.stringify({ ok: true, version: VERSION, hasResendKey: !!env.RESEND_API_KEY }),
    { headers: { "Content-Type": "application/json" } });
}

export async function onRequestPost(context) {
  const { request, env } = context;
  const H = { "Content-Type": "application/json" };
  const json = (o, s) => new Response(JSON.stringify(o), { status: s || 200, headers: H });
  async function tfetch(url, opts, ms) {
    const c = new AbortController(); const t = setTimeout(() => c.abort(), ms || 12000);
    try { return await fetch(url, Object.assign({}, opts, { signal: c.signal })); }
    finally { clearTimeout(t); }
  }
  try {
    const secret = (request.headers.get("x-cron-secret") || "").trim();
    if (!secret) return json({ error: "missing secret" }, 401);
    if (!env.RESEND_API_KEY) return json({ error: "RESEND_API_KEY not set" }, 200);
    const supaUrl = env.SUPABASE_URL || SUPA;
    const anon = env.SUPABASE_ANON_KEY || ANON;
    const rpcHdr = { apikey: anon, Authorization: "Bearer " + anon, "Content-Type": "application/json" };
    const rpc = (fn, args) => tfetch(supaUrl + "/rest/v1/rpc/" + fn, { method: "POST", headers: rpcHdr, body: JSON.stringify(args) }, 12000);

    const dRes = await rpc("ask_alerts_for_send", { p_secret: secret });
    const due = await dRes.json().catch(() => null);
    if (!dRes.ok) return json({ error: "could not load alerts", detail: due }, dRes.status === 401 ? 401 : 200);
    if (!Array.isArray(due) || !due.length) return json({ ok: true, due: 0, sent: 0 });

    const from = (env.INVITE_FROM || "Space Work Orbit <invites@spacework.ai>").trim();
    const origin = new URL(request.url).origin;
    const sent = [], failed = [], errors = [];
    for (const a of due) {
      const to = (Array.isArray(a.recipients) ? a.recipients : []).filter(Boolean);
      if (!to.length) { sent.push(a.id); continue; }   // nobody opted in any more: nothing to send
      try {
        const res = await tfetch("https://api.resend.com/emails", {
          method: "POST",
          headers: { Authorization: "Bearer " + String(env.RESEND_API_KEY).trim(), "Content-Type": "application/json" },
          body: JSON.stringify({ from, to, subject: subjectFor(a), html: buildHtml(a, origin), text: buildText(a, origin) })
        }, 12000);
        const sj = await res.json().catch(() => ({}));
        if (res.ok) sent.push(a.id);
        else { failed.push(a.id); errors.push((sj && (sj.message || (sj.error && sj.error.message))) || ("Resend " + res.status)); }
      } catch (e) { failed.push(a.id); errors.push(String((e && e.name) || e)); }
    }
    await rpc("ask_alerts_mark", { p_secret: secret, p_sent: sent, p_failed: failed, p_error: errors.join("; ") });
    return json({ ok: true, due: due.length, sent: sent.length, failed: failed.length });
  } catch (e) {
    return json({ error: String((e && e.message) || e) }, 200);
  }
}

function esc(s) {
  return String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}
function clip(s, n) { s = String(s || ""); return s.length > n ? s.slice(0, n - 3) + "..." : s; }
function subjectFor(a) {
  return clip((a.is_new ? "New Ask from " : "Ask reply from ") + (a.requester || "someone") + ": " + (a.subject || ""), 150);
}
function msgs(a) { return (Array.isArray(a.messages) ? a.messages : []).map((m) => String(m.text || "").trim()).filter(Boolean); }
function buildText(a, origin) {
  const lines = [(a.requester || "Someone") + " (" + (a.company || "") + ") " + (a.is_new ? "sent a new request" : "replied") + ": " + (a.subject || ""), ""];
  msgs(a).forEach((t) => { lines.push(t, ""); });
  if (a.files) lines.push("Files attached: " + a.files, "");
  lines.push("Open Orbit: " + origin + "/", "Or tell Claude in the ORBIT project: /algecoask");
  return lines.join("\n");
}
function buildHtml(a, origin) {
  const body = msgs(a).map((t) => '<div style="background:#f4f4f7;border-radius:10px;padding:10px 12px;margin:8px 0;white-space:pre-wrap">' + esc(clip(t, 2000)) + "</div>").join("");
  return '<div style="font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;font-size:15px;color:#1a1a2e;max-width:560px">'
    + '<p style="margin:0 0 4px"><b>' + esc(a.requester || "Someone") + "</b> " + (a.is_new ? "sent a new request" : "replied") + "</p>"
    + '<p style="margin:0 0 10px;color:#555">' + esc(a.company || "") + " &middot; " + esc(a.subject || "") + "</p>"
    + (body || '<p style="color:#555">(no text)</p>')
    + (a.files ? '<p style="color:#555">Files attached: ' + esc(a.files) + "</p>" : "")
    + '<p style="margin:16px 0"><a href="' + esc(origin) + '/" style="background:#5b4ef5;color:#fff;text-decoration:none;padding:10px 16px;border-radius:8px;display:inline-block">Open Orbit</a></p>'
    + '<p style="color:#777;font-size:13px">Or tell Claude in the ORBIT project: /algecoask</p></div>';
}
