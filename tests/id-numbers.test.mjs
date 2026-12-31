// ID and passport numbers are kept away from the employee row that other apps read.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../js/app.js", import.meta.url), "utf8");
const sql = readFileSync(new URL("../supabase/333-id-numbers-for-hr-only.sql", import.meta.url), "utf8");

test("no screen reads the number from the employee row", () => {
  assert.equal(/\be\.identification_no\b/.test(src), false);
  assert.match(src, /hr_employee_ids\(identification_no\)/);
});
test("saving a person sends the number only when it was changed, so a role that cannot read it never wipes it", () => {
  assert.match(src, /if \(gv\("e-id"\)\.trim\(\) !== idNoOf\(e\)\) row\.identification_no = /);
  assert.equal(/identification_no: gv\(/.test(src), false);
});
test("the table is read with the Employees app and written by the trigger only", () => {
  assert.match(sql, /can_view_app\(company_id, '\{employees\}'::text\[\]\)/);
  assert.match(sql, /grant select on public\.hr_employee_ids to authenticated/);
  assert.equal(/grant [^;]*(insert|update|delete)[^;]*hr_employee_ids/i.test(sql), false);
});
