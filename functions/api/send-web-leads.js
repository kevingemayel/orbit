// Cloudflare Pages Function  ->  /api/send-web-leads
// Rung by the database (pg_net) the moment a website lead is saved, and by a cron that
// retries whatever has not gone out. The lead is already stored by then, so a failed
// email never costs one. The shared x-cron-secret is checked inside the Postgres
// functions; the Resend key lives only in the Cloudflare environment.
const SUPA = "https://hlkwzbkgkwywomuvilwe.supabase.co";
const ANON = "sb_publishable_lp-wGR9RM2Ws-BvA-Z5XpQ_F_YZk1SW";
const LANG = { en: "English", fr: "French", ar: "Arabic" };

export async function onRequestPost(context) {
  const { request, env } = context;
  const json = (o, s) => new Response(JSON.stringify(o), { status: s || 200, headers: { "Content-Type": "application/json" } });
  async function tfetch(url, opts, ms) {
    const c = new AbortController(); const t = setTimeout(() => c.abort(), ms || 12000);
    try { return await fetch(url, Object.assign({}, opts, { signal: c.signal })); }
    finally { clearTimeout(t); }
  }
  try {
    const secret = (request.headers.get("x-cron-secret") || "").trim();
    if (!secret) return json({ error: "missing secret" }, 401);
    if (!env.RESEND_API_KEY) return json({ error: "RESEND_API_KEY not set" });
    const anon = env.SUPABASE_ANON_KEY || ANON;
    const rpc = (fn, args) => tfetch((env.SUPABASE_URL || SUPA) + "/rest/v1/rpc/" + fn, {
      method: "POST", headers: { apikey: anon, "Content-Type": "application/json" }, body: JSON.stringify(args)
    });

    const dRes = await rpc("web_leads_for_send", { p_secret: secret });
    const due = await dRes.json().catch(() => null);
    if (!dRes.ok) return json({ error: "could not load leads" }, dRes.status === 401 ? 401 : 200);
    if (!Array.isArray(due) || !due.length) return json({ ok: true, due: 0, sent: 0 });

    const from = (env.INVITE_FROM || "Space Work Orbit <invites@spacework.ai>").trim();
    const origin = new URL(request.url).origin;
    const sent = [], failed = [], errors = [];
    for (const l of due) {
      try {
        const mail = { from, to: l.recipients, subject: subjectFor(l), html: buildHtml(l, origin), text: buildText(l, origin) };
        if (l.email) mail.reply_to = l.email;   // Reply answers the person who wrote
        const res = await tfetch("https://api.resend.com/emails", {
          method: "POST",
          // the same lead asked for twice within a day is one email
          headers: { Authorization: "Bearer " + String(env.RESEND_API_KEY).trim(), "Content-Type": "application/json", "Idempotency-Key": "web-lead-" + l.id },
          body: JSON.stringify(mail)
        });
        const sj = await res.json().catch(() => ({}));
        if (res.ok) sent.push(l.id);
        else { failed.push(l.id); errors.push((sj && sj.message) || ("Resend " + res.status)); }
      } catch (e) { failed.push(l.id); errors.push(String((e && e.name) || e)); }
    }
    await rpc("web_leads_mark", { p_secret: secret, p_sent: sent, p_failed: failed, p_error: errors.join("; ") });
    return json({ ok: true, due: due.length, sent: sent.length, failed: failed.length });
  } catch (e) {
    return json({ error: String((e && e.message) || e) });
  }
}

function esc(s) {
  return String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}
export function subjectFor(l) {
  const s = (l.type === "document_request" ? "Website request for " + l.document : "New website message") + " from " + l.name + (l.from_company ? ", " + l.from_company : "");
  return s.replace(/[\r\n]+/g, " ").slice(0, 150);
}
function rows(l) {
  return [["Name", l.name], ["Company", l.from_company], ["Email", l.email], ["Phone", l.phone], ["Asked for", l.document],
    ["Language", LANG[l.language]], ["Page", l.page_url], ["In Orbit", l.known_client ? "Already a contact" : ""]].filter((r) => r[1]);
}
const link = (l, origin) => origin + "/#/crm/crm.web/renderWebLeadForm/" + encodeURIComponent(l.lead_id);
export function buildText(l, origin) {
  return rows(l).map((r) => r[0] + ": " + r[1]).concat(l.message ? ["", l.message] : [], ["", "Open in Orbit: " + link(l, origin)]).join("\n");
}
export function buildHtml(l, origin) {
  return '<div style="font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;font-size:15px;color:#1a1a2e;max-width:560px">'
    + '<p style="margin:0 0 10px"><b>' + (l.type === "document_request" ? "Someone asked for a document on your website" : "New message from your website") + "</b> &middot; " + esc(l.company) + "</p>"
    + '<table style="border-collapse:collapse;font-size:15px">' + rows(l).map((r) => '<tr><td style="padding:4px 14px 4px 0;color:#555;vertical-align:top">' + r[0] + '</td><td style="padding:4px 0">' + esc(r[1]) + "</td></tr>").join("") + "</table>"
    + (l.message ? '<div dir="auto" style="background:#f4f4f7;border-radius:10px;padding:10px 12px;margin:12px 0;white-space:pre-wrap">' + esc(l.message) + "</div>" : "")
    + '<p style="margin:16px 0"><a href="' + esc(link(l, origin)) + '" style="background:#5b4ef5;color:#fff;text-decoration:none;padding:10px 16px;border-radius:8px;display:inline-block">Open in Orbit</a></p></div>';
}
