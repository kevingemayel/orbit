// Web Push, written against the standards so it needs no npm package:
//   RFC 8291 (message encryption, aes128gcm), RFC 8188 (the record format) and
//   RFC 8292 (VAPID, the signed "this is Orbit" header).
// Imported by functions/api/send-push.js. Pure WebCrypto, so it runs the same
// on Cloudflare and in Node (tests/webpush.test.mjs decrypts what it encrypts).
// Exports no onRequest handler, so Pages does not serve it as a route.
//
// Keys: VAPID_PUBLIC_KEY is the 65-byte uncompressed P-256 point, VAPID_PRIVATE_KEY
// the 32-byte private scalar, both base64url. They live only in the Cloudflare
// environment; the public one is handed to the browser by GET /api/send-push.

const enc = new TextEncoder();

export function b64u(bytes) {
  const b = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  let s = "";
  for (let i = 0; i < b.length; i++) s += String.fromCharCode(b[i]);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
export function unb64u(str) {
  const s = String(str || "").replace(/-/g, "+").replace(/_/g, "/");
  const bin = atob(s + "===".slice((s.length + 3) % 4));
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}
function concat(...parts) {
  const n = parts.reduce((a, p) => a + p.length, 0);
  const out = new Uint8Array(n); let o = 0;
  for (const p of parts) { out.set(p, o); o += p.length; }
  return out;
}
// HKDF extract + expand in one step (what WebCrypto's HKDF does)
async function hkdf(salt, ikm, info, len) {
  const k = await crypto.subtle.importKey("raw", ikm, "HKDF", false, ["deriveBits"]);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt, info }, k, len * 8));
}

// RFC 8291: encrypt one message for one browser subscription.
// p256dh and auth are the subscription's keys, base64url, as the browser gives them.
export async function encryptPayload(payload, p256dh, auth, opts) {
  const uaPub = unb64u(p256dh), authSecret = unb64u(auth);
  if (uaPub.length !== 65 || authSecret.length !== 16) throw new Error("bad subscription keys");
  const as = (opts && opts.serverKeys) || await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, ["deriveBits"]);
  const asPub = new Uint8Array(await crypto.subtle.exportKey("raw", as.publicKey));
  const uaKey = await crypto.subtle.importKey("raw", uaPub, { name: "ECDH", namedCurve: "P-256" }, false, []);
  const shared = new Uint8Array(await crypto.subtle.deriveBits({ name: "ECDH", public: uaKey }, as.privateKey, 256));
  const ikm = await hkdf(authSecret, shared, concat(enc.encode("WebPush: info\0"), uaPub, asPub), 32);
  const salt = (opts && opts.salt) || crypto.getRandomValues(new Uint8Array(16));
  const cek = await hkdf(salt, ikm, enc.encode("Content-Encoding: aes128gcm\0"), 16);
  const nonce = await hkdf(salt, ikm, enc.encode("Content-Encoding: nonce\0"), 12);
  const body = typeof payload === "string" ? enc.encode(payload) : payload;
  const plain = concat(body, new Uint8Array([2]));          // 0x02 = last (and only) record
  const key = await crypto.subtle.importKey("raw", cek, "AES-GCM", false, ["encrypt"]);
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce }, key, plain));
  const header = new Uint8Array(21);
  header.set(salt, 0);
  new DataView(header.buffer).setUint32(16, 4096);          // record size
  header[20] = asPub.length;                                // key id length
  return concat(header, asPub, ct);
}

// RFC 8292: the Authorization header proving the push comes from Orbit.
export async function vapidHeader(endpoint, publicKey, privateKey, subject) {
  const pub = unb64u(publicKey);
  if (pub.length !== 65 || unb64u(privateKey).length !== 32) throw new Error("bad VAPID keys");
  const jwk = { kty: "EC", crv: "P-256", d: privateKey, x: b64u(pub.slice(1, 33)), y: b64u(pub.slice(33, 65)), ext: true };
  const key = await crypto.subtle.importKey("jwk", jwk, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const head = b64u(enc.encode(JSON.stringify({ typ: "JWT", alg: "ES256" })));
  const claims = b64u(enc.encode(JSON.stringify({
    aud: new URL(endpoint).origin,
    exp: Math.floor(Date.now() / 1000) + 12 * 3600,
    sub: subject || "mailto:no-reply@spacework.ai"
  })));
  const sig = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, enc.encode(head + "." + claims)));
  return "vapid t=" + head + "." + claims + "." + b64u(sig) + ", k=" + publicKey;
}

// Send one push. Returns { status, gone } where gone = the browser dropped this
// subscription (404/410) and it should be deleted.
export async function sendPush(sub, message, vapid, opts) {
  const o = opts || {};
  const body = await encryptPayload(JSON.stringify(message), sub.p256dh, sub.auth);
  const headers = {
    "Content-Type": "application/octet-stream",
    "Content-Encoding": "aes128gcm",
    TTL: String(o.ttl == null ? 86400 : o.ttl),
    Urgency: o.urgency || "normal",
    Authorization: await vapidHeader(sub.endpoint, vapid.publicKey, vapid.privateKey, vapid.subject)
  };
  if (o.topic) headers.Topic = String(o.topic).replace(/[^A-Za-z0-9_-]/g, "").slice(0, 32);
  const f = o.fetch || fetch;
  const res = await f(sub.endpoint, { method: "POST", headers, body });
  let text = "";
  if (!res.ok) { try { text = (await res.text()).slice(0, 200); } catch (e) { } }
  return { status: res.status, ok: res.ok, gone: res.status === 404 || res.status === 410, error: res.ok ? "" : ("push " + res.status + (text ? " " + text : "")) };
}

// Make a key pair (used once, to set the Cloudflare environment).
export async function makeVapidKeys() {
  const k = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign"]);
  const pub = new Uint8Array(await crypto.subtle.exportKey("raw", k.publicKey));
  const jwk = await crypto.subtle.exportKey("jwk", k.privateKey);
  return { publicKey: b64u(pub), privateKey: jwk.d };
}

// Several pushes for one person in the same run become one summary, so a burst
// (a morning of reminders) never buzzes the phone ten times.
export function plan(rows) {
  const byUser = new Map();
  for (const r of rows) {
    if (!byUser.has(r.user_id)) byUser.set(r.user_id, []);
    byUser.get(r.user_id).push(r);
  }
  const out = [];
  for (const [, list] of byUser) {
    const subs = (list[0] && Array.isArray(list[0].subs)) ? list[0].subs : [];
    const many = list.length > 3;
    const items = many ? [list] : list.map((r) => [r]);
    for (const group of items) {
      const r = group[0];
      const where = r.companies > 1 && r.company ? r.company : "";
      const msg = many
        ? { title: group.length + " new notifications in Orbit", body: group.slice(0, 3).map((g) => g.title).join("\n"), url: "/?notif=" + r.notification_id, tag: "orbit-batch" }
        : { title: r.title || "Orbit", body: [r.body, where].filter(Boolean).join(" \u00b7 "), url: "/?notif=" + r.notification_id, tag: (r.kind || "n") + "-" + (r.link_id || r.notification_id) };
      out.push({ ids: group.map((g) => g.id), subs, msg, urgency: /^(ask|approval|applicant|mention|push_test)/.test(r.kind || "") ? "high" : "normal" });
    }
  }
  return out;
}
