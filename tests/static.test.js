/* Node runner for the structural checks. Uses only node: built-ins, so there is
 * no package.json, no install step and nothing to keep up to date.
 *
 *   node --test tests/
 *
 * The same checks run in a browser via tests/browser.html, which is how they are
 * verified on a machine with no Node installed. */
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");

const root = path.join(__dirname, "..");
const src = fs.readFileSync(path.join(root, "js", "app.js"), "utf8");
const css = fs.readFileSync(path.join(root, "css", "app.css"), "utf8");
const CHECKS = require("./checks.js");
// the screen help pages, one file per group of apps, keyed by file name
const help = {};
const helpDir = path.join(root, "js", "help");
if (fs.existsSync(helpDir)) {
  for (const f of fs.readdirSync(helpDir)) {
    if (f.endsWith(".js")) help[f.slice(0, -3)] = fs.readFileSync(path.join(helpDir, f), "utf8");
  }
}

for (const check of CHECKS.checks) {
  test(check.name, () => {
    let r;
    try { r = check.run(src, css, help); } catch (e) { assert.fail("check threw: " + e.stack); }
    assert.ok(r.ok, r.detail + "\n\n  why this matters: " + check.why);
  });
}

// A check that only ever passes proves nothing, so the suite also verifies that
// each check FAILS when its bug is reintroduced. Two of these were written wrong
// the first time and were caught only by this.
const MUTATIONS = {
  "app.js parses": s => s + "\n function (",
  "every icon name exists": s => s.replace("{{ico:box}}", "{{ico:nosuchicon}}"),
  "every menu action is routed": s => s.replace('action: "mfg.dies"', 'action: "mfg.ghost"'),
  "no duplicate route labels": s => s.replace('case "mfg.dies":', 'case "mfg.wo":'),
  "no manual chapter is orphaned from its app": s => s.replace('plot: ["property"]', ""),
  "every screen grid belongs to a real chapter": s => s.replace(/^    property: \{$/m, "    ghostapp: {"),
  "every tutorial has a chapter and routed steps": s => s.replace('go: "mfg.boms"', 'go: "mfg.nowhere"'),
  "every walkthrough opens a routed screen and points at a real control": s => s.replace('sel: "#f-pay"', 'sel: "#f-nosuchbutton"'),
  "every image has alt text": s => s.replace('<img alt="" src=', "<img src="),
  "the accessibility layer is wired": s => s.replace("function a11yPromote", "function a11yRemoved"),
  "every ledger report honours the selected book": s => s.replace('bookFilter(sb.from("journal_lines").select("account_id', 'noFilter(sb.from("journal_lines").select("account_id'),
  "the offline outbox is wired": s => s.replace("async function svcWrite", "async function svcRemoved"),
  "status colours are readable as text":
    s => s.replace(".badge.paid{background:var(--good-s);color:var(--good-t)}", ".badge.paid{background:var(--good-s);color:var(--good)}"),
  "every approval document type is actually enforced":
    s => s.replace('approvalGate("expense"', 'noGate("expense"'),
  "an approval decision is authorised by the database":
    s => s.replace('sb.rpc("approval_decide"', 'sb.rpc("approval_decide_OFF"'),
  "an Ask request is written only through the database functions":
    s => s.split('sb.rpc("ask_post"').join('sb.from("ask_messages").insert'),
  "a table bill charges the same tax as the register":
    s => s.replace("var due = svcR2(T.tot - takenSoFar)", "var due = svcR2(T.sub - takenSoFar)"),
  "account and ledger reads page past the 1,000-row cap":
    s => s + '\n var x = (await sb.from("accounts").select("id").eq("company_id", S.company.id)).data || [];',
  "every table name is a real table name":
    s => s.replace('sb.from("subcontracts")', 'sb.from("sc.list")'),
  "record forms name the breadcrumb through bcTitle":
    s => s.replace("    bcTitle(", "    document.querySelector(\".o-bc span:last-child\").textContent = ("),
  "every screen has its own help page": s => s.replace('"inv.in": {', '"inv.in.gone": {'),
  "a posted document is reopened by the database, never set back to draft by the app":
    s => s + '\n sb.from("invoices").update({ state: "draft" }).eq("id", x);',
  "no function is declared twice": s => s + "\n  function bcTitle() {}\n",
  "a confirmed order is amended in place":
    s => s.replace('if (!amend) await sb.from(ltbl).delete().eq("order_id", id);', 'await sb.from(ltbl).delete().eq("order_id", id);'),
  "suppliers never see a project's name":
    s => s.replace("esc(projCode) + '</div>'", "esc(projCode) + ' ' + esc(projRec.name) + '</div>'"),
  "the Counter never picks an account by a fixed code":
    s => s.replace("var cid = S.company.id, cashGl = pf.cashGl", 'var guess = cashAcctByCode(chart, "5300"); var cid = S.company.id, cashGl = pf.cashGl'),
  "keyboard data entry runs from one engine":
    s => s.replace('document.addEventListener("keydown", keyflowKey, true)', 'document.addEventListener("keydown", keyflowGone, true)'),
  "the allowed-networks rule belongs to the database, and the app only explains it":
    s => s.replace("S.ipStatus = await ipStatus();", "S.ipStatus = null;"),
  "the access review reads the app map instead of a list of its own":
    s => s.replace('to: "inv.receipts"', 'to: "inv.nowhere"'),
  "the inventory rules drive the stock paths":
    s => s.replace(/var want = \(dst === "warehouse"\) \? await putawayLoc\(pr, rcpLocIds\) : null;/, "var want = null;")
      .replace(/var want = await putawayLoc\(p, \(inv\.internal \|\| \[\]\)\.map\(function \(l\) \{ return l\.id; \}\)\);/, "var want = null;"),
  "a heading or a note on a document is honoured everywhere it is drawn":
    s => s.replace('if (tr.dataset.ltype && tr.dataset.ltype !== "item") return;   // a heading or a note is in no total', ""),
  "a discount on a line reaches every total that quotes it":
    s => s.replace("var ln = q * ru.unit * (1 - disc / 100);", "var ln = q * ru.unit;"),
  "a purchase order is confirmed only with a product on every line":
    s => s.replace("if (!isSale && confirmIt) {\n        var _noProd", "if (false) {\n        var _noProd"),
  "a product tree is read by company, never by organisation":
    s => s.replace('.from("classification_nodes").select("*").eq("company_id", S.company.id).order("sort")', '.from("classification_nodes").select("*").eq("org_id", S.company.org_id).order("sort")'),
  "rich text on a document is rebuilt, never passed through":
    s => s.replace("var h = rtHTML(t);", 'var h = esc(String(t == null ? "" : t));'),
  "the terms a customer reads go out with the document":
    s => s.replace("pdocTerms(inv.narration) +", ""),
  "a document's lines come back in the order they were written":
    s => s.replace('.eq("order_id", id).order("sequence").order("id")', '.eq("order_id", id).order("id")'),
  "the letterhead a company picks is the letterhead on its documents":
    s => s.replace('return buildPrintHeader(printTplData(), docTitle, docNum || "");', 'return "<div class=\"phead\"></div>";'),
  "the header, the table and the footer of a document are each a setting":
    s => s.replace(/function pdocTableClass\(over\) \{/, "function pdocTableClassGone(over) {"),
  "a statement reads the same on the screen, on paper and in the email":
    s => s.replace('pdocHead("Statement of Account", pdocDate(asAt))',
                    'pdocHead(\'<h1 class="pdt-t">Statement of Account</h1>\', pdocDate(asAt))'),
  "a receipt exists, and a statement can be sent":
    s => s.replace('<button class="o-filtbtn" id="rp-mail">Email</button>', ""),
  "a record has a way in and a way out":
    s => s.replace('if (!row.zone_id || (row.fee != null && row.fee !== "")) return;', "return;"),
  "a pass is honoured by the till and counted by the database":
    s => s.replace("var passUsed = POS.usePass && t.passDisc > 0 && POS.pass && POS.pass.subscription;", "var passUsed = false;"),
  "the rota checks who can actually work it":
    s => s.replace('sb.rpc("roster_problems", {', 'Promise.resolve({ data: [] }) || sb.rpc("nothing", {'),
  "a gift card is money you owe, and the till says which card":
    s => s.replace("stored_value_account_id: isCardMethod(r.method) ? (r.card || null) : null", "stored_value_account_id: null"),
  "loyalty runs off the programme the shop set up":
    s => s.replace("var ptVal = Number((POS.loy || {}).redeem_value) || 0;", "var ptVal = Number((S.company.profile || {}).loyalty_point_value) || 0;"),
  "the drawer count knows what left the drawer":
    s => s.replace("var expected = (Number(POS.session.opening_cash) || 0) + cashHome - dropHome;", "var expected = (Number(POS.session.opening_cash) || 0) + cashHome;"),
  "a cheque only touches the bank when the bank pays it":
    s => s.replace('sb.rpc("cheque_clear"', 'sb.from("cheques").update({ status: "cleared" })'),
  "a document can carry the paper it came from":
    s => s.replace("wireAttach(attEnt);", ""),
  "an openings list keeps a mark used on several floors":
    s => s.replace("return [r.floor, r.apartment, r.label || r.code]", "return [r.label || r.code]").replace("listed[k]--; already++;", "already++;"),
  "logging out on one device leaves the others signed in":
    s => s.replace('signOut({ scope: "local" })', "signOut()"),
  "every list and table can be sorted":
    s => s.replace('if (_tsWatch) _tsWatch.observe(document.documentElement,', 'if (_tsWatch) _tsWatch.observeGone(document.documentElement,'),
  "a raise is a dated change, made by the database": (s) => s.replace('sb.rpc("pay_change"', 'sb.from("hr_contracts").update("pay_change"'),
  "a country rule acts on pay only through its switch": (s) => s.replace('.eq("is_on", true)', ''),
  "a service provider is paid from the contract, never by payroll": (s) => s.replace('sb.rpc("service_period_bill"', 'sb.from("invoices").insert("service"'),
  "an agency bill comes only from its closed hours": (s) => s.replace('sb.rpc("agency_sheet_bill"', 'sb.from("invoices").insert("agency"'),
  "pay is posted and paid by the database, for the whole period": (s) => s.replace('sb.rpc("pay_run_paid"', 'sb.from("hr_payslips").update("paid"'),
  "project hours of the day stay apart from pay": (s) => s.replace('async function payRunBuild(run) {', 'async function payRunBuild(run) { await sb.from("timesheets").select("hours");'),
  "attendance is one record per person per day": (s) => s.replace('sb.from("hr_time_days").select("work_date,time_in', 'sb.from("hr_attendances").select("work_date,time_in'),
  "a payslip is posted by the database in one step": (s) => s.replace('sb.rpc("payslip_post"', 'sb.from("journal_entries").insert("payslip"'),
  "a new company can be saved":
    s => s.replace('sb.from("companies").insert(row);', 'sb.from("companies").insert(row).select("id").single();'),
  "no em dash": s => s.replace("Fabrication", "Fabri—cation"),
};

test("the checks actually catch their bug", async (t) => {
  for (const check of CHECKS.checks) {
    await t.test(check.name, () => {
      const mutate = MUTATIONS[check.name];
      assert.ok(mutate, "no mutation defined - add one so this check is proven to work");
      // the help check mutates the help files instead of the source
      if (/own help page/.test(check.name)) {
        const brokenHelp = {};
        for (const k of Object.keys(help)) brokenHelp[k] = mutate(help[k]);
        assert.notDeepStrictEqual(brokenHelp, help, "the mutation changed nothing, so the check was never exercised");
        assert.strictEqual(check.run(src, css, brokenHelp).ok, false, "the check passed on deliberately broken help");
        return;
      }
      // a CSS-level check mutates the stylesheet instead of the source
      const cssCheck = /status colours/.test(check.name);
      const broken = mutate(cssCheck ? css : src);
      assert.notStrictEqual(broken, cssCheck ? css : src, "the mutation changed nothing, so the check was never exercised");
      const r = cssCheck ? check.run(src, broken, help) : check.run(broken, css, help);
      assert.strictEqual(r.ok, false, "the check passed on deliberately broken source");
    });
  }
});
