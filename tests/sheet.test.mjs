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

test("a total under one line is no line, and lines at zero do not end the list", () => {
  const one = costing(); one.rows.splice(3, 1); one.rows[3].cells = one.rows[3].cells.map((x) => x.replace(/3:([A-K])4/, "3:$13"));
  assert.deepEqual(X.guessBid(one, one).lines, { from: 2, to: 2 });
  const long = costing(), last = long.rows.splice(3, 2)[0], empty = (r) => Object.assign({}, last, { cells: last.cells.map((x) => (x[0] === "=" ? x.replace(/([A-K])4/g, "$1" + r) : "")) });
  for (let r = 4; r < 13; r++) long.rows.push(empty(r));
  long.rows.push(Object.assign({}, last, { cells: last.cells.map((x) => x.replace(/([A-K])4/g, "$113")) }));
  assert.deepEqual(X.guessBid(long, long).lines, { from: 2, to: 12 });
});

// width, height, qty, area, two rates, cost, sell, then a rate nobody uses and side figures
function cluttered() {
  return sheet([
    ["", "", "", "", "10", "20", "99", "", "", "", "", ""],
    ["Ref", "W", "H", "Qty", "Oak", "Pine", "Idle", "Cost", "Total", "Sell", "Waste", "Note"],
    ["A", "2", "3", "2", "=B3*C3*E$1", "", "", "=E3+F3+G3", "=H3*D3", "=I3*1.1", "=K9/0", ""],
    ["B", "1", "1", "1", "", "=B4*C4*F$1", "0", "=SUM(E4:G4)", "=H4*D4", "=I4*1.1", "=1/0", ""],
    ["Total", "", "", "", "", "", "", "", "=SUM(I3:I4)", "=SUM(J3:J4)", "", ""],
    ["Waste check", "=K3", "", "", "", "", "", "", "", "", "", ""]
  ], {
    cols: [{ key: "code" }, {}, {}, { key: "qty" }, { part: "p" }, { part: "p" }, { part: "p" }, { key: "ucost" }, { key: "cost" }, { key: "sell" }, {}, {}], lines: { from: 2, to: 3 },
    names: { Old: { ref: "Letter!$A$1" } }, tabs: [{ name: "Letter", cols: [{}], rows: [{ cells: ["=Costing!J5"] }] }, { name: "Option", cols: [{}], rows: [{ cells: ["7"] }] }], at: 0
  });
}

test("cleaning a sheet takes out what the price does not use and moves no figure", () => {
  const wb = cluttered(), before = JSON.stringify(wb), r = O.trim(wb), w = r.wb, v = O.compute(w).all[0];
  assert.equal(JSON.stringify(wb), before, "the sheet given is left alone");
  assert.deepEqual(r.sheets, ["Letter", "Option"]);
  assert.equal(O.sheets(w).length, 1);
  assert.equal(r.cols, 3, "the idle rate, the waste and the empty note");
  assert.deepEqual(w.cols.map((c) => c.key || c.part || ""), ["code", "", "", "qty", "p", "p", "ucost", "cost", "sell"]);
  assert.equal(w.rows[2].cells[6], "=E3+F3");
  assert.equal(w.rows[3].cells[6], "=SUM(E4:F4)");
  assert.deepEqual([v[2][7], v[3][7], v[4][7]], [120, 20, 140]);
  assert.equal(O.compute(w).errors.length, 0);
  assert.deepEqual(w.names, {});
  assert.ok(!w.rows.some((x) => x.cells[0] === "Waste check"), "a caption whose figure went goes too");
});

test("cleaning a sheet copes with a line that reads an empty row", () => {
  const wb = cluttered(); O.insertRows(wb, wb, 0, 5, () => ({ lvl: 0, cells: wb.cols.map(() => "") })); wb.rows[7].cells[7] = "=E8+F8+B4";
  const r = O.trim(wb); assert.ok(!r.moved && r.sheets.length === 2); assert.equal(O.compute(r.wb).errors.length, 0);
});

