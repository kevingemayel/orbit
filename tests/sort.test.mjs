// How a column is ordered, lifted out of js/app.js between its markers. Every
// list, table and board sorts through these functions.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../js/app.js", import.meta.url), "utf8");
const block = src.slice(src.indexOf("// [sort:start]"), src.indexOf("// [sort:end]"));
const P = new Function(block + "\nreturn { srtRows, srtDate, srtNum };")();
const up = (list, numeric) => P.srtRows(list, x => x, 1, numeric);
const down = (list, numeric) => P.srtRows(list, x => x, -1, numeric);

test("text sorts with the numbers inside it in order", () => {
  assert.deepEqual(up(["SHS 100", "Angle 30", "SHS 20", "angle 4"]), ["angle 4", "Angle 30", "SHS 20", "SHS 100"]);
  assert.deepEqual(up(["REF-30", "REF-4", "REF-100"]), ["REF-4", "REF-30", "REF-100"]);
  assert.deepEqual(up(["12B", "2A", "12A"]), ["2A", "12A", "12B"]);
});
test("amounts sort by value, whatever is written around them", () => {
  assert.deepEqual(up(["USD 1,250.00", "USD 90.50", "USD 12,000.00"]), ["USD 90.50", "USD 1,250.00", "USD 12,000.00"]);
  assert.deepEqual(up(["(300.00)", "20", "-5", "1,000"]), ["(300.00)", "-5", "20", "1,000"]);
  assert.deepEqual(up(["12 pcs", "3 pcs", "100 pcs"]), ["3 pcs", "12 pcs", "100 pcs"]);
  assert.deepEqual(up(["1,200.00 (3 late)", "90.00 (12 late)"], true), ["90.00 (12 late)", "1,200.00 (3 late)"]);
});
test("dates sort by date in every shape Orbit writes one", () => {
  assert.deepEqual(up(["2027-01-04", "2026-12-24 10:05", "2026-12-24 09:00"]), ["2026-12-24 09:00", "2026-12-24 10:05", "2027-01-04"]);
  assert.deepEqual(up(["03/01/2027", "24/12/2026"]), ["24/12/2026", "03/01/2027"]);
  assert.deepEqual(up(["2 Jan 2027", "Thu 24 Dec 2026", "5 March 2026"]), ["5 March 2026", "Thu 24 Dec 2026", "2 Jan 2027"]);
  assert.deepEqual(up(["Feb 2027", "Dec 2026", "Jan 2027"]), ["Dec 2026", "Jan 2027", "Feb 2027"]);
  assert.equal(P.srtDate("12 Marble slabs"), null);
  assert.equal(P.srtDate("2026-0012"), null);
});
test("a day written without its year is the one nearest today", () => {
  const now = new Date(), soon = new Date(now.getTime() + 20 * 864e5), past = new Date(now.getTime() - 20 * 864e5);
  const mon = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"], w = d => d.getDate() + " " + mon[d.getMonth()];
  assert.deepEqual(up([w(soon), w(past)]), [w(past), w(soon)]);
});
test("priorities go low to high, not by alphabet", () => {
  assert.deepEqual(up(["High", "Low", "Urgent", "Normal"]), ["Low", "Normal", "High", "Urgent"]);
});
test("empty cells stay last both ways, and ties keep their order", () => {
  assert.deepEqual(up(["", "b", "-", "a"]), ["a", "b", "", "-"]);
  assert.deepEqual(down(["", "b", "-", "a"]), ["b", "a", "", "-"]);
  const rows = [{ n: 1, k: "x" }, { n: 2, k: "x" }, { n: 3, k: "a" }];
  assert.deepEqual(P.srtRows(rows, r => r.k, -1).map(r => r.n), [1, 2, 3]);
});
