// The rate of a priced item by the size of the piece (migration 314), lifted out of js/app.js
// between its markers. The figures are invented.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../js/app.js", import.meta.url), "utf8");
const at = new Function(src.slice(src.indexOf("// [priced-size:start]"), src.indexOf("// [priced-size:end]")) + "\nreturn pricedAt;")();
const item = { cost_rate: "100", sale_rate: "130", small_under: "4", small_cost: "125", large_from: "8", large_cost: "85" };

test("a small piece costs more per m2 and a large one less, with the same markup", () => {
  assert.deepEqual(at(item, 2), { cost: 125, sale: 162.5, size: "small" });
  assert.deepEqual(at(item, 5), { cost: 100, sale: 130, size: "" });
  assert.deepEqual(at(item, 9), { cost: 85, sale: 110.5, size: "large" });
});
test("the limits: under the first is small, the second itself is large", () => {
  assert.equal(at(item, 4).size, "");
  assert.equal(at(item, 7.99).size, "");
  assert.equal(at(item, 8).size, "large");
});
test("no size given, or an item without sizes, takes the normal price", () => {
  assert.equal(at(item, 0).cost, 100);
  assert.equal(at({ cost_rate: 100, sale_rate: 130, small_cost: null, large_cost: null }, 1).cost, 100);
  assert.deepEqual(at({}, 3), { cost: 0, sale: 0, size: "" });
});
test("one size alone works, and a normal cost of 0 keeps the sale price", () => {
  assert.equal(at({ cost_rate: 100, sale_rate: 130, small_under: 2, small_cost: 140, large_cost: null }, 50).cost, 100);
  assert.deepEqual(at({ cost_rate: 0, sale_rate: 50, small_under: 2, small_cost: 10, large_cost: null }, 1), { cost: 10, sale: 50, size: "small" });
});
