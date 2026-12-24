/* Orbit spreadsheet engine: formulas, number formats, row and column edits, Excel files.
 *
 * No screen code in here, so tests/sheet.test.mjs runs it as it is under Node.
 *
 * A workbook is one sheet object with the others hanging off it:
 *   { v:2, name, cols:[{label,kind,key,part,w,s}], rows:[{lvl,cells:[raw],s:[style],h,items}],
 *     merges:[[r1,c1,r2,c2]], freeze:{r,c}, tabs:[sheet...], at:<place of the first sheet among
 *     the tabs>, names:{Waste:{ref:"Factors!$B$2",note}}, styles:[null,{...}], lines:{from,to} }
 * The first sheet is the one a document reads its lines from. A saved sheet from before there
 * were tabs ({cols,rows}) is a workbook with one sheet and opens unchanged.
 *
 * A raw cell is a string: a number, a text, or a formula that starts with "=".
 *   A1, $A$1, A1:B9, A:A, Factors!B2, 'My tab'!B2, names, @D (this row's column D)
 * Column kinds: text (never a number), num, money (a parent row adds up its children), or
 * none, where a cell is whatever was typed in it, as in Excel.
 */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory(); else root.OrbitSheet = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  // ------------------------------------------------------------------ small helpers
  function colName(i) { var s = "", n = i + 1; while (n > 0) { var m = (n - 1) % 26; s = String.fromCharCode(65 + m) + s; n = Math.floor((n - 1) / 26); } return s; }
  function colIndex(letters) { var n = 0, u = String(letters).toUpperCase(); if (!u) return -1; for (var i = 0; i < u.length; i++) { var c = u.charCodeAt(i) - 64; if (c < 1 || c > 26) return -1; n = n * 26 + c; } return n - 1; }
  function Err(code) { this.e = code; }
  Err.prototype.toString = function () { return this.e; };
  var E = {}; ["#DIV/0!", "#VALUE!", "#REF!", "#NAME?", "#N/A", "#NUM!", "#CIRC!", "#NULL!"].forEach(function (k) { E[k] = new Err(k); });
  function isErr(v) { return v instanceof Err; }
  function clone(o) { return o == null ? o : JSON.parse(JSON.stringify(o)); }

  // ------------------------------------------------------------------ workbook shape
  function sheets(wb) { var l = (wb.tabs || []).slice(), at = Math.max(0, Math.min(l.length, wb.at || 0)); l.splice(at, 0, wb); return l; }
  function setOrder(wb, list) { wb.at = list.indexOf(wb); wb.tabs = list.filter(function (s) { return s !== wb; }); }
  function sheetName(s, i) { return s.name || "Sheet" + ((i || 0) + 1); }
  function normalize(wb) {
    var list = sheets(wb), seen = {};
    wb.styles = wb.styles && wb.styles.length ? wb.styles : [null];
    wb.names = wb.names || {};
    list.forEach(function (s, i) {
      if (!s.name) s.name = s === wb && list.length === 1 ? "Estimate" : "Sheet" + (i + 1);
      while (seen[s.name.toLowerCase()]) s.name += " 2"; seen[s.name.toLowerCase()] = 1;
      s.cols = s.cols || []; s.rows = s.rows || []; s.merges = s.merges || [];
      var w = s.cols.length;
      s.rows.forEach(function (r) { r.lvl = Math.max(0, r.lvl | 0); r.cells = r.cells || []; if (r.cells.length > w) w = r.cells.length; });
      while (s.cols.length < w) s.cols.push({});
      s.rows.forEach(function (r) { while (r.cells.length < w) r.cells.push(""); });
    });
    return wb;
  }
  // what is stored: no trailing blanks, no empty style lists
  function pack(wb) {
    var o = clone(wb);
    sheets(o).forEach(function (s) {
      s.rows.forEach(function (r) {
        if (s !== o || !(s.cols[0] && s.cols[0].key !== undefined)) { var n = r.cells.length; while (n > 0 && (r.cells[n - 1] === "" || r.cells[n - 1] == null)) n--; r.cells.length = n; }
        if (r.s) { var m = r.s.length; while (m > 0 && !r.s[m - 1]) m--; if (m) { r.s.length = m; for (var i = 0; i < m; i++) r.s[i] = r.s[i] || 0; } else delete r.s; }
        if (s !== o && !r.lvl) delete r.lvl;
      });
      if (s !== o) { var k = s.rows.length; while (k > 0 && !s.rows[k - 1].cells.length && !s.rows[k - 1].s && !s.rows[k - 1].h) k--; s.rows.length = k; }
      if (!s.merges.length) delete s.merges;
    });
    o.v = 2; return o;
  }
  // styles are kept once and pointed at by number
  function styleId(wb, st) {
    var keys = Object.keys(st || {}).filter(function (k) { return st[k] !== undefined && st[k] !== null && st[k] !== "" && st[k] !== 0 && st[k] !== false; }).sort();
    if (!keys.length) return 0;
    var o = {}; keys.forEach(function (k) { o[k] = st[k]; }); var j = JSON.stringify(o);
    if (!wb.styles._ix || wb.styles._ixn !== wb.styles.length) { var ix = {}; wb.styles.forEach(function (x, i) { if (x) { var y = {}; Object.keys(x).sort().forEach(function (k) { y[k] = x[k]; }); ix[JSON.stringify(y)] = i; } }); Object.defineProperty(wb.styles, "_ix", { value: ix, configurable: true, writable: true }); Object.defineProperty(wb.styles, "_ixn", { value: wb.styles.length, configurable: true, writable: true }); }
    if (wb.styles._ix[j]) return wb.styles._ix[j];
    wb.styles.push(o); wb.styles._ix[j] = wb.styles.length - 1; wb.styles._ixn = wb.styles.length; return wb.styles.length - 1;
  }
  function styleAt(wb, s, r, c) { var row = s.rows[r], i = row && row.s && row.s[c], col = s.cols[c]; return (i && wb.styles[i]) || (col && col.s && wb.styles[col.s]) || null; }

  // ------------------------------------------------------------------ reading a formula
  var RX_SHEET = /(?:'((?:[^']|'')+)'|([A-Za-z_\u00C0-\uFFFF][\w.\u00C0-\uFFFF]*))!/y;
  var RX_REF = /(\$?)([A-Za-z]{1,3})(\$?)(\d{1,7})(?::(\$?)([A-Za-z]{1,3})(\$?)(\d{1,7}))?(?![\w(.])/y;
  var RX_COLS = /(\$?)([A-Za-z]{1,3}):(\$?)([A-Za-z]{1,3})(?![\w(.])/y, RX_ROWS = /(\$?)(\d{1,7}):(\$?)(\d{1,7})(?![\w(.])/y;
  var RX_AT = /@([A-Za-z]{1,3})(?![\w(])/y, RX_NUM = /(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?/y;
  var RX_NAME = /[A-Za-z_\\\u00C0-\uFFFF][\w.\\\u00C0-\uFFFF]*/y, RX_STR = /"(?:[^"]|"")*"/y, RX_ERR = /#(?:DIV\/0!|VALUE!|REF!|NAME\?|N\/A|NUM!|NULL!|CIRC!)/iy, RX_OP = /<>|<=|>=|[-+*\/^&=<>%(),;{}:]/y, RX_WS = /\s+/y;
  function rx(re, s, i) { re.lastIndex = i; return re.exec(s); }
  // t: ws num str err ref cols rows at name fn op bad. Refs keep their sheet in .sh
  function tokenize(src) {
    var out = [], i = 0, m;
    while (i < src.length) {
      var st = i, tk = null;
      if ((m = rx(RX_WS, src, i))) tk = { t: "ws" };
      else if ((m = rx(RX_STR, src, i))) tk = { t: "str", v: m[0].slice(1, -1).replace(/""/g, '"') };
      else if ((m = rx(RX_ERR, src, i))) tk = { t: "err", v: m[0].toUpperCase() };
      else {
        var sh = null, j = i, sm = rx(RX_SHEET, src, i); if (sm) { sh = sm[1] != null ? sm[1].replace(/''/g, "'") : sm[2]; j = i + sm[0].length; }
        if ((m = rx(RX_REF, src, j))) { tk = { t: "ref", sh: sh, ca: !!m[1], c: colIndex(m[2]), ra: !!m[3], r: +m[4] - 1 }; if (m[6]) { tk.rng = true; tk.ca2 = !!m[5]; tk.c2 = colIndex(m[6]); tk.ra2 = !!m[7]; tk.r2 = +m[8] - 1; } }
        else if ((m = rx(RX_COLS, src, j))) tk = { t: "cols", sh: sh, ca: !!m[1], c: colIndex(m[2]), ca2: !!m[3], c2: colIndex(m[4]) };
        else if ((m = rx(RX_ROWS, src, j))) tk = { t: "rows", sh: sh, ra: !!m[1], r: +m[2] - 1, ra2: !!m[3], r2: +m[4] - 1 };
        else if (sh != null && (m = rx(RX_ERR, src, j))) tk = { t: "err", v: "#REF!" };
        else if (sh != null && (m = rx(RX_NAME, src, j))) tk = { t: "name", v: m[0] };
        if (tk && sh != null) i = j;
        if (!tk) {
          if ((m = rx(RX_AT, src, i))) tk = { t: "at", c: colIndex(m[1]) };
          else if ((m = rx(RX_NUM, src, i))) tk = { t: "num", v: parseFloat(m[0]) };
          else if ((m = rx(RX_NAME, src, i))) { var nx = src.slice(i + m[0].length).match(/^\s*\(/); tk = { t: nx ? "fn" : "name", v: m[0] }; }
          else if ((m = rx(RX_OP, src, i))) tk = { t: "op", v: m[0] };
          else { m = [src.charAt(i)]; tk = { t: src.charAt(i) === "@" ? "ws" : "bad" }; }
        }
      }
      i += m[0].length; tk.s = st; tk.e = i; tk.x = src.slice(st, i); out.push(tk);
    }
    return out;
  }
  function quoteSheet(n) { return /^[A-Za-z_\u00C0-\uFFFF][\w.\u00C0-\uFFFF]*$/.test(n) && !/^[A-Za-z]{1,3}\d+$/.test(n) ? n : "'" + String(n).replace(/'/g, "''") + "'"; }
  function refText(k) {
    var p = k.sh != null ? quoteSheet(k.sh) + "!" : "";
    if (k.t === "at") return "@" + colName(k.c);
    if (k.t === "cols") return p + (k.ca ? "$" : "") + colName(k.c) + ":" + (k.ca2 ? "$" : "") + colName(k.c2);
    if (k.t === "rows") return p + (k.ra ? "$" : "") + (k.r + 1) + ":" + (k.ra2 ? "$" : "") + (k.r2 + 1);
    return p + (k.ca ? "$" : "") + colName(k.c) + (k.ra ? "$" : "") + (k.r + 1) + (k.rng ? ":" + (k.ca2 ? "$" : "") + colName(k.c2) + (k.ra2 ? "$" : "") + (k.r2 + 1) : "");
  }
  // rewrite every reference of a formula: fn(token) returns true (kept, possibly changed) or false (gone)
  function mapRefs(raw, fn) {
    if (typeof raw !== "string" || raw.charAt(0) !== "=") return raw;
    return "=" + tokenize(raw.slice(1)).map(function (k) {
      if (k.t !== "ref" && k.t !== "cols" && k.t !== "rows" && k.t !== "at") return k.x;
      var q = {}; for (var a in k) q[a] = k[a];
      var res = fn(q); return res === false ? "#REF!" : res === undefined ? k.x : refText(q);
    }).join("");
  }
  // a formula copied dr rows down and dc columns right
  function shift(raw, dr, dc) {
    if (!dr && !dc) return raw;
    return mapRefs(raw, function (k) {
      if (k.t === "at") { k.c += dc; return k.c >= 0; }
      if (k.t !== "rows") { if (!k.ca) k.c += dc; if ((k.rng || k.t === "cols") && !k.ca2) k.c2 += dc; if (k.c < 0 || k.c2 < 0) return false; }
      if (k.t !== "cols") { if (!k.ra) k.r += dr; if ((k.rng || k.t === "rows") && !k.ra2) k.r2 += dr; if (k.r < 0 || k.r2 < 0) return false; }
      return true;
    });
  }

  // precedence: compare < & < + - < * / < ^ < unary minus < %
  var BIN = { "=": 1, "<>": 1, "<": 1, ">": 1, "<=": 1, ">=": 1, "&": 2, "+": 3, "-": 3, "*": 4, "/": 4, "^": 5 };
  var cache = new Map();
  function parse(src) {
    var hit = cache.get(src); if (hit) return hit;
    var node; try { node = parse0(src); } catch (e) { node = { k: "err", v: E["#NAME?"], bad: String(e && e.message || e) }; }
    if (cache.size > 60000) cache.clear(); cache.set(src, node); return node;
  }
  function parse0(src) {
    var tk = tokenize(src).filter(function (x) { return x.t !== "ws"; }), p = 0;
    function peek(v) { return tk[p] && tk[p].t === "op" && tk[p].v === v; }
    function need(v) { if (!peek(v)) throw new Error("Missing " + v); p++; }
    function expr(min) {
      var a = unary();
      for (;;) { var o = tk[p]; if (!o || o.t !== "op" || !BIN[o.v] || BIN[o.v] < min) return a; p++; var b = expr(BIN[o.v] + 1); a = { k: "op", o: o.v, a: a, b: b }; }
    }
    function unary() {
      if (peek("-")) { p++; return { k: "neg", a: unary() }; }
      if (peek("+")) { p++; return unary(); }
      return post();
    }
    function post() { var a = prim(); while (peek("%")) { p++; a = { k: "pct", a: a }; } return a; }
    function prim() {
      var t = tk[p]; if (!t) throw new Error("The formula is not finished"); p++;
      if (t.t === "num" || t.t === "str") return { k: "v", v: t.v };
      if (t.t === "err") return { k: "err", v: E[t.v] || E["#REF!"] };
      if (t.t === "at") return { k: "at", c: t.c };
      if (t.t === "ref" && !t.rng) { if (peek(":") && tk[p + 1] && tk[p + 1].t === "fn") throw new Error("Range"); return { k: "ref", sh: t.sh, r: t.r, c: t.c }; }
      if (t.t === "ref") return { k: "rng", sh: t.sh, r1: Math.min(t.r, t.r2), c1: Math.min(t.c, t.c2), r2: Math.max(t.r, t.r2), c2: Math.max(t.c, t.c2) };
      if (t.t === "cols") return { k: "rng", sh: t.sh, r1: 0, r2: Infinity, c1: Math.min(t.c, t.c2), c2: Math.max(t.c, t.c2) };
      if (t.t === "rows") return { k: "rng", sh: t.sh, c1: 0, c2: Infinity, r1: Math.min(t.r, t.r2), r2: Math.max(t.r, t.r2) };
      if (t.t === "name") { var u = t.v.toUpperCase(); if (u === "TRUE" || u === "FALSE") return { k: "v", v: u === "TRUE" }; return { k: "name", n: t.v }; }
      if (t.t === "fn") {
        var args = []; need("(");
        if (!peek(")")) for (;;) { if (peek(",") || peek(";") || peek(")")) args.push({ k: "none" }); else args.push(expr(1)); if (peek(",") || peek(";")) { p++; continue; } break; }
        need(")"); return { k: "fn", n: t.v.toUpperCase().replace(/^_XLFN\./, ""), a: args };
      }
      if (t.t === "op" && t.v === "(") { var a = expr(1); if (peek(",")) throw new Error("Union"); need(")"); return a; }
      if (t.t === "op" && t.v === "{") {
        var rows = [[]]; while (!peek("}")) { var neg = peek("-") && ++p, x = tk[p++]; if (!x) throw new Error("Missing }"); rows[rows.length - 1].push(neg ? -x.v : x.t === "name" ? /^true$/i.test(x.v) : x.v); if (peek(",")) p++; else if (peek(";")) { p++; rows.push([]); } }
        p++; return { k: "v", v: new Arr(rows) };
      }
      throw new Error("Unexpected " + t.x);
    }
    if (!tk.length) throw new Error("Empty");
    var out = expr(1); if (p < tk.length) throw new Error("Unexpected " + tk[p].x); return out;
  }
  // is the text after "=" a formula that can be read? Gives the reason when it is not.
  function check(raw) { var n = parse(String(raw).slice(1)); return n.bad || ""; }

  // ------------------------------------------------------------------ values
  function Arr(rows) { this.rows = rows; }
  Arr.prototype.h = function () { return this.rows.length; }; Arr.prototype.w = function () { return this.rows[0] ? this.rows[0].length : 0; }; Arr.prototype.get = function (r, c) { return this.rows[r] ? this.rows[r][c] : null; };
  function Rng(cx, si, r1, c1, r2, c2) { this.cx = cx; this.si = si; this.r1 = r1; this.c1 = c1; this.r2 = Math.min(r2, r2 === Infinity ? Math.max(r1, cx.S[si].rows.length - 1) : r2); this.c2 = Math.min(c2, c2 === Infinity ? Math.max(c1, cx.S[si].cols.length - 1) : c2); }
  Rng.prototype.h = function () { return this.r2 - this.r1 + 1; }; Rng.prototype.w = function () { return this.c2 - this.c1 + 1; };
  Rng.prototype.get = function (r, c) { return this.cx.cell(this.si, this.r1 + r, this.c1 + c); };
  function isArr(v) { return v instanceof Arr || v instanceof Rng; }
  // every filled cell of a range or list, without walking the empty tail of A:A
  function each(v, fn) {
    if (!isArr(v)) { fn(v, 0, 0); return; }
    var h = v.h(), w = v.w(); if (v instanceof Rng) { h = Math.min(h, v.cx.S[v.si].rows.length - v.r1); w = Math.min(w, v.cx.S[v.si].cols.length - v.c1); }
    for (var r = 0; r < h; r++) for (var c = 0; c < w; c++) fn(v.get(r, c), r, c);
  }
  function parseNum(s) {
    s = String(s).trim(); if (!s) return NaN;
    var neg = /^\(.*\)$/.test(s); if (neg) s = s.slice(1, -1);
    var pct = /%$/.test(s); if (pct) s = s.slice(0, -1).trim();
    s = s.replace(/^([-+]?)\s*(?:[$\u20ac\u00a3]|[A-Z]{3}\s)\s*/, "$1");
    if (/^[-+]?\d{1,3}(,\d{3})+(\.\d*)?$/.test(s)) s = s.replace(/,/g, "");
    if (!/^[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?$/.test(s)) return NaN;
    return (neg ? -1 : 1) * parseFloat(s) / (pct ? 100 : 1);
  }
  function num(v) {
    if (typeof v === "number") return v; if (v == null) return 0; if (typeof v === "boolean") return v ? 1 : 0; if (isErr(v)) return v;
    if (v === "") return E["#VALUE!"]; var n = parseNum(v); return isNaN(n) ? E["#VALUE!"] : n;
  }
  function str(v) { return v == null ? "" : isErr(v) ? v : typeof v === "boolean" ? (v ? "TRUE" : "FALSE") : typeof v === "number" ? general(v) : String(v); }
  function bool(v) { if (isErr(v)) return v; if (typeof v === "string") { if (/^true$/i.test(v)) return true; if (/^false$/i.test(v)) return false; return E["#VALUE!"]; } return !!v; }
  function cmp(a, b) {
    if (a == null) a = typeof b === "string" ? "" : typeof b === "boolean" ? false : 0; if (b == null) b = typeof a === "string" ? "" : typeof a === "boolean" ? false : 0;
    var rk = function (x) { return typeof x === "number" ? 0 : typeof x === "string" ? 1 : 2; }, d = rk(a) - rk(b); if (d) return d;
    if (typeof a === "string") { a = a.toLowerCase(); b = b.toLowerCase(); return a < b ? -1 : a > b ? 1 : 0; }
    if (typeof a === "number") { var q = a - b; return Math.abs(q) <= Math.max(Math.abs(a), Math.abs(b)) * 1e-15 ? 0 : q; }
    return (a ? 1 : 0) - (b ? 1 : 0);
  }
  function binop(o, a, b) {
    if (isErr(a)) return a; if (isErr(b)) return b;
    if (o === "&") return str(a) + str(b);
    if (BIN[o] === 1) { var d = cmp(a, b); return o === "=" ? d === 0 : o === "<>" ? d !== 0 : o === "<" ? d < 0 : o === ">" ? d > 0 : o === "<=" ? d <= 0 : d >= 0; }
    a = num(a); if (isErr(a)) return a; b = num(b); if (isErr(b)) return b; var v;
    if (o === "+") { v = a + b; } else if (o === "-") { v = a - b; } else if (o === "*") v = a * b;
    else if (o === "/") { if (b === 0) return E["#DIV/0!"]; v = a / b; } else { v = Math.pow(a, b); if (a === 0 && b === 0) return E["#NUM!"]; }
    // a sum that should be nothing but for the last binary digit is nothing, as in Excel
    if ((o === "+" || o === "-") && v !== 0 && Math.abs(v) < Math.max(Math.abs(a), Math.abs(b)) * 1e-15) v = 0;
    return isFinite(v) ? v : E["#NUM!"];
  }
  function lift(a, b, fn) {
    if (!isArr(a) && !isArr(b)) return fn(a, b);
    var h = Math.max(isArr(a) ? a.h() : 1, isArr(b) ? b.h() : 1), w = Math.max(isArr(a) ? a.w() : 1, isArr(b) ? b.w() : 1), out = [];
    function g(x, r, c) { if (!isArr(x)) return x; var hh = x.h(), ww = x.w(); if ((hh > 1 && r >= hh) || (ww > 1 && c >= ww)) return E["#N/A"]; return x.get(hh === 1 ? 0 : r, ww === 1 ? 0 : c); }
    for (var r = 0; r < h; r++) { var row = []; for (var c = 0; c < w; c++) row.push(fn(g(a, r, c), g(b, r, c))); out.push(row); }
    return new Arr(out);
  }

  // ------------------------------------------------------------------ calculating a workbook
  // compute(wb) gives vals[r][c] and grp[r] of the first sheet, and the same for every tab in .all
  function compute(wb) {
    normalize(wb);
    var S = sheets(wb), byName = {}, V = [], D = [], G = [], names = {}, errors = [];
    S.forEach(function (s, i) { byName[s.name.toLowerCase()] = i; V.push(s.rows.map(function () { return []; })); D.push(s.rows.map(function () { return []; })); G.push(s.rows.map(function (r, j) { return j + 1 < s.rows.length && (s.rows[j + 1].lvl | 0) > (r.lvl | 0); })); });
    Object.keys(wb.names || {}).forEach(function (n) { names[n.toLowerCase()] = wb.names[n]; });
    var cx = { S: S, cell: cell, wb: wb, byName: byName, names: names };
    function kids(si, i) { var rows = S[si].rows, lvl = rows[i].lvl | 0, o = []; for (var j = i + 1; j < rows.length; j++) { var lj = rows[j].lvl | 0; if (lj <= lvl) break; if (lj === lvl + 1 || !o.length) o.push(j); } return o; }
    function cell(si, r, c) {
      var s = S[si]; if (!s || r < 0 || c < 0) return E["#REF!"]; if (r >= s.rows.length || c >= s.cols.length) return null;
      var d = D[si][r][c]; if (d === 2) return V[si][r][c]; if (d === 1) { V[si][r][c] = E["#CIRC!"]; return E["#CIRC!"]; }
      D[si][r][c] = 1; var v = calc(si, r, c); if (V[si][r][c] === E["#CIRC!"] && D[si][r][c] === 1) v = E["#CIRC!"]; D[si][r][c] = 2; V[si][r][c] = v; return v;
    }
    function calc(si, r, c) {
      var s = S[si], col = s.cols[c], kind = col.kind, raw = s.rows[r].cells[c], v;
      if (G[si][r] && kind === "money") { var sum = 0; kids(si, r).forEach(function (j) { var x = cell(si, j, c); if (typeof x === "number") sum += x; else if (isErr(x)) sum = x; }); return sum; }
      if (raw == null || raw === "") return kind === "num" || kind === "money" ? 0 : kind === "text" ? "" : null;
      raw = String(raw);
      if (raw.charAt(0) === "=" && raw.length > 1) { v = run(parse(raw.slice(1)), { cx: cx, si: si, r: r, c: c }); if (isArr(v)) v = pick(v, r, c, si); return v == null ? 0 : v; }
      return literal(raw, kind);
    }
    S.forEach(function (s, si) { s.rows.forEach(function (row, r) { for (var c = 0; c < s.cols.length; c++) { var v = cell(si, r, c); if (isErr(v)) errors.push({ s: si, r: r, c: c, e: v.e }); } }); });
    var me = S.indexOf(wb);
    return { vals: V[me], grp: G[me], kids: function (i) { return kids(me, i); }, all: V, grps: G, sheets: S, errors: errors, eval: function (raw, si, r, c) { return run(parse(String(raw).slice(1)), { cx: cx, si: si, r: r || 0, c: c || 0 }); } };
  }
  function literal(raw, kind) {
    if (kind === "text") return raw;
    if (raw.charAt(0) === "'") return raw.slice(1);
    if (kind === "num" || kind === "money") { var k = parseFloat(raw.replace(/%/g, "").replace(/,/g, "")); return isNaN(k) ? 0 : k; }
    var n = parseNum(raw); if (!isNaN(n)) return n;
    if (/^true$/i.test(raw)) return true; if (/^false$/i.test(raw)) return false;
    if (raw.charAt(0) === "#" && E[raw.toUpperCase()]) return E[raw.toUpperCase()];
    return raw;
  }
  // one cell out of a range used where a single value belongs: the one on the same row or column
  function pick(v, r, c, si) {
    if (v instanceof Rng) {
      if (v.h() === 1 && v.w() === 1) return v.get(0, 0);
      if (v.w() === 1 && r >= v.r1 && r <= v.r2) return v.cx.cell(v.si, r, v.c1);
      if (v.h() === 1 && c >= v.c1 && c <= v.c2) return v.cx.cell(v.si, v.r1, c);
      return E["#VALUE!"];
    }
    return v.get(0, 0);
  }
  function run(n, at) {
    var a, b, v;
    switch (n.k) {
      case "v": return n.v;
      case "none": return null;
      case "err": return n.v;
      case "ref": case "rng": {
        var si = at.si; if (n.sh != null) { si = at.cx.byName[n.sh.toLowerCase()]; if (si === undefined) return E["#REF!"]; }
        return n.k === "ref" ? new Rng(at.cx, si, n.r, n.c, n.r, n.c) : new Rng(at.cx, si, n.r1, n.c1, n.r2, n.c2);
      }
      case "at": return at.cx.cell(at.si, at.r, n.c);
      case "name": {
        var d = at.cx.names[n.n.toLowerCase()]; if (!d) return E["#NAME?"]; at.depth = (at.depth || 0) + 1; if (at.depth > 40) return E["#CIRC!"];
        v = run(parse(String(d.ref).replace(/^=/, "")), at); at.depth--; return v;
      }
      case "neg": return lift(one(run(n.a, at), at), 0, function (x) { x = num(x); return isErr(x) ? x : -x; });
      case "pct": return lift(one(run(n.a, at), at), 0, function (x) { x = num(x); return isErr(x) ? x : x / 100; });
      case "op": a = one(run(n.a, at), at); b = one(run(n.b, at), at); return lift(a, b, function (x, y) { return binop(n.o, x, y); });
      case "fn": { var f = FN[n.n]; if (!f) return E["#NAME?"]; at.fn = (at.fn || 0) + 1; try { v = f(n.a, at); } finally { at.fn--; } return v === undefined ? E["#VALUE!"] : typeof v === "number" && !isFinite(v) ? E["#NUM!"] : v; }
    }
    return E["#VALUE!"];
  }
  // outside a function a range stands for one cell; inside one it stays a list
  function one(v, at) { if (v instanceof Rng && v.r1 === v.r2 && v.c1 === v.c2) return v.get(0, 0); return isArr(v) && !at.fn ? pick(v, at.r, at.c, at.si) : v; }

  // ------------------------------------------------------------------ functions
  var FN = {};
  function V1(n, at) { if (!n) return null; var v = run(n, at); return isArr(v) ? pick(v, at.r, at.c, at.si) : v; }
  // a plain function of single values; an error in any of them is the answer
  function plain(names, fn, min) {
    names.split(" ").forEach(function (nm) {
      FN[nm] = function (a, at) {
        if (min && a.length < min) return E["#VALUE!"]; var av = a.map(function (x) { var v = run(x, at); return isArr(v) && v.h() * v.w() === 1 ? v.get(0, 0) : v; }), i;
        if (av.length && av.length < 3 && av.some(function (x) { return isArr(x); })) return lift(av[0], av.length > 1 ? av[1] : null, function (x, y) { return isErr(x) ? x : isErr(y) ? y : av.length > 1 ? fn(x, y) : fn(x); });
        for (i = 0; i < av.length; i++) { if (isArr(av[i])) av[i] = pick(av[i], at.r, at.c, at.si); if (isErr(av[i])) return av[i]; }
        return fn.apply(null, av);
      };
    });
  }
  function N(fn) { return function () { var a = []; for (var i = 0; i < arguments.length; i++) { var v = num(arguments[i]); if (isErr(v)) return v; a.push(v); } return fn.apply(null, a); }; }
  // the numbers in a list of arguments: text inside a range is passed over, text typed as an argument counts
  function nums(a, at, fn) {
    var bad = null;
    a.forEach(function (x) { if (bad || x.k === "none") return; var v = run(x, at); if (isArr(v)) each(v, function (y) { if (isErr(y)) bad = bad || y; else if (typeof y === "number") fn(y); }); else { v = num(v); if (isErr(v)) bad = v; else fn(v); } });
    return bad;
  }
  function list(a, at) { var o = []; var b = nums(a, at, function (v) { o.push(v); }); return b || o; }
  function agg(names, fn) { names.split(" ").forEach(function (nm) { FN[nm] = function (a, at) { var l = list(a, at); return isErr(l) ? l : fn(l); }; }); }
  function sum(l) { var t = 0; for (var i = 0; i < l.length; i++) t += l[i]; return t; }
  function dev(l, p) { var n = l.length - (p ? 0 : 1); if (n <= 0) return E["#DIV/0!"]; var m = sum(l) / l.length; return Math.sqrt(l.reduce(function (t, x) { return t + (x - m) * (x - m); }, 0) / n); }
  function maxOf(l) { return l.reduce(function (a, b) { return a > b ? a : b; }); } function minOf(l) { return l.reduce(function (a, b) { return a < b ? a : b; }); }
  agg("SUM", sum); agg("AVERAGE AVG", function (l) { return l.length ? sum(l) / l.length : E["#DIV/0!"]; });
  agg("MIN", function (l) { return l.length ? minOf(l) : 0; }); agg("MAX", function (l) { return l.length ? maxOf(l) : 0; });
  agg("PRODUCT", function (l) { return l.length ? l.reduce(function (a, b) { return a * b; }, 1) : 0; }); agg("SUMSQ", function (l) { return l.reduce(function (a, b) { return a + b * b; }, 0); });
  agg("MEDIAN", function (l) { if (!l.length) return E["#NUM!"]; l.sort(function (a, b) { return a - b; }); var m = l.length >> 1; return l.length % 2 ? l[m] : (l[m - 1] + l[m]) / 2; });
  agg("STDEV STDEV.S", function (l) { return dev(l); }); agg("STDEVP STDEV.P", function (l) { return dev(l, true); });
  FN.COUNT = function (a, at) { var n = 0; a.forEach(function (x) { each(run(x, at), function (v) { if (typeof v === "number") n++; }); }); return n; };
  FN.COUNTA = function (a, at) { var n = 0; a.forEach(function (x) { each(run(x, at), function (v) { if (v != null) n++; }); }); return n; };
  FN.COUNTBLANK = function (a, at) { var v = run(a[0], at), n = 0; if (!isArr(v)) return v == null || v === "" ? 1 : 0; each(v, function (x) { if (x != null && x !== "") n++; }); return v.h() * v.w() - n; };
  FN.SUBTOTAL = function (a, at) {
    var k = num(V1(a[0], at)); if (isErr(k)) return k; k = k > 100 ? k - 100 : k; var l = [], all = 0, bad = null;
    a.slice(1).forEach(function (x) { var v = run(x, at); if (!isArr(v)) return; each(v, function (y, r, c) { if (v instanceof Rng) { var row = at.cx.S[v.si].rows[v.r1 + r], raw = row && row.cells[v.c1 + c]; if (typeof raw === "string" && /^=\s*[-+]?\s*SUBTOTAL\s*\(/i.test(raw)) return; } if (isErr(y)) bad = bad || y; if (y != null) all++; if (typeof y === "number") l.push(y); }); });
    if (bad) return bad; var f = [null, "AVERAGE", "COUNT", "COUNTA", "MAX", "MIN", "PRODUCT", "STDEV", "STDEVP", "SUM"][k]; if (!f) return E["#VALUE!"]; if (f === "COUNT") return l.length; if (f === "COUNTA") return all;
    return FN[f]([{ k: "v", v: new Arr([l]) }], at);
  };
  FN.SUMPRODUCT = function (a, at) {
    var av = a.map(function (x) { return run(x, at); }), h = 0, w = 0, t = 0, bad = null; av.forEach(function (v) { if (isArr(v)) { h = Math.max(h, v.h()); w = Math.max(w, v.w()); } else { h = Math.max(h, 1); w = Math.max(w, 1); } });
    if (av.some(function (v) { return isArr(v) ? v.h() !== h || v.w() !== w : h * w > 1; })) return E["#VALUE!"];
    var lim = h, wid = w; av.forEach(function (v) { if (v instanceof Rng) { lim = Math.min(lim, Math.max(0, at.cx.S[v.si].rows.length - v.r1)); wid = Math.min(wid, Math.max(0, at.cx.S[v.si].cols.length - v.c1)); } });
    for (var r = 0; r < lim; r++) for (var c = 0; c < wid; c++) { var p = 1; av.forEach(function (v) { var x = isArr(v) ? v.get(r, c) : v; if (isErr(x)) bad = bad || x; p *= typeof x === "number" ? x : 0; }); t += p; }
    return bad || t;
  };
  // "=x", ">5", "<>", "a*" as SUMIF and its family read them
  function criterion(cr) {
    if (isErr(cr)) return function (v) { return v === cr; }; if (cr == null) cr = 0;
    if (typeof cr !== "string") return function (v) { return v != null && cmp(v, cr) === 0 && typeof v === typeof cr; };
    var m = cr.match(/^(<>|<=|>=|=|<|>)?([\s\S]*)$/), o = m[1] || "=", s = m[2], n = parseNum(s), isN = !isNaN(n);
    if (s === "") return function (v) { var blank = v == null || v === ""; return o === "<>" ? !(v == null) : (o === "=" ? blank : false); };
    if (isN) return function (v) { if (typeof v !== "number") { if (typeof v === "string" && (o === "=" || o === "<>")) { var q = parseNum(v), same = !isNaN(q) && q === n; return o === "=" ? same : !same; } return o === "<>"; } var d = cmp(v, n); return o === "=" ? d === 0 : o === "<>" ? d !== 0 : o === "<" ? d < 0 : o === ">" ? d > 0 : o === "<=" ? d <= 0 : d >= 0; };
    if (o === "=" || o === "<>") { var re = new RegExp("^" + s.replace(/~([*?~])|([.+^${}()|[\]\\\/])|(\*)|(\?)/g, function (x, a, b, c, d) { return a ? "\\" + a : b ? "\\" + b : c ? "[\\s\\S]*" : "[\\s\\S]"; }) + "$", "i"); return function (v) { var ok = typeof v === "string" && re.test(v); return o === "=" ? ok : !ok; }; }
    return function (v) { if (typeof v !== "string") return false; var d = cmp(v, s); return o === "<" ? d < 0 : o === ">" ? d > 0 : o === "<=" ? d <= 0 : d >= 0; };
  }
  function ifs(pairs, val, at, fin) {
    var tests = []; for (var i = 0; i + 1 < pairs.length; i += 2) { var rg = run(pairs[i], at); if (!isArr(rg)) rg = new Arr([[rg]]); tests.push([rg, criterion(V1(pairs[i + 1], at))]); }
    if (!tests.length) return E["#VALUE!"]; var src = val ? run(val, at) : tests[0][0], l = [], n = 0, bad = null; if (!isArr(src)) return E["#VALUE!"];
    var f = tests[0][0], h = f.h(), w = f.w(); if (f instanceof Rng) { h = Math.min(h, Math.max(0, at.cx.S[f.si].rows.length - f.r1)); }
    for (var r = 0; r < h; r++) for (var c = 0; c < w; c++) { if (!tests.every(function (t) { return t[1](t[0].get(r, c)); })) continue; n++; var v = src.get(r, c); if (isErr(v)) bad = bad || v; else if (typeof v === "number") l.push(v); }
    return fin(l, n, bad);
  }
  function fSum(l, n, b) { return b || sum(l); } function fCnt(l, n) { return n; } function fAvg(l, n, b) { return b || (l.length ? sum(l) / l.length : E["#DIV/0!"]); }
  FN.SUMIF = function (a, at) { return ifs(a.slice(0, 2), a[2], at, fSum); }; FN.AVERAGEIF = function (a, at) { return ifs(a.slice(0, 2), a[2], at, fAvg); }; FN.COUNTIF = function (a, at) { return ifs(a.slice(0, 2), null, at, fCnt); };
  FN.SUMIFS = function (a, at) { return ifs(a.slice(1), a[0], at, fSum); }; FN.AVERAGEIFS = function (a, at) { return ifs(a.slice(1), a[0], at, fAvg); }; FN.COUNTIFS = function (a, at) { return ifs(a, null, at, fCnt); };
  FN.MAXIFS = function (a, at) { return ifs(a.slice(1), a[0], at, function (l, n, b) { return b || (l.length ? maxOf(l) : 0); }); }; FN.MINIFS = function (a, at) { return ifs(a.slice(1), a[0], at, function (l, n, b) { return b || (l.length ? minOf(l) : 0); }); };
  // rounding on the decimal digits people see, not on the binary ones behind them
  function rnd(x, d, how) { d = Math.trunc(d || 0); var f = Math.pow(10, Math.abs(d)), y = d >= 0 ? x * f : x / f, a = Math.abs(y), k = parseFloat(a.toPrecision(15)); k = how === "up" ? Math.ceil(k) : how === "down" ? Math.floor(k) : Math.floor(k + 0.5); y = (y < 0 ? -1 : 1) * k; return d >= 0 ? y / f : y * f; }
  plain("ROUND", N(function (x, d) { return rnd(x, d); })); plain("ROUNDUP", N(function (x, d) { return rnd(x, d, "up"); })); plain("ROUNDDOWN TRUNC", N(function (x, d) { return rnd(x, d, "down"); }));
  plain("INT", N(function (x) { return Math.floor(parseFloat(x.toPrecision(15))); }), 1); plain("ABS", N(Math.abs), 1); plain("SIGN", N(function (x) { return x > 0 ? 1 : x < 0 ? -1 : 0; }), 1);
  plain("SQRT", N(function (x) { return x < 0 ? E["#NUM!"] : Math.sqrt(x); }), 1); plain("POWER", N(Math.pow), 2); plain("EXP", N(Math.exp), 1); plain("LN", N(function (x) { return x <= 0 ? E["#NUM!"] : Math.log(x); }), 1); plain("LOG10", N(function (x) { return x <= 0 ? E["#NUM!"] : Math.log10(x); }), 1);
  plain("LOG", N(function (x, b) { return x <= 0 ? E["#NUM!"] : Math.log(x) / Math.log(b == null ? 10 : b); }), 1); plain("MOD", N(function (a, b) { return b === 0 ? E["#DIV/0!"] : a - b * Math.floor(a / b); }), 2); plain("QUOTIENT", N(function (a, b) { return b === 0 ? E["#DIV/0!"] : Math.trunc(a / b); }), 2);
  plain("CEILING CEILING.MATH", N(function (x, s) { s = Math.abs(s == null ? 1 : s); return s === 0 ? 0 : parseFloat((Math.ceil(parseFloat((x / s).toPrecision(14))) * s).toPrecision(15)); }), 1); plain("FLOOR FLOOR.MATH", N(function (x, s) { s = Math.abs(s == null ? 1 : s); return s === 0 ? E["#DIV/0!"] : parseFloat((Math.floor(parseFloat((x / s).toPrecision(14))) * s).toPrecision(15)); }), 1); plain("MROUND", N(function (x, s) { return s === 0 ? 0 : parseFloat((Math.round(parseFloat((x / s).toPrecision(14))) * s).toPrecision(15)); }), 2);
  plain("EVEN", N(function (x) { var k = Math.ceil(Math.abs(x) / 2) * 2; return x < 0 ? -k : k; }), 1); plain("ODD", N(function (x) { var a = Math.abs(x), k = Math.ceil((a - 1) / 2) * 2 + 1; if (k < 1) k = 1; return x < 0 ? -k : k; }), 1);
  plain("PI", function () { return Math.PI; }); ["SIN", "COS", "TAN", "ASIN", "ACOS", "ATAN"].forEach(function (k) { plain(k, N(Math[k.toLowerCase()]), 1); }); plain("ATAN2", N(function (x, y) { return Math.atan2(y, x); }), 2); plain("RADIANS", N(function (x) { return x * Math.PI / 180; }), 1); plain("DEGREES", N(function (x) { return x * 180 / Math.PI; }), 1);
  plain("RAND", function () { return Math.random(); });
  // choices
  FN.IF = function (a, at) { var t = bool(V1(a[0], at)); if (isErr(t)) return t; return t ? (a.length > 1 ? (a[1].k === "none" ? 0 : run(a[1], at)) : true) : (a.length > 2 ? (a[2].k === "none" ? 0 : run(a[2], at)) : false); };
  // {=...} of an Excel file: IF goes through its lists one by one
  FN.ARRAYFORMULA = function (a, at) { var was = at.arr; at.arr = true; try { var v = run(a[0], at); return isArr(v) ? v.get(0, 0) : v; } finally { at.arr = was; } };
  var IF1 = FN.IF; FN.IF = function (a, at) { if (at.arr) { var t = run(a[0], at); if (isArr(t) && t.h() * t.w() > 1) { var y = a[1] ? run(a[1], at) : true, n = a[2] ? run(a[2], at) : false, pickd = lift(t, y, function (c, v) { var b = bool(c); return isErr(b) ? b : b ? (v == null ? 0 : v) : NO; }); return lift(pickd, n, function (v, w) { return v === NO ? w : v; }); } } return IF1(a, at); };
  var NO = {};
  FN.IFS = function (a, at) { for (var i = 0; i + 1 < a.length; i += 2) { var t = bool(V1(a[i], at)); if (isErr(t)) return t; if (t) return run(a[i + 1], at); } return E["#N/A"]; };
  FN.IFERROR = function (a, at) { var v = a[0] ? run(a[0], at) : null; if (isArr(v) && v.h() * v.w() > 1) return lift(v, a[1] ? run(a[1], at) : "", function (x, y) { return isErr(x) ? y : x; }); if (isArr(v)) v = pick(v, at.r, at.c, at.si); return isErr(v) ? (a[1] ? V1(a[1], at) : "") : v; }; FN.IFNA = function (a, at) { var v = V1(a[0], at); return v === E["#N/A"] ? V1(a[1], at) : v; };
  FN.SWITCH = function (a, at) { var v = V1(a[0], at), i; if (isErr(v)) return v; for (i = 1; i + 1 < a.length; i += 2) if (cmp(V1(a[i], at), v) === 0) return run(a[i + 1], at); return i < a.length ? run(a[i], at) : E["#N/A"]; };
  FN.CHOOSE = function (a, at) { var k = num(V1(a[0], at)); if (isErr(k)) return k; k = Math.trunc(k); return k >= 1 && k < a.length ? run(a[k], at) : E["#VALUE!"]; };
  function logic(a, at, fn) { var l = [], bad = null; a.forEach(function (x) { var v = run(x, at), arr = isArr(v) && !(v.h() * v.w() === 1); each(v, function (y) { if (isErr(y)) bad = bad || y; else if (typeof y === "string") { if (!arr) { var q = bool(y); if (isErr(q)) bad = bad || q; else l.push(q); } } else if (y != null || !arr) l.push(!!y); }); }); return bad || fn(l); }
  FN.AND = function (a, at) { return logic(a, at, function (l) { return l.every(Boolean); }); }; FN.OR = function (a, at) { return logic(a, at, function (l) { return l.some(Boolean); }); }; FN.XOR = function (a, at) { return logic(a, at, function (l) { return l.filter(Boolean).length % 2 === 1; }); };
  plain("NOT", function (x) { x = bool(x); return isErr(x) ? x : !x; }, 1); plain("TRUE", function () { return true; }); plain("FALSE", function () { return false; }); plain("NA", function () { return E["#N/A"]; });
  // lookups
  function same(a, b) { if (typeof b === "string" && typeof a === "string" && /[*?]/.test(b)) return criterion("=" + b)(a); return a != null && typeof a === typeof b && cmp(a, b) === 0; }
  function seek(n, get, key, mode) {
    var i; if (key == null) key = 0; if (isErr(key)) return key;
    if (mode === 0) { for (i = 0; i < n; i++) if (same(get(i), key)) return i; return -1; }
    var best = -1; for (i = 0; i < n; i++) { var v = get(i); if (v == null || typeof v !== typeof key) continue; var d = cmp(v, key); if (mode > 0 ? d <= 0 : d >= 0) best = i; else break; } return best;
  }
  function span(v, down) { var n = down ? v.h() : v.w(); return v instanceof Rng ? Math.min(n, down ? Math.max(0, v.cx.S[v.si].rows.length - v.r1) : Math.max(0, v.cx.S[v.si].cols.length - v.c1)) : n; }
  function vh(down) { return function (a, at) { var key = V1(a[0], at), t = run(a[1], at), k = num(V1(a[2], at)), near = a[3] ? (a[3].k === "none" ? false : bool(V1(a[3], at))) : true; if (isErr(key)) return key; if (isErr(k)) return k; if (isErr(t)) return t; if (!isArr(t)) return E["#N/A"]; k = Math.trunc(k); if (k < 1) return E["#VALUE!"]; if (k > (down ? t.w() : t.h())) return E["#REF!"]; var i = seek(span(t, down), function (x) { return down ? t.get(x, 0) : t.get(0, x); }, key, near ? 1 : 0); if (isErr(i)) return i; if (i < 0) return E["#N/A"]; var v = down ? t.get(i, k - 1) : t.get(k - 1, i); return v == null ? 0 : v; }; }
  FN.VLOOKUP = vh(true); FN.HLOOKUP = vh(false);
  FN.MATCH = function (a, at) { var key = V1(a[0], at), t = run(a[1], at), m = a[2] ? num(V1(a[2], at)) : 1; if (isErr(key)) return key; if (!isArr(t)) return isErr(t) ? t : E["#N/A"]; var down = t.w() === 1, i = seek(span(t, down), function (x) { return down ? t.get(x, 0) : t.get(0, x); }, key, m); return i < 0 ? E["#N/A"] : isErr(i) ? i : i + 1; };
  FN.INDEX = function (a, at) {
    var t = run(a[0], at), r = a[1] ? num(V1(a[1], at)) : 0, c = a[2] ? num(V1(a[2], at)) : 0; if (isErr(t)) return t; if (isErr(r)) return r; if (isErr(c)) return c; if (!isArr(t)) return t; r = Math.trunc(r); c = Math.trunc(c);
    if (a.length < 3 && t.h() === 1 && t.w() > 1) { c = r; r = 1; } if (r > t.h() || c > t.w() || r < 0 || c < 0) return E["#REF!"];
    if (t instanceof Rng) return new Rng(at.cx, t.si, r ? t.r1 + r - 1 : t.r1, c ? t.c1 + c - 1 : t.c1, r ? t.r1 + r - 1 : t.r2, c || t.w() === 1 ? (c ? t.c1 + c - 1 : t.c1) : t.c2);
    return t.get(Math.max(0, r - 1), Math.max(0, c - 1));
  };
  FN.LOOKUP = function (a, at) { var key = V1(a[0], at), t = run(a[1], at), o = a[2] ? run(a[2], at) : null; if (isErr(key)) return key; if (!isArr(t)) return E["#N/A"]; var down = t.h() >= t.w(), i = seek(span(t, down), function (x) { return down ? t.get(x, 0) : t.get(0, x); }, key, 1); if (i < 0) return E["#N/A"]; if (o && isArr(o)) return o.h() >= o.w() ? o.get(i, 0) : o.get(0, i); return down ? t.get(i, t.w() - 1) : t.get(t.h() - 1, i); };
  FN.XLOOKUP = function (a, at) { var key = V1(a[0], at), t = run(a[1], at), o = run(a[2], at); if (isErr(key)) return key; if (!isArr(t) || !isArr(o)) return E["#VALUE!"]; var down = t.w() === 1, i = seek(span(t, down), function (x) { return down ? t.get(x, 0) : t.get(0, x); }, key, 0); if (i < 0) return a[3] && a[3].k !== "none" ? V1(a[3], at) : E["#N/A"]; return down ? o.get(i, 0) : o.get(0, i); };
  FN.OFFSET = function (a, at) { var b = run(a[0], at); if (!(b instanceof Rng)) return E["#VALUE!"]; var v = a.slice(1).map(function (x) { return x.k === "none" ? null : num(V1(x, at)); }), e = v.filter(isErr)[0]; if (e) return e; var r = b.r1 + Math.trunc(v[0] || 0), c = b.c1 + Math.trunc(v[1] || 0), h = v[2] == null ? b.h() : Math.trunc(v[2]), w = v[3] == null ? b.w() : Math.trunc(v[3]); if (r < 0 || c < 0 || h < 1 || w < 1) return E["#REF!"]; return new Rng(at.cx, b.si, r, c, r + h - 1, c + w - 1); };
  FN.INDIRECT = function (a, at) { var s = V1(a[0], at); if (isErr(s)) return s; var n = parse(String(s)); return n.k === "ref" || n.k === "rng" || n.k === "name" ? run(n, at) : E["#REF!"]; };
  FN.ROW = function (a, at) { if (!a.length) return at.r + 1; var v = run(a[0], at); return v instanceof Rng ? v.r1 + 1 : E["#VALUE!"]; }; FN.COLUMN = function (a, at) { if (!a.length) return at.c + 1; var v = run(a[0], at); return v instanceof Rng ? v.c1 + 1 : E["#VALUE!"]; };
  FN.ROWS = function (a, at) { var v = run(a[0], at); return isArr(v) ? v.h() : 1; }; FN.COLUMNS = function (a, at) { var v = run(a[0], at); return isArr(v) ? v.w() : 1; };
  FN.LARGE = function (a, at) { var l = list([a[0]], at), k = num(V1(a[1], at)); if (isErr(l)) return l; if (isErr(k)) return k; l.sort(function (x, y) { return y - x; }); return k >= 1 && k <= l.length ? l[Math.ceil(k) - 1] : E["#NUM!"]; }; FN.SMALL = function (a, at) { var l = list([a[0]], at), k = num(V1(a[1], at)); if (isErr(l)) return l; if (isErr(k)) return k; l.sort(function (x, y) { return x - y; }); return k >= 1 && k <= l.length ? l[Math.ceil(k) - 1] : E["#NUM!"]; };
  FN.RANK = FN["RANK.EQ"] = function (a, at) { var x = num(V1(a[0], at)), l = list([a[1]], at), up = a[2] ? num(V1(a[2], at)) : 0; if (isErr(x)) return x; if (isErr(l)) return l; if (l.indexOf(x) < 0) return E["#N/A"]; return 1 + l.filter(function (y) { return up ? y < x : y > x; }).length; };
  // text
  function T(fn) { return function () { var a = [].slice.call(arguments); a[0] = str(a[0]); return fn.apply(null, a); }; }
  function strs(a, at, sep, skip) { var o = [], bad = null; a.forEach(function (x) { each(run(x, at), function (v) { if (isErr(v)) bad = bad || v; else if (!(skip && (v == null || v === ""))) o.push(str(v)); }); }); return bad || o.join(sep); }
  FN.CONCATENATE = FN.CONCAT = function (a, at) { return strs(a, at, ""); }; FN.TEXTJOIN = function (a, at) { return strs(a.slice(2), at, str(V1(a[0], at)), !!V1(a[1], at)); };
  plain("LEFT", T(function (s, n) { return s.slice(0, n == null ? 1 : Math.max(0, num(n))); }), 1); plain("RIGHT", T(function (s, n) { n = n == null ? 1 : num(n); return n <= 0 ? "" : s.slice(-n); }), 1); plain("MID", T(function (s, i, n) { i = num(i); return i < 1 ? E["#VALUE!"] : s.substr(i - 1, num(n)); }), 3); plain("LEN", T(function (s) { return s.length; }), 1);
  plain("UPPER", T(function (s) { return s.toUpperCase(); }), 1); plain("LOWER", T(function (s) { return s.toLowerCase(); }), 1); plain("PROPER", T(function (s) { return s.toLowerCase().replace(/(^|[^a-z\u00e0-\u00ff])([a-z\u00e0-\u00ff])/g, function (m, a, b) { return a + b.toUpperCase(); }); }), 1); plain("TRIM", T(function (s) { return s.replace(/ +/g, " ").trim(); }), 1); plain("CLEAN", T(function (s) { return s.replace(/[\x00-\x1f]/g, ""); }), 1);
  plain("FIND", function (f, s, i) { var k = str(s).indexOf(str(f), (i || 1) - 1); return k < 0 ? E["#VALUE!"] : k + 1; }, 2); plain("SEARCH", function (f, s, i) { var k = str(s).toLowerCase().indexOf(str(f).toLowerCase(), (i || 1) - 1); return k < 0 ? E["#VALUE!"] : k + 1; }, 2);
  plain("SUBSTITUTE", T(function (s, f, t, n) { f = str(f); t = str(t); if (!f) return s; if (n == null) return s.split(f).join(t); var i = -1, k = 0; while ((i = s.indexOf(f, i + 1)) >= 0) if (++k === n) return s.slice(0, i) + t + s.slice(i + f.length); return s; }), 3); plain("REPLACE", T(function (s, i, n, t) { return s.slice(0, num(i) - 1) + str(t) + s.slice(num(i) - 1 + num(n)); }), 4);
  plain("REPT", T(function (s, n) { return s.repeat(Math.max(0, Math.min(500, num(n)))); }), 2); plain("EXACT", function (a, b) { return str(a) === str(b); }, 2); plain("CHAR", function (n) { return String.fromCharCode(num(n)); }, 1); plain("CODE", T(function (s) { return s ? s.charCodeAt(0) : E["#VALUE!"]; }), 1); plain("VALUE", function (v) { return v === "" ? E["#VALUE!"] : num(v); }, 1); plain("TEXT", function (v, f) { return typeof v === "string" && isNaN(parseNum(v)) ? v : format(num(v), str(f)); }, 2); plain("FIXED", N(function (x, d) { d = d == null ? 2 : d; return format(x, "#,##0" + (d > 0 ? "." + "0".repeat(d) : "")); }), 1); plain("T", function (v) { return typeof v === "string" ? v : ""; }, 1); plain("N", function (v) { return typeof v === "number" ? v : v === true ? 1 : 0; }, 1);
  // what is in a cell
  function is(nm, fn) { FN[nm] = function (a, at) { var v = a[0] ? run(a[0], at) : null; return isArr(v) && v.h() * v.w() > 1 ? lift(v, null, function (x) { return fn(x); }) : fn(isArr(v) ? pick(v, at.r, at.c, at.si) : v); }; }
  is("ISBLANK", function (v) { return v == null; }); is("ISNUMBER", function (v) { return typeof v === "number"; }); is("ISTEXT", function (v) { return typeof v === "string"; }); is("ISNONTEXT", function (v) { return typeof v !== "string"; }); is("ISLOGICAL", function (v) { return typeof v === "boolean"; }); is("ISERROR", isErr); is("ISERR", function (v) { return isErr(v) && v !== E["#N/A"]; }); is("ISNA", function (v) { return v === E["#N/A"]; });
  // dates count the days since 30 December 1899, as Excel does
  var DAY = 864e5, D0 = Date.UTC(1899, 11, 30);
  function serial(y, m, d) { return Math.round((Date.UTC(y, m - 1, d) - D0) / DAY); } function ymd(n) { return new Date(D0 + Math.floor(n) * DAY); }
  function nowSerial() { var d = new Date(); return serial(d.getFullYear(), d.getMonth() + 1, d.getDate()) + (d.getHours() * 60 + d.getMinutes()) / 1440; }
  plain("DATE", N(function (y, m, d) { return serial(y < 1900 ? y + 1900 : y, m, d); }), 3); plain("TODAY", function () { return Math.floor(nowSerial()); }); plain("NOW", nowSerial); plain("YEAR", N(function (n) { return ymd(n).getUTCFullYear(); }), 1); plain("MONTH", N(function (n) { return ymd(n).getUTCMonth() + 1; }), 1); plain("DAY", N(function (n) { return ymd(n).getUTCDate(); }), 1); plain("WEEKDAY", N(function (n, k) { var d = ymd(n).getUTCDay(); return k === 2 ? (d + 6) % 7 + 1 : d + 1; }), 1); plain("DAYS", N(function (a, b) { return Math.floor(a) - Math.floor(b); }), 2);
  function edate(n, m, end) { var d = ymd(n), y = d.getUTCFullYear(), k = d.getUTCMonth() + m, last = new Date(Date.UTC(y, k + 1, 0)).getUTCDate(); return Math.round((Date.UTC(y, k, end ? last : Math.min(last, d.getUTCDate())) - D0) / DAY); }
  plain("EDATE", N(function (n, m) { return edate(n, Math.trunc(m)); }), 2); plain("EOMONTH", N(function (n, m) { return edate(n, Math.trunc(m), true); }), 2);
  plain("PMT", N(function (r, n, pv, fv, ty) { fv = fv || 0; if (!r) return -(pv + fv) / n; var q = Math.pow(1 + r, n); return -(pv * q + fv) * r / ((1 + r * (ty || 0)) * (q - 1)); }), 3);

  // what each one is for, shown while a formula is typed
  var HELP = {
    SUM: ["number or range, ...", "Adds up"], IF: ["test, then, otherwise", "One value when the test is true, another when it is not"], ROUND: ["number, decimals", "Rounds"], ROUNDUP: ["number, decimals", "Rounds up"], ROUNDDOWN: ["number, decimals", "Rounds down"], CEILING: ["number, step", "Up to the next step, for example whole bars"], FLOOR: ["number, step", "Down to the step below"], MROUND: ["number, step", "To the nearest step"], INT: ["number", "Whole number below"], ABS: ["number", "Without its sign"],
    AVERAGE: ["range, ...", "Average"], MIN: ["range, ...", "Smallest"], MAX: ["range, ...", "Largest"], COUNT: ["range, ...", "How many numbers"], COUNTA: ["range, ...", "How many filled cells"], PRODUCT: ["range, ...", "Multiplies together"], SUMPRODUCT: ["range, range, ...", "Multiplies side by side and adds up, for example quantity by rate"], SUBTOTAL: ["9, range", "Adds up without counting other subtotals"], MEDIAN: ["range", "Middle value"],
    SUMIF: ["range, condition, range to add", "Adds up what meets a condition"], SUMIFS: ["range to add, range, condition, ...", "Adds up what meets several conditions"], COUNTIF: ["range, condition", "Counts what meets a condition"], COUNTIFS: ["range, condition, ...", "Counts what meets several conditions"], AVERAGEIF: ["range, condition, range to average", "Average of what meets a condition"],
    VLOOKUP: ["what, table, column number, FALSE", "Finds a row by its first column and gives another column"], HLOOKUP: ["what, table, row number, FALSE", "The same, across"], XLOOKUP: ["what, look in, give back, if missing", "Finds a value and gives the one beside it"], INDEX: ["table, row, column", "The cell at that row and column"], MATCH: ["what, range, 0", "The place of a value in a list"], LOOKUP: ["what, look in, give back", "Nearest match in a sorted list"], CHOOSE: ["number, first, second, ...", "Picks by number"], OFFSET: ["cell, rows, columns, height, width", "A cell or range counted from another"], INDIRECT: ["text", "The cell whose name is in the text"],
    IFERROR: ["value, if it fails", "Replaces an error"], IFS: ["test, value, test, value, ...", "The first test that is true"], SWITCH: ["value, case, result, ...", "Picks by value"], AND: ["test, test, ...", "All are true"], OR: ["test, test, ...", "At least one is true"], NOT: ["test", "The opposite"], ISBLANK: ["cell", "Is it empty"], ISNUMBER: ["cell", "Is it a number"],
    CONCATENATE: ["text, text, ...", "Joins texts"], TEXTJOIN: ["separator, TRUE, text, ...", "Joins texts with a separator"], TEXT: ["number, \"0.00\"", "A number written in a format"], LEFT: ["text, how many", "First letters"], RIGHT: ["text, how many", "Last letters"], MID: ["text, from, how many", "Letters from the middle"], LEN: ["text", "Number of letters"], TRIM: ["text", "Without extra spaces"], UPPER: ["text", "Capitals"], SUBSTITUTE: ["text, old, new", "Replaces in a text"], VALUE: ["text", "A text read as a number"],
    SQRT: ["number", "Square root"], POWER: ["number, power", "To a power"], PI: ["", "3.14159..."], MOD: ["number, divisor", "What is left after dividing"], TODAY: ["", "Today's date"], DATE: ["year, month, day", "A date"], EDATE: ["date, months", "Months later"], PMT: ["rate, periods, amount", "A loan instalment"], LARGE: ["range, place", "Nth largest"], SMALL: ["range, place", "Nth smallest"], TRUNC: ["number, decimals", "Cuts the decimals"]
  };

  // ------------------------------------------------------------------ showing a number
  function general(v, room) {
    if (!isFinite(v)) return String(v); if (v === 0) return "0"; var a = Math.abs(v);
    if (a >= 1e15 || a < 1e-9) return v.toExponential(5).replace(/\.?0+e/, "e").replace("e", "E");
    var s = String(parseFloat(v.toPrecision(15))); if (s.indexOf("e") >= 0) s = v.toFixed(12).replace(/0+$/, "");
    room = room || 11; if (s.length > room && s.indexOf(".") >= 0) { var ip = s.indexOf("."), d = Math.max(0, room - ip - 1); s = String(parseFloat(v.toFixed(Math.min(d, 15)))); if (s.indexOf("e") >= 0) s = v.toFixed(Math.min(d, 12)); }
    return s;
  }
  var MON = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"], WD = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
  var fcache = {};
  function sections(f) { if (fcache[f]) return fcache[f]; var out = [""], q = false, b = false; for (var i = 0; i < f.length; i++) { var ch = f.charAt(i); if (ch === "\\") { out[out.length - 1] += ch + (f.charAt(++i) || ""); continue; } if (ch === '"') q = !q; else if (ch === "[" && !q) b = true; else if (ch === "]" && !q) b = false; if (ch === ";" && !q && !b) out.push(""); else out[out.length - 1] += ch; } return (fcache[f] = out); }
  // pieces of one section: {l:literal} {d:"0"|"#"|"?"} {p:1} {c:1} {pct} {e} {dt:"yyyy"} {g:1}
  function pieces(sec) {
    var o = [], i = 0, m; sec = sec.replace(/\[(Black|Blue|Cyan|Green|Magenta|Red|White|Yellow|Color\s*\d+)\]/gi, "").replace(/\[(<|>|=|<>|<=|>=)[^\]]*\]/g, "");
    while (i < sec.length) {
      var r = sec.slice(i);
      if ((m = r.match(/^"([^"]*)"/))) o.push({ l: m[1] }); else if ((m = r.match(/^\\([\s\S])/))) o.push({ l: m[1] }); else if ((m = r.match(/^_[\s\S]/))) o.push({ l: " " }); else if ((m = r.match(/^\*[\s\S]/))) o.push({ fill: 1 });
      else if ((m = r.match(/^\[\$([^\]-]*)(?:-[^\]]*)?\]/))) o.push({ l: m[1] }); else if ((m = r.match(/^\[(h+|m+|s+)\]/i))) o.push({ dt: m[1].toLowerCase(), el: 1 }); else if ((m = r.match(/^General/i))) o.push({ g: 1 }); else if ((m = r.match(/^(AM\/PM|A\/P)/i))) o.push({ ap: 1 });
      else if ((m = r.match(/^E[+-]0+/i))) o.push({ e: m[0].length - 2 }); else if ((m = r.match(/^[0#?]/))) o.push({ d: m[0] }); else if ((m = r.match(/^\./))) o.push({ p: 1 }); else if ((m = r.match(/^,/))) o.push({ c: 1 }); else if ((m = r.match(/^%/))) o.push({ pct: 1 }); else if ((m = r.match(/^@/))) o.push({ at: 1 }); else if ((m = r.match(/^(y+|m+|d+|h+|s+)/i))) o.push({ dt: m[1].toLowerCase() }); else m = [r.charAt(0)], o.push({ l: m[0] });
      i += m[0].length;
    }
    return o;
  }
  function isDateFormat(f) { if (!f) return false; return pieces(sections(f)[0]).some(function (x) { return x.dt; }); }
  function format(v, f, room) {
    if (v == null) return ""; if (isErr(v)) return v.e; if (typeof v === "boolean") return v ? "TRUE" : "FALSE";
    var secs = f ? sections(f) : null;
    if (typeof v === "string") { if (!secs || secs.length < 4) return v; return pieces(secs[3]).map(function (p) { return p.at ? v : p.l || ""; }).join(""); }
    if (!f || /^general$/i.test(f) || f === "@") return general(v, room);
    var ix = 0, neg = v < 0; if (secs.length === 2) { if (neg) { ix = 1; v = -v; neg = false; } } else if (secs.length > 2) { if (neg) { ix = 1; v = -v; neg = false; } else if (v === 0) ix = 2; }
    var ps = pieces(secs[ix]);
    if (ps.some(function (p) { return p.dt; })) return fdate(v, ps);
    if (ps.some(function (p) { return p.g; })) return ps.map(function (p) { return p.g ? general(v, room) : p.l || ""; }).join("");
    var pct = ps.filter(function (p) { return p.pct; }).length; if (!ps.some(function (p) { return p.d; })) { var lit = ps.map(function (p) { return p.l || (p.pct ? "%" : ""); }).join(""); return secs.length === 1 && neg ? "-" + lit : lit; }
    for (var k = 0; k < pct; k++) v *= 100;
    var first = -1, last = -1, dot = -1, sci = null; ps.forEach(function (p, i) { if (p.d) { if (first < 0) first = i; last = i; } if (p.p && dot < 0) dot = i; if (p.e) sci = p; });
    var group = ps.some(function (p, i) { return p.c && i > first && i < (dot < 0 ? last : dot) + 0 && ps.slice(i).some(function (q, j) { return q.d && (dot < 0 || i + j < dot); }); }), tail = ps.filter(function (p, i) { return p.c && i > last; }).length; for (k = 0; k < tail; k++) v /= 1000;
    var id = 0, dd = 0, dmin = 0; ps.forEach(function (p, i) { if (!p.d) return; if (dot < 0 || i < dot) { if (p.d === "0") id++; } else { dd++; if (p.d === "0") dmin = dd; } });
    if (sci) { var ex = v === 0 ? 0 : Math.floor(Math.log10(Math.abs(v))), mt = (v / Math.pow(10, ex)).toFixed(dd); return mt + "E" + (ex < 0 ? "-" : "+") + String(Math.abs(ex)).padStart(sci.e, "0"); }
    var x = Math.abs(v), t = x < 1e15 ? Math.abs(rnd(x, dd)).toFixed(dd) : x.toFixed(dd), ip = t.split(".")[0], fp = t.split(".")[1] || ""; while (fp.length > dmin && fp.slice(-1) === "0") fp = fp.slice(0, -1);
    if (id === 0 && ip === "0") ip = ""; while (ip.length < id) ip = "0" + ip; if (group) ip = ip.replace(/\B(?=(\d{3})+(?!\d))/g, ",");
    var out = "", di = 0, done = false; ps.forEach(function (p, i) { if (p.d) { if (dot < 0 || i < dot) { if (!done) { out += ip; done = true; } } else { out += fp.charAt(di++) || (p.d === "?" ? " " : ""); } } else if (p.p) { if (!done) { out += ip; done = true; } if (fp || dmin) out += "."; } else if (p.pct) out += "%"; else if (p.l) out += p.l; });
    return (neg && /[1-9]/.test(ip + fp) ? "-" : "") + out;
  }
  function fdate(v, ps) {
    var d = ymd(v), sec = Math.round((v - Math.floor(v)) * 86400), h = Math.floor(sec / 3600), mi = Math.floor(sec / 60) % 60, s = sec % 60, ap = ps.some(function (p) { return p.ap; }), h12 = ap ? (h % 12 || 12) : h, prev = "";
    function z(n, l) { return String(n).padStart(l, "0"); }
    return ps.map(function (p, i) {
      if (p.ap) return h < 12 ? "AM" : "PM"; if (p.p) return "."; if (p.c) return ","; if (!p.dt) return p.l || ""; var c = p.dt.charAt(0), n = p.dt.length, out;
      if (c === "m") { var nx = ps.slice(i + 1).filter(function (q) { return q.dt; })[0]; if (prev === "h" || (nx && nx.dt.charAt(0) === "s")) out = p.el ? Math.floor(v * 1440) : z(mi, n > 1 ? 2 : 1); else { var mo = d.getUTCMonth(); out = n === 1 ? mo + 1 : n === 2 ? z(mo + 1, 2) : n === 3 ? MON[mo].slice(0, 3) : n === 5 ? MON[mo].charAt(0) : MON[mo]; } }
      else if (c === "y") out = n <= 2 ? z(d.getUTCFullYear() % 100, 2) : d.getUTCFullYear(); else if (c === "d") out = n === 1 ? d.getUTCDate() : n === 2 ? z(d.getUTCDate(), 2) : n === 3 ? WD[d.getUTCDay()].slice(0, 3) : WD[d.getUTCDay()]; else if (c === "h") out = p.el ? Math.floor(v * 24) : z(h12, n > 1 ? 2 : 1); else out = z(s, n > 1 ? 2 : 1);
      prev = c; return out;
    }).join("");
  }
  // one more or one fewer decimal in a format
  function moreDecimals(f, by) {
    f = f && !/^general$/i.test(f) ? f : (by > 0 ? "0" : "0.00"); if (isDateFormat(f)) return f;
    return sections(f).map(function (s) { var m = s.match(/^([\s\S]*?[0#?])(?:\.([0#?]+))?(?![0#?,.])([\s\S]*)$/); if (!m) return s; var n = Math.max(0, Math.min(10, (m[2] || "").length + by)); return m[1] + (n ? "." + "0".repeat(n) : "") + m[3]; }).join(";");
  }
  // what a person typed, turned into what is stored: 12%, 1,500.50, 24/12/2026
  function typed(text) {
    var t = String(text), s = t.trim(), m; if (!s || s.charAt(0) === "=" || s.charAt(0) === "'") return { raw: s.charAt(0) === "=" ? s : t };
    if (s.charAt(0) === "+" && s.length > 1 && isNaN(parseNum(s))) { if (!check("=" + s.slice(1))) return { raw: "=" + s.slice(1) }; }
    if ((m = s.match(/^(\d{1,2})[\/.-](\d{1,2})[\/.-](\d{4})$/)) && +m[2] >= 1 && +m[2] <= 12 && +m[1] >= 1 && +m[1] <= 31) return { raw: String(serial(+m[3], +m[2], +m[1])), nf: "dd/mm/yyyy" };
    if ((m = s.match(/^(\d{4})-(\d{2})-(\d{2})$/)) && +m[2] >= 1 && +m[2] <= 12) return { raw: String(serial(+m[1], +m[2], +m[3])), nf: "dd/mm/yyyy" };
    var n = parseNum(s); if (isNaN(n)) return { raw: t };
    if (/%\)?$/.test(s)) return { raw: String(parseFloat(n.toPrecision(15))), nf: /\./.test(s) ? "0.00%" : "0%" };
    if (/,\d{3}/.test(s)) return { raw: String(n), nf: /\./.test(s) ? "#,##0.00" : "#,##0" };
    return { raw: String(n).length > 21 ? s : String(n) };
  }

  // ------------------------------------------------------------------ rows and columns in and out
  // Rows are replaced, never changed in place, so an earlier copy of the list stays as it was.
  function eachFormula(wb, fn) {
    sheets(wb).forEach(function (s) { s.rows = s.rows.map(function (row) { var cells = null; row.cells.forEach(function (raw, c) { if (typeof raw !== "string" || raw.charAt(0) !== "=") return; var n = fn(raw, s); if (n !== raw) { cells = cells || row.cells.slice(); cells[c] = n; } }); return cells ? Object.assign({}, row, { cells: cells }) : row; }); });
    sheets(wb).forEach(function (s) { if (s.cols.some(function (c) { return c.pick && !wb.names[c.pick]; })) s.cols = s.cols.map(function (c) { if (!c.pick || wb.names[c.pick]) return c; var p = fn("=" + c.pick, s).slice(1); return p === c.pick ? c : Object.assign({}, c, { pick: p }); }); });
    var names = {}; Object.keys(wb.names || {}).forEach(function (k) { var d = wb.names[k], r = fn("=" + String(d.ref).replace(/^=/, ""), null).slice(1); names[k] = r === d.ref ? d : Object.assign({}, d, { ref: r }); }); wb.names = names;
  }
  function slide(a, b, at, n) { // a..b after n rows go in at "at" (n > 0) or -n rows from "at" go out
    if (n > 0) return [a >= at ? a + n : a, b >= at ? b + n : b]; var end = at - n; if (a >= at && b < end) return null;
    return [a >= end ? a + n : a >= at ? at : a, b >= end ? b + n : b >= at ? at - 1 : b];
  }
  function move(wb, s, axis, at, n) {
    eachFormula(wb, function (raw, own) {
      return mapRefs(raw, function (k) {
        if (k.t === "at") { if (axis !== "c" || own !== s) return; var w = slide(k.c, k.c, at, n); if (!w) return false; if (w[0] === k.c) return; k.c = w[0]; return true; }
        if ((k.sh == null ? own : null) !== s && !(k.sh != null && k.sh.toLowerCase() === s.name.toLowerCase())) return;
        if (axis === "r" ? k.t === "cols" : k.t === "rows") return; var f = axis, g = axis + "2", two = k.rng || k.t !== "ref", lo = two ? Math.min(k[f], k[g]) : k[f], hi = two ? Math.max(k[f], k[g]) : k[f], x = slide(lo, hi, at, n); if (!x) return false;
        if (x[0] === lo && x[1] === hi) return; k[f] = x[0]; if (two) k[g] = x[1]; return true;
      });
    });
    var a = axis === "r" ? 0 : 1;
    s.merges = (s.merges || []).map(function (m) { var x = slide(m[a], m[a + 2], at, n); if (!x) return null; var q = m.slice(); q[a] = x[0]; q[a + 2] = x[1]; return q[0] === q[2] && q[1] === q[3] ? null : q; }).filter(Boolean);
    if (axis === "r" && s.lines) { var z = slide(s.lines.from, s.lines.to, at, n) || [at, at]; s.lines = { from: z[0], to: Math.max(z[0], z[1]) }; }
  }
  // A line added right under the last bid line is a bid line too, and totals that end there take it in.
  function insertRows(wb, s, at, n, make) {
    move(wb, s, "r", at, n);
    if (s.lines && s.lines.to === at - 1) { s.lines = { from: s.lines.from, to: at - 1 + n }; eachFormula(wb, function (raw, own) { return mapRefs(raw, function (k) { if (k.t !== "ref" || !k.rng || !(k.sh == null ? own === s : k.sh.toLowerCase() === s.name.toLowerCase())) return; var f = k.r2 >= k.r ? "r2" : "r"; if (k[f] !== at - 1 || (k.r === k.r2 && k.c !== k.c2)) return; k[f] += n; return true; }); }); }
    var add = []; for (var i = 0; i < n; i++) add.push(make ? make(i) : { lvl: 0, cells: s.cols.map(function () { return ""; }) }); s.rows = s.rows.slice(0, at).concat(add, s.rows.slice(at));
  }
  function deleteRows(wb, s, at, n) { move(wb, s, "r", at, -n); s.rows = s.rows.slice(0, at).concat(s.rows.slice(at + n)); }
  function insertCols(wb, s, at, n, make) { move(wb, s, "c", at, n); var add = []; for (var i = 0; i < n; i++) add.push(make ? make(i) : {}); s.cols = s.cols.slice(0, at).concat(add, s.cols.slice(at)); s.rows = s.rows.map(function (r) { var c = r.cells.slice(0, at).concat(add.map(function () { return ""; }), r.cells.slice(at)), o = Object.assign({}, r, { cells: c }); if (r.s) { var q = r.s.slice(); while (q.length < at) q.push(0); o.s = q.slice(0, at).concat(add.map(function (x, j) { return at > 0 ? q[at - 1] || 0 : 0; }), q.slice(at)); } return o; }); }
  function deleteCols(wb, s, at, n) { move(wb, s, "c", at, -n); s.cols = s.cols.slice(0, at).concat(s.cols.slice(at + n)); s.rows = s.rows.map(function (r) { var o = Object.assign({}, r, { cells: r.cells.slice(0, at).concat(r.cells.slice(at + n)) }); if (r.s) o.s = r.s.slice(0, at).concat(r.s.slice(at + n)); return o; }); }
  // cells cut from q (r1..r2, c1..c2 of sheet s) and put down at r, c of sheet t: formulas that read them follow
  function moveCells(wb, s, q, t, r, c) {
    eachFormula(wb, function (raw, own) { return mapRefs(raw, function (k) {
      if (k.t !== "ref" || !(k.sh == null ? own === s : k.sh.toLowerCase() === s.name.toLowerCase())) return; var r2 = k.rng ? k.r2 : k.r, c2 = k.rng ? k.c2 : k.c;
      if (Math.min(k.r, r2) < q.r1 || Math.max(k.r, r2) > q.r2 || Math.min(k.c, c2) < q.c1 || Math.max(k.c, c2) > q.c2) return; k.r += r - q.r1; k.c += c - q.c1; if (k.rng) { k.r2 += r - q.r1; k.c2 += c - q.c1; } if (t !== s) k.sh = own === t ? null : t.name; return true;
    }); });
  }
  function renameSheet(wb, s, name) { var old = s.name.toLowerCase(); eachFormula(wb, function (raw) { return mapRefs(raw, function (k) { if (k.sh == null || k.sh.toLowerCase() !== old) return; k.sh = name; return true; }); }); s.name = name; }
  function removeSheet(wb, s) { var old = s.name.toLowerCase(); eachFormula(wb, function (raw) { return mapRefs(raw, function (k) { return k.sh != null && k.sh.toLowerCase() === old ? false : undefined; }); }); setOrder(wb, sheets(wb).filter(function (x) { return x !== s; })); Object.keys(wb.names).forEach(function (n) { if (/#REF!/.test(wb.names[n].ref)) delete wb.names[n]; }); }
  // the same workbook with another tab as the one the document reads
  function reroot(wb, s) {
    if (s === wb) return wb; var list = sheets(wb), w = Object.assign({}, s, { v: 2, names: wb.names, styles: wb.styles, nogrid: wb.nogrid, plain: wb.plain }), old = {};
    ["name", "cols", "rows", "merges", "freeze", "lines", "color", "hidden"].forEach(function (k) { if (wb[k] !== undefined) old[k] = wb[k]; });
    setOrder(w, list.map(function (x) { return x === s ? w : x === wb ? old : x; })); return normalize(w);
  }
  // the cells or names a formula reads, for the coloured frames around them
  function refsOf(raw) { return typeof raw === "string" && raw.charAt(0) === "=" ? tokenize(raw.slice(1)).filter(function (k) { return k.t === "ref" || k.t === "cols" || k.t === "rows" || k.t === "at" || k.t === "name"; }) : []; }
  // the choices of a column whose cells are picked from a list: col.pick names a range, or gives it.
  // A row of codes explains itself by the words under each one, a column of codes by the words beside it.
  function picks(wb, comp, s, r, c) {
    var p = s.cols[c] && s.cols[c].pick; if (!p || (s.lines && (r < s.lines.from || r > s.lines.to + 1))) return null;
    var S = comp.sheets, d = wb.names[p], k = refsOf("=" + (d ? d.ref : p))[0]; if (!k || k.t !== "ref") return null;
    var i = k.sh == null ? S.indexOf(s) : S.map(function (x) { return x.name.toLowerCase(); }).indexOf(k.sh.toLowerCase()), V = comp.all[i], out = [], seen = {}; if (!V) return null;
    var flat = k.rng && k.r2 === k.r, end = flat && S[i].lines ? S[i].lines.from : 0;
    for (var a = k.r; a <= Math.min(k.rng ? k.r2 : k.r, V.length - 1); a++) for (var b = k.c; b <= (k.rng ? k.c2 : k.c); b++) {
      var v = V[a][b], t = ""; if (v == null || v === "" || isErr(v) || seen[v]) continue; seen[v] = 1;
      if (flat) { for (var j = a + 1; j < end; j++) if (typeof V[j][b] === "string" && V[j][b].length > t.length) t = V[j][b]; } else if (V[a][b + 1] != null && !isErr(V[a][b + 1])) t = String(V[a][b + 1]);
      out.push({ v: String(v), d: t.replace(/\s+/g, " ") });
    }
    return out;
  }
  function swapName(raw, from, to) { return typeof raw === "string" && raw.charAt(0) === "=" ? "=" + tokenize(raw.slice(1)).map(function (k) { return k.t === "name" && k.v.toLowerCase() === from.toLowerCase() ? to : k.x; }).join("") : raw; }
  function renameName(wb, from, to) { var d = wb.names[from]; eachFormula(wb, function (raw) { return swapName(raw, from, to); }); sheets(wb).forEach(function (s) { s.cols.forEach(function (c) { if (c.pick === from) c.pick = to; }); }); delete wb.names[from]; wb.names[to] = d; }
  function validName(n) { return /^[A-Za-z_\u00C0-\uFFFF][\w.\u00C0-\uFFFF]*$/.test(n) && !/^[A-Za-z]{1,3}\d+$/.test(n) && !/^(true|false|r|c)$/i.test(n); }
  function nameFrom(label) { var s = String(label || "").replace(/%/g, " pct ").replace(/[^\w\u00C0-\uFFFF]+/g, "_").replace(/^_+|_+$/g, "").replace(/^(\d)/, "_$1"); return !s ? "" : validName(s) ? s : s + "_"; }

  // The factors of a tab: named cells, and single figures that formulas point at from several rows
  // (a rate over a column, a waste percentage in a corner). heading() finds what each one is about.
  function factors(wb, si) {
    var list = sheets(wb), s = list[si], low = list.map(function (x) { return x.name.toLowerCase(); }), hits = {}, out = [], byCell = {};
    function cellOf(k, own) { if (!k || k.t !== "ref" || k.rng) return null; var i = k.sh == null ? own : low.indexOf(k.sh.toLowerCase()); return i < 0 || k.r < 0 || k.c < 0 ? null : i + ":" + k.r + ":" + k.c; }
    var named = {}; Object.keys(wb.names).forEach(function (n) { var c = cellOf(refsOf("=" + wb.names[n].ref)[0], -1); if (c) named[n.toLowerCase()] = { n: n, c: c }; });
    list.forEach(function (t, i) {
      t.rows.forEach(function (row, r) {
        row.cells.forEach(function (x) {
          if (typeof x !== "string" || x.charAt(0) !== "=") return;
          refsOf(x).forEach(function (k) {
            var c = k.t === "name" ? named[k.v.toLowerCase()] && named[k.v.toLowerCase()].c : i === si || k.sh != null ? cellOf(k, i) : null; if (!c) return;
            var h = hits[c] || (hits[c] = { n: 0, rows: {}, own: 0 }); h.n++; if (i === si) { h.own++; if (k.t === "name" || k.ra) h.fix = 1; h.rows[r] = 1; }
          });
        });
      });
    });
    Object.keys(named).forEach(function (l) { var x = named[l], p = x.c.split(":"), h = hits[x.c]; if (byCell[x.c]) return; byCell[x.c] = out[out.push({ name: x.n, s: +p[0], r: +p[1], c: +p[2], uses: h ? h.n : 0, label: wb.names[x.n].label || heading(list[p[0]], +p[1], +p[2]) || x.n.replace(/_/g, " ") }) - 1]; });
    Object.keys(hits).forEach(function (c) {
      var h = hits[c], p = c.split(":"), r = +p[1], k = +p[2]; if (byCell[c] || +p[0] !== si || !h.own) return; var row = s.rows[r], raw = row && row.cells[k] != null ? String(row.cells[k]) : "", lone = h.fix || Object.keys(h.rows).length > 2; if (!lone || (h.rows[r] && Object.keys(h.rows).length < 2)) return;
      if (s.lines ? r >= s.lines.from && r <= s.lines.to : s.cols[k].key || s.cols[k].part) return; if (raw === "" ? !h.fix : raw.charAt(0) === "=" ? refsOf(raw).some(function (x) { return x.rng || x.t === "cols"; }) : isNaN(parseNum(raw))) return; // a total is not a factor
      out.push({ s: si, r: r, c: k, uses: h.n, label: heading(s, r, k) || colName(k) + (r + 1) });
    });
    return out.sort(function (a, b) { return (a.s === si ? 0 : 1) - (b.s === si ? 0 : 1) || a.s - b.s || a.r - b.r || a.c - b.c; });
  }
  // the words nearest to a figure: under it (a rate over its column), before it, over it
  function heading(s, r, c) {
    function t(a, b) { var v = s.rows[a] && s.rows[a].cells[b]; v = v == null ? "" : String(v); return v && v.charAt(0) !== "=" && isNaN(parseNum(v)) && /[^\W\d_]{2}/.test(v) && !/^\W*[$\u20ac\u00a3]?\s*\/\s*\w+$/.test(v) ? v.replace(/^'/, "").replace(/\s+/g, " ").trim().slice(0, 80) : ""; }
    return t(r + 1, c) || t(r + 2, c) || t(r, c - 1) || t(r, c - 2) || t(r - 1, c) || t(r - 2, c) || (s.cols[c] && s.cols[c].label) || "";
  }

  // The same bid without what its price does not use: tabs nothing reads, rate columns no line
  // fills in, side calculations. It starts from the cells the bid is read from (its lines) and
  // follows every formula back. A new workbook is returned and wb is left alone; "keep" names tabs
  // to leave in. The figures of the lines are worked out again, and if one moved nothing is removed.
  var ADDS = /^(sum|sumproduct)$/i, FARS = /^(indirect|offset|address|column|columns|cell)$/i;
  function trim(wb, keep) {
    var none = { wb: wb, sheets: [], cols: 0, cells: 0 }; if (wb.lines && !wb.cols.some(function (c) { return /^(ucost|cost|usell|sell)$/.test(c.key || ""); })) return none; // nothing says what the price is
    var w = normalize(clone(wb)), S = sheets(w), root = S.indexOf(w), V = compute(w).all, low = S.map(function (s) { return s.name.toLowerCase(); }), names = {}, stay = (keep || []).map(function (x) { return x.toLowerCase(); });
    Object.keys(w.names).forEach(function (n) { names[n.toLowerCase()] = refsOf("=" + String(w.names[n].ref).replace(/^=/, ""))[0]; });
    function zero(v) { return v == null || v === "" || v === 0; }
    function line(i, r) { var l = S[i].lines; return !!l && r >= l.from && r <= l.to; }
    function toks(raw) { return typeof raw === "string" && raw.charAt(0) === "=" ? tokenize(raw.slice(1)).filter(function (k) { return k.t !== "ws"; }) : []; }
    // the block of cells a token points at: [sheet, r1, c1, r2, c2]
    function block(k, i, r) {
      if (k.t === "name") { k = names[k.v.toLowerCase()]; if (!k || k.t === "name") return null; } else if (k.t === "at") return [i, r, k.c, r, k.c];
      if (k.t !== "ref" && k.t !== "cols" && k.t !== "rows") return null; if (k.sh != null) { i = low.indexOf(k.sh.toLowerCase()); if (i < 0) return null; }
      var R = S[i].rows.length - 1, C = S[i].cols.length - 1, r1 = k.t === "cols" ? 0 : k.r, c1 = k.t === "rows" ? 0 : k.c, r2 = k.t === "cols" ? R : k.rng || k.t === "rows" ? k.r2 : r1, c2 = k.t === "rows" ? C : k.rng || k.t === "cols" ? k.c2 : c1;
      return [i, Math.min(r1, r2), Math.min(c1, c2), Math.min(R, Math.max(r1, r2)), Math.min(C, Math.max(c1, c2))];
    }
    // may a token that counts for nothing leave its formula? a term of a sum may, a factor may not
    function term(tk, j, fn, z) {
      var a = tk[j - 1], b = tk[j + 1], k = tk[j]; if (k.rng) { if (!ADDS.test(fn || "")) return false; if (/^sum$/i.test(fn)) return true; for (var c = z[2]; c <= z[4]; c++) if (!idle[z[0]] || !idle[z[0]][c]) return true; return false; } // the ranges of a SUMPRODUCT go in pairs
      if (!(!a || (a.t === "op" && /^[-+(,]$/.test(a.v))) || !(!b || (b.t === "op" && /^[-+),]$/.test(b.v)))) return false; return !(a && a.v === "," && !ADDS.test(fn || "")) && !(b && b.v === "," && !ADDS.test(fn || ""));
    }
    function inside(tk) { var st = [], o = []; tk.forEach(function (k, j) { if (k.t === "op" && k.v === "(") st.push(j && tk[j - 1].t === "fn" ? tk[j - 1].v : ""); else if (k.t === "op" && k.v === ")") st.pop(); o.push(st[st.length - 1] || ""); }); return o; }
    var far = false, idle, need;
    function walk() {
      need = S.map(function () { return {}; }); var q = [];
      function want(i, r, c) { var id = r + "," + c; if (need[i][id] || !S[i].rows[r] || c >= S[i].cols.length) return; need[i][id] = 1; q.push([i, r, c]); }
      S.forEach(function (s, i) {
        var own = i === root || stay.indexOf(low[i]) >= 0; if (!own) return;
        if (!s.lines) { s.rows.forEach(function (row, r) { row.cells.forEach(function (x, c) { if (x !== "") want(i, r, c); }); }); return; }
        var last = -1; s.cols.forEach(function (c, k) { if (c.key) last = k; });
        s.cols.forEach(function (col, c) {
          var text = false, typed = false, sums = false, bad = false, made = false;
          for (var r = s.lines.from; r <= s.lines.to; r++) { var x = s.rows[r].cells[c], v = V[i][r][c]; if (x === "" || x == null) continue; if (isErr(v)) bad = true; if (x.charAt(0) !== "=") { if (typeof v === "string" && v) text = true; if (!zero(v)) typed = true; } else if ((made = true) && refsOf(x).some(function (k) { return k.t === "ref" && k.sh == null && k.r === r && /^(usell|sell)$/.test((s.cols[k.c] || {}).key || ""); })) sums = true; }
          if (col.key || (col.part && !idle[i][c]) || (text && (c < last || !made)) || (typed && c < last) || (sums && !bad && c === last + 1)) for (r = s.lines.from; r <= s.lines.to; r++) want(i, r, c); // c === last + 1: the price per m2 beside the total
        });
      });
      while (q.length) {
        var p = q.pop(), tk = toks(S[p[0]].rows[p[1]].cells[p[2]]); if (!tk.length) continue; var fn = inside(tk);
        tk.forEach(function (k, j) {
          if (k.t === "fn" && FARS.test(k.v)) far = true; var b = block(k, p[0], p[1]); if (!b) return; var soft = idle[b[0]] && k.t === "ref" && term(tk, j, fn[j], b);
          if (k.t === "name") { var d = names[k.v.toLowerCase()]; if (d.sh == null) far = true; }
          for (var c = b[2]; c <= b[4]; c++) { if (idle[b[0]] && idle[b[0]][c]) { var nil = soft; for (var r = b[1]; r <= b[3] && nil; r++) nil = zero(V[b[0]][r][c]); if (nil) continue; idle[b[0]][c] = false; again = true; } for (r = b[1]; r <= b[3]; r++) want(b[0], r, c); }
        });
      }
    }
    idle = S.map(function (s, i) { return s.lines ? s.cols.map(function (c, k) { if (c.key) return false; for (var r = s.lines.from; r <= s.lines.to; r++) if (!zero(V[i][r][k])) return false; return true; }) : null; });
    var again = true; while (again) { again = false; walk(); } if (far) return none;
    // what stays: a tab with a cell in use, and in a tab with lines the columns in use
    var alive = S.map(function (s, i) { return i === root || stay.indexOf(low[i]) >= 0 || Object.keys(need[i]).length > 0; }), cols = S.map(function (s, i) {
      if (!s.lines) return s.cols.map(function () { return true; }); var o = s.cols.map(function (c) { return !!c.key; }); Object.keys(need[i]).forEach(function (id) { o[+id.split(",")[1]] = true; });
      (s.merges || []).forEach(function (m) { if (m[0] >= s.lines.from && m[2] <= s.lines.to && o[m[1]]) for (var c = m[1]; c <= m[3]; c++) o[c] = true; }); return o;
    });
    var out = { sheets: [], cols: 0, cells: 0 }, dead = S.map(function () { return {}; }), more = true;
    function gone(i, r, c) { return !alive[i] || !cols[i][c] || dead[i][r + "," + c]; }
    // side figures that read something that goes, or only show an error, go with it
    while (more) {
      more = false; S.forEach(function (s, i) {
        if (!alive[i]) return; s.rows.forEach(function (row, r) { row.cells.forEach(function (x, c) {
          var id = r + "," + c; if (need[i][id] || !cols[i][c] || dead[i][id] || typeof x !== "string" || x.charAt(0) !== "=") return; var tk = toks(x), fn = inside(tk);
          if (!isErr(V[i][r][c]) && !tk.some(function (k, j) { var b = block(k, i, r); if (!b) return false; var soft = k.t === "ref" && term(tk, j, fn[j], b); for (var a = b[1]; a <= b[3]; a++) for (var e = b[2]; e <= b[4]; e++) if (gone(b[0], a, e) && !(soft && zero(V[b[0]][a][e]))) return true; return false; })) return;
          dead[i][id] = 1; out.cells++; more = true;
        }); });
      });
    }
    S.forEach(function (s, i) {
      if (!alive[i]) return; s.rows = s.rows.map(function (row, r) {
        var hit = false, cells = row.cells.map(function (x, c) {
          if (!cols[i][c]) return x; if (dead[i][r + "," + c]) { hit = true; return ""; } var tk = toks(x); if (!tk.length) return x; var fn = inside(tk), cut = {};
          tk.forEach(function (k, j) { // a term that is always nothing leaves the sum
            var b = block(k, i, r); if (!b || k.t !== "ref" || !term(tk, j, fn[j], b)) return; for (var a = b[1]; a <= b[3]; a++) for (var e = b[2]; e <= b[4]; e++) if (!gone(b[0], a, e)) return;
            var p = j - 1; while (cut[p] === true) p--; var before = tk[p], after = tk[j + 1];
            if (before && before.t === "op" && /^[-+]$/.test(before.v) && p > 0 && !(tk[p - 1].t === "op" && /^[-+(,*\/^=<>&]/.test(tk[p - 1].v))) { cut[p] = true; cut[j] = true; } else if (!k.rng && after && after.v === "+" && !(before && /^[-+]$/.test(before.v))) { cut[j] = true; cut[j + 1] = true; } else cut[j] = "0";
          });
          return Object.keys(cut).length ? "=" + tk.map(function (k, j) { return cut[j] === true ? "" : cut[j] || k.x; }).join("") : x;
        });
        if (hit && s.lines && r > s.lines.to && !cells.some(function (x, c) { return cols[i][c] && x !== "" && (x.charAt(0) === "=" || !isNaN(parseNum(x))); })) cells = cells.map(function () { return ""; }); // a caption with no figure left
        return Object.assign({}, row, { cells: cells });
      });
    });
    S.forEach(function (s, i) { if (!alive[i]) { out.sheets.push(s.name); s.rows = []; } });
    S.forEach(function (s, i) { if (!alive[i]) removeSheet(w, s); });
    S.forEach(function (s, i) {
      if (!alive[i]) return; var c = s.cols.length - 1; while (c >= 0) { if (cols[i][c]) { c--; continue; } var e = c; while (c >= 0 && !cols[i][c]) c--; deleteCols(w, s, c + 1, e - c); out.cols += e - c; }
      var read = {}; Object.keys(need[i]).forEach(function (id) { read[id.split(",")[0]] = 1; }); // an empty cell a line reads by mistake still has to be there
      if (s.lines) for (var r = s.rows.length - 1; r > 0; r--) { var bare = function (x) { return s.rows[x].cells.every(function (y) { return y === ""; }) && !(s.merges || []).some(function (m) { return m[0] <= x && m[2] >= x; }); }; if (!read[r] && !line(i, r) && !line(i, r - 1) && bare(r) && bare(r - 1)) deleteRows(w, s, r, 1); }
    });
    var used = {}; S.forEach(function (s, i) { if (alive[i]) s.rows.forEach(function (row) { row.cells.forEach(function (x) { toks(x).forEach(function (k) { if (k.t === "name") used[k.v.toLowerCase()] = 1; }); }); s.cols.forEach(function (c) { if (c.pick) used[c.pick.toLowerCase()] = 1; }); }); });
    Object.keys(w.names).forEach(function (n) { if (/#REF!/.test(w.names[n].ref) || !used[n.toLowerCase()]) delete w.names[n]; });
    if (!out.sheets.length && !out.cols && !out.cells) return none;
    // the proof: every figure of every line, before and after
    var A = compute(w).all[sheets(w).indexOf(w)], B = V[root], from = S[root].lines ? S[root].lines.from : 0, to = S[root].lines ? S[root].lines.to : S[root].rows.length - 1, f0 = wb.lines ? wb.lines.from : 0, map = []; cols[root].forEach(function (y, c) { if (y) map.push(c); });
    for (var r = from; r <= to; r++) for (var c = 0; c < map.length; c++) { var x = A[r][c], y = B[r - from + f0][map[c]], z = need[root][(r - from + f0) + "," + map[c]]; if (z && !(x === y || (isErr(x) && isErr(y)) || (zero(x) && zero(y)) || (typeof x === "number" && typeof y === "number" && Math.abs(x - y) <= 1e-7 * Math.max(1, Math.abs(y))))) return Object.assign(none, { moved: colName(map[c]) + (r - from + f0 + 1) }); }
    out.wb = w; return out;
  }

  var api = { trim: trim, factors: factors, heading: heading, colName: colName, colIndex: colIndex, Err: Err, isErr: isErr, clone: clone, sheets: sheets, setOrder: setOrder, normalize: normalize, pack: pack, styleId: styleId, styleAt: styleAt, tokenize: tokenize, quoteSheet: quoteSheet, refText: refText, shift: shift, check: check, parseNum: parseNum, compute: compute, format: format, general: general, isDateFormat: isDateFormat, moreDecimals: moreDecimals, typed: typed, insertRows: insertRows, deleteRows: deleteRows, insertCols: insertCols, deleteCols: deleteCols, renameSheet: renameSheet, moveCells: moveCells, removeSheet: removeSheet, reroot: reroot, refsOf: refsOf, picks: picks, validName: validName, swapName: swapName, renameName: renameName, nameFrom: nameFrom, functions: Object.keys(FN).sort(), help: HELP };
  return api;
});
