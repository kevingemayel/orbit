// Cloudflare Pages Function  ->  /api/send-order-alerts
// Rung by the database (pg_net) the moment a website order is saved, and by a cron that
// retries whatever has not gone out. The order is already stored by then, so a failed
// email never costs one. The shared x-cron-secret is checked inside the Postgres
// functions; the Resend key lives only in the Cloudflare environment.
const SUPA = "https://hlkwzbkgkwywomuvilwe.supabase.co";
const ANON = "sb_publishable_lp-wGR9RM2Ws-BvA-Z5XpQ_F_YZk1SW";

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

    const dRes = await rpc("website_order_alerts_for_send", { p_secret: secret });
    const due = await dRes.json().catch(() => null);
    if (!dRes.ok) return json({ error: "could not load orders" }, dRes.status === 401 ? 401 : 200);
    if (!Array.isArray(due) || !due.length) return json({ ok: true, due: 0, sent: 0 });

    const from = (env.INVITE_FROM || "Space Work Orbit <invites@spacework.ai>").trim();
    const origin = new URL(request.url).origin;
    const sent = [], failed = [], errors = [];
    for (const o of due) {
      try {
        const mail = { from, to: o.recipients, subject: subjectFor(o), html: buildHtml(o, origin), text: buildText(o, origin) };
        // Reply answers the customer. The shop does not check what was typed, and Resend
        // refuses the whole email over a bad address, so only a sound one is used.
        if (/^[^@\s<>,;"]+@[^@\s<>,;"]+\.[^@\s<>,;".]+$/.test(o.email || "")) mail.reply_to = o.email;
        const res = await tfetch("https://api.resend.com/emails", {
          method: "POST",
          // the same order asked for twice within a day is one email
          headers: { Authorization: "Bearer " + String(env.RESEND_API_KEY).trim(), "Content-Type": "application/json", "Idempotency-Key": "web-order-" + o.id },
          body: JSON.stringify(mail)
        });
        const sj = await res.json().catch(() => ({}));
        if (res.ok) sent.push(o.id);
        else { failed.push(o.id); errors.push((sj && sj.message) || ("Resend " + res.status)); }
      } catch (e) { failed.push(o.id); errors.push(String((e && e.name) || e)); }
    }
    await rpc("website_order_alerts_mark", { p_secret: secret, p_sent: sent, p_failed: failed, p_error: errors.join("; ") });
    return json({ ok: true, due: due.length, sent: sent.length, failed: failed.length });
  } catch (e) {
    return json({ error: String((e && e.message) || e) });
  }
}

function esc(s) {
  return String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}
const money = (o, v) => ((o.currency || "") + " " + Number(v || 0).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 })).trim();
const link = (o, origin) => origin + "/?order=" + encodeURIComponent(o.id);
export function subjectFor(o) {
  return ("New " + o.company + " order " + (o.number || "") + " from " + (o.customer || "a customer") + ", " + money(o, o.total)).replace(/[\r\n]+/g, " ").slice(0, 150);
}
export function buildText(o, origin) {
  return ["New website order for " + o.company + ": " + (o.number || ""), ""]
    .concat((o.lines || []).map((l) => Number(l.qty) + " x " + l.name + ": " + money(o, l.amount)), ["Total: " + money(o, o.total), "", o.note || "", "", "Open in Orbit: " + link(o, origin)]).join("\n");
}
export function buildHtml(o, origin) {
  const row = (a, b, st) => '<tr><td style="padding:4px 14px 4px 0;' + st + '">' + a + '</td><td style="padding:4px 0;text-align:right;white-space:nowrap;' + st + '">' + b + "</td></tr>";
  return '<div style="font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;font-size:15px;color:#1a1a2e;max-width:560px">'
    + '<p style="margin:0 0 10px"><b>New website order ' + esc(o.number) + "</b> &middot; " + esc(o.company) + "</p>"
    + '<table style="border-collapse:collapse;font-size:15px">' + (o.lines || []).map((l) => row(esc(Number(l.qty)) + " x " + esc(l.name), esc(money(o, l.amount)), "vertical-align:top")).join("")
    + row("Total", esc(money(o, o.total)), "font-weight:600;border-top:1px solid #ddd") + "</table>"
    + (o.note ? '<div dir="auto" style="background:#f4f4f7;border-radius:10px;padding:10px 12px;margin:12px 0;white-space:pre-wrap">' + esc(o.note) + "</div>" : "")
    + '<p style="margin:16px 0"><a href="' + esc(link(o, origin)) + '" style="background:#5b4ef5;color:#fff;text-decoration:none;padding:10px 16px;border-radius:8px;display:inline-block">Open in Orbit</a></p></div>';
}
