// Supplier prices closed on a role: what leaves the network layer, lifted out of js/app.js.
// The items and figures here are invented.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../js/app.js", import.meta.url), "utf8");
const sql = readFileSync(new URL("../supabase/324-supplier-prices-switch.sql", import.meta.url), "utf8");
const block = src.slice(src.indexOf("  var PRICE_KEYS = {"), src.indexOf("  var sb = window.supabase.createClient("));
const base = "https://x.test/rest/v1/";

function layer(closed, answer) {
  const sent = [], S = {};
  const fetch = async (url, opts) => { sent.push({ url: String(url), opts }); return new Response(JSON.stringify(answer), { headers: { "content-type": "application/json" } }); };
  const priceFetch = new Function("fetch", "S", "pricesClosed", block + "\nreturn priceFetch;")(fetch, S, () => closed);
  return { priceFetch, sent, S };
}
const product = { id: 1, name: "Bar", cost_price: 12, list_price: 20, comp: { cost_price: 3, uom: "m" } };

test("a closed role reads a product without its cost, nested rows included", async () => {
  const L = layer(true, [product]);
  const got = await (await L.priceFetch(base + "products?select=*")).json();
  assert.deepEqual(got, [{ id: 1, name: "Bar", cost_price: null, list_price: null, comp: { cost_price: null, uom: "m" } }]);
});
test("an open role gets the row as it is", async () => {
  const got = await (await layer(false, [product]).priceFetch(base + "products?select=*")).json();
  assert.deepEqual(got, [product]);
});
test("a goods line of a shipment loses its value, another table keeps a column of that name", async () => {
  assert.equal((await (await layer(true, [{ value: 9 }]).priceFetch(base + "shipment_items?select=*")).json())[0].value, null);
  assert.equal((await (await layer(true, [{ value: 9 }]).priceFetch(base + "settings?select=*")).json())[0].value, 9);
});
test("saving a product never writes the cost back", async () => {
  const L = layer(true, []);
  await L.priceFetch(base + 'products?columns="name","cost_price"', { method: "POST", body: JSON.stringify([{ name: "Bar", cost_price: 0 }]) });
  assert.equal(L.sent[0].opts.body, '[{"name":"Bar"}]');
  assert.equal(new URL(L.sent[0].url).searchParams.get("columns"), '"name"');
});
test("booking finished work into stock still uses the real cost", async () => {
  const L = layer(true, [product]); L.S.pricesForPosting = 1;
  assert.equal((await (await L.priceFetch(base + "products?select=*")).json())[0].cost_price, 12);
});
test("the copies of an order a closed role reads carry no amount", () => {
  const views = [...sql.matchAll(/create (?:or replace )?view public\.(purchase_order\w*_open)([\s\S]*?);/g)];
  assert.equal(views.length, 2);
  for (const v of views) assert.doesNotMatch(v[2], /price|amount|note|budget/i, v[1]);
});
