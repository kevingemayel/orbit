// The arithmetic behind pay from a time sheet, lifted out of js/app.js between its
// markers. People, shifts and wages here are invented.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../js/app.js", import.meta.url), "utf8");
const block = src.slice(src.indexOf("// [pay-time:start]"), src.indexOf("// [pay-time:end]"));
const P = new Function(block + "\nreturn { ptPayslip, ptDay, ptRates, ptParseClock, ptMatch, ptOverlap, ptCellTime, ptCellDate, ptStatus };")();

const FROM = "2027-03-01", TO = "2027-03-31";                  // Monday to Wednesday, 23 weekdays
const shift = { start_time: "08:00", end_time: "17:00", grace_minutes: 10, work_days: "12345" };
const monthly = { wage: 2300, working_days: 23, daily_hours: 8, ot_multiplier: 1.5, wage_basis: "monthly", time_rule: "clock", hourly_exclude: 0 };
function month(change = {}, days = "12345") {
  const out = {};
  for (let d = 1; d <= 31; d++) {
    const date = "2027-03-" + String(d).padStart(2, "0"), dow = new Date(date + "T00:00:00Z").getUTCDay() || 7;
    if (days.includes(String(dow))) out[date] = { time_in: "08:00", time_out: "17:00", kind: "work" };
  }
  for (const k in change) { if (change[k] === null) delete out[k]; else out[k] = { kind: "work", ...change[k] }; }
  return out;
}
const pay = (ct, days, inputs, sh = shift, upto) => P.ptPayslip(ct, sh, days, FROM, TO, inputs, upto);

