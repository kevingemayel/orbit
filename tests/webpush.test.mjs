// Web Push sender (functions/api/webpush-core.js): checks that what it sends a
// phone can actually be read. Plays the phone's side of RFC 8291: decrypts the
// message with the subscription's private key and auth secret, and verifies the
// VAPID signature with the public key. No network, node built-ins only.
import test from "node:test";
import assert from "node:assert";
import { encryptPayload, vapidHeader, makeVapidKeys, sendPush, plan, b64u, unb64u } from "../functions/api/webpush-core.js";

const enc = new TextEncoder(), dec = new TextDecoder();
async function hkdf(salt, ikm, info, len) {
  const k = await crypto.subtle.importKey("raw", ikm, "HKDF", false, ["deriveBits"]);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt, info }, k, len * 8));
}
const cat = (...p) => { const o = new Uint8Array(p.reduce((a, x) => a + x.length, 0)); let i = 0; for (const x of p) { o.set(x, i); i += x.length; } return o; };

// a browser's subscription: its own key pair and auth secret
async function fakeBrowser() {
  const kp = await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, ["deriveBits"]);
  const pub = new Uint8Array(await crypto.subtle.exportKey("raw", kp.publicKey));
  const auth = crypto.getRandomValues(new Uint8Array(16));
  return { kp, pub, auth, sub: { endpoint: "https://web.push.apple.com/QGuQyavXutnMH-test", p256dh: b64u(pub), auth: b64u(auth) } };
}
async function browserDecrypt(b, body) {
  const salt = body.slice(0, 16);
  const rs = new DataView(body.buffer, body.byteOffset).getUint32(16);
  const idlen = body[20];
  const asPub = body.slice(21, 21 + idlen);
  const ct = body.slice(21 + idlen);
  assert.equal(rs, 4096); assert.equal(idlen, 65);
  const asKey = await crypto.subtle.importKey("raw", asPub, { name: "ECDH", namedCurve: "P-256" }, false, []);
  const shared = new Uint8Array(await crypto.subtle.deriveBits({ name: "ECDH", public: asKey }, b.kp.privateKey, 256));
  const ikm = await hkdf(b.auth, shared, cat(enc.encode("WebPush: info\0"), b.pub, asPub), 32);
  const cek = await hkdf(salt, ikm, enc.encode("Content-Encoding: aes128gcm\0"), 16);
  const nonce = await hkdf(salt, ikm, enc.encode("Content-Encoding: nonce\0"), 12);
  const key = await crypto.subtle.importKey("raw", cek, "AES-GCM", false, ["decrypt"]);
  const plain = new Uint8Array(await crypto.subtle.decrypt({ name: "AES-GCM", iv: nonce }, key, ct));
  assert.equal(plain[plain.length - 1], 2, "last record delimiter");
  return dec.decode(plain.slice(0, -1));
}

test("a phone can decrypt the push Orbit sends", async () => {
  const b = await fakeBrowser();
  const msg = JSON.stringify({ title: "New applicant: Rita Haddad", body: "Procurement Officer \u00b7 ALGECO", url: "/?notif=x" });
  const body = await encryptPayload(msg, b.sub.p256dh, b.sub.auth);
  assert.equal(await browserDecrypt(b, body), msg);
});

test("the VAPID header is a valid ES256 token for the push service", async () => {
  const keys = await makeVapidKeys();
  assert.equal(unb64u(keys.publicKey).length, 65);
  assert.equal(unb64u(keys.privateKey).length, 32);
  const h = await vapidHeader("https://web.push.apple.com/abc", keys.publicKey, keys.privateKey, "mailto:no-reply@spacework.ai");
  const m = /^vapid t=([^.]+)\.([^.]+)\.([^,]+), k=(.+)$/.exec(h);
  assert.ok(m, h);
  assert.equal(m[4], keys.publicKey);
  const claims = JSON.parse(dec.decode(unb64u(m[2])));
  assert.equal(claims.aud, "https://web.push.apple.com");
  assert.ok(claims.exp > Date.now() / 1000 && claims.exp <= Date.now() / 1000 + 86400, "exp within 24 h (Apple rejects more)");
  assert.match(claims.sub, /^mailto:/);
  const pub = await crypto.subtle.importKey("raw", unb64u(keys.publicKey), { name: "ECDSA", namedCurve: "P-256" }, false, ["verify"]);
  const ok = await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, pub, unb64u(m[3]), enc.encode(m[1] + "." + m[2]));
  assert.ok(ok, "signature verifies");
});

test("sendPush posts an encrypted body and reports a dropped device", async () => {
  const keys = await makeVapidKeys(), b = await fakeBrowser();
  let seen;
  const fakeFetch = async (url, o) => { seen = { url, o }; return new Response("", { status: 410 }); };
  const r = await sendPush(b.sub, { title: "t", body: "b" }, keys, { fetch: fakeFetch, topic: "ask-1234", urgency: "high" });
  assert.equal(seen.url, b.sub.endpoint);
  assert.equal(seen.o.headers["Content-Encoding"], "aes128gcm");
  assert.equal(seen.o.headers.Urgency, "high");
  assert.ok(/^vapid t=/.test(seen.o.headers.Authorization));
  assert.equal(JSON.parse(await browserDecrypt(b, seen.o.body)).title, "t");
  assert.equal(r.gone, true);
});

test("a burst for one person becomes one summary push", () => {
  const subs = [{ id: "s1" }];
  const row = (i, u) => ({ id: "q" + i, user_id: u, notification_id: "n" + i, kind: "reminder", title: "Task overdue " + i, body: "Beac", company: "ALGECO", companies: 2, subs });
  const many = plan([1, 2, 3, 4, 5].map((i) => row(i, "u1")).concat([row(9, "u2")]));
  assert.equal(many.length, 2);
  assert.equal(many[0].ids.length, 5);
  assert.match(many[0].msg.title, /^5 new notifications/);
  assert.equal(many[1].msg.body, "Beac \u00b7 ALGECO", "company named when the person has more than one");
  const one = plan([Object.assign(row(1, "u1"), { companies: 1 })]);
  assert.equal(one[0].msg.body, "Beac");
  assert.equal(one[0].msg.url, "/?notif=n1");
});
