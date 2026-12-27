// Website order alerts: what the email says, and that one bad order never blocks another.
import { test } from "node:test";
import assert from "node:assert";
import { onRequestPost, subjectFor, buildHtml, buildText } from "../functions/api/send-order-alerts.js";

const order = { id: "o1", number: "SO/2026/0002", company: "Solid Work", customer: "Rita <b>Haddad</b>\nBcc: a@b.c", email: "rita@example.com", currency: "USD", total: 1350,
  note: "Online order - CASH ON DELIVERY\nNotes: <script>1</script>", recipients: ["shop@example.com"],
  lines: [{ name: "Pontile - 160 x 90 cm | Coated steel, Black", qty: 3, amount: 1350 }] };

test("the email shows the order and never runs what a customer typed", () => {
  assert.ok(!/[\r\n]/.test(subjectFor(order)));
  assert.match(subjectFor(order), /SO\/2026\/0002.*USD 1,350\.00/);
  const h = buildHtml(order, "https://orbit.example");
  assert.ok(!h.includes("<script>") && !h.includes("<b>Haddad"));
  assert.ok(h.includes("https://orbit.example/?order=o1"));
  assert.match(buildText(order, "https://orbit.example"), /3 x Pontile.*USD 1,350\.00/);
});

test("a mistyped customer email still sends, and one refused order does not stop the next", async () => {
  const mails = []; let marked;
  globalThis.fetch = async (url, opts) => {
    const body = JSON.parse(opts.body);
    if (url.endsWith("website_order_alerts_for_send")) return Response.json([{ ...order, id: "bad" }, { ...order, id: "o2", email: "rita@" }]);
    if (url.endsWith("website_order_alerts_mark")) { marked = body; return Response.json(1); }
    mails.push(body);
    return mails.length === 1 ? Response.json({ message: "no" }, { status: 422 }) : Response.json({ id: "x" });
  };
  const call = (h) => onRequestPost({ env: { RESEND_API_KEY: "test" }, request: new Request("https://orbit.example/api/send-order-alerts", { method: "POST", headers: h }) });
  assert.equal((await call({})).status, 401);
  assert.equal((await (await call({ "x-cron-secret": "s" })).json()).sent, 1);
  assert.deepEqual([marked.p_failed, marked.p_sent], [["bad"], ["o2"]]);
  assert.equal(mails[0].reply_to, "rita@example.com");
  assert.equal(mails[1].reply_to, undefined);
});