test("a full month on time pays the wage", () => {
  const r = pay(monthly, month());
  assert.equal(r.net, 2300); assert.equal(r.measures.absent_used, 0);
});
test("an absent day comes off at the day rate, a holiday and paid leave do not", () => {
  assert.equal(pay(monthly, month({ "2027-03-09": null })).net, 2200);
  assert.equal(pay(monthly, month({ "2027-03-09": { kind: "holiday" }, "2027-03-10": { kind: "leave" } })).net, 2300);
});
test("overtime pays the multiplier, lateness the plain hour, and grace is all or nothing", () => {
  assert.equal(pay(monthly, month({ "2027-03-02": { time_in: "08:00", time_out: "19:00" } })).net, 2337.5);   // 2 h x 12.5 x 1.5
  assert.equal(pay(monthly, month({ "2027-03-02": { time_in: "08:10", time_out: "17:00" } })).net, 2300);
  assert.equal(pay(monthly, month({ "2027-03-02": { time_in: "08:30", time_out: "17:00" } })).net, 2293.75);
  assert.equal(pay(monthly, month({ "2027-03-02": { time_in: "08:30", time_out: "17:00", excused: true } })).net, 2300);
});
test("a set rate, no rate and the part of the wage left out of the hour", () => {
  const late = month({ "2027-03-02": { time_in: "09:00", time_out: "18:00" } });
  assert.equal(pay({ ...monthly, ot_rate: 5, late_rate: 3 }, late).net, 2302);
  assert.equal(pay({ ...monthly, ot_rate: 0, late_rate: 0 }, late).net, 2300);
  assert.equal(P.ptRates({ ...monthly, hourly_exclude: 460 }).hour, 10);
  assert.equal(P.ptRates({ ...monthly, hourly_exclude: 460 }).day, 100);
});
test("early arrival counts only when the contract says so", () => {
  const d = month({ "2027-03-02": { time_in: "07:00", time_out: "17:00" } });
  assert.equal(pay(monthly, d).net, 2300);
  assert.equal(pay({ ...monthly, early_in_counts: true }, d).net, 2318.75);
});
test("Saturday has its own end, a rest day worked is all overtime, a night crosses midnight", () => {
  const six = { ...shift, sat_end_time: "12:00", work_days: "123456" };
  assert.equal(P.ptDay({ time_in: "08:00", time_out: "13:00" }, monthly, six, "2027-03-06").late_out, 1);
  assert.equal(P.ptDay({ time_in: "09:00", time_out: "12:00" }, monthly, shift, "2027-03-07").late_out, 3);
  const night = { start_time: "22:00", end_time: "06:00", work_days: "12345" };
  assert.equal(P.ptDay({ time_in: "22:00", time_out: "07:00" }, monthly, night, "2027-03-02").late_out, 1);
});
test("a day rate pays days worked, net hours both ways, and no holidays", () => {
  const daily = { wage: 40, working_days: 25, daily_hours: 8, wage_basis: "daily", time_rule: "net", ot_rate: 4 };
  const r = pay(daily, { "2027-03-01": { time_in: "08:00", time_out: "18:00" }, "2027-03-02": { time_in: "09:00", time_out: "16:30" }, "2027-03-03": { kind: "holiday" } });
  assert.equal(r.net, 78);                                      // 2 x 40, then (1 - 1.5) x 4
});
test("one punch is a day worked and is flagged", () => {
  const r = pay(monthly, month({ "2027-03-02": { time_in: "08:00", time_out: null } }));
  assert.equal(r.net, 2300); assert.equal(r.measures.half, 1);
});
test("no times at all pays the full wage, flagged; days still to come are not absences", () => {
  const r = pay(monthly, {});
  assert.equal(r.net, 2300); assert.equal(r.measures.untimed, true);
  assert.equal(pay(monthly, { "2027-03-09": { kind: "holiday" } }).net, 2300, "a holiday marked before the clock file is in");
  const half = {}; Object.entries(month()).forEach(([k, v]) => { if (k <= "2027-03-15") half[k] = v; });
  assert.equal(pay(monthly, half, {}, shift, "2027-03-15").net, 2300);
  assert.equal(pay(monthly, half, {}, shift, "2027-04-01").measures.absent, 12);
});
test("part of a month: two contracts together pay the month once", () => {
  const a = pay({ ...monthly, date_end: "2027-03-15" }, month()), b = pay({ ...monthly, date_start: "2027-03-16" }, month());
  assert.equal(a.net + b.net, 2300); assert.ok(a.measures.partial);
  assert.equal(pay({ ...monthly, date_start: "2027-03-16" }, {}).net, b.net);
  assert.equal(P.ptOverlap({ date_end: "2027-03-15" }, { date_start: "2027-03-16" }), false);
  assert.equal(P.ptOverlap({ date_end: "2027-03-16" }, { date_start: "2027-03-16" }), true);
  assert.equal(P.ptOverlap({}, { date_start: "2027-03-16" }), true);
});
test("typed figures replace the count or add to it, and the lines add up to the net", () => {
  const r = pay({ ...monthly, round_to: 1 }, month({ "2027-03-09": null }), { absent_days: 0, extra_days: 1, extra_hours: -1, other_amount: -20.4, other_note: "Phone" });
  assert.equal(r.net, 2361);                                    // 2300 + 100 - 18.75 - 20.4, rounded
  assert.equal(Math.round(r.lines.reduce((s, l) => s + l.amount, 0) * 100) / 100, r.net);
  assert.ok(r.lines.some((l) => l.name === "Phone") && r.lines.some((l) => l.code === "ROUND"));
});
test("a clock report is read with or without headings, in any usual date and time form", () => {
  const a = P.ptParseClock([["Report"], ["Name", "Department", "Date", "In", "Out"], ["Ann Lee", "Shop", "02/03/2027", "08:01", "17:05"], ["Ann Lee", "Shop", "03/03/2027", "--", "--"], ["Ann Lee", "Shop", "02/04/2027", "08:00", "17:00"]], FROM, TO);
  assert.deepEqual(a.rows, [{ name: "Ann Lee", date: "2027-03-02", in: "08:01", out: "17:05" }, { name: "Ann Lee", date: "2027-03-03", in: null, out: null }]);
  assert.equal(a.outside, 1);
  const serial = Date.parse("2027-03-04") / 864e5 + 25569;
  const b = P.ptParseClock([["7", "Bo Ray", "2027-03-02 08:00:00", "8:02 AM", "5:30 PM"], ["7", "Bo Ray", serial, 0.25, 0.75]], FROM, TO);
  assert.deepEqual(b.rows.map((r) => [r.name, r.date, r.in, r.out]), [["Bo Ray", "2027-03-02", "08:02", "17:30"], ["Bo Ray", "2027-03-04", "06:00", "18:00"]]);
  const c = P.ptParseClock([["Name", "Date", "In", "Out"], ["Cy", "2027-03-02", "12:58", "17:00"], ["Cy", "2027-03-02", "08:00", "12:01"]], FROM, TO);
  assert.deepEqual([c.rows[0].in, c.rows[0].out], ["08:00", "17:00"]);
  const d = P.ptParseClock([["Name", "Date", "In", "Out"], ["Di", "2027-03-02", "08:00", "08:00"]], FROM, TO);
  assert.deepEqual([d.rows[0].in, d.rows[0].out], ["08:00", null], "a single punch repeated is one punch");
});
test("a clock name finds its employee, and a guess says it is one", () => {
  const e = [{ id: 1, name: "Ann Lee" }, { id: 2, name: "Bo Ray Chen", clock_name: "204-bo; B. Chen" }, { id: 3, name: "Cy Ray" }];
  assert.deepEqual(P.ptMatch("ann  LEE", e), { id: 1, sure: true });
  assert.deepEqual(P.ptMatch("204-Bo", e), { id: 2, sure: true });
  assert.deepEqual(P.ptMatch("b chen", e), { id: 2, sure: true });
  assert.deepEqual(P.ptMatch("12 Ann", e), { id: 1, sure: false });
  assert.deepEqual(P.ptMatch("Ray", e), { id: null, sure: false });
});
test("today is not judged before it is over", () => {
  const upto = "2027-03-09", till = month(); for (const d in till) if (d > upto) delete till[d];
  const without = { ...till }; delete without[upto];
  assert.equal(pay(monthly, without, {}, shift, upto).net, 2300);                                                     // not in yet
  assert.equal(pay(monthly, { ...till, [upto]: { time_in: "08:00", time_out: "12:30", kind: "work" } }, {}, shift, upto).net, 2300);   // a lunch punch
  assert.equal(pay(monthly, { ...till, [upto]: { time_in: "08:00", time_out: "19:00", kind: "work" } }, {}, shift, upto).net, 2337.5);
  assert.equal(pay(monthly, without, {}, shift, "2027-03-10").net, 2200);                                             // a day later it is an absence
});
test("a night is a full day: in place of the day, on top of it, or on a day off", () => {
  const night = { kind: "night", time_in: "19:00", time_out: null };
  assert.equal(pay(monthly, month({ "2027-03-02": night })).net, 2300);
  assert.equal(pay(monthly, month({ "2027-03-07": night })).net, 2400);          // a Sunday
  const both = pay(monthly, month({ "2027-03-02": { kind: "daynight", time_in: "08:00", time_out: "06:00" } }));
  assert.equal(both.net, 2400); assert.equal(both.measures.ot_hours, 0);
  assert.equal(pay(monthly, month({ "2027-03-07": { kind: "daynight" } })).net, 2500);
  assert.equal(pay(monthly, month({ "2027-03-02": { kind: "daynight", time_in: "09:00" } })).net, 2387.5);   // an hour late in the morning
  const daily = { ...monthly, wage: 40, wage_basis: "daily" };
  assert.equal(pay(daily, { "2027-03-02": night }).net, 40);
  assert.equal(pay(daily, { "2027-03-02": { ...night, kind: "daynight" } }).net, 80);
  assert.equal(pay(daily, { "2027-03-07": night }).net, 40);
  assert.equal(pay({ ...monthly, time_rule: "net" }, month({ "2027-03-02": { ...night, kind: "daynight", time_in: "08:00" } })).net, 2400);
});
test("a lone punch after 17:00 is counted as a possible night", () => {
  const m = pay(monthly, month({ "2027-03-02": { time_in: "18:30", time_out: null }, "2027-03-03": { time_in: "08:00", time_out: null } })).measures;
  assert.equal(m.half, 2); assert.equal(m.evening, 1);
});

