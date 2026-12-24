// The cost sheet: formulas, rows and columns that move, templates and Excel files.
import test from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";
const require = createRequire(import.meta.url);
const O = require("../js/sheet-engine.js");
globalThis.OrbitSheet = O;
const X = require("../js/sheet-xlsx.js");

const sheet = (rows, more) => O.normalize(Object.assign({ v: 2, name: "Costing", cols: [], rows: rows.map((r) => ({ lvl: 0, cells: r.map(String) })) }, more));
const val = (wb, ref, tab = 0) => { const c = O.compute(wb), k = O.refsOf("=" + ref)[0], v = c.all[tab][k.r][k.c]; return O.isErr(v) ? v.e : v; };
const calc = (f, cells = [[]]) => { const wb = sheet([[f]].concat(cells)); return val(wb, "A1"); };

// Rates over the columns, lines under them, one unit costed and marked up: the shape of a costing sheet
function costing() {
  return sheet([
    ["Rate", "", "", "", "10", "4", "", "", "0.1", "", ""],
    ["Ref", "Width", "Height", "Qty", "Panel", "Labour", "Cost of one", "Total cost", "Profit", "Price of one", "Total price"],
    ["A", "2", "3", "2", "=B3*C3*E$1", "=B3*C3*Labour", "=SUM(E3:F3)", "=G3*D3", "=G3*$I$1", "=G3+I3", "=J3*D3"],
    ["B", "1", "1", "5", "=B4*C4*E$1", "=B4*C4*Labour", "=SUM(E4:F4)", "=G4*D4", "=G4*$I$1", "=G4+I4", "=J4*D4"],
    ["Total", "", "", "=SUM(D3:D4)", "", "", "", "=SUM(H3:H4)", "", "", "=SUM(K3:K4)"]
  ], { names: { Labour: { ref: "Costing!$F$1", label: "Labour" } }, lines: { from: 2, to: 3 } });
}

test("arithmetic follows Excel's order of work", () => {
  assert.equal(calc("=2+3*4^2/8"), 8);
  assert.equal(calc("=-2^2"), 4);
  assert.equal(calc("=10%*50"), 5);
  assert.equal(calc('="a"&1+1'), "a2");
  assert.equal(calc("=1/0"), "#DIV/0!");
  assert.equal(calc("=NOSUCH(1)"), "#NAME?");
});

test("functions an estimate leans on", () => {
  const c = [["1", "x"], ["2", "y"], ["3", "x"]];
  assert.equal(calc("=SUM(A2:A4)", c), 6);
  assert.equal(calc('=SUMIF(B2:B4,"x",A2:A4)', c), 4);
  assert.equal(calc('=COUNTIF(B2:B4,"x")', c), 2);
  assert.equal(calc('=VLOOKUP(2,A2:B4,2,FALSE)', c), "y");
  assert.equal(calc('=SUMPRODUCT((B2:B4="x")*A2:A4)', c), 4);
  assert.equal(calc('=IF(AND(A2=1,A3=2),ROUND(2.345,2),0)', c), 2.35);
  assert.equal(calc('=IFERROR(VLOOKUP(9,A2:B4,2,FALSE),"none")', c), "none");
});

test("a cell that ends up reading itself says so instead of hanging", () => {
  const wb = sheet([["=B1", "=A1"]]);
  assert.equal(val(wb, "A1"), "#CIRC!");
});

test("a costing sheet adds up, and a factor changes every line", () => {
  const wb = costing();
  assert.equal(val(wb, "H5"), 238);
  assert.ok(Math.abs(val(wb, "K5") - 261.8) < 1e-9);
  wb.rows[0].cells[5] = "6";
  assert.equal(val(wb, "H5"), 272);
});

test("a row put under the last line joins the totals and the lines of the bid", () => {
  const wb = costing();
  O.insertRows(wb, wb, 4, 1);
  assert.deepEqual(wb.lines, { from: 2, to: 4 });
  assert.equal(wb.rows[5].cells[7], "=SUM(H3:H5)");
});

