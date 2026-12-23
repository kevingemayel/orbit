// Cloudflare Pages Function  ->  /api/clock-sync
// Called every half hour by the database scheduler (pg_cron -> pg_net), and when somebody
// presses "Check now", with the shared x-cron-secret header. It asks Supabase which online
// time clocks are due, reads the new punches of each from HikCentral Connect (also sold as
// Hik-Connect for Teams) and hands them back; the database turns them into time sheet days.
// The secret is verified inside the Postgres functions and never lives in this file.
import { hikToken, hikPunches } from "./clock-core.js";

const SUPA = "https://hlkwzbkgkwywomuvilwe.supabase.co";
const ANON = "sb_publishable_lp-wGR9RM2Ws-BvA-Z5XpQ_F_YZk1SW";
const VERSION = "clock-v1";
const H = { "Content-Type": "application/json" };
const json = (o, s) => new Response(JSON.stringify(o), { status: s || 200, headers: H });

export async function onRequestGet() { return json({ ok: true, version: VERSION }); }

export async function onRequestPost({ request, env }) {
  const secret = (request.headers.get("x-cron-secret") || "").trim();
  if (!secret) return json({ error: "missing secret" }, 401);
  const url = env.SUPABASE_URL || SUPA, anon = env.SUPABASE_ANON_KEY || ANON;
  async function rpc(name, args) {
    const r = await fetch(url + "/rest/v1/rpc/" + name, { method: "POST", headers: { apikey: anon, Authorization: "Bearer " + anon, ...H }, body: JSON.stringify({ p_secret: secret, ...args }) });
    const j = await r.json().catch(() => null);
    if (!r.ok) throw new Error((j && j.message) || "database " + r.status);
    return j;
  }
  try {
    const body = await request.json().catch(() => ({}));
    const list = await rpc("clock_due", { p_source: (body && body.source) || null });
    const out = [];
    for (const s of list || []) {
      let got = { rows: [], sample: null }, error = null;
      try {
        const auth = await hikToken(fetch, s);
        got = await hikPunches(fetch, auth, s, new Date());
        error = got.error;
      } catch (e) { error = String((e && e.message) || e); }
      const saved = await rpc("clock_ingest", { p_source: s.id, p_rows: got.rows, p_error: error, p_sample: got.sample });
      out.push({ source: s.id, read: got.rows.length, saved, error });
    }
    return json({ ok: true, clocks: out });
  } catch (e) { return json({ ok: false, error: String((e && e.message) || e) }); }
}