test("where a person stands on a day, for the attendance board", () => {
  const D = "2027-03-09", SAT = "2027-03-13", at = (row, date = D, today = "2027-03-20", now = 600, daily = false, sh = shift) => P.ptStatus(row, sh, date, today, now, daily).k;
  assert.equal(at({ time_in: "08:00", time_out: "17:00" }), "worked");
  assert.equal(at({ time_in: "08:00" }), "half");
  assert.equal(at(null), "missing");
  assert.equal(at(null, D, "2027-03-20", 600, true), "unmarked");           // paid by the day: not an absence
  assert.equal(at(null, SAT), "off");
  assert.equal(at(null, D, "2027-03-20", 600, false, null), "none");         // nobody said which hours
  assert.equal(at({ kind: "leave" }), "leave"); assert.equal(at({ kind: "absent" }), "absent");
  assert.equal(at({ kind: "night", time_in: "19:00" }), "night");
  // today is not over: nobody is missing before the shift has started, and a midday punch is not leaving
  assert.equal(at(null, D, D, 480), "soon"); assert.equal(at(null, D, D, 500), "missing");
  assert.equal(at({ time_in: "08:00" }, D, D, 600), "in");
  assert.equal(at({ time_in: "08:00", time_out: "12:30" }, D, D, 760), "in");
  assert.equal(at({ time_in: "08:00", time_out: "12:30" }, D, D, 900), "left");
  assert.equal(at({ time_in: "08:00", time_out: "17:02" }, D, D, 1025), "left");
  assert.equal(at(null, "2027-03-30", D), "soon");
  // late beyond the grace, unless it was excused
  assert.equal(P.ptStatus({ time_in: "08:40", time_out: "17:00" }, shift, D, "2027-03-20", 0).late, 40);
  assert.equal(P.ptStatus({ time_in: "08:09", time_out: "17:00" }, shift, D, "2027-03-20", 0).late, 0);
  assert.equal(P.ptStatus({ time_in: "08:40", time_out: "17:00", excused: true }, shift, D, "2027-03-20", 0).late, 0);
});

