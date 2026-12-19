// Cloudflare Pages Function  ->  /api/send-push
// Rung by the database (pg_net) the moment a notification is written for
// someone with a phone set up, and by a two-minute cron that retries anything
// still waiting (supabase/280-web-push.sql). It asks Supabase for the pending
// pushes, encrypts and sends each to the person's devices, then marks them.
// The shared x-cron-secret is checked inside the Postgres functions (it never
// lives in this file). The VAPID key pair lives only in the Cloudflare
// environment (VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY). Always returns JSON.
//
// GET returns the public key, which the browser needs to subscribe.
import { sendPush, plan } from "./webpush-core.js";

const SUPA = "https://hlkwzbkgkwywomuvilwe.supabase.co";
const ANON = "sb_publishable_lp-wGR9RM2Ws-BvA-Z5XpQ_F_YZk1SW";
const VERSION = "send-push-v1";
const H = { "Content-Type": "application/json", "Cache-Control": "no-store" };
const json = (o) => new Response(JSON.stringify(o), { status: 200, headers: H });

export async function onRequestGet(context) {
  const { env } = context;
  return json({ ok: true, version: VERSION, publicKey: (env.VAPID_PUBLIC_KEY || "").trim() || null });
}

export async function onRequestPost(context) {
  const { request, env } = context;
  async function tfetch(url, opts, ms) {
    const c = new AbortController(); const t = setTimeout(() => c.abort(), ms || 12000);
    try { return await fetch(url, Object.assign({}, opts, { signal: c.signal })); }
    finally { clearTimeout(t); }
  }
  try {
    const secret = (request.headers.get("x-cron-secret") || "").trim();
    if (!secret) return json({ ok: false, error: "missing secret" });
    const vapid = { publicKey: (env.VAPID_PUBLIC_KEY || "").trim(), privateKey: (env.VAPID_PRIVATE_KEY || "").trim(), subject: (env.VAPID_SUBJECT || "mailto:no-reply@spacework.ai").trim() };
    if (!vapid.publicKey || !vapid.privateKey) return json({ ok: false, error: "VAPID keys not set" });
    const supaUrl = env.SUPABASE_URL || SUPA;
    const anon = env.SUPABASE_ANON_KEY || ANON;
    const rpcHdr = { apikey: anon, Authorization: "Bearer " + anon, "Content-Type": "application/json" };
    const rpc = (fn, args) => tfetch(supaUrl + "/rest/v1/rpc/" + fn, { method: "POST", headers: rpcHdr, body: JSON.stringify(args) }, 12000);

    const dRes = await rpc("push_for_send", { p_secret: secret });
    const due = await dRes.json().catch(() => null);
    if (!dRes.ok) return json({ ok: false, error: "could not load pushes", detail: due });
    if (!Array.isArray(due) || !due.length) return json({ ok: true, due: 0, sent: 0 });

    const sent = [], failed = [], okSubs = new Set(), gone = new Set(), bad = new Set(), errors = [];
    const jobs = plan(due);
    await Promise.all(jobs.map(async (j) => {
      if (!j.subs.length) { sent.push(...j.ids); return; }   // device removed meanwhile: nothing to send
      let delivered = false, retry = false;
      for (const s of j.subs) {
        try {
          const r = await sendPush(s, j.msg, vapid, { urgency: j.urgency, topic: j.msg.tag, fetch: (u, o) => tfetch(u, o, 10000) });
          if (r.ok) { delivered = true; okSubs.add(s.id); }
          else if (r.gone) gone.add(s.id);
          else { bad.add(s.id); errors.push(r.error); if (r.status === 429 || r.status >= 500) retry = true; }
        } catch (e) { bad.add(s.id); retry = true; errors.push(String((e && e.message) || e)); }
      }
      if (delivered || !retry) sent.push(...j.ids); else failed.push(...j.ids);
    }));
    await rpc("push_mark", {
      p_secret: secret, p_sent: sent, p_failed: failed,
      p_ok_subs: [...okSubs], p_gone_subs: [...gone], p_bad_subs: [...bad].filter((x) => !okSubs.has(x) && !gone.has(x)),
      p_error: [...new Set(errors)].join("; ").slice(0, 500)
    });
    return json({ ok: true, due: due.length, pushes: jobs.length, sent: sent.length, failed: failed.length, gone: gone.size });
  } catch (e) {
    return json({ ok: false, error: String((e && e.message) || e) });
  }
}
