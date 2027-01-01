// The quotation with pictures, lifted out of js/app.js between its markers: which picture a
// line gets, what it says, and that no line or amount is lost. The products are invented.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../js/app.js", import.meta.url), "utf8");
const q = new Function(src.slice(src.indexOf("// [picture-quote:start]"), src.indexOf("// [picture-quote:end]")) + "\nreturn { pqWords, pqLines, pqTermRows, pqFinish, pqVariant, pqPhotoLinks, pqOrderPhotos, pqThird, pqHTML };")();
const item = (o) => Object.assign({ line_type: "item", product_id: "p", quantity: 1, unit_price: 100, discount: 0, name: "Arco Table" }, o);
const page = (lines, photos, more) => {
  const r = q.pqLines(lines, (l) => (l.product_id ? "Arco Table" : ""), (l) => l.pct || 0);
  r.lines.forEach((l) => { l.photo = photos(l) ? "https://x.test/" + l.i + ".jpg" : ""; });
  return q.pqHTML(Object.assign({ brand: "Test Co", currency: "USD", title: "Quotation", number: "SO/1", customer: "A & B", lines: r.lines, notes: r.notes, terms: "" }, more));
};

test("a line reads as its product and a list, and a colour with commas stays whole", () => {
  assert.deepEqual(q.pqWords("Arco Table - Small | Coated steel, Dark grey", "Arco Table", "Small | Coated steel").specs, ["Small", "Coated steel", "Dark grey"]);
  assert.deepEqual(q.pqWords("Arco Table - Three, 40 x 60 cm | Coated steel, Red, yellow and blue", "Arco Table", "Three, 40 x 60 cm | Coated steel").specs, ["Three, 40 x 60 cm", "Coated steel", "Red, yellow and blue"]);
  assert.deepEqual(q.pqWords("OPTION, not in the total: Arco Table - Coated steel | Black glass, White", "Arco Table", "Standard | Coated steel | Black glass").specs, ["Coated steel", "White", "Black glass"]);
  assert.deepEqual(q.pqWords("Arco Table - Large | Chrome, Clear glass", "Arco Table", "Large | Chrome coated"), { name: "Arco Table", specs: ["Large", "Chrome", "Clear glass"], text: "" });
  assert.deepEqual(q.pqWords("Supply and install, as drawn", "Bracket"), { name: "Bracket", specs: [], text: "Supply and install, as drawn" });
});
test("the website's photo of the exact version, then the nearest", () => {
  const pics = { "small_dark-grey": "a", "small_brass_bronze-glass": "b", "black": "c" };
  assert.equal(q.pqVariant(pics, "Small | Coated steel", "Dark grey"), "a");
  assert.equal(q.pqVariant(pics, "Small | Brass | Bronze glass", ""), "b");
  assert.equal(q.pqVariant(pics, "Large | Coated steel", "Black"), "c");
  assert.equal(q.pqVariant(pics, "Small | Copper", ""), "");
});
test("photo links by number, never other links; order pictures by line", () => {
  assert.deepEqual(q.pqPhotoLinks([{ label: "Photo 2: side", url: "https://x.test/2" }, { label: "Picture source", url: "https://x.test/s" }, { label: "Photo 1: front", url: "https://x.test/1" }, { label: "Photo 3", url: "javascript:1" }]), ["https://x.test/1", "https://x.test/2"]);
  assert.deepEqual(q.pqPhotoLinks(null), []);
  assert.deepEqual(q.pqOrderPhotos([{ kind: "image", caption: "Line 2.jpg", path: "a" }, { kind: "image", caption: "site.jpg", path: "b" }, { kind: "pdf", caption: "Line 1.pdf", path: "c" }]), { 2: "a" });
});
test("a size row with no glass named is clear, or none where clear is sold", () => {
  const rows = (a) => a.map((name) => ({ name }));
  let r = rows(["S | Steel", "S | Steel | Black glass"]); assert.equal(q.pqThird(r, r[0]), "Clear glass");
  r = rows(["S | Steel", "S | Steel | Clear glass"]); assert.equal(q.pqThird(r, r[0]), "No glass");
  r = rows(["S | Steel"]); assert.equal(q.pqThird(r, r[0]), "");
});
test("totals: discount and tax counted, an option left out, every line on paper", () => {
  const h = page([item({ quantity: 2, discount: 10, pct: 11 }), item({ product_id: null, name: "Delivery", unit_price: 50 }), item({ quantity: 0, unit_price: 999, name: "Option: Arco Table" })], (l) => l.product);
  assert.match(h, /Before tax<\/span><span>USD 230</); assert.match(h, /Taxes<\/span><span>USD 19\.80</); assert.match(h, /<b>USD 249\.80<\/b>/);
  assert.match(h, /Delivery/); assert.match(h, /USD 999<\/b><div class="n">Option/);
});
test("one product with options of itself is a page to choose from, with no single total", () => {
  const h = page([item({ quantity: 0, unit_price: 60 }), item({})], () => true, { deposit: 50 });
  assert.match(h, /Choose one of 2/); assert.match(h, /Deposit USD 30/); assert.doesNotMatch(h, /class="tot"/);
  assert.doesNotMatch(page([item({ quantity: 0, product_id: null, name: "Other" }), item({})], () => true), /Choose one of/);
});
test("long lists keep every line, and what people typed is escaped", () => {
  const h = page(Array.from({ length: 30 }, (x, i) => item({ product_id: null, name: "Row " + (i + 1) + " <b>" })).concat(item({})), (l) => l.product);
  for (let i = 1; i <= 30; i++) assert.ok(h.includes("<tr><td>Row " + i + " &lt;b&gt;"), "row " + i);
  assert.ok(h.includes("A &amp; B"));
});
test("terms written word and colon become a table, anything else stays text", () => {
  assert.deepEqual(q.pqTermRows("<p>Payment: half now</p><p>Ready in: two weeks</p>"), [["Payment", "half now"], ["Ready in", "two weeks"]]);
  assert.equal(q.pqTermRows("<p>Payment: half now</p><p>See the drawings.</p>"), null);
  assert.equal(q.pqTermRows("<h2>Scope</h2><p>A: b</p>"), null);
});