// ---- social security and tax on top of the pay (rules are invented) ----
const R = new Function(block + "\nreturn { ruleLines };")();
const amounts = (list, gross, whole) => Object.fromEntries(R.ruleLines(list, gross, whole).map((l) => [l.name, l.amount]));
test("no rule, or no pay, keeps nothing back", () => {
  assert.deepEqual(R.ruleLines([], 1000), []);
  assert.deepEqual(R.ruleLines([{ name: "a", side: "employee", rate: 3 }], 0), []);
});
test("a ceiling stops the count, and the company's share is not kept back from the person", () => {
  const l = R.ruleLines([{ name: "co", side: "employer", rate: 8, ceiling: 1000 }, { name: "me", side: "employee", rate: 3, ceiling: 1000 }], 1500);
  assert.deepEqual(l.map((x) => [x.name, x.category, x.amount]), [["me", "deduction", 30], ["co", "employer_cost", 80]]);
});
test("steps tax each slice at its own rate, after the allowance and the person's own social security", () => {
  const list = [{ name: "tax", side: "employee", after_social: true, less_pct: 30, less_amount: 100, bands: [{ over: 0, rate: 10 }, { over: 500, rate: 20 }] }, { name: "ss", side: "employee", rate: 5 }];
  // 2000 less 30% = 1400, less 100 of social security, less 100 = 1200: 500 at 10% and 700 at 20%
  assert.deepEqual(amounts(list, 2000), { ss: 100, tax: 190 });
});
test("a currency without cents gets whole amounts", () => {
  assert.deepEqual(amounts([{ name: "ss", side: "employee", rate: 4.2, ceiling: 750000 }], 333333, true), { ss: 14000 });
});
