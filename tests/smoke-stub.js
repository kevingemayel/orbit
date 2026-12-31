/* Orbit screen smoke test: the fake backend and the error recorder.
 *
 * Loaded by tests/smoke-frame.html BEFORE js/app.js. It stands in for the
 * Supabase client, answers every other network call with a local fake, and
 * records every exception, unhandled promise rejection and console.error into
 * window.__smoke, which tests/smoke.html reads.
 *
 * Nothing here talks to a database or to any server other than this one.
 * ES5 on purpose, like the app. */
(function () {
  "use strict";
  var W = window;
  var SMOKE = W.__smoke = { errors: [], activity: 0, blocked: [], missing: [] };

  // ---- what went wrong ----------------------------------------------------
  function text(v) {
    if (v instanceof Error) return v.message;
    if (typeof v === "string") return v;
    try { return JSON.stringify(v); } catch (e) { return String(v); }
  }
  function record(kind, message, stack) {
    SMOKE.errors.push({ kind: kind, message: String(message || "(no message)"), stack: String(stack || ""), at: Date.now() });
  }
  W.addEventListener("error", function (e) {
    var t = e.target;
    // an image or script that did not load is a missing file, not a crash
    if (t && t !== W && t.nodeType === 1) { SMOKE.missing.push(t.src || t.href || t.tagName); return; }
    record("exception", e.message || (e.error && e.error.message), e.error && e.error.stack);
  }, true);
  W.addEventListener("unhandledrejection", function (e) {
    var r = e.reason;
    record("unhandled rejection", r && r.message ? r.message : text(r), r && r.stack);
  });
  var realError = console.error;
  console.error = function () {
    var args = [].slice.call(arguments), err = args.filter(function (a) { return a instanceof Error; })[0];
    var here = String((new Error()).stack || "").split("\n").slice(2).join("\n");
    record("console.error", args.map(text).join(" "), err && err.stack ? err.stack : here);
    return realError.apply(console, arguments);
  };
  // the harness waits until nothing has changed for a moment before moving on
  new MutationObserver(function () { SMOKE.activity++; }).observe(document, { childList: true, subtree: true, characterData: true });

  // ---- nothing may block the run or leave this page ------------------------
  W.alert = function () { };
  W.confirm = function () { return true; };
  W.prompt = function (m, d) { return d == null ? "" : String(d); };
  W.print = function () { };
  W.open = function () {
    // print previews write into the window they open; give them a detached document
    var doc = document.implementation.createHTMLDocument("print");
    return { document: doc, print: function () { }, close: function () { }, focus: function () { }, addEventListener: function () { }, closed: false, location: { href: "" } };
  };
  var realFetch = W.fetch ? W.fetch.bind(W) : null;
  W.fetch = function (input, init) {
    var url = typeof input === "string" ? input : (input && input.url) || String(input), u = null;
    try { u = new URL(url, document.baseURI); } catch (e) { }
    // files on this server load for real; everything else gets an empty JSON answer
    if (realFetch && u && u.origin === location.origin && u.pathname.indexOf("/__supabase__") !== 0) return realFetch(input, init);
    SMOKE.blocked.push(String(url).slice(0, 160));
    return Promise.resolve(new Response("{}", { status: 200, headers: { "Content-Type": "application/json" } }));
  };
  try { navigator.sendBeacon = function (url) { SMOKE.blocked.push(String(url)); return true; }; } catch (e) { }
  try {
    if (navigator.geolocation) {
      navigator.geolocation.getCurrentPosition = function (okFn, noFn) { if (noFn) Promise.resolve().then(function () { noFn({ code: 1, message: "smoke test: no location" }); }); };
      navigator.geolocation.watchPosition = function () { return 0; };
    }
  } catch (e) { }
  try { if (navigator.mediaDevices) navigator.mediaDevices.getUserMedia = function () { return Promise.reject(new DOMException("smoke test: no camera", "NotAllowedError")); }; } catch (e) { }
  try { if (W.Notification) W.Notification.requestPermission = function () { return Promise.resolve("denied"); }; } catch (e) { }
  try { localStorage.setItem("orbit_welcomed", "1"); localStorage.removeItem("orbit_lang"); } catch (e) { }

  // ---- the signed-in user, their organisation and company -----------------
  var ORG_ID = "00000000-0000-4000-8000-00000000000a";
  var CO_ID = "00000000-0000-4000-8000-00000000000c";
  var USER_ID = "00000000-0000-4000-8000-000000000001";
  var USER = { id: USER_ID, email: "smoke@example.test", aud: "authenticated", role: "authenticated", app_metadata: {}, user_metadata: { full_name: "Smoke Test" }, created_at: "2026-01-01T00:00:00Z" };
  var SESSION = { access_token: "smoke", refresh_token: "smoke", token_type: "bearer", expires_in: 3600, expires_at: 4102444800, user: USER };
  var ORG = { id: ORG_ID, name: "Smoke Test Org", status: "active" };
  var COMPANY = { id: CO_ID, org_id: ORG_ID, name: "Smoke Test Company", currency_code: "USD", country: "Lebanon", is_active: true, profile: {} };
  var ROLE = { id: "00000000-0000-4000-8000-0000000000r1", slug: "owner", name: "Owner", org_id: null, full_access: true, can_manage_roles: true, can_see_money: true, rank: 100, permissions: { "*": { v: true, m: true } } };
  // Rows a table returns. Anything not listed is an empty company: [] for a
  // list, null for single()/maybeSingle().
  var TABLES = {
    profiles: [{ id: USER_ID, email: USER.email, full_name: "Smoke Test", active_company_id: CO_ID }],
    companies: [COMPANY],
    orgs: [ORG],
    org_members: [{ org_id: ORG_ID, user_id: USER_ID, role: "owner", company_ids: null }],
    roles: [ROLE],
    // one captured email linked to a project, so Documents > Inbox, the email form
    // and the Correspondence block are exercised with data
    email_messages: [{ id: "00000000-0000-4000-8000-0000000e0001", company_id: CO_ID, internet_id: "<smoke@test>", conversation_id: "conv1", mailbox: "smoke@example.test", folder: "inbox", direction: "in",
      from_email: "pm@client.test", from_name: "Client PM", to_emails: ["smoke@example.test"], cc_emails: [], subject: "SMOKE PROJECT: NCR-AR-01-A Joint", sent_at: "2026-12-18T10:00:00Z",
      snippet: "Please find the NCR attached.", body_text: "Please find the NCR attached.", has_attachments: true, web_link: "https://example.test/mail", kind: "ncr",
      refs: { ncr: ["NCR-AR-01-A"], av: [], po: [] }, status: "linked", restricted: false, email_links: [{ entity: "project" }] },
      { id: "00000000-0000-4000-8000-0000000e0002", company_id: CO_ID, internet_id: "<smoke2@test>", conversation_id: "conv2", mailbox: "smoke@example.test", folder: "inbox", direction: "in",
        from_email: "sales@supplier.test", from_name: "Supplier Sales", to_emails: ["smoke@example.test"], cc_emails: [], subject: "Price list 2027", sent_at: "2026-12-19T09:00:00Z",
        snippet: "New prices attached.", body_text: "New prices attached.", has_attachments: false, kind: "other", refs: {}, status: "new", restricted: false, email_links: [],
        suggestions: [{ entity: "partner", id: "00000000-0000-4000-8000-0000000e0090", name: "Smoke Supplier", why: "2 earlier emails with sales@supplier.test linked to it" },
                      { entity: "project", id: "00000000-0000-4000-8000-0000000e0091", name: "Smoke Project", why: "Its name is in the subject" }] }],
    email_links: [{ id: "00000000-0000-4000-8000-0000000e0002", company_id: CO_ID, email_id: "00000000-0000-4000-8000-0000000e0001", entity: "project", entity_id: "00000000-0000-4000-8000-0000000e0003", how: "auto", reason: "Project name in subject",
      email_messages: { id: "00000000-0000-4000-8000-0000000e0001", subject: "SMOKE PROJECT: NCR-AR-01-A Joint", sent_at: "2026-12-18T10:00:00Z", direction: "in", from_name: "Client PM", from_email: "pm@client.test", to_emails: [], kind: "ncr", has_attachments: true } }],
    email_attachments: [{ id: "00000000-0000-4000-8000-0000000e0004", email_id: "00000000-0000-4000-8000-0000000e0001", name: "NCR-AR-01-A.pdf", mime: "application/pdf", bytes: 120000, is_inline: false }],
    // one quotation sent twice, so Tenders shows the register columns and the
    // tender form its Revisions sent table
    tenders: [{ id: "00000000-0000-4000-8000-0000000e0010", company_id: CO_ID, number: "AV.1000.26", name: "Smoke villa", status: "submitted", stage_id: "00000000-0000-4000-8000-0000000e0014", owner_id: "00000000-0000-4000-8000-0000000e0015", tender_date: "2026-12-01", submitted_date: "2026-12-01",
      revision: 1, last_sent_at: "2026-12-10T09:00:00Z", offered_amount: 12500, offered_currency: "USD", contact_email: "buyer@client.test", total_sell: 1150 }],
    // its priced line, and the costs kept apart from it (308)
    tender_lines: [{ id: "00000000-0000-4000-8000-0000000e0017", company_id: CO_ID, tender_id: "00000000-0000-4000-8000-0000000e0010", sequence: 10, code: "W1", description: "Sliding window", unit: "pcs", quantity: 2, sell_rate: 575, line_total: 1150 }],
    tender_costs: [{ tender_id: "00000000-0000-4000-8000-0000000e0010", company_id: CO_ID, cost_sheet: null, total_cost: 1000, margin_pct: 15, notes: "Glass price of 1 Dec" }],
    // one unit of the smoke window is a priced item under the first cost part (310)
    tender_line_parts: [{ id: "00000000-0000-4000-8000-0000000e0091", company_id: CO_ID, tender_id: "00000000-0000-4000-8000-0000000e0010", line_id: "00000000-0000-4000-8000-0000000e0017", sequence: 10, cost_code_id: "00000000-0000-4000-8000-0000000e0092", product_id: "00000000-0000-4000-8000-0000000e0083", quantity: 5, cost_rate: 100, sale_rate: 130, amount: 500, tenders: { number: "AV.1000.26", name: "Smoke villa", tender_date: "2026-12-01" } }],
    cost_codes: [
      { id: "00000000-0000-4000-8000-0000000e0092", company_id: CO_ID, code: "MAT", name: "Materials", category: "Materials", sort: 10, is_active: true },
      { id: "00000000-0000-4000-8000-0000000e0093", company_id: CO_ID, code: "LAB", name: "Labour", category: "Labour", sort: 20, is_active: true }],
    projects: [{ id: "00000000-0000-4000-8000-0000000e00c0", company_id: CO_ID, name: "Smoke tower", code: "SMT", is_active: true, contract_value: 15000 }],
    // one article for everyone, one kept to chosen people (313)
    articles: [{ id: "00000000-0000-4000-8000-0000000e00a1", company_id: CO_ID, title: "Smoke guide", category: "Process", body: "# First\n\nOne paragraph.", is_published: true, limited: false, updated_at: "2026-12-01T09:00:00Z" },
      { id: "00000000-0000-4000-8000-0000000e00a2", company_id: CO_ID, title: "Smoke pricing", category: "Process", body: "# How we price\n\n- one", is_published: true, limited: true, updated_at: "2026-12-02T09:00:00Z" }],
    article_access: [{ id: "00000000-0000-4000-8000-0000000e00a3", article_id: "00000000-0000-4000-8000-0000000e00a2", company_id: CO_ID, user_id: USER.id, role: null }],
    // the pages of an article that is a booklet (333)
    article_pages: [
      { id: "00000000-0000-4000-8000-0000000e00a4", article_id: "00000000-0000-4000-8000-0000000e00a2", n: 0, kind: "style", html: "body{margin:0}.pg{padding:40px}", txt: "" },
      { id: "00000000-0000-4000-8000-0000000e00a5", article_id: "00000000-0000-4000-8000-0000000e00a2", n: 1, kind: "page", chapter: "Start", title: "Cover", html: "<div class='pg'><h1>Smoke pricing</h1></div>", txt: "smoke pricing" },
      { id: "00000000-0000-4000-8000-0000000e00a6", article_id: "00000000-0000-4000-8000-0000000e00a2", n: 2, kind: "page", chapter: "Prices", title: "Glass", html: "<div class='pg'><h1>Glass</h1><a href='#' data-go='1'>Back</a></div>", txt: "glass prices" }],
    cost_sheet_templates: [{ id: "00000000-0000-4000-8000-0000000e00a0", company_id: CO_ID, name: "Smoke shelves, small job", category: "Shelves", size: "small", description: "Up to ten units", sort: 10, is_active: true, updated_at: "2026-12-01T09:00:00Z", sheet: { v: 2, name: "Costing", cols: [{ key: "desc", w: 200 }, { key: "qty" }, { key: "ucost" }, { key: "cost" }, { key: "sell" }], rows: [{ lvl: 0, cells: ["", "", "12", "", "0.2"] }, { lvl: 0, cells: ["Item", "Qty", "Unit cost", "Cost", "Price"] }, { lvl: 0, cells: ["", "", "=Rate", "=B3*C3", "=D3*(1+$E$1)"] }], names: { Rate: { ref: "Costing!$C$1", label: "Rate of one" } }, styles: [null], lines: { from: 2, to: 2 }, freeze: { r: 2, c: 1 } } }],
    tender_line_costs: [{ line_id: "00000000-0000-4000-8000-0000000e0017", company_id: CO_ID, tender_id: "00000000-0000-4000-8000-0000000e0010", material_cost: 500, labour_cost: 0, subcontract_cost: 0, other_cost: 0, margin_pct: 15 }],
    tender_stages: [
      { id: "00000000-0000-4000-8000-0000000e0013", company_id: CO_ID, name: "Being priced", sequence: 10, status: "draft" },
      { id: "00000000-0000-4000-8000-0000000e0014", company_id: CO_ID, name: "Submitted", sequence: 20, status: "submitted" },
      { id: "00000000-0000-4000-8000-0000000e0016", company_id: CO_ID, name: "Awarded", sequence: 30, status: "won" }
    ],
    tender_revisions: [
      { id: "00000000-0000-4000-8000-0000000e0011", company_id: CO_ID, tender_id: "00000000-0000-4000-8000-0000000e0010", revision: 1, variant: "Discount", sent_at: "2026-12-10T09:00:00Z", sent_to: ["buyer@client.test"], amount: 12500, currency: "USD", email_id: "00000000-0000-4000-8000-0000000e0001", files: ["AV.1000.26 Smoke villa-R1.pdf"] },
      { id: "00000000-0000-4000-8000-0000000e0012", company_id: CO_ID, tender_id: "00000000-0000-4000-8000-0000000e0010", revision: 0, sent_at: "2026-12-01T09:00:00Z", sent_to: [], amount: null, currency: "USD", email_id: null, files: [] }
    ],
    // two NCRs: one open past its response date, one on hold with an action date
    ncrs: [
      { id: "00000000-0000-4000-8000-0000000e0020", company_id: CO_ID, number: "NCR/2026/0001", client_ref: "NCR-AR-01-A", title: "Joint between mullions", direction: "received", issued_by: "Client QA/QC", raised_date: "2026-12-01", response_due: "2026-12-08", status: "open", location: "Zone 1, ground floor" },
      { id: "00000000-0000-4000-8000-0000000e0021", company_id: CO_ID, number: "NCR/2026/0002", client_ref: "NCR-AR-02-A", title: "Steel bracket thickness", direction: "received", raised_date: "2026-12-03", response_due: "2026-12-10", responded_date: "2026-12-05", action_due: "2027-01-15", status: "on_hold", our_position: "Calculation note rev. 02 will justify it." }
    ],
    // a received letter owed a reply past its date, and our reply to an earlier one
    letters: [
      { id: "00000000-0000-4000-8000-0000000e0030", company_id: CO_ID, number: "LTR/2026/0001", ref: "ACC-BEAC-LTR-1226-026-S-S000162", direction: "in", kind: "notice", subject: "Rejection of our letter on NCRs", letter_date: "2026-12-15", reply_required: true, reply_due: "2026-12-16", status: "open" },
      { id: "00000000-0000-4000-8000-0000000e0031", company_id: CO_ID, number: "LTR/2026/0002", ref: "ALG-BEAC-LTR-018", direction: "out", kind: "letter", subject: "NCRs and site coordination", letter_date: "2026-12-10", reply_required: true, status: "replied", replied_date: "2026-12-15", in_reply_to: null }
    ],
    // one meeting with an open late action and a done one
    project_meetings: [
      { id: "00000000-0000-4000-8000-0000000e0040", company_id: CO_ID, number: "MOM/2026/0001", title: "Weekly coordination no. 1", kind: "coordination", held_on: "2026-12-12", status: "issued", issued_on: "2026-12-12", attendees: "PM ALGECO\nPM client", minutes: "Shared site-observation list agreed.", project_meeting_actions: [{ status: "open", due_date: "2026-12-14" }, { status: "done", due_date: "2026-12-13" }] }
    ],
    // a running performance guarantee expiring soon, and an LC with no expiry date
    bank_guarantees: [
      { id: "00000000-0000-4000-8000-0000000e0050", company_id: CO_ID, number: "GTE/2026/0001", kind: "performance", side: "given", issuer: "Test Bank", bank_ref: "RU7026", applicant: "Smoke Test Company", beneficiary: "Client", currency_code: "USD", amount: 100000, current_amount: 100000, issue_date: "2026-01-10", expiry_date: "2027-01-10", status: "issued" },
      { id: "00000000-0000-4000-8000-0000000e0051", company_id: CO_ID, number: "GTE/2026/0002", kind: "lc", side: "received", issuer: null, bank_ref: "LCI0004/NBB/25", beneficiary: "Glass supplier", currency_code: "EUR", amount: 548976.51, current_amount: 300000, status: "reduced" }
    ],
    // a booked business trip with its ticket details
    business_trips: [
      { id: "00000000-0000-4000-8000-0000000e00b0", company_id: CO_ID, number: "TRP/2027/0001", traveller: "Site engineer", purpose: "Trade fair visit", destination: "Munich", route: "BEY-MUC-BEY", depart_on: "2027-01-10", return_on: "2027-01-13", status: "booked", carrier: "Airline", pnr: "ABC123", ticket_no: "2350000000000", fare: 781.54, currency_code: "USD", created_at: "2026-12-19T10:00:00Z" }
    ],
    // a supplier statement that does not match our ledger
    statements_received: [
      { id: "00000000-0000-4000-8000-0000000e00a0", company_id: CO_ID, number: "SOA/2026/0001", side: "payable", counterparty: "Courier Co", statement_date: "2026-12-16", currency_code: "USD", their_balance: 6453, our_balance: 6460.43, difference: -7.43, status: "received", their_ref: "Account 19100", created_at: "2026-12-16T10:00:00Z" }
    ],
    // a submittal answered by the consultant (code B) and one waiting
    submittals: [
      { id: "00000000-0000-4000-8000-0000000e0090", company_id: CO_ID, number: "SUB/2026/0002", title: "Roof sandwich panel 50 mm", doc_type: "material_approval", revision: "R00", status: "approved_comments", response_code: "B", consultant: "Engineer", ref: "MA-004-R00", client_ref: "MAR-A-086", reviewer: "Project architect", response_date: "2026-12-16", response_ref: "MAR-A-086-B.pdf", response_comments: "Confirm the panel colour on site.", submitted_date: "2026-12-07", created_at: "2026-12-07T10:00:00Z" },
      { id: "00000000-0000-4000-8000-0000000e0091", company_id: CO_ID, number: "SUB/2026/0003", title: "Anchors M10", doc_type: "material_approval", revision: "R00", status: "submitted", consultant: "Engineer", ref: "MA-002-R00", submitted_date: "2026-12-07", due_date: "2026-12-14", created_at: "2026-12-07T10:00:00Z" }
    ],
    // one item with two current supplier prices and one older price (history)
    products: [
      { id: "00000000-0000-4000-8000-0000000e0080", company_id: CO_ID, name: "Glass carrier 40-44", default_code: "SCU-268737", type: "product", uom: "pack", is_active: true, cost_price: 0, list_price: 0 },
      { id: "00000000-0000-4000-8000-0000000e0083", company_id: CO_ID, name: "Sliding window, 2 leaves", default_code: "PRI-001", type: "service", item_type: "priced", uom: "m2", cost_code_id: "00000000-0000-4000-8000-0000000e0092", is_active: true, cost_price: 0, list_price: 0, custom: { cost_part: "Material", measured_by: "area" }, product_categories: { name: "Systems" } }
    ],
    // the priced item's rates, kept apart from the product (309)
    priced_item_rates: [{ id: "00000000-0000-4000-8000-0000000e0084", product_id: "00000000-0000-4000-8000-0000000e0083", company_id: CO_ID, valid_from: "2026-12-01", cost_rate: 100, sale_rate: 130, low: 90, high: 120, bids: 4, last_used: "2026-12-01", to_check: true, note: "Average of 4 bids", small_under: 4, small_cost: 125, large_from: 8, large_cost: 85 }],
    product_supplier_prices: [
      { id: "00000000-0000-4000-8000-0000000e0081", company_id: CO_ID, product_id: "00000000-0000-4000-8000-0000000e0080", supplier_name: "Profile supplier GmbH", price: 41.5, currency_code: "USD", price_basis: "pack", uom: "pack", valid_from: "2026-12-08", valid_to: null, source: "po", purchase_order_id: "00000000-0000-4000-8000-0000000e0072", purchase_orders: { number: "PO/2026/0010" }, created_at: "2026-12-08T10:00:00Z" },
      { id: "00000000-0000-4000-8000-0000000e0082", company_id: CO_ID, product_id: "00000000-0000-4000-8000-0000000e0080", supplier_name: "Profile supplier GmbH", price: 38.0, currency_code: "USD", price_basis: "pack", uom: "pack", valid_from: "2026-03-01", valid_to: "2026-12-08", source: "quote", quote_ref: "Q-2026-031", created_at: "2026-03-01T10:00:00Z" },
      { id: "00000000-0000-4000-8000-0000000e0083", company_id: CO_ID, product_id: "00000000-0000-4000-8000-0000000e0080", supplier_name: "Second source FZE", price: 44.0, currency_code: "USD", price_basis: "pack", uom: "pack", origin_country: "UAE", price_term: "EXW", valid_from: "2026-11-02", valid_to: null, source: "manual", created_at: "2026-11-02T10:00:00Z" }
    ],
    // a supplier advance sent by SWIFT and a receipt from a sister company
    purchase_orders: [
      { id: "00000000-0000-4000-8000-0000000e0072", company_id: CO_ID, number: "PO/2026/0010", state: "purchase", currency_code: "EUR", amount_untaxed: 40366.56, amount_tax: 0, amount_total: 40366.56, date_order: "2026-12-08" }
    ],
    bank_transfers: [
      { id: "00000000-0000-4000-8000-0000000e0070", company_id: CO_ID, number: "TRF/2026/0001", direction: "out", status: "recorded", purchase_order_id: "00000000-0000-4000-8000-0000000e0072", counterparty: "TVITEC SYSTEM GLASS", value_date: "2026-12-15", currency_code: "EUR", amount: 20183.28, debit_currency: "USD", debit_amount: 22091.11, fx_rate: 1.0945253348, our_bank: "Test Bank", uetr: "433f3901-a46c-474b-96de-9bc9494bf764", bank_ref: "005OCB3263420020", remittance: "50 PCT ADVANCE PAYMT FOR OC 4412204", charges: "SHA" },
      { id: "00000000-0000-4000-8000-0000000e0071", company_id: CO_ID, number: "TRF/2026/0002", direction: "in", status: "recorded", counterparty: "SISTER CO SARL", value_date: "2026-11-26", currency_code: "USD", amount: 91587.96, debit_currency: "USD", debit_amount: 91587.96, remittance: "SETTLEMENT INVOICE 608/2026", charges: "OUR" }
    ],
    // one sea shipment with two freight quotes, one picked
    shipments: [
      { id: "00000000-0000-4000-8000-0000000e0060", company_id: CO_ID, number: "SHP-0001", status: "in_transit", mode: "sea", incoterm: "FOB", container_no: "TRLU6427656", bl_no: "HBL123", currency_code: "USD", freight: 1200, insurance: 0, duty: 0, clearing: 0, eta: "2026-12-28" }
    ],
    shipment_freight_quotes: [
      { id: "00000000-0000-4000-8000-0000000e0061", company_id: CO_ID, shipment_id: "00000000-0000-4000-8000-0000000e0060", forwarder_name: "Forwarder A", quote_ref: "Q006338", quoted_on: "2026-12-01", valid_until: "2026-12-31", transit_days: 30, amount: 1200, currency_code: "USD", selected: true },
      { id: "00000000-0000-4000-8000-0000000e0062", company_id: CO_ID, shipment_id: "00000000-0000-4000-8000-0000000e0060", forwarder_name: "Forwarder B", quote_ref: "FB-77", quoted_on: "2026-12-02", amount: 1350, currency_code: "USD", selected: false }
    ],
    project_meeting_actions: [
      { id: "00000000-0000-4000-8000-0000000e0041", company_id: CO_ID, meeting_id: "00000000-0000-4000-8000-0000000e0040", sequence: 10, description: "Submit calculation note rev. 02", owner: "ALGECO engineering", due_date: "2026-12-14", status: "open" },
      { id: "00000000-0000-4000-8000-0000000e0042", company_id: CO_ID, meeting_id: "00000000-0000-4000-8000-0000000e0040", sequence: 20, description: "Start weekly list", owner: "Both PMs", due_date: "2026-12-13", status: "done", done_on: "2026-12-13" }
    ]
  };
  var SV_PERIODS = [
    { id: "00000000-0000-4000-8000-0000000e0b04", from: "2026-09-01", to: "2026-12-31", last: "2026-12-31", fee: 12000, expected: 784, extra: 0, state: "closed", hours: 700.5, open: 0, earned: 10722.96, brought: 0, invoiced: 11000, paid: 0, bills: 1, balance: -277.04 },
    { id: "00000000-0000-4000-8000-0000000e0b05", from: "2027-01-01", to: "2027-08-31", last: "2027-08-31", fee: 12000, expected: 1562, extra: 0, state: "running", hours: 9, open: 1, earned: 69.14, brought: -277.04, invoiced: 0, paid: 0, bills: 0, balance: -207.9 }];
  // What an rpc returns when an empty company would not return []. The user is
  // a platform operator in their own organisation, so the platform screens open.
  var RPC = {
    next_tender_number: "TND/2026/0002",
    // one service contract in force: a closed period paid too much, the running one, and one invoice (335)
    service_board: [{ id: "00000000-0000-4000-8000-0000000e0b01", employee_id: "00000000-0000-4000-8000-0000000e0b02", name: "Smoke Provider", title: "Interior design", from: "2026-09-01", to: "2027-08-31", status: "running", measured: true, payroll: false, periods: SV_PERIODS }],
    service_contract: { id: "00000000-0000-4000-8000-0000000e0b01", employee_id: "00000000-0000-4000-8000-0000000e0b02", partner_id: "00000000-0000-4000-8000-0000000e0b03", title: "Interior design", date_from: "2026-09-01", date_to: "2027-08-31", measured: true, hours_week: 45, break_minutes: 60, due_days: 0, signed_on: "2026-08-28", signed_by: "smoke@example.test", status: "running", periods: SV_PERIODS,
      person: { name: "Smoke Provider", type: "provider", login: true, shift: false, active: true }, partner: "Smoke Provider", tasks: 1, pay_terms: 0,
      bills: [{ id: "00000000-0000-4000-8000-0000000e0b06", period_id: "00000000-0000-4000-8000-0000000e0b04", number: "BILL/2026/0001", ref: "SP-1", date: "2026-12-20", amount: 11000, state: "draft", paid: "not_paid", left: 11000, note: "Agreed" }] },
    service_period_days: [{ date: "2027-01-04", "in": "08:00", out: "18:00", kind: "work", hours: 9, open: false }, { date: "2027-01-05", "in": "08:00", out: null, kind: "work", hours: 0, open: true }],
    // a month of page views from a connected website (318)
    website_analytics: {
      totals: { visits: 9, visitors: 7, views: 15, seconds_per_visit: 96, avg_scroll: 71, actions: 4 },
      days: [["2026-12-20", 2], ["2026-12-21", 0], ["2026-12-22", 4], ["2026-12-23", 3]].map(function (x) { return { d: x[0], visits: x[1] }; }),
      pages: [{ page: "/", views: 9, visits: 8, avg_seconds: 48, avg_scroll: 64 }, { page: "/contact.html", views: 6, visits: 5, avg_seconds: 72, avg_scroll: 82 }],
      sections: [{ page: "/", section: "our-projects", views: 7, avg_seconds: 31 }, { page: "/contact.html", section: "form", views: 5, avg_seconds: 55 }],
      pauses: [{ page: "/", section: "our-projects", views: 7, avg_pause: 12, longest: 65 }],
      exits: [{ page: "/contact.html", section: "form", visits: 4 }, { page: "/", section: null, visits: 3 }],
      actions: [{ label: "WhatsApp", n: 3, visits: 2 }, { label: "Form sent", n: 1, visits: 1 }],
      countries: [{ label: "LB", n: 6 }, { label: "FR", n: 2 }, { label: null, n: 1 }],
      devices: [{ label: "mobile", n: 6 }, { label: "desktop", n: 3 }], languages: [{ label: "en", n: 7 }, { label: "ar", n: 2 }],
      sources: [{ label: "Direct", n: 5 }, { label: "google.com", n: 3 }, { label: "linkedin", n: 1 }]
    },
    // the smoke tower: estimated, partly ordered, one part over (310)
    project_cost_parts: [["estimate", "0092", 7000], ["estimate", "0093", 3000], ["ordered", "0092", 7600], ["issue", "0092", 1200]].map(function (x) { return { project_id: "00000000-0000-4000-8000-0000000e00c0", kind: x[0], cost_code_id: "00000000-0000-4000-8000-0000000e" + x[1], currency_code: "USD", amount: x[2] }; }),
    // a colleague who owns the smoke tender, and one bid shared with me
    client_people: [{ user_id: "00000000-0000-4000-8000-0000000e0015", name: "Smoke Colleague", private_clients: true }, { user_id: USER.id, name: "Smoke User", private_clients: false }],
    shared_with_me: [{ entity: "tender", id: "00000000-0000-4000-8000-0000000e0010", number: "AV.1000.26", name: "Smoke villa", stage: "Submitted", client: null, contact: null, email: "buyer@client.test", amount: 12500, currency: "USD", shared_by: "Smoke Colleague", shared_at: "2026-12-12T09:00:00Z" }],
    is_platform_admin: true, my_home_orgs: [ORG_ID], my_pending_invites: [],
    // the receipt is a document the database works out, so a screen that renders one
    // needs the shape back from here or it is never exercised
    // one mailbox set up for the Inbox, not connected yet, so the Connect Outlook bar draws
    email_connection_status: [{ mailbox: "office@example.com", connected: false, connected_at: null, last_sync_at: null, last_error: null }],
    // the shipping papers checklist of a shipment (293): one found in its mail, one ticked, the rest missing
    shipment_documents: [
      { key: "bl", label: "Bill of lading / air waybill", found: true, file: "MEDUE1731524.pdf", media_id: null, email_id: "00000000-0000-4000-8000-0000000e0001", on: "2026-12-18T10:00:00Z", ticked: false },
      { key: "invoice", label: "Commercial invoice", found: false, ticked: true },
      { key: "packing", label: "Packing list", found: false, ticked: false },
      { key: "origin", label: "Certificate of origin", found: false, ticked: false },
      { key: "insurance", label: "Insurance certificate", found: false, ticked: false },
      { key: "customs", label: "Customs declaration", found: false, ticked: false }],
    // a client statement: two contracts, an approved variation, a change, typed and unplaced payments
    project_statement_data: {
      projects: [{ id: "00000000-0000-4000-8000-0000000e00c0", name: "Smoke tower", code: "SMT", client: "Smoke Customer", is_active: true, contract_value: 15000, date_start: "2026-09-01" }],
      setups: [],
      contracts: [
        { id: "00000000-0000-4000-8000-0000000e00c1", company_id: CO_ID, project_id: "00000000-0000-4000-8000-0000000e00c0", sequence: 10, name: "Contract 1", title: "Facade", contract_date: "2026-09-01", note: "Contract signed", amount: 11100, vat_pct: 11, currency_code: "USD" },
        { id: "00000000-0000-4000-8000-0000000e00c2", company_id: CO_ID, project_id: "00000000-0000-4000-8000-0000000e00c0", sequence: 20, name: "Contract 2", title: "Doors", contract_date: "2026-10-01", note: "Contract signed", amount: 5550, vat_pct: 11, currency_code: "USD" }],
      lines: [
        { id: "00000000-0000-4000-8000-0000000e00c3", project_id: "00000000-0000-4000-8000-0000000e00c0", contract_id: "00000000-0000-4000-8000-0000000e00c1", kind: "payment", line_date: "2026-09-10", description: "Payment", amount: 5000 },
        { id: "00000000-0000-4000-8000-0000000e00c4", project_id: "00000000-0000-4000-8000-0000000e00c0", contract_id: "00000000-0000-4000-8000-0000000e00c2", kind: "change", line_date: "2026-10-20", description: "One door removed", amount: -550 },
        { id: "00000000-0000-4000-8000-0000000e00c5", project_id: "00000000-0000-4000-8000-0000000e00c0", contract_id: "00000000-0000-4000-8000-0000000e00c2", kind: "payment", line_date: "2026-10-21", description: "Payment, cheque", amount: 2000, from_books: true }],
      variations: [{ id: "00000000-0000-4000-8000-0000000e00c6", project_id: "00000000-0000-4000-8000-0000000e00c0", number: "VO-01", description: "Extra bay", amount: 1000, vdate: "2026-09-15", contract_id: null }],
      payments: [{ id: "00000000-0000-4000-8000-0000000e00c7", date: "2026-09-11", amount: 5000, remaining: 5000, currency_code: "USD", method: "bank", reference: "TR-1" }],
      opening: { id: "00000000-0000-4000-8000-0000000e00c8", entry_number: "JV/2026/0001", date: "2026-09-30", credit: 5000 }
    },
    payment_receipt_issue: "RCT/2026/0001",
    payment_receipt: {
      payment: { id: "00000000-0000-4000-8000-00000000y001", receipt_no: "RCT/2026/0001", date: "2026-10-07",
                 amount: 1500, currency_code: "USD", method: "bank", reference: "Down payment",
                 memo: "Payment for INV/2026/00003", payment_type: "inbound", state: "posted" },
      company: { id: CO_ID, name: "Smoke Test Company", currency_code: "USD" },
      partner: { name: "Smoke Customer", email: "" },
      invoice: { number: "INV/2026/00003", invoice_date: "2026-10-07", amount_total: 10000,
                 amount_residual: 8500, currency_code: "USD" },
      account_balance: 8500
    }
  };
  SMOKE.fixtures = { tables: TABLES, rpc: RPC, user: USER, company: COMPANY, org: ORG };

  var seq = 0;
  function answer(st) {
    SMOKE.activity++;
    var out;
    if (st.written) {
      // an insert or upsert comes back as the rows written, with ids, as the database returns them
      var made = (Array.isArray(st.written) ? st.written : [st.written]).map(function (r) {
        var id = "00000000-0000-4000-9000-" + ("000000000000" + (++seq)).slice(-12), at = new Date().toISOString();
        var row = { id: id, created_at: at, updated_at: at };
        Object.keys(r || {}).forEach(function (k) { row[k] = r[k]; });
        return row;
      });
      out = st.single ? { data: made[0] || null, error: null } : { data: made, error: null, count: made.length };
    } else if (st.rpc) {
      var v = Object.prototype.hasOwnProperty.call(RPC, st.rpc) ? RPC[st.rpc] : [];
      out = st.single ? { data: Array.isArray(v) ? (v.length ? v[0] : null) : v, error: null }
                      : { data: v, error: null, count: Array.isArray(v) ? v.length : 0 };
    } else {
      var rows = TABLES[st.table] || [];
      out = st.single ? { data: rows.length ? rows[0] : null, error: null } : { data: rows, error: null, count: rows.length };
    }
    // a copy, so a screen that edits what it got back cannot change the fixtures
    return Promise.resolve(JSON.parse(JSON.stringify(out)));
  }
  // A chainable query: every method returns the same builder, and awaiting it
  // (or calling then/catch/finally) gives the answer.
  function builder(st) {
    var p = new Proxy(function () { }, {
      get: function (t, k) {
        if (typeof k === "symbol") return undefined;
        if (k === "then") return function (okFn, noFn) { return answer(st).then(okFn, noFn); };
        if (k === "catch") return function (noFn) { return answer(st).catch(noFn); };
        if (k === "finally") return function (f) { return answer(st).finally(f); };
        if (k === "single" || k === "maybeSingle") return function () { st.single = true; return p; };
        if (k === "insert" || k === "upsert") return function (payload) { st.written = payload; return p; };
        return function () { return p; };
      },
      apply: function () { return p; }
    });
    return p;
  }
  function resolved(v) { return Promise.resolve(v); }
  function lenient(known, fallback) {
    return new Proxy(known, { get: function (t, k) { if (typeof k === "symbol") return undefined; return k in t ? t[k] : fallback; } });
  }
  var auth = lenient({
    getSession: function () { return resolved({ data: { session: SESSION }, error: null }); },
    getUser: function () { return resolved({ data: { user: USER }, error: null }); },
    onAuthStateChange: function () { return { data: { subscription: { unsubscribe: function () { } } } }; },
    signInWithPassword: function () { return resolved({ data: { session: SESSION, user: USER }, error: null }); },
    signUp: function () { return resolved({ data: { session: SESSION, user: USER }, error: null }); },
    updateUser: function () { return resolved({ data: { user: USER }, error: null }); },
    refreshSession: function () { return resolved({ data: { session: SESSION, user: USER }, error: null }); },
    signOut: function () { return resolved({ error: null }); }
  }, function () { return resolved({ data: {}, error: null }); });
  var storage = {
    from: function () {
      return lenient({
        getPublicUrl: function (path) { return { data: { publicUrl: location.origin + "/__supabase__/storage/" + path } }; },
        createSignedUrls: function (paths) { return resolved({ data: (paths || []).map(function (p) { return { path: p, signedUrl: "", error: null }; }), error: null }); },
        list: function () { return resolved({ data: [], error: null }); }
      }, function () { return resolved({ data: null, error: null }); });
    }
  };
  function channel() {
    var c = lenient({
      subscribe: function () { return c; },
      unsubscribe: function () { return resolved("ok"); },
      send: function () { return resolved("ok"); }
    }, function () { return c; });
    return c;
  }
  var client = {
    from: function (table) { return builder({ table: table }); },
    rpc: function (fn) { return builder({ rpc: fn }); },
    auth: auth,
    storage: storage,
    functions: { invoke: function () { return resolved({ data: null, error: null }); } },
    channel: channel,
    removeChannel: function () { return resolved("ok"); },
    removeAllChannels: function () { return resolved([]); },
    getChannels: function () { return []; }
  };
  client.schema = function () { return client; };
  W.APP_CONFIG = W.APP_CONFIG || { SUPABASE_URL: location.origin + "/__supabase__", SUPABASE_ANON_KEY: "smoke" };
  W.supabase = { createClient: function () { return client; } };
})();
