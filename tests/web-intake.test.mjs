// The two public doors a company's website posts to (functions/api/web): who may send,
// how much, what the database is told about the sender, and what a browser gets back.
// The database is played by a fake; its own rules live in 318. No network.
import test from "node:test";
import assert from "node:assert";
import { onRequest as lead } from "../functions/api/web/lead.js";
import { onRequest as visit } from "../functions/api/web/visit.js";
import { subjectFor, buildHtml } from "../functions/api/send-web-leads.js";

const env = { WEB_INTAKE_SECRET: "test-only-0123456789012345678901234567" };
const SITE = "https://www.algecoltd.com";
let calls = [], answer = { ok: true };
globalThis.fetch = async (url, opts) => {
  const fn = url.split("/").pop(), args = JSON.parse(opts.body);
  if (fn === "web_origins") return Response.json({ [SITE]: "co" });
  calls.push({ fn, args });
  if (answer instanceof Error) throw answer;
  return Response.json(answer);
};
const send = (fn, body, h = {}, method = "POST") => {
  calls = [];
  return fn({ env, request: new Request("https://orbit.example/api/web/x", { method, headers: { Origin: SITE, "cf-connecting-ip": "203.0.113.9", "cf-ipcountry": "LB", ...h }, body: method === "POST" ? body : undefined }) });
};

test("a page view sent by sendBeacon as text/plain is taken, with its country and no IP address", async () => {
  const r = await send(visit, JSON.stringify({ page: "services" }), { "Content-Type": "text/plain;charset=UTF-8" });
  assert.equal(r.status, 200);
  assert.equal(r.headers.get("access-control-allow-origin"), SITE);
  assert.equal(calls[0].fn, "web_visit_submit");
  assert.equal(calls[0].args.p_country, "LB");
  assert.match(calls[0].args.p_client, /^[0-9a-f]{32}$/);
  assert.ok(!JSON.stringify(calls).includes("203.0.113.9"));
});
test("a lead is preflighted, and only for a connected website", async () => {
  const ok = await send(lead, null, {}, "OPTIONS");
  assert.equal(ok.status, 204);
  assert.equal(ok.headers.get("access-control-allow-headers"), "Content-Type");
  const no = await send(lead, null, { Origin: "https://evil.example" }, "OPTIONS");
  assert.equal(no.status, 403);
  assert.equal(no.headers.get("access-control-allow-origin"), null);
});
test("another website, a missing origin and a GET are refused before the database is asked", async () => {
  for (const [h, m, st] of [[{ Origin: "https://evil.example" }, "POST", 403], [{ Origin: "" }, "POST", 403], [{ Origin: "constructor" }, "POST", 403], [{}, "GET", 405]]) {
    const r = await send(lead, "{}", h, m);
    assert.equal(r.status, st); assert.equal(calls.length, 0); assert.equal((await r.json()).ok, false);
  }
});
test("an oversized or broken body never reaches the database", async () => {
  let r = await send(lead, JSON.stringify({ message: "x".repeat(40000) }));
  assert.equal(r.status, 413); assert.equal(calls.length, 0);
  for (const b of ["{", "[]", "null", "", "7"]) { r = await send(visit, b); assert.equal(r.status, 400); assert.equal(calls.length, 0); }
});
test("a refusal keeps its field, and a failure on our side is a readable answer that gives nothing away", async () => {
  answer = { ok: false, error: "required", field: "name", message: "Please fill in: name." };
  let r = await send(lead, "{}"); assert.equal(r.status, 400); assert.equal((await r.json()).field, "name");
  answer = { ok: false, error: "rate_limited", message: "Later." };
  r = await send(lead, "{}"); assert.equal(r.status, 429);
  answer = new Error("secret detail"); const log = console.error; console.error = () => {};
  r = await send(lead, "{}"); console.error = log;
  const j = await r.json(); assert.equal(r.status, 200); assert.equal(j.ok, false); assert.equal(j.error, "try_again"); assert.ok(!JSON.stringify(j).includes("secret"));
  answer = { ok: true };
});
test("the lead email shows what was typed and never runs it", () => {
  const l = { id: "1", lead_id: "2", type: "document_request", document: "Company profile", name: "<img src=x onerror=1>\nBcc: a@b.c", company: "ALGECO", message: "<script>1</script>" };
  assert.ok(!/[\r\n]/.test(subjectFor(l)));
  const h = buildHtml(l, "https://orbit.example");
  assert.ok(!h.includes("<script>") && !h.includes("<img"));
});