test("a column put in before a rate keeps every formula on its rate", () => {
  const wb = costing(), before = val(wb, "K5");
  O.insertCols(wb, wb, 4, 1);
  assert.equal(val(wb, "L5"), before);
  assert.equal(wb.names.Labour.ref, "Costing!$G$1");
  O.deleteCols(wb, wb, 4, 1);
  assert.equal(val(wb, "K5"), before);
});

test("a deleted cell leaves #REF! rather than a wrong figure", () => {
  const wb = sheet([["1", "2", "=A1+B1"]]);
  O.deleteCols(wb, wb, 0, 1);
  assert.equal(val(wb, "B1"), "#REF!");
});

test("copying a formula moves its plain addresses and keeps the fixed ones", () => {
  assert.equal(O.shift("=A1*$B$1+C$1", 2, 1), "=B3*$B$1+D$1");
});

test("rates over the columns are found as factors, totals are not", () => {
  const f = O.factors(costing(), 0).map((x) => O.colName(x.c) + (x.r + 1));
  assert.ok(f.includes("E1") && f.includes("F1") && f.includes("I1"));
  assert.ok(!f.includes("H5") && !f.includes("K5"));
});

test("a column picked from a list offers the codes with their names", () => {
  const wb = sheet([["", "P1", "P2"], ["", "Oak", "Pine"], ["", "", ""]], { cols: [{ pick: "Woods" }, {}, {}], names: { Woods: { ref: "Costing!$B$1:$C$1" } }, lines: { from: 2, to: 2 } });
  assert.deepEqual(O.picks(wb, O.compute(wb), wb, 2, 0), [{ v: "P1", d: "Oak" }, { v: "P2", d: "Pine" }]);
  assert.equal(O.picks(wb, O.compute(wb), wb, 0, 0), null);
  O.renameName(wb, "Woods", "Timber");
  assert.equal(wb.cols[0].pick, "Timber");
});

test("a sheet saved before there were tabs opens with the same figures", () => {
  const old = O.normalize({ cols: [{ label: "Qty", kind: "num", key: "qty" }, { label: "Cost", kind: "money", key: "cost" }], rows: [{ lvl: 0, cells: ["", ""] }, { lvl: 1, cells: ["2", "=@A*5"] }, { lvl: 1, cells: ["1", "7"] }] });
  const c = O.compute(old);
  assert.equal(c.vals[0][1], 17);
  assert.equal(c.vals[1][1], 10);
});

test("a workbook goes out to Excel and comes back the same", async () => {
  const wb = costing(); wb.tabs = [{ name: "Summary", cols: [{}, {}], rows: [{ lvl: 0, cells: ["Total", "=Costing!K5"] }], merges: [] }]; wb.at = 0;
  wb.cols[0].pick = "Refs"; wb.names.Refs = { ref: "Summary!$A$1:$A$9" }; O.normalize(wb);
  const out = await X.write(wb), buf = out.arrayBuffer ? await out.arrayBuffer() : out, back = (await X.read(buf)).wb, tabs = O.sheets(back);
  assert.deepEqual(tabs.map((s) => s.name), ["Costing", "Summary"]);
  const v = O.compute(back).all;
  assert.ok(Math.abs(v[0][4][10] - 261.8) < 1e-9 && Math.abs(v[1][0][1] - 261.8) < 1e-9);
  assert.equal(back.names.Labour.ref, "Costing!$F$1");
  assert.equal(tabs[0].cols[0].pick, "Refs");
});

test("the lines and columns of a costing sheet are recognised", () => {
  const wb = costing(), g = X.guessBid(wb, wb);
  assert.deepEqual(g.lines, { from: 2, to: 3 });
  assert.equal(g.cols.qty, 3); assert.equal(g.cols.cost, 7); assert.equal(g.cols.sell, 10);
});
