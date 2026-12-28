// Reading punches from an online time clock, against a stand-in for the clock service.
// Names and records are invented.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const C = await import("data:text/javascript," + encodeURIComponent(readFileSync(new URL("../functions/api/clock-core.js", import.meta.url), "utf8")));

const src = { base_url: "https://ieu.hikcentralconnect.com", app_key: "k", app_secret: "s", time_zone: "Asia/Beirut", since: "2027-02-28T22:00:00Z" };
const rec = (first, last, t) => ({ recordGuid: "g", deviceName: "Door 1", personInfo: { baseInfo: { firstName: first, lastName: last, personCode: "7" } }, occurrenceTime: t });
const reply = (data, code = "0") => ({ ok: true, status: 200, json: async () => ({ errorCode: code, errorMsg: code === "0" ? "" : "bad key", data }) });

test("a token is asked from the account's address and the region it answers with is used", async () => {
  const a = await C.hikToken(async (u, o) => { assert.equal(u, "https://ieu.hikcentralconnect.com/api/hccgw/platform/v1/token/get"); assert.deepEqual(JSON.parse(o.body), { appKey: "k", secretKey: "s" }); return reply({ accessToken: "t", areaDomain: "https://isgp.hikcentralconnect.com" }); }, src);
  assert.deepEqual(a, { token: "t", base: "https://isgp.hikcentralconnect.com" });
});
test("keys and tokens never go outside the clock's own domains", async () => {
  await assert.rejects(C.hikToken(() => assert.fail("called"), { ...src, base_url: "https://hikcentralconnect.com.evil.test" }), /not a HikCentral/);
  assert.equal(C.hikHost("http://ieu.hikcentralconnect.com"), null);
  assert.equal((await C.hikToken(async () => reply({ accessToken: "t", areaDomain: "https://evil.test" }), src)).base, "https://ieu.hikcentralconnect.com");
});
test("every page is read, and a refusal says why", async () => {
  const pages = [], all = Array.from({ length: 250 }, (_, i) => rec("Ann", "Lee", "2027-03-01T08:" + String(i % 60).padStart(2, "0") + ":00+02:00"));
  const got = await C.hikPunches(async (u, o) => { const b = JSON.parse(o.body); assert.equal(o.headers.Token, "t"); assert.equal(b.searchCriteria.beginTime, "2027-03-01T00:00:00+02:00"); pages.push(b.pageIndex); return reply({ totalNum: 250, recordList: all.slice((b.pageIndex - 1) * 200, b.pageIndex * 200) }); }, { token: "t", base: src.base_url }, src, new Date("2027-03-02T10:00:00Z"));
  assert.deepEqual(pages, [1, 2]); assert.equal(got.rows.length, 250); assert.equal(got.error, null);
  assert.deepEqual(got.rows[0], { name: "Ann Lee", at: "2027-03-01T08:00:00", device: "Door 1", code: "7" });
  await assert.rejects(C.hikPunches(async () => reply(null, "OPEN000006"), { token: "t", base: src.base_url }, src, new Date()), /refused: bad key \(OPEN000006\)/);
});
test("a time is the wall clock where the person stood", () => {
  assert.equal(C.punchTime("2027-03-01T08:05:00+01:00", "Asia/Beirut"), "2027-03-01T08:05:00");
  assert.equal(C.punchTime("2027-03-01T06:05:00Z", "Asia/Beirut"), "2027-03-01T08:05:00");
  assert.equal(C.punchTime(Date.parse("2027-07-01T05:00:00Z"), "Asia/Beirut"), "2027-07-01T08:00:00");
  assert.equal(C.punchTime("2027-03-01 08:05", "Asia/Beirut"), "2027-03-01T08:05:00");
  assert.equal(C.punchTime("soon", "Asia/Beirut"), null);
});
test("records it cannot read are reported, with the shape of the answer and nobody's data", async () => {
  const got = await C.hikPunches(async () => reply({ totalNum: 1, recordList: [{ who: "Ann Lee", moment: "2027-03-01T08:00:00" }] }), { token: "t", base: src.base_url }, src, new Date());
  assert.match(got.error, /1 records but Orbit could not read/);
  assert.ok(!JSON.stringify(got.sample).includes("Ann")); assert.ok(!JSON.stringify(got.sample).includes("2027"));
});