test("cleaning a sheet keeps the tabs asked for, and a column that is multiplied", () => {
  const r = O.trim(cluttered(), ["Option"]);
  assert.deepEqual(r.sheets, ["Letter"]);
  const wb = cluttered(); wb.rows[2].cells[7] = "=E3+F3+G3*2"; const k = O.trim(wb);
  assert.ok(k.wb.rows[2].cells[7].includes("*2"), "a factor may not leave its formula");
  assert.equal(O.compute(k.wb).all[0][2][8], 120);
});

test("cleaning leaves a sheet alone when nothing is spare or a formula builds its own references", () => {
  const plain = O.trim(costing()); assert.ok(!plain.sheets.length && !plain.cols);
  const wb = cluttered(); wb.rows[2].cells[7] = '=INDIRECT("E3")'; const r = O.trim(wb);
  assert.equal(r.wb, wb); assert.equal(r.cols, 0);
});

// Excel keeps a name per tab. A copied tab then has its own Rate and reads the first one as Costing!Rate.
test("a name read through its tab is that tab's cell", async () => {
  const cell = (r, x) => `<c r="${r}">${x}</c>`, sheet = (...rows) => `<worksheet><sheetData>${rows.map((c, i) => `<row r="${i + 1}">${c}</row>`).join("")}</sheetData></worksheet>`;
  const files = {
    "xl/workbook.xml": '<workbook><sheets><sheet name="Costing" r:id="a"/><sheet name="Costing (2)" r:id="b"/></sheets><definedNames><definedName name="Rate">#REF!</definedName><definedName name="Rate" localSheetId="0">Costing!$A$1</definedName><definedName name="Rate" localSheetId="1">\'Costing (2)\'!$A$1</definedName></definedNames></workbook>',
    "xl/_rels/workbook.xml.rels": '<Relationships><Relationship Id="a" Type="x/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="b" Type="x/worksheet" Target="worksheets/sheet2.xml"/></Relationships>',
    "xl/worksheets/sheet1.xml": sheet(cell("A1", "<v>7</v>"), cell("A2", "<f>Rate*2</f><v>14</v>")),
    "xl/worksheets/sheet2.xml": sheet(cell("A1", "<f>Costing!Rate+1</f><v>8</v>"), cell("A2", "<f>Rate*2</f><v>16</v>"), cell("A3", "<f>'Costing (2)'!Rate*3</f><v>24</v>"), cell("A4", "<f>Costing!A2</f><v>14</v>")),
  };
  const r = await X.read(stored(files)), c = X.compare(r);
  assert.deepEqual(c.off, []); assert.equal(c.same, 5);
});
// a zip with nothing compressed, enough for the reader
function stored(files) {
  const body = [], dir = []; let at = 0;
  for (const n in files) {
    const name = Buffer.from(n), data = Buffer.from(files[n]), h = Buffer.alloc(30), d = Buffer.alloc(46);
    h.writeUInt32LE(0x04034b50, 0); h.writeUInt32LE(data.length, 18); h.writeUInt32LE(data.length, 22); h.writeUInt16LE(name.length, 26);
    d.writeUInt32LE(0x02014b50, 0); d.writeUInt32LE(data.length, 20); d.writeUInt32LE(data.length, 24); d.writeUInt16LE(name.length, 28); d.writeUInt32LE(at, 42);
    body.push(h, name, data); dir.push(d, name); at += 30 + name.length + data.length;
  }
  const size = dir.reduce((a, b) => a + b.length, 0), end = Buffer.alloc(22), k = Object.keys(files).length;
  end.writeUInt32LE(0x06054b50, 0); end.writeUInt16LE(k, 8); end.writeUInt16LE(k, 10); end.writeUInt32LE(size, 12); end.writeUInt32LE(at, 16);
  return Buffer.concat([...body, ...dir, end]);
}
