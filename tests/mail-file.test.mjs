// Email files opened straight from Outlook: who gets one, what never leaves the server,
// and what happens when the email was filed in another folder.
import { test } from "node:test";
import assert from "node:assert";
import { onRequestPost } from "../functions/api/mail-file.js";

const ATT = "11111111-2222-3333-4444-555555555555";
const env = { WEB_INTAKE_SECRET: "server-secret", MS_CLIENT_ID: "c", MS_CLIENT_SECRET: "cs", MS_TENANT_ID: "t" };
const src = (box, more) => ({ mailbox: box, message: "old", internet_id: "<o'neil@x>", att: "a1", name: "plan.pdf", mime: "application/pdf", bytes: 4, refresh_token: "mailbox-key", ...more });
function world(source, graph) {
  const calls = [];
  globalThis.fetch = async (url, opts) => {
    calls.push({ url: String(url), opts });
    if (url.includes("email_attachment_source")) return Response.json(source);
    if (url.includes("/oauth2/")) return Response.json({ access_token: "graph-token", expires_in: 3600 });
    return graph(String(url));
  };
  return calls;
}
const open = (headers, att = ATT) => onRequestPost({ env, request: new Request("https://orbit.example/api/mail-file", { method: "POST", headers, body: JSON.stringify({ att }) }) });
const signedIn = { Authorization: "Bearer person" };

test("nobody gets a file without signing in, and the database decides who may see it", async () => {
  let calls = world({ error: "This file is not available to you." }, () => assert.fail("Outlook must not be asked"));
  assert.match((await (await open({})).json()).error, /Sign in/);
  assert.equal(calls.length, 0);
  const r = await open(signedIn);
  assert.equal(r.headers.get("X-Orbit-File"), null);
  assert.match((await r.json()).error, /not available to you/);
  assert.equal(calls[0].opts.headers.Authorization, "Bearer person");
});

test("the file passes through, and the mailbox key stays on the server", async () => {
  world(src("a@x.com"), () => new Response("%PDF", { headers: { "content-type": "text/html" } }));
  const r = await open(signedIn), body = await r.text();
  assert.equal(r.headers.get("X-Orbit-File"), "1");
  assert.equal(r.headers.get("Content-Type"), "application/octet-stream");
  assert.equal(body, "%PDF");
  assert.ok(!JSON.stringify([...r.headers]).match(/mailbox-key|graph-token|server-secret/));
});

test("an email filed in another folder is found by its own number", async () => {
  const calls = world(src("b@x.com"), (u) => {
    if (u.includes("/messages/old/")) return new Response("", { status: 404 });
    if (u.includes("$filter=")) return Response.json({ value: [{ id: "new" }] });
    if (u.includes("/attachments?")) return Response.json({ value: [{ id: "z", name: "logo.png", size: 4 }, { id: "a9", name: "plan.pdf", size: 4 }] });
    return new Response(u.includes("/messages/new/attachments/a9/$value") ? "%PDF" : "", { status: 200 });
  });
  assert.equal(await (await open(signedIn)).text(), "%PDF");
  assert.ok(calls.some((c) => decodeURIComponent(c.url).includes("eq '<o''neil@x>'")));
});

test("a deleted email, a busy Outlook and a mailbox that is not connected each say so", async () => {
  world(src("c@x.com"), (u) => (u.includes("$filter=") ? Response.json({ value: [] }) : new Response("", { status: 404 })));
  assert.match((await (await open(signedIn)).json()).error, /no longer in Outlook/);
  world(src("d@x.com"), () => new Response("", { status: 429 }));
  assert.match((await (await open(signedIn)).json()).error, /busy/);
  world(src("e@x.com", { refresh_token: null }), () => assert.fail());
  assert.match((await (await open(signedIn)).json()).error, /not connected/);
});
