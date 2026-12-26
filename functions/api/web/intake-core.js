// Shared by /api/web/lead and /api/web/visit: what a company's own website sends to
// Orbit. Public on purpose (a visitor has no login), so everything a stranger could
// abuse is handled here or in the database function behind it (318):
//   - only the addresses in website_connections may send, and each speaks for its company
//   - the body is cut off at a small size while it is being read
//   - the database counts requests per sender. It is given a one-way code that changes
//     every day, never the IP address
//   - WEB_INTAKE_SECRET (Cloudflare environment) proves to the database that the request
//     came through here. It is never sent to a browser.
// Errors carry ok:false and a message. Cloudflare replaces 5xx answers with a page of its
// own, so a failure on our side is a 200 with ok:false and error "try_again".
const SUPA = "https://hlkwzbkgkwywomuvilwe.supabase.co";
const ANON = "sb_publishable_lp-wGR9RM2Ws-BvA-Z5XpQ_F_YZk1SW";
const STATUS = { origin: 403, too_large: 413, rate_limited: 429, try_again: 200, method: 405 };

let origins = null, originsAt = 0;   // kept a few minutes per server, so a preflight costs nothing

async function rpc(env, fn, args) {
  const anon = env.SUPABASE_ANON_KEY || ANON;
  const c = new AbortController(), t = setTimeout(() => c.abort(), 12000);
  try {
    const r = await fetch((env.SUPABASE_URL || SUPA) + "/rest/v1/rpc/" + fn, {
      method: "POST", signal: c.signal,
      headers: { apikey: anon, "Content-Type": "application/json" },
      body: JSON.stringify(args)
    });
    const j = await r.json().catch(() => null);
    if (!r.ok) throw new Error(fn + " " + r.status + " " + ((j && j.message) || ""));
    return j;
  } finally { clearTimeout(t); }
}

async function allowed(env, origin) {
  if (!origin) return false;
  if (!origins || Date.now() - originsAt > 300000) {
    origins = await rpc(env, "web_origins", { p_secret: env.WEB_INTAKE_SECRET }) || {};
    originsAt = Date.now();
  }
  return Object.prototype.hasOwnProperty.call(origins, origin.toLowerCase());
}

// The body as text, or null once it passes the limit.
async function readBody(request, max) {
  if (Number(request.headers.get("content-length") || 0) > max) return null;
  if (!request.body) return "";
  const reader = request.body.getReader(), parts = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > max) { await reader.cancel().catch(() => {}); return null; }
    parts.push(value);
  }
  const all = new Uint8Array(size); let at = 0;
  parts.forEach((p) => { all.set(p, at); at += p.byteLength; });
  return new TextDecoder().decode(all);
}

async function senderCode(env, request) {
  const enc = new TextEncoder(), day = new Date().toISOString().slice(0, 10);
  const key = await crypto.subtle.importKey("raw", enc.encode(env.WEB_INTAKE_SECRET), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, enc.encode(day + "|" + (request.headers.get("cf-connecting-ip") || "")));
  return Array.from(new Uint8Array(sig).slice(0, 16)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

// spec: { fn, max, args(request, data, client) }
export async function intake(context, spec) {
  const { request, env } = context, origin = request.headers.get("Origin") || "";
  let ok = false;
  const headers = () => {
    const h = { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", Vary: "Origin" };
    if (ok) {
      h["Access-Control-Allow-Origin"] = origin;
      h["Access-Control-Allow-Methods"] = "POST, OPTIONS";
      h["Access-Control-Allow-Headers"] = "Content-Type";
      h["Access-Control-Max-Age"] = "86400";
    }
    return h;
  };
  const refuse = (error, message, extra) => new Response(JSON.stringify(Object.assign({ ok: false, error, message }, extra)),
    { status: STATUS[error] || 400, headers: headers() });
  try {
    if (!env.WEB_INTAKE_SECRET) { console.error("WEB_INTAKE_SECRET is not set"); return refuse("try_again", "This service is not ready yet. Please try again later."); }
    ok = await allowed(env, origin);
    if (request.method === "OPTIONS") return new Response(null, { status: ok ? 204 : 403, headers: headers() });
    if (request.method !== "POST") return refuse("method", "Send a POST request.");
    if (!ok) return refuse("origin", "This website is not connected to Orbit.");
    const text = await readBody(request, spec.max);
    if (text === null) return refuse("too_large", "The request is too large.");
    let data = null;
    // a NUL character is valid JSON that no database text can hold
    try { data = JSON.parse(text.replace(/\\u0000/g, "")); } catch (e) { data = null; }
    if (!data || typeof data !== "object" || Array.isArray(data)) return refuse("invalid", "The request is not valid JSON.", { field: "body" });
    const out = await rpc(env, spec.fn, Object.assign({ p_secret: env.WEB_INTAKE_SECRET, p_origin: origin, p_client: await senderCode(env, request), p_data: data }, spec.args ? spec.args(request) : {}));
    if (!out || out.ok !== true) return refuse((out && out.error) || "try_again", (out && out.message) || "Please try again.", out && out.field ? { field: out.field } : {});
    return new Response(JSON.stringify(out), { status: 200, headers: headers() });
  } catch (e) {
    console.error(spec.fn, String((e && e.message) || e));
    return refuse("try_again", "We could not save this just now. Please try again.");
  }
}
