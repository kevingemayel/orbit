/* ===========================================================================
 * Orbit structural checks.
 *
 * Orbit is one large IIFE with no build step and no module system, so there is
 * nothing to import and unit-test in the usual way. What HAS actually broken in
 * this codebase is structural: a menu pointing at a screen that no longer
 * exists, an icon name that silently renders a grey dot, a manual chapter that
 * no app can reach. Every check below was written after a real bug of that
 * shape, and each one runs against the source text so it needs no runtime.
 *
 * Runs identically in Node (tests/static.test.js) and in a browser
 * (tests/browser.html). No dependencies, deliberately.
 * ======================================================================== */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.ORBIT_CHECKS = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  // ---- helpers -----------------------------------------------------------
  // Slice a top-level `  var NAME = {` ... `  };` block out of the source.
  function block(src, name) {
    var re = new RegExp("^  var " + name + " = [\\{\\[]", "m");
    var m = re.exec(src);
    if (!m) return "";
    var lines = src.slice(m.index).split("\n"), out = [];
    for (var i = 0; i < lines.length; i++) {
      out.push(lines[i]);
      if (i > 0 && /^  [\}\]];\s*$/.test(lines[i])) break;
    }
    return out.join("\n");
  }
  function all(src, re, group) {
    var out = [], m; re.lastIndex = 0;
    while ((m = re.exec(src)) !== null) { out.push(m[group == null ? 1 : group]); if (m.index === re.lastIndex) re.lastIndex++; }
    return out;
  }
  function uniq(a) { return a.filter(function (v, i) { return a.indexOf(v) === i; }); }
  function missing(needles, haystack) { return uniq(needles).filter(function (n) { return haystack.indexOf(n) < 0; }); }
  function ok(detail) { return { ok: true, detail: detail || "" }; }
  function bad(detail) { return { ok: false, detail: detail }; }
  // The source of one function, found at any depth: from its declaration down to
  // the closing brace at the same indentation. Orbit's indentation is consistent
  // enough for that to be exact, and it keeps a check inside the function it is
  // about instead of matching the same words somewhere else in the file.
  // Call it on its own result to reach a function nested inside another.
  function fnBody(src, name) {
    var m = new RegExp("^([ \\t]*)(?:async )?function " + name + "\\s*\\(", "m").exec(src || "");
    if (!m) return "";
    var lines = src.slice(m.index).split("\n"), out = [];
    for (var i = 0; i < lines.length; i++) {
      out.push(lines[i]);
      if (i === 0 && /\}\s*$/.test(lines[0]) && lines[0].split("{").length === lines[0].split("}").length) return out.join("\n");
      if (i > 0 && lines[i].replace(/\s+$/, "") === m[1] + "}") return out.join("\n");
    }
    return "";
  }

  // Actions the router resolves by prefix or suffix rather than a case label.
  var DYNAMIC = [/^help\./, /\.help$/, /^act\./, /^platform\./];
  function isDynamic(a) { return DYNAMIC.some(function (re) { return re.test(a); }); }

  function iconNames(src) { return all(block(src, "ICON"), /^\s*([a-zA-Z][a-zA-Z0-9]*)\s*:/gm); }
  function menuActions(src) {
    var b = block(src, "APPS");
    return uniq(all(b, /action:\s*"([a-zA-Z0-9_.]+)"/g)
      .concat(all(b, /\["[^"]*",\s*"([a-zA-Z0-9_.]+)"\]/g)));
  }
  function routedActions(src) { return uniq(all(src, /case\s+"([a-zA-Z0-9_.]+)":/g)); }
  function appKeys(src) { return all(block(src, "APPS"), /^    ([a-z_]+):\s*\{/gm); }
  function chapterKeys(src) { return all(block(src, "HELP_MANUAL"), /key:\s*"([a-z_]+)"/g); }
  function mapKeys(src) { return all(block(src, "MAN_MAPS"), /^    ([a-z_]+):\s*\{/gm); }
  function appHelpKeys(src) { return all(block(src, "APP_HELP"), /([a-z_]+):\s*\[/g); }
  function appHelpValues(src) { return all(block(src, "APP_HELP"), /"([a-z_]+)"/g); }
  function tutorialKeys(src) { return all(block(src, "HELP_TUTORIALS"), /^    ([a-z_]+):\s*\{/gm); }

  // ---- the checks --------------------------------------------------------
  var checks = [

    { name: "app.js parses",
      why: "A syntax error ships a blank app. This has happened (a double-quoted string closed with a single quote).",
      run: function (src) {
        try { new Function(src); return ok(src.length.toLocaleString() + " chars"); }
        catch (e) { return bad(e.name + ": " + e.message); }
      } },

    { name: "every icon name exists",
      why: "hSvg falls back to a grey dot for an unknown name, so a typo never errors and looks fine in a smoke test.",
      run: function (src) {
        var known = iconNames(src);
        if (!known.length) return bad("could not read the ICON map");
        var used = []
          .concat(all(src, /\{\{ico:([a-zA-Z]+)\}\}/g))     // manual article tokens
          .concat(all(src, /\{ i: "([a-zA-Z]+)"/g))          // MAN_MAPS screen tiles
          .concat(all(src, /\bico: "([a-zA-Z]+)"/g))         // tutorial steps
          .concat(all(src, /hIcon\("([a-zA-Z]+)"\)/g));      // direct calls
        // "name" appears only inside the comments documenting the syntax
        var gone = missing(used, known).filter(function (n) { return n !== "name"; });
        return gone.length ? bad("unknown icon(s): " + gone.join(", ")) : ok(uniq(used).length + " names, all real");
      } },

    { name: "every menu action is routed",
      why: "A menu entry pointing at an action with no case label is a dead button.",
      run: function (src) {
        var routed = routedActions(src);
        var dead = menuActions(src).filter(function (a) { return routed.indexOf(a) < 0 && !isDynamic(a); });
        return dead.length ? bad("dead menu action(s): " + dead.join(", ")) : ok(menuActions(src).length + " actions all resolve");
      } },

    { name: "no duplicate route labels",
      why: "A second case for the same action silently shadows the first.",
      run: function (src) {
        var seen = {}, dupes = [];
        all(src, /case\s+"([a-zA-Z0-9_.]+)":/g).forEach(function (a) {
          if (seen[a]) { if (dupes.indexOf(a) < 0) dupes.push(a); } else seen[a] = 1;
        });
        return dupes.length ? bad("duplicated: " + dupes.join(", ")) : ok(Object.keys(seen).length + " unique routes");
      } },

    { name: "no manual chapter is orphaned from its app",
      why: "Property had a full chapter and a 28-screen grid that no user could open from inside the Property app, because APP_HELP had no entry for it. Note the app key ('plot') and the chapter key ('property') differ, so comparing names is not enough: what matters is that some app claims each chapter.",
      run: function (src) {
        // Chapters that exist only inside the Help app and belong to no single app.
        var STANDALONE = ["overview", "glossary"];
        var chapters = chapterKeys(src);
        var apps = appKeys(src).filter(function (k) { return k !== "help"; });
        var claimed = uniq(appHelpValues(src).concat(apps.filter(function (k) { return chapters.indexOf(k) >= 0; })));
        var orphan = chapters.filter(function (c) { return claimed.indexOf(c) < 0 && STANDALONE.indexOf(c) < 0; });
        if (!orphan.length) return ok(chapters.length + " chapters, every one claimed by an app");
        var unmapped = apps.filter(function (k) { return appHelpKeys(src).indexOf(k) < 0 && chapters.indexOf(k) < 0; });
        return bad("chapter(s) no app opens: " + orphan.join(", ") +
          (unmapped.length ? " | app(s) with no chapter mapped: " + unmapped.join(", ") + " - is one of these meant to claim it?" : ""));
      } },

    { name: "every screen grid belongs to a real chapter",
      why: "MAN_MAPS is appended onto a chapter by key. A map with no chapter is never rendered.",
      run: function (src) {
        var gone = missing(mapKeys(src), chapterKeys(src));
        return gone.length ? bad("screen grid with no chapter: " + gone.join(", ")) : ok(mapKeys(src).length + " grids matched");
      } },

    { name: "every tutorial has a chapter and routed steps",
      why: "A tutorial links back to its chapter and each step opens a screen. Both are dead links if wrong.",
      run: function (src) {
        var b = block(src, "HELP_TUTORIALS"), routed = routedActions(src), problems = [];
        var chapters = chapterKeys(src);
        missing(all(b, /chapter:\s*"([a-z_]+)"/g), chapters).forEach(function (c) { problems.push("tutorial chapter '" + c + "' does not exist"); });
        all(b, /\bgo:\s*"([a-zA-Z0-9_.]+)"/g).forEach(function (a) {
          if (routed.indexOf(a) < 0 && !isDynamic(a)) problems.push("tutorial step opens dead action '" + a + "'");
        });
        missing(all(src, /data-tut=\\?"([a-z_]+)\\?"/g), tutorialKeys(src)).forEach(function (t) { problems.push("button starts missing tutorial '" + t + "'"); });
        return problems.length ? bad(uniq(problems).join("; ")) : ok(tutorialKeys(src).length + " tutorial(s) wired");
      } },

    { name: "every walkthrough opens a routed screen and points at a real control",
      why: "A walkthrough lights up a control by its id, class or attribute and waits for it. Rename the id on the screen and the walk stops at that step saying it cannot find the control, while the page itself still loads and works, so nothing else would catch it.",
      run: function (src) {
        var b = block(src, "HELP_WALKS"), cl = block(src, "WK_CHECKLISTS");
        if (!b) return bad("HELP_WALKS is missing");
        if (!cl) return bad("WK_CHECKLISTS is missing");
        // the walks name the controls, so the controls must exist somewhere else in the file
        var rest = src.split(b).join(""), routed = routedActions(src), problems = [];
        all(b + "\n" + cl, /\bgo:\s*"([a-zA-Z0-9_.]+)"/g).forEach(function (a) {
          if (routed.indexOf(a) < 0 && !isDynamic(a)) problems.push("opens dead action '" + a + "'");
        });
        var sels = uniq(all(b, /(?:\bsel:\s*|wkHas\()"([^"]+)"/g));
        sels.forEach(function (s) {
          all(s, /#([A-Za-z][\w-]*)/g).forEach(function (id) {
            if (!new RegExp("id\\s*=\\s*\\\\?[\"']" + id + "\\\\?[\"']").test(rest)) problems.push("no element has the id " + id);
          });
          all(s, /\.([A-Za-z][\w-]*)/g).forEach(function (c) {
            if (!new RegExp("class=\\\\?\"[^\"]*\\b" + c + "\\b").test(rest)) problems.push("no element has the class " + c);
          });
          all(s, /\[([a-z][\w-]*)\]/g).forEach(function (at) { if (rest.indexOf(at + "=\"") < 0) problems.push("no element has the attribute " + at); });
        });
        var keys = all(b, /^    ([a-z_]+):\s*\{/gm), ids = all(b, /\bid:\s*"([a-z_]+)"/g);
        all(cl, /\bwalk:\s*"([a-z_]+)"/g).forEach(function (k) { if (keys.indexOf(k) < 0) problems.push("checklist starts missing walk '" + k + "'"); });
        all(cl, /\bat:\s*"([a-z_]+)"/g).forEach(function (k) { if (ids.indexOf(k) < 0) problems.push("checklist starts at missing step '" + k + "'"); });
        return problems.length ? bad(uniq(problems).join("; ")) : ok(keys.length + " walkthroughs and " + sels.length + " controls, every one real");
      } },

    { name: "every image has alt text",
      why: "An <img> with no alt is announced as its filename, or as nothing at all. Decorative thumbnails need alt=\"\", not a missing attribute.",
      run: function (src) {
        var bare = all(src, /(<img (?![^>]*\balt=)[^>]{0,120})/g);
        return bare.length ? bad(bare.length + " image(s) without alt, first: " + bare[0].slice(0, 70))
                           : ok(all(src, /(<img)/g).length + " images, all have alt");
      } },

    { name: "the accessibility layer is wired",
      why: "Orbit's keyboard access depends on one interceptor promoting click-bound divs to buttons. If it is removed or renamed, 1,000 controls silently become mouse-only again and nothing else fails.",
      run: function (src) {
        var need = [
          ["onclick interceptor", /Object\.defineProperty\(HTMLElement\.prototype,\s*"onclick"/],
          ["promote to button", /function a11yPromote/],
          ["keyboard activation", /e\.key === "Enter" \|\| e\.key === " "/],
          ["dialog role and focus trap", /function a11yDialog/],
          ["skip link", /id = "o-skip"/],
          ["toasts announced", /setAttribute\("aria-live", "polite"\)/],
          ["fields get names", /function a11yFields/],
          ["the naming pass is scheduled", /queued = true; setTimeout\(flush, 0\)/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        return gone.length ? bad("missing: " + gone.join(", ")) : ok(need.length + " pieces present");
      } },

    { name: "status colours are readable as text",
      why: "A green Paid pill was drawing 2.79:1 green on pale green, and amber on cream was 2.82:1. Both are far under the 4.5:1 EN 301 549 and WCAG AA floor for body text, which is what closes UK and EU public sector. The fills are fine; it is the WORDS that were unreadable, so there is a separate token for the text and every text use must take it.",
      run: function (src, css) {
        var sheet = css || src;
        // the `color` property only: border-color and background-color are
        // fills, and a fill at that contrast is fine
        var raw = (sheet.match(/(?:^|[;{\s"'>])color:\s*var\(--(?:good|warn|bad)[,)]/g) || []);
        if (raw.length) return bad(raw.length + " place(s) still use a status fill colour as text");
        var t = (sheet.match(/--good-t:/g) || []).length;
        if (t < 5) return bad("only " + t + " theme(s) define the readable text tokens");
        return ok(t + " themes define --good-t/--warn-t/--bad-t, no raw status colour used as text");
      } },

    { name: "every ledger report honours the selected book",
      why: "Multi-book only works if EVERY report filters by the chosen book. One report that forgets shows statutory and management mixed together, which is worse than having no books at all: the number looks right and is not.",
      run: function (src) {
        var problems = [];
        // Any query joining journal_entries for reporting must pass through
        // bookFilter. Note bookFilter WRAPS the query, so it sits to the LEFT of
        // sb.from - the window has to look backwards, not forwards.
        // The filter can appear on either side: bookFilter(sb.from(...)) wraps it,
        // or the query is built into a variable and filtered on a following line.
        var joins = [], re = /sb\.from\("journal_lines"\)[\s\S]{0,400}?journal_entries!inner/g, m;
        while ((m = re.exec(src)) !== null) {
          var window = src.slice(Math.max(0, m.index - 80), m.index + m[0].length + 320);
          joins.push(window);
          if (window.indexOf("bookFilter") < 0) {
            problems.push("a journal_lines report query near line " + src.slice(0, m.index).split("\n").length + " does not use bookFilter");
          }
        }
        // Every trial_balance caller must pass the book codes.
        var tb = all(src, /(sb\.rpc\("trial_balance",[^)]*\))/g);
        tb.forEach(function (c) { if (c.indexOf("p_book_codes") < 0) problems.push("a trial_balance call does not pass p_book_codes"); });
        if (!/function bookFilter/.test(src)) problems.push("bookFilter is missing");
        if (!/function bookCodes/.test(src)) problems.push("bookCodes is missing");
        if (!/function bookChipHTML/.test(src)) problems.push("the non-primary book warning chip is missing");
        return problems.length ? bad(uniq(problems).join("; "))
                               : ok(tb.length + " trial_balance call(s) and " + joins.length + " ledger query(ies) all book-aware");
      } },

    { name: "the offline outbox is wired",
      why: "A till that stops taking orders when the wifi drops is the failure this exists to prevent. If the outbox is removed, or a service write stops going through svcWrite, everything still parses and the loss only shows up mid-shift.",
      run: function (src) {
        var need = [
          ["outbox write path", /async function svcWrite/],
          ["durable queue", /indexedDB\.open\("orbit_outbox"/],
          ["client-generated ids", /if \(op === "insert" && !payload\.id\) payload\.id = uuid\(\)/],
          ["idempotent replay", /upsert\(entry\.payload, \{ onConflict: "id" \}\)/],
          ["drains on reconnect", /addEventListener\("online"/],
          ["offline indicator", /function obPaint/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        // and nothing on the service path may write straight past the queue
        var a = src.indexOf("SERVICE: the two screens"), b = src.indexOf("THE THREE REPORTS");
        var svc = (a >= 0 && b > a) ? src.slice(a, b) : "";
        var direct = all(svc, /(sb\.from\("[a-z_]+"\)\.(?:insert|update|delete))/g);
        return direct.length
          ? bad(direct.length + " service write(s) bypass the outbox, first: " + direct[0])
          : ok(need.length + " pieces present, no service write bypasses the queue");
      } },

    { name: "every approval document type is actually enforced",
      why: "subcontract, variation and expense were offered in the rule editor and nothing ever called approvalGate for them. A rule set there did nothing at all, and the user had no way to find that out: the screen showed an active rule and the document posted anyway.",
      run: function (src) {
        var m = /var APPR_DOC_LABEL = \{([^}]*)\}/.exec(src);
        if (!m) return bad("could not read APPR_DOC_LABEL");
        var types = uniq(all(m[1], /([a-z_]+):/g));
        if (!types.length) return bad("no document types found");
        // The type is not always a literal in the call: some sites pass a
        // ternary, some a variable set on the line above. Look at the call and
        // the statement leading up to it, which is where those are decided.
        var zones = "", re = /approvalGate\(/g, mm;
        while ((mm = re.exec(src)) !== null) zones += src.slice(Math.max(0, mm.index - 260), mm.index + 120) + "\n";
        var miss = types.filter(function (t) { return zones.indexOf('"' + t + '"') < 0; });
        return miss.length
          ? bad(miss.length + " type(s) offered in the rule editor but never checked: " + miss.join(", "))
          : ok(types.length + " document types, every one gated");
      } },

    { name: "an approval decision is authorised by the database",
      why: "the approvals table had one write policy for every command, so anyone who could raise a purchase order could also approve it, whoever the rule named, and the audit trail then said a named person signed it off. A browser-side check is not authorisation.",
      run: function (src) {
        var need = [
          ["decisions go through the guarded function", /sb\.rpc\("approval_decide"/],
          ["the inbox separates what is yours", /function isMine/],
          ["someone else's items are not actionable", /Not yours to decide/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        return gone.length ? bad("missing: " + gone.join(", ")) : ok(need.length + " pieces present");
      } },

    { name: "an Ask request is written only through the database functions",
      why: "Ask requests are private to the person who asked and the administrators, and the reply label (an administrator, or their assistant) is part of the record. The database stamps the author and the status from the sign-in; a screen that inserted or updated the rows itself could post as someone else or close a request it may not.",
      run: function (src) {
        var need = [
          ["a request is created by ask_create", /sb\.rpc\("ask_create"/],
          ["a message is posted by ask_post", /sb\.rpc\("ask_post"/],
          ["a status is changed by ask_set_status", /sb\.rpc\("ask_set_status"/],
          ["the screen asks the database who administers the inbox", /sb\.rpc\("ask_is_manager"/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        if (/sb\.from\("ask_(requests|messages)"\)\.(insert|update|upsert|delete)\(/.test(src)) return bad("the app writes ask_requests or ask_messages directly");
        return ok(need.length + " functions used, no direct writes");
      } },

    { name: "a table bill charges the same tax as the register",
      why: "The floor pad wrote subtotal = total and left tax at 0, so the same order rung at the table came out 11% cheaper than at the counter and the sales tax report quietly under-declared. Nothing errors when this breaks; the money is just wrong.",
      run: function (src) {
        var need = [
          ["reads the sales rate", /async function svcVat/],
          ["one totals routine", /function svcTotals/],
          ["the order stores its tax", /svcWrite\("pos_orders", "update", \{ subtotal: t\.sub, tax: t\.tax, total: t\.tot \}/],
          ["the bill is due on the tax-inclusive total", /var due = svcR2\(T\.tot - takenSoFar\)/],
          ["splits are tax inclusive", /var grossUp = function/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        return gone.length ? bad("missing: " + gone.join(", ")) : ok(need.length + " pieces present");
      } },

    { name: "record forms name the breadcrumb through bcTitle",
      why: "A positional selector on the breadcrumb (span:last-child) broke every record form the day a button was added after the title. The title has an id and one helper writes it.",
      run: function (src) {
        if (src.indexOf(".o-bc span:last-child") >= 0) return bad("a screen still uses the positional selector");
        if (!/id="bc-title"/.test(src)) return bad("bcHTML no longer names the title span");
        if (!/function bcTitle\(/.test(src)) return bad("bcTitle helper is missing");
        var n = (src.match(/^\s+bcTitle\(/gm) || []).length;
        return n ? ok(n + " forms use bcTitle") : bad("no form calls bcTitle");
      } },

    { name: "no function is declared twice",
      why: "Orbit is one scope, so a second function with the same name silently replaces the first wherever it sits in the file. A list-engine helper called wireQuickAdd was shadowed by an older agile-board helper of the same name, and the add line did nothing, without an error anywhere.",
      run: function (src) {
        var seen = {}, dup = [];
        all(src, /^  (?:async )?function ([A-Za-z_$][\w$]*)\s*\(/gm).forEach(function (n) { if (seen[n]) { if (dup.indexOf(n) < 0) dup.push(n); } seen[n] = 1; });
        return dup.length ? bad("declared twice: " + dup.join(", ")) : ok(Object.keys(seen).length + " top-level functions, all unique");
      } },

    { name: "account and ledger reads page past the 1,000-row cap",
      why: "Supabase returns at most 1,000 rows a request. ALGECO's chart has 1,136 accounts, so every screen that read the whole chart in one request silently lost the last 136: the income accounts vanished from pickers, and a company setting showed 'not set' and would have been wiped on save. The ledger reports add journal lines up in the browser, so the same cap would make a trial balance come out short without any error.",
      run: function (src) {
        if (!/async function allRows\(/.test(src)) return bad("the allRows paging helper is missing");
        var acc = /\(await sb\.from\("accounts"\)\.select\("[^"]*"\)\.eq\("company_id", [A-Za-z.]+\)(?:\.eq\("is_active", true\)|\.or\("is_active\.is\.null,is_active\.eq\.true"\))?(?:\.order\("code"\))?\)\.data/g;
        var led = /\(await bookFilter\(sb\.from\("journal_lines"\)/g;
        var n = (src.match(acc) || []).length, m = (src.match(led) || []).length + (/var q = sb\.from\("journal_lines"\)[\s\S]{0,400}?\(await q\)\.data/.test(src) ? 1 : 0);
        if (n || m) return bad((n ? n + " full account list(s)" : "") + (n && m ? " and " : "") + (m ? m + " ledger read(s)" : "") + " without paging");
        return ok("every full account list and ledger read pages");
      } },

    { name: "every table name is a real table name",
      why: "A search-and-replace for the Subcontracts screen key turned sb.from(\"subcontracts\") into sb.from(\"sc.list\") in six places. Nothing errored at load; the list, the form, the approval hand-off and the certificate lookup all read a table that cannot exist, for weeks.",
      run: function (src) {
        var bad1 = uniq(all(src, /sb\.from\("([^"]*)"\)/g)).filter(function (t) { return !/^[a-z][a-z0-9_]*$/.test(t); });
        return bad1.length ? bad(bad1.length + " impossible table name(s): " + bad1.join(", ")) : ok("every sb.from() names a plain identifier");
      } },

    { name: "every screen has its own help page",
      why: "Every screen explains itself: what it is for, when and how to use it, every field, and how it connects to the other apps. A screen added to a menu without a page quietly has none, a help file that does not parse takes every page in it down, and a link to a screen that does not exist is a dead end in the middle of the explanation.",
      run: function (src, css, help) {
        var fm = /var SCREEN_HELP_FILES = \[([^\]]*)\]/.exec(src);
        if (!fm) return bad("SCREEN_HELP_FILES is missing from app.js");
        var files = all(fm[1], /"([a-z0-9-]+)"/g);
        help = help || {};
        var absent = files.filter(function (f) { return !help[f]; });
        if (absent.length) return bad("help file(s) listed but not found: " + absent.map(function (f) { return "js/help/" + f + ".js"; }).join(", "));
        for (var i = 0; i < files.length; i++) {
          try { new Function(help[files[i]]); } catch (e) { return bad("js/help/" + files[i] + ".js does not parse: " + e.message); }
          if (help[files[i]].indexOf("—") >= 0) return bad("js/help/" + files[i] + ".js contains an em dash");
        }
        // the header comment documents the page shape with example keys; skip it
        var text = files.map(function (f) { return help[f]; }).join("\n").replace(/\/\*[\s\S]*?\*\//g, "");
        var pages = uniq(all(text, /^\s*"([a-zA-Z0-9_.]+)":\s*\{/gm));
        var gone = menuActions(src).filter(function (a) { return !isDynamic(a) && pages.indexOf(a) < 0; });
        if (gone.length) return bad(gone.length + " screen(s) with no help page: " + gone.join(", "));
        var routed = routedActions(src);
        var dead = uniq(all(text, /\bto:\s*"([a-zA-Z0-9_.]+)"/g)).filter(function (a) { return routed.indexOf(a) < 0 && !isDynamic(a); });
        return dead.length ? bad("help links to screen(s) that do not exist: " + dead.join(", ")) : ok(pages.length + " pages in " + files.length + " files, every menu screen covered");
      } },

    { name: "a posted document is reopened by the database, never set back to draft by the app",
      why: "Edit on a posted voucher or bill goes through reopen_journal_entry and reopen_invoice, which keep the posted version in document_revisions, refuse a closed period and keep a bill's payments matched. An update that set state to draft directly would skip all three, and the database refuses it, so the button would only ever fail.",
      run: function (src) {
        var direct = all(src, /sb\.from\("(invoices|journal_entries)"\)\.update\(\{[^}]*\bstate:\s*"draft"/g);
        if (direct.length) return bad(direct.length + " direct update(s) set a posted document back to draft: " + direct.join(", "));
        var missing = ["reopen_journal_entry", "reopen_invoice"].filter(function (f) { return src.indexOf('sb.rpc("' + f + '"') < 0; });
        return missing.length ? bad("Edit no longer calls " + missing.join(" and ")) : ok("both Edit buttons reopen through the database");
      } },

    { name: "a confirmed order is amended in place",
      why: "Editing a confirmed purchase or sales order must keep its lines, because the lines carry what was already received and billed. Deleting them by order_id and inserting fresh rows resets those quantities to zero, so a half-received PO could be received and billed a second time. Only a draft may replace its lines wholesale; an amend updates, adds and removes lines one by one.",
      run: function (src) {
        var save = fnBody(fnBody(src, "renderOrderForm"), "save");
        if (!save) return bad("could not find save() inside renderOrderForm");
        if (!/\bif \(amend\)/.test(save)) return bad("save() no longer has an amend branch");
        if (!/sb\.from\([\w$]+\)\.update\(rows\[/.test(save)) return bad("an amend no longer updates the existing lines in place");
        // every delete of an order's lines must sit right behind the not-amending guard
        var re = /sb\.from\([^)]*\)\.delete\(\)\s*\.(?:eq|in)\(\s*"order_id"/g, m, n = 0, loose = [];
        while ((m = re.exec(save)) !== null) {
          n++;
          var before = save.slice(Math.max(0, m.index - 80), m.index);
          if (!/if \(!amend\)\s*\{?\s*(?:(?:var\s+[\w$]+\s*=\s*)?await\s+)?$/.test(before)) loose.push(save.slice(m.index, m.index + 60).split(/\r?\n/)[0]);
        }
        if (loose.length) return bad(loose.length + " delete(s) of an order's lines also run when amending: " + loose.join(" | "));
        return ok(n ? n + " delete of an order's lines, only when not amending; an amend updates lines in place" : "save() deletes no lines by order; an amend updates lines in place");
      } },

    { name: "suppliers never see a project's name",
      why: "A purchase order or an RFQ goes to a supplier, and a supplier who can read the project's name can go round the contractor to its client. Both prints show the project's short code instead. The name is one small edit away from coming back, because the order form already holds every project's name for its picker.",
      run: function (src) {
        var problems = [], LEAKS = [
          [/\bprojects?\.name\b/, "a joined project's .name"],
          [/\bprojects\s*\([^)]*\bname\b/, "projects(name) in a select"],
          [/\bprojLabel\(/, "projLabel(), which includes the name"],
          [/\bproject_name\b/, "project_name"],
          [/\b(?:projRec|rp|proj|prj)\.name\b/, "a project record's .name"]
        ];
        [["renderOrderForm", "printOrder", "the purchase order print"], ["renderRFQForm", "printRfq", "the RFQ print"]].forEach(function (t) {
          var fn = fnBody(fnBody(src, t[0]), t[1]);
          if (!fn) { problems.push(t[1] + " not found inside " + t[0]); return; }
          if (!/Project code/.test(fn) || !/\.code\b/.test(fn)) problems.push(t[2] + " no longer prints the project code");
          var hits = [];
          // whatever a record taken from a project list is called in this print, its .name is off limits
          all(fn, /\b([A-Za-z_$][\w$]*)\s*=\s*[\w$.]*[Pp]roj[\w$]*\.filter\(/g).forEach(function (v) {
            if (new RegExp("\\b" + v.replace(/\$/g, "\\$") + "\\s*\\.\\s*name\\b").test(fn)) hits.push(v + ".name");
          });
          LEAKS.forEach(function (p) { if (p[0].test(fn)) hits.push(p[1]); });
          if (hits.length) problems.push(t[2] + " prints a project's name: " + uniq(hits).join(", "));
        });
        return problems.length ? bad(problems.join("; ")) : ok("the PO and RFQ prints show the project code and never the name");
      } },

    { name: "the Counter never picks an account by a fixed code",
      why: "Counter postings used to look accounts up by standard codes: card and transfer lines went to 5100 whatever the cash account was, and a guessed 5300 or 4190 put money in accounts nobody had chosen or could see, or that the chart did not have. Every side now posts to an account the cashier can see: the cash account's own ledger account and the Counter account chosen in the dialog. The one default left is 6900 for a daily-close difference, shown in the field and changeable.",
      run: function (src) {
        var names = ["cashPreflight", "cashPostLedger", "confirmHandover", "openCashCountModal"], body = {}, problems = [];
        names.forEach(function (n) { body[n] = fnBody(src, n); if (!body[n]) problems.push(n + " not found"); });
        if (problems.length) return bad(problems.join("; "));
        // the visible over/short default is allowed once, in exactly this shape
        var allowed = /\bos0\s*=\s*cashAcctByCode\(ccChart,\s*"6900"\)/, hasDefault = allowed.test(body.openCashCountModal);
        body.openCashCountModal = body.openCashCountModal.replace(allowed, "os0 = null");
        names.forEach(function (n) {
          all(body[n], /(cashAcctByCode\([^)]*\))/g).forEach(function (c) { problems.push(n + " calls " + c); });
          all(body[n], /((?:\.code\s*===?\s*|\.eq\(\s*"code"\s*,\s*)"(?:5100|5300|4190|6900)")/g).forEach(function (c) { problems.push(n + " matches " + c); });
        });
        return problems.length ? bad(uniq(problems).join("; "))
                               : ok(names.length + " posting functions use chosen accounts" + (hasDefault ? "; 6900 only as the visible close-difference default" : ""));
      } },

    { name: "keyboard data entry runs from one engine",
      why: "Enter used to do nothing in any Orbit form, so every purchase order line cost a trip to the mouse. One capture-phase listener now walks the fields on every form, dialog and lines table, and at the end of the last row presses that table's own Add button so the cursor lands in the new line's first field. It has to stay one engine and stay wired: a copy per screen drifts apart, and losing the skip list makes Enter fire twice in the four editors that already answer it themselves (the spreadsheet grid, the quick-add line, an in-place list cell and the journal voucher), which saves a record and jumps a field on the same keystroke.",
      run: function (src) {
        var kf = fnBody(src, "keyflowKey");
        if (!kf) return bad("the keyflow engine (keyflowKey) is gone");
        if (!/document\.addEventListener\("keydown", keyflowKey, true\)/.test(src)) return bad("keyflowKey is no longer wired as a document-level capture listener, so Enter does nothing again");
        var skip = /var KEYFLOW_SKIP = '([^']*)'/.exec(src);
        if (!skip) return bad("KEYFLOW_SKIP is missing, so the editors that own Enter are no longer skipped");
        var owns = [".sg-in", ".o-qa", "o-ecell", "je-grid", 'data-enter="own"'];
        var lost = owns.filter(function (s) { return skip[1].indexOf(s) < 0; });
        if (lost.length) return bad("KEYFLOW_SKIP no longer skips " + lost.join(", ") + ", so Enter fires twice there");
        if (!/function keyflowAddRow\(/.test(src) || !/\.o-addln/.test(fnBody(src, "keyflowAddBtn")))
          return bad("Enter at the end of a lines table no longer presses that table's own Add button");
        if (!/tagName === "TEXTAREA"/.test(kf)) return bad("Enter no longer leaves a textarea alone, so it cannot start a new paragraph");
        if (!/closest\("\.o-form"\)/.test(kf) || !/\.modal/.test(kf) || !/table\.o-lines/.test(kf))
          return bad("the engine no longer recognises forms, dialogs and lines tables, so it either does nothing or acts on screens it should not");
        return ok("one capture listener, " + skip[1].split(",").length + " opted-out editors, lines tables grow through .o-addln");
      } },

    { name: "the allowed-networks rule belongs to the database, and the app only explains it",
      why: "The browser talks to PostgREST directly with the publishable key, so an address rule enforced in app.js is advice: the same request can be repeated by hand with the same token. The rule lives in migration 196, inside my_member_in, my_role_in and my_company_ids, and two jobs are left to the app that it must not lose. The Settings screen has to show the address the DATABASE reports (ip_whoami), because an address looked up from a service in the browser can be a different one, and somebody would then arm the rule against the wrong address and shut the office out. And start-up has to ask ip_status, because a refused person's membership simply stops existing: every list comes back empty and the company picker goes short, with nothing anywhere on screen saying why.",
      run: function (src) {
        var problems = [];
        var scr = fnBody(src, "renderIpRules");
        if (!scr) return bad("renderIpRules is gone, so there is nowhere to set an address rule up");
        if (scr.indexOf('sb.rpc("ip_whoami")') < 0) problems.push("the screen no longer asks the database which address it sees (ip_whoami)");
        if (/fetch\s*\(/.test(scr)) problems.push("the screen reads an address from somewhere other than the database, which can differ from the one the rule compares");
        var st = fnBody(src, "ipStatus");
        if (!st || st.indexOf('sb.rpc("ip_status")') < 0) problems.push("ipStatus no longer asks the database who is refused");
        if (!/function renderIpBlocked\(/.test(src)) problems.push("the screen that tells a refused person why is gone");
        var bt = fnBody(src, "boot");
        if (!bt) problems.push("boot not found");
        else {
          if (!/ipStatus\(\)/.test(bt)) problems.push("start-up no longer asks whether this connection is allowed, so a refused person gets an empty app and no reason");
          if (!/renderIpBlocked\(/.test(bt)) problems.push("start-up no longer shows the refused screen");
        }
        return problems.length ? bad(problems.join("; ")) : ok("the rule is the database's; the screen reads ip_whoami and start-up reads ip_status");
      } },

    { name: "the access review reads the app map instead of a list of its own",
      why: "The access review answers 'is anything missing from what this person can do' by following work across two screens: raise a purchase order, then receive against it. If those steps named permission modules directly they would rot the first time a screen moved, which in this codebase has already happened twice (the Contracting split, and the document registers). So every step names a SCREEN, and the review turns it into a module through ACTION_MODULE and ACTION_APP at the moment it runs. A step naming a screen that no longer exists resolves to nothing and its rule vanishes silently, which is worse than a wrong answer: the page looks complete and is not.",
      run: function (src) {
        var chains = block(src, "ACCESS_CHAINS"), needs = block(src, "MONEY_NEEDS"), appr = block(src, "APPR_DOC_ACTION");
        if (!chains || !needs || !appr) return bad("ACCESS_CHAINS, MONEY_NEEDS or APPR_DOC_ACTION is gone, so the review no longer asks about missing access");
        var steps = uniq(all(chains, /\b(?:from|to):\s*"([a-zA-Z0-9_.]+)"/g)
          .concat(all(needs, /"([a-zA-Z0-9_.]+)"/g).filter(function (s) { return s.indexOf(".") > 0; }))
          .concat(all(appr, /:\s*"([a-zA-Z0-9_.]+)"/g)));
        if (steps.length < 10) return bad("only " + steps.length + " screen(s) named: the review's rules have been emptied out");
        var routed = routedActions(src);
        var dead = steps.filter(function (a) { return routed.indexOf(a) < 0 && !isDynamic(a); });
        if (dead.length) return bad("the access review names screen(s) that no longer exist: " + dead.join(", "));
        // ACTION_APP writes a key with a dot in quotes and one without a dot bare, so accept both
        var mapped = block(src, "ACTION_APP") + "\n" + block(src, "ACTION_MODULE");
        var lost = steps.filter(function (a) {
          var e = a.replace(/\./g, "\\.");
          return !new RegExp('(?:"' + e + '"|(?:^|[{,\\s])' + e + ')\\s*:', "m").test(mapped);
        });
        if (lost.length) return bad("screen(s) the review cannot turn into a permission module: " + lost.join(", "));
        var mods = all(block(src, "MONEY_SWITCHES"), /"([a-z]+)"/g);
        var ghost = missing(mods, all(block(src, "MODULE_CATALOG"), /key:\s*"([a-z]+)"/g));
        if (ghost.length) return bad("money switch(es) naming app(s) that do not exist: " + ghost.join(", "));
        var body = fnBody(src, "renderAccessReview");
        if (!body) return bad("renderAccessReview is gone");
        if (!/arMod\(/.test(body)) return bad("the review no longer resolves its screens through the app map, so its rules can no longer follow a screen that moves");
        var kinds = uniq(all(body, /\bq\("([a-z]+)",/g));
        var odd = kinds.filter(function (k) { return ["wide", "gap", "note"].indexOf(k) < 0; });
        if (odd.length) return bad("question kind(s) the page cannot count or colour: " + odd.join(", "));
        return ok(steps.length + " screens, " + kinds.length + " question kinds, all resolved through the app map");
      } },

    { name: "the inventory rules drive the stock paths",
      why: "Putaway rules, storage categories, kit components, delivery methods and package types were all screens you could fill in that changed nothing: goods landed in the first stock location whatever the rule said, a shelf went past its capacity in silence, a kit left the shelf as itself, and a carrier was never asked for. Each table had a tidy configuration screen, so nothing looked wrong. This check holds the wiring in place: the engine must exist AND be called from the paths that move stock.",
      run: function (src) {
        var need = [
          ["the putaway engine", /async function putawayLoc\(/],
          ["the capacity check", /async function capacityWarning\(/],
          ["the kit explosion", /async function kitParts\(/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        // the helpers are useless unless the stock paths call them: a definition with
        // no caller is exactly the shape of the bug this check exists for
        var callers = [
          ["putawayLoc", 2], // the goods receipt and the stock modal
          ["capacityWarning", 2], // the goods receipt and the stock modal
          ["kitParts", 2] // the modal's note and its save
        ];
        var thin = callers.filter(function (c) { return all(src, new RegExp("[^n] " + c[0] + "\\(|await " + c[0] + "\\(", "g")).length < c[1]; });
        if (thin.length) return bad("defined but barely called: " + thin.map(function (c) { return c[0]; }).join(", "));
        // and the delivery note has to read the two carrier tables
        var a = src.indexOf("async function renderDeliveryNoteForm"), b = src.indexOf("COMPANIES (create / subcompany)");
        var dn = (a >= 0 && b > a) ? src.slice(a, b) : "";
        var missTbl = ["delivery_methods", "package_types"].filter(function (t) { return dn.indexOf(t) < 0; });
        if (missTbl.length) return bad("the delivery note never reads: " + missTbl.join(", "));
        return ok("putaway, capacity and kits all called from the stock paths; the delivery note reads both carrier tables");
      } },

    { name: "a heading or a note on a document is honoured everywhere it is drawn",
      why: "A quotation is not a flat price list: a facade quote reads as a heading, the scope under it in words, then the next heading. A line can be an item, a section or a note, and that only works if EVERY place that draws or totals a line knows the difference. Miss one and the damage is quiet: a note is numbered as a position, or worse, counted into the total. The line type must be read from the database into the form, written back on save, skipped by the arithmetic, and drawn on both the screen and the printed document.",
      run: function (src) {
        var need = [
          ["read into the form", /line_type: l\.line_type \|\| "item"/],
          ["a row for text lines", /function addTextRow\(/],
          ["written back on save", /line_type: l\.line_type \|\| "item" \}/],
          ["left out of the order total", /a heading or a note is in no total/],
          ["left out of the invoice total", /a heading or a note is in no invoice total/],
          ["not given a position", /if \(tr\.dataset\.ltype && tr\.dataset\.ltype !== "item"\) \{ c\.textContent = ""; return; \}/],
          ["drawn on the printed document", /if \(l\.line_type === "section" \|\| l\.line_type === "note"\) \{\s*\n?\s*var cols/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        // and the buttons that put one there
        if (!/id="addsec"/.test(src) || !/id="addnote"/.test(src)) return bad("the Section and Note buttons are not on the form");
        // and both document forms, not just the order: an invoice carries the
        // headings of the quotation it came from, and the import brought notes in
        if ((src.match(/function addTextRow\(/g) || []).length < 2) return bad("only one of the two document forms can hold a heading or a note");
        if (!/line_type: l\.line_type \|\| "item", product_id: l\.product_id, name: l\.name, account_id: acc/.test(src)) return bad("an invoice made from an order drops the headings");
        return ok(need.length + " places honour the line type, on both forms, with both buttons");
      } },

    { name: "a discount on a line reaches every total that quotes it",
      why: "The discount column existed on a line for a year and nothing read it, so a quotation imported with 40 percent off every line showed its gross: 18,000 on a document whose total is 10,800. A discount is only safe when EVERY total agrees - the line's own subtotal, the document total on screen, the amount saved to the database, the read-only view and the printed page - because a quote that prints one number and saves another is worse than no discount at all.",
      run: function (src) {
        var need = [
          ["the line's own subtotal", /var ln = q \* ru\.unit \* \(1 - disc \/ 100\);/],
          ["the order total on save", /var lineNet = function \(l\) \{ return l\.quantity \* l\.unit_price \* \(1 - \(Number\(l\.discount\) \|\| 0\) \/ 100\); \};/],
          ["what is written to the line", /discount: Number\(l\.discount\) \|\| 0, tax_id: l\.tax_id, price_subtotal: l\.quantity \* l\.unit_price \* \(1 -/],
          ["the printed document", /var ls = Number\(l\.quantity \|\| 0\) \* Number\(l\.unit_price \|\| 0\) \* \(1 - disc \/ 100\);/],
          ["the invoice line total", /var dsc = parseFloat\(\(tr\.querySelector\("\.l-disc"\) \|\| \{\}\)\.value\) \|\| 0, ln = q \* p \* \(1 - dsc \/ 100\);/],
          ["a cell to type it in", /class="l-disc num"/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        return gone.length ? bad("the discount never reaches: " + gone.join(", "))
          : ok(need.length + " places apply the line discount");
      } },

    { name: "a purchase order is confirmed only with a product on every line",
      why: "Purchase orders were confirmed with free-text lines (machines, die costs, VAT, rounding) that no product, stock card or price history could see, and their totals drifted from the supplier's PI by cents. Migration 266 makes the database refuse it; the form says so first, in words.",
      run: function (src) {
        return /if \(!isSale && confirmIt\) \{\s*var _noProd = lns\.filter/.test(src) ? ok("the order form checks products before confirming")
          : bad("the order form no longer checks that every line has a product before confirming");
      } },

    { name: "a product tree is read by company, never by organisation",
      why: "classification_nodes was keyed on org_id, so every company in an organisation saw every other one's Family and Type tree: Space Work opened its product form and found ALGECO's 1,811 brands, series and models in the pickers. A catalogue's structure is as private as the catalogue itself. Migration 217 put a company on the node and scoped the policies to it, and this check keeps the app on the same side of the line, because the two failures are silent: a read left on org_id now returns nothing at all, and an insert that forgets the company writes a node no screen can ever show.",
      run: function (src) {
        var reads = src.match(/from\("classification_nodes"\)[^;]*?\.eq\("(company_id|org_id)"/g) || [];
        var byOrg = reads.filter(function (r) { return /org_id/.test(r); });
        if (!reads.length) return bad("nothing reads classification_nodes any more");
        if (byOrg.length) return bad(byOrg.length + " classification read(s) still filter on org_id");
        if (!/classification_nodes"\)\.insert\(\{ company_id: S\.company\.id/.test(src)) return bad("the single-node insert does not stamp the company");
        if (!/want\[k\] = \{ company_id: S\.company\.id, org_id: S\.company\.org_id, tree: spec\.tree/.test(src)) return bad("the bulk tree import does not stamp the company");
        return ok(reads.length + " reads and both inserts are company-scoped");
      } },

    { name: "the terms a customer reads go out with the document",
      why: "The terms are the offer. A facade quotation carries four to seven thousand characters of scope, exclusions and payment milestones under the prices, and the whole import from Odoo would be pointless if that text sat in the database and never reached the customer. It has to survive the round trip: read into the form, saved from it, and drawn on the printed page AND in the emailed copy, which is the document most customers actually open. The invoice form had a Narration box for a year with no column behind it, which is exactly how this fails quietly.",
      run: function (src) {
        var need = [
          ["one block, drawn the same way everywhere", /function pdocTerms\(t\) \{/],
          ["on the printed order", /pdocTerms\(document\.getElementById\("o-terms"\)/],
          ["on the printed invoice", /pdocTerms\(inv\.narration\)/],
          ["in the emailed invoice", /var termsBlock = _terms/],
          ["carried onto the invoice made from the order", /if \(order\.narration\) hdr\.narration = order\.narration;/],
          ["a box to type them in", /rtEditorHTML\("o-terms",/],
          ["saved from the order form", /narration: document\.getElementById\("o-terms"\)/],
          ["saved from the invoice form", /hdr\.narration = rtValue\("f-narr"\)/],
          ["the template holds the master copy", /rtEditorHTML\("qt-note",/],
          ["and stamps it onto the quotation", /narration: rtValue\("qt-note"\) \|\| null/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        return gone.length ? bad("the terms never reach: " + gone.join(", "))
          : ok(need.length + " places carry the terms");
      } },

    { name: "rich text on a document is rebuilt, never passed through",
      why: "The terms are a small subset of HTML, which is the only way a payment schedule prints as a table and a defined term prints bold. That subset is also the one place in Orbit where what one person types becomes another person's markup: a quotation's terms are drawn on the form, printed, and emailed from the company's own verified domain. So nothing is passed through. rtClean parses the string and writes a new one from an allowlist, keeping no attribute but a link's href and a cell's span; every renderer goes through rtHTML; and what the editor holds goes through rtClean again on the way to the database. A renderer that drops the stored value straight into a page is stored cross-site scripting with the customer's own quotation as the carrier, and it is invisible until the day somebody pastes the wrong thing in.",
      run: function (src) {
        var need = [
          ["a real parser, not a regular expression", /function rtClean\(html, opts\) \{/],
          ["an allowlist of tags", /var RT_KEEP = \{/],
          ["a drop list that takes the contents with it", /if \(RT_DROP\[tag\]\) return "";/],
          ["one way in for every renderer", /function rtHTML\(v, opts\) \{/],
          ["the printed page goes through it", /function pdocTerms\(t\) \{\s*var h = rtHTML\(t\);/],
          ["the emailed copy goes through it", /var _terms = rtHTML\(inv\.narration, \{ inline: true \}\);/],
          ["a document read rather than edited goes through it", /function rtViewHTML\(v, opts\) \{\s*var h = rtHTML\(v, opts\);/],
          ["plain text written before this still reads", /function rtFromText\(t\) \{/],
          ["and the sanitiser can be driven by a test", /window\.__rt = \{ clean: rtClean/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        if (!/var h = rtClean\(ed\.innerHTML\);/.test(src)) return bad("what the editor holds is saved without being cleaned again");
        if (/img: 1/.test((/var RT_KEEP = \{[^}]*\}/.exec(src) || [""])[0])) return bad("the allowlist keeps images, so a document can carry a tracking pixel into an email");
        // the shape this replaced: the stored value escaped straight into markup.
        // It is safe and it is why a four column payment schedule printed as pipes.
        var raw = src.match(/esc\((?:String\()?(?:inv|order|t)\.narration/g) || [];
        if (raw.length) return bad(raw.length + " place(s) still put the terms on a page as escaped text: use rtViewHTML or pdocTerms");
        return ok(need.length + " guards in place, and no renderer passes the stored value through");
      } },

    { name: "a document's lines come back in the order they were written",
      why: "The order form read its lines with .order(\"id\"), and an id here is a random uuid. So every quotation and every purchase order opened with its lines shuffled, the positions were renumbered into that shuffle on save, and the printed document showed the scope in an order nobody chose: on Francois Eid's quotation the heading \"Down Payments\" sat between line 1 and line 2 and the first item of the scope printed last. Sequence is the order the author put the lines in; id is only a tie-break for two lines that share one.",
      run: function (src) {
        if (!/\.eq\("order_id", id\)\.order\("sequence"\)\.order\("id"\)/.test(src)) return bad("the order form does not read its lines by sequence");
        if (/\.eq\("order_id", id\)\.order\("id"\)/.test(src)) return bad("an order form reads its lines by id only");
        var byIdOnly = src.match(/order_lines"\)[^;]{0,120}\.order\("id"\)(?!\s*\))/g) || [];
        var lineReads = (src.match(/from\("invoice_lines"\)\.select\([^)]*\)\.eq\("invoice_id", id\)\.order\("sequence"\)/g) || []).length;
        if (!lineReads) return bad("the invoice form does not read its lines by sequence");
        return ok("both document forms read their lines by sequence");
      } },

    { name: "the letterhead a company picks is the letterhead on its documents",
      why: "Company Profile offers five letterheads and shows a live preview of the one you choose. Printed documents drew a sixth head of their own, so choosing a template moved the preview and changed nothing a customer ever received: the quotation, the invoice and the delivery note all came out of the same fixed layout. One builder draws the head now, for the page prints and for the documents, and the preview previews the real thing.",
      run: function (src) {
        if (!/function pdocHead\(docTitle, docNum\) \{\s*\r?\n\s*return buildPrintHeader\(printTplData\(\), docTitle, docNum \|\| ""\);/.test(src))
          return bad("a printed document does not go through the letterhead builder");
        if (!/function buildPrintHeader\(t, title, sub\)/.test(src)) return bad("the letterhead builder cannot take a document number");
        var layouts = (src.match(/if \(tmpl === [2-5]\) return '<div class="ph ph-t[2-5]"/g) || []).length;
        if (layouts < 4) return bad("only " + (layouts + 1) + " of the five letterheads are drawn");
        if (!/buildPrintHeader\(t, "Quotation", "SO-0001"\)/.test(src)) return bad("the live preview does not show a document head");
        return ok("five letterheads, one builder, used by the preview and by every document");
      } },

    { name: "the header, the table and the footer of a document are each a setting",
      why: "One \"print template\" picker set a letterhead and nothing else: the table was ruled the way each printer happened to write it, the footer always printed the same five details, and the logo could only be swapped, never arranged. A company's paperwork is not one choice, it is a header, a table and a footer, each with a style and a content of its own. If a printer stops reading one of these settings, the screen keeps offering the choice and the document quietly ignores it, which is the failure this check exists to catch.",
      run: function (src) {
        var need = [
          ["the settings themselves", /header_fields: ps\.header_fields[\s\S]{0,400}footer_fields: ps\.footer_fields/],
          ["the header honours its fields", /var hf = t\.header_fields \|\| \["tagline", "address", "contact"\];/],
          ["one table class for every document", /function pdocTableClass\(over\) \{/],
          ["one footer, built from the chosen fields", /function pdocFooterParts\(t\) \{/],
          ["the document footer uses it", /function pdocFoot\(over\) \{\s*\r?\n\s*var t = over \|\| printTplData\(\), p = pdocFooterParts\(t\);/],
          ["and so does a page print", /function buildPrintFooter\(t\) \{\s*\r?\n\s*var p = pdocFooterParts\(t\);/],
          ["the logo can be sized", /ph-logo ph-logo-' \+ \(t\.logo_size \|\| "medium"\)/],
          ["the screen offers all of it", /id="cp-tablestyle"[\s\S]{0,3000}id="cp-footerstyle"/],
          ["and saves all of it", /footer_style: gv\("cp-footerstyle"\) \|\| "centered", footer_fields: cpPicked\("ff"\) \};/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        var hard = (src.match(/<table class="ptab[ "]/g) || []).length;
        if (hard) return bad(hard + " document table(s) still hardcode their own style");
        return ok(need.length + " parts of the design are settings the printers read");
      } },

    { name: "a cheque only touches the bank when the bank pays it",
      why: "The whole point of the register is that a post-dated cheque settles the invoice without putting money in the bank. If a screen moved a cheque on by writing its status, the holding account and the bank would both be wrong and nothing would say so. Every move has to go through the database functions in migration 235.",
      run: function (src) {
        var need = [
          ["the register is on the Accounting menu", /\["Cheque Register", "acc\.cheques"\]/],
          ["and routed", /case "acc\.cheques": return renderList\(cfgCheques\(\)\);/],
          ["the position report is routed", /case "acc\.chqpos": return renderChequePosition\(\);/],
          ["recording it posts in the database", /call\("cheque_post", \{ p_cheque: c\.id \}/],
          ["banking it does too", /call\("cheque_deposit", \{ p_cheque: c\.id/],
          ["so does clearing", /sb\.rpc\("cheque_clear", \{ p_cheque: c\.id/],
          ["and returning it unpaid", /sb\.rpc\("cheque_bounce", \{/],
          ["and signing it over", /sb\.rpc\("cheque_endorse", \{ p_cheque: c\.id/],
          ["and cancelling it", /call\("cheque_cancel", \{ p_cheque: c\.id/],
          ["a cheque taken off an invoice goes to the register", /if \(_how\.value === "CHQ"\)/],
          ["and is posted there, not banked", /sb\.rpc\("cheque_post", \{ p_cheque: ins\.data\.id \}\)/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        var byhand = (src.match(/\.update\(\{\s*status: "(cleared|bounced|endorsed|deposited)"/g) || []).length;
        if (byhand) return bad(byhand + " place(s) move a cheque on by writing its status instead of posting");
        return ok(need.length + " moves all go through the database, and none is faked by a status write");
      } },

    { name: "the drawer count knows what left the drawer",
      why: "A cash drop is money taken out of the till mid-shift and put in the safe. If the close does not deduct it, the drawer counts short by exactly what was dropped, and a real cash variance cannot be told apart from money somebody moved properly. This is the check that keeps the deduction, the button the cashier actually uses, and the posting wired together.",
      run: function (src) {
        var need = [
          ["cash drops are routed", /case "cash\.drops": return renderList\(cfgCashDrops\(\)\);/],
          ["and on the Counter menu", /\{ label: "Cash drops", action: "cash\.drops" \}/],
          ["the register has its own drop button", /id="pos-drop">Drop to safe<\/button>/],
          ["wired to the till's own route", /document\.getElementById\("pos-drop"\)\.onclick = function \(\) \{ posDropToSafe\(\); \};/],
          ["the close reads the shift's drops", /from\("cash_drops"\)\.select\("amount,currency_code"\)\.eq\("session_id", POS\.session\.id\)/],
          ["and takes them off what it expects", /var expected = \(Number\(POS\.session\.opening_cash\) \|\| 0\) \+ cashHome - dropHome;/],
          ["a drop posts in the database", /sb\.rpc\("cash_drop_post", \{ p_drop:/],
          ["tip pools are routed", /case "tips\.pools": return renderList\(cfgTipPools\(\)\);/],
          ["the takings are pulled, not typed", /sb\.rpc\("tip_pool_pull", \{ p_pool: p\.id \}\)/],
          ["the split is worked out in the database", /sb\.rpc\("tip_pool_allocate", \{ p_pool: p\.id \}\)/],
          ["and paying out posts it", /sb\.rpc\("tip_pool_post", \{ p_pool: p\.id, p_via: via/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        var typed = (src.match(/from\("tip_allocations"\)[\s\S]{0,200}?amount: parseFloat/g) || []).length;
        if (typed) return bad("a tip share is typed into the allocation instead of being worked out");
        return ok(need.length + " pieces present: the drop is deducted, the button is wired, and every money move posts");
      } },

    { name: "loyalty runs off the programme the shop set up",
      why: "There were two loyalty systems that never met: a Loyalty programmes screen where you set points per unit, the value of a point, how many stamps make a reward and what the reward is, and a till that read none of it and kept one running number on the contact. A shop could configure buy-nine-get-one and nothing would ever count to nine. One engine now, in the database, and this check keeps every part of the till pointed at it.",
      run: function (src) {
        var need = [
          ["the till reads the rules in force", /sb\.rpc\("loyalty_rules", \{ p_company: S\.company\.id \}\)/],
          ["a point is worth what the programme says", /var ptVal = Number\(\(POS\.loy \|\| \{\}\)\.redeem_value\) \|\| 0;/],
          ["earning is per unit spent", /var earned = cust && !isStamp && earnRate > 0 \? Math\.floor\(t\.sub \* earnRate\) : 0;/],
          ["a stamp card says so at the till", /cust && isStamp \?/],
          ["the sale writes the account", /sb\.rpc\("loyalty_post", \{ p_company: S\.company\.id, p_partner: cust\.id, p_order: oid/],
          ["the refund takes back what that sale gave", /sb\.rpc\("loyalty_reverse", \{ p_order: b\.dataset\.id/],
          ["a full card is claimed through the database", /sb\.rpc\("loyalty_claim_reward", \{ p_account: a\.id/],
          ["and the accounts have a screen", /case "gst\.accounts": return renderList\(cfgLoyaltyAccounts\(\)\);/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        var byhand = (src.match(/from\("partners"\)\.update\(\{ loyalty_points:/g) || []).length;
        if (byhand) return bad(byhand + " place(s) write the points straight onto the contact, which leaves it disagreeing with the account behind it");
        return ok(need.length + " parts read one engine, and nothing writes the points behind its back");
      } },

    { name: "a gift card is money you owe, and the till says which card",
      why: "The card screen used to say \"nothing is posted\", which hid a real money bug: the Wallet / gift card tender posted to the BANK, so a card paying for a coffee recorded money arriving that never arrived and never touched the card's balance. Loading now posts a liability, the tender names the card it is paying from, and the balance is moved by the database rather than by a screen. Take the card off the tender and the whole thing silently goes back to being wrong.",
      run: function (src) {
        var need = [
          ["loading a card posts", /sb\.rpc\("stored_value_load", \{/],
          ["a correction posts too", /sb\.rpc\("stored_value_adjust", \{ p_account: s\.id/],
          ["a wallet tender knows it needs a card", /function isCardMethod\(mm\) \{ return mm === "wallet" \|\| mm === "voucher"; \}/],
          ["and says so before the sale goes through", /pad\.ready = !t\.missing && !cp && t\.short <= 0\.005;/],
          ["the tender carries the card", /stored_value_account_id: isCardMethod\(r\.method\) \? \(r\.card \|\| null\) : null/],
          ["the balance is shown, never typed", /\{ label: "Balance", num: true, get: function \(s\) \{ return '<b>' \+ money\(s\.balance\) \+ '<\/b>'; \} \}/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        // the balance must not be an editable field on the card form, and the
        // screen must not claim the old record-only behaviour any more
        if (/id="sv-bal"/.test(src)) return bad("the card form still lets the balance be typed");
        if (/nothing is posted/i.test(src)) return bad("a screen still tells the user nothing is posted");
        return ok(need.length + " parts present: loading posts, the tender names its card, and the balance follows the movements");
      } },

    { name: "the rota checks who can actually work it",
      why: "77 rows of stated availability sat in the database and nothing read them, so a rota was built by somebody who could not see what people had already said: the shift went out, nobody turned up, and the manager found out on the morning. The problems are worked out in the database and shown on the rota as warnings, never refusals. Drop the call and the rota silently goes back to knowing nothing.",
      run: function (src) {
        var need = [
          ["the week planner asks about every cell", /sb\.rpc\("roster_problems", \{ p_company: S\.company\.id, p_from: days\[0\], p_to: days\[6\] \}\)/],
          ["and the planner is routed", /case "hr\.rosterweek": return renderRoster\(\);/],
          ["and shows it on the row", /\{ label: "Watch out", get: function \(r\) \{/],
          ["a shift can be handed over", /from\("shift_swaps"\)\.insert\(\{/],
          ["and the decision moves it in the database", /sb\.rpc\("shift_swap_decide", \{ p_swap: s\.id/],
          ["availability has its own screen", /case "hr\.avail": return renderList\(cfgPeopleAvailability\(\)\);/],
          ["so do the requests", /case "hr\.swaps": return renderList\(cfgShiftSwaps\(\)\);/],
          ["a course place can be invoiced", /case "rst\.bookings": return renderList\(cfgTrainingBookings\(\)\);/],
          ["exactly once", /from\("training_bookings"\)\.update\(\{ invoice_id: ins\.data\.id, amount: amt \}\)/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        // BOTH the list and the week planner have to ask. One of them reading the
        // problems and the other not is how a rota gets built blind on the screen
        // people actually use.
        var calls = (src.match(/sb\.rpc\("roster_problems",/g) || []).length;
        if (calls < 2) return bad("only " + calls + " place(s) read the problems; the rota list and the week planner both must");
        // the rota must warn, not refuse: nothing may block a save on a problem
        if (/_probs\.length\)\s*\{\s*toast/.test(src)) return bad("the rota refuses a shift over a warning, which takes the judgement away from the manager");
        return ok(need.length + " parts present: the rota reads availability, warns rather than refuses, and a swap really moves the shift");
      } },

    { name: "a pass is honoured by the till and counted by the database",
      why: "A plan could be configured - unlimited coffee, 2 a day, 40 a month - and the help page admitted the rest: the tills did not enforce it. So a shop took the money and then had nothing to ring the coffee up against, and the limit was a number in a table. The limits live in the database because a limit a screen enforces is a limit the next screen forgets, and the pass is spent when the sale goes through rather than when the cashier ticks the box, so an abandoned sale does not spend it.",
      run: function (src) {
        var need = [
          ["the till asks what the customer is entitled to", /sb\.rpc\("subscription_for", \{ p_company: S\.company\.id, p_partner: POS\.partner/],
          ["the pass takes one off the bill", /if \(POS\.usePass && passLine\) passDisc = Math\.min\(passLine\.price/],
          ["and only one", /return lines\.slice\(\)\.sort\(function \(a, b\) \{ return b\.price - a\.price; \}\)\[0\];/],
          ["it is spent on the sale, not on the tick", /var passUsed = POS\.usePass && t\.passDisc > 0 && POS\.pass && POS\.pass\.subscription;/],
          ["through the database", /sb\.rpc\("subscription_redeem", \{ p_subscription: POS\.pass\.subscription, p_order: oid/],
          ["billing is a posting, not a screen", /sb\.rpc\("subscription_bill", \{ p_company: S\.company\.id/],
          ["a pass can be cancelled with its reason", /sb\.rpc\("subscription_cancel", \{ p_subscription: s\.id/],
          ["and a standing order raises itself", /sb\.rpc\("standing_orders_raise", \{ p_company: S\.company\.id/],
          ["both have a screen", /case "gst\.passes": return renderList\(cfgSubscriptions\(\)\);/],
          ["and so do the standing orders", /case "rst\.standing": return renderList\(cfgStandingOrders\(\)\);/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        // the count must never be kept by the browser
        if (/redemptions_this_period:\s*\(?Number/.test(src)) return bad("a screen works out the period count instead of reading it");
        return ok(need.length + " parts present: the till offers it, the database counts it, and the billing posts");
      } },

    { name: "a record has a way in and a way out",
      why: "The last four tables with rows and no way to them: work done on a machine, a delivery zone, a franchise marketing levy and an aggregator dispute. Each is closed the same way, by giving the record an entry and an exit rather than a screen. The generic form grew one hook to do it - a child list it shows and does not own - because the alternative was four more screens, and a screen is how these became records nobody reads in the first place.",
      run: function (src) {
        var need = [
          ["the form can show records it does not own", /for \(var ci = 0; ci < \(spec\.children \|\| \[\]\)\.length; ci\+\+\) \{/],
          ["a maintenance schedule is closed by the work", /sb\.rpc\("maintenance_log_add", \{/],
          ["and shows what has been done to the machine", /\{ title: "What has been done to this machine", table: "maintenance_logs", fk: "schedule_id"/],
          ["a delivery takes its zone's fee", /if \(!row\.zone_id \|\| \(row\.fee != null && row\.fee !== ""\)\) return;/],
          ["a payout shows what is disputed", /\{ title: "What they are arguing about", table: "aggregator_disputes", fk: "payout_id"/],
          ["a dispute is raised in the database", /sb\.rpc\("aggregator_dispute_raise", \{ p_payout: p\.id/],
          ["and closed there", /sb\.rpc\("aggregator_dispute_close", \{/],
          ["the fund balance is worked out in the database", /sb\.rpc\("marketing_fund_balance", \{ p_company: S\.company\.id/],
          ["the service history has a screen", /case "ops\.maintlog": return renderList\(cfgMaintenanceLog\(\)\);/],
          ["so do the zones", /case "dlv\.zones": return renderList\(cfgDeliveryZones\(\)\);/],
          ["and the fund", /case "fr\.fund": return renderMarketingFund\(\);/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        // a child list is read-only on purpose: it must never write
        var block = src.slice(src.indexOf("spec.children || []"), src.indexOf("spec.children || []") + 1600);
        if (/\.insert\(|\.update\(|\.delete\(/.test(block)) return bad("the child list writes, which is not what a child list is for");
        return ok(need.length + " parts present, and the child list only reads");
      } },

    { name: "a receipt exists, and a statement can be sent",
      why: "Orbit could email an invoice and nothing else. A customer who paid had no receipt at all - the payment had a record, an Edit and a Reverse, and no piece of paper - and the statement of account printed but could not be sent. Both documents are now worked out in the database, so the screen, the printed page and the email are three renderings of one answer. The email body is built server-side on purpose: the browser posts ids, never HTML, or anyone who can reach the endpoint could send arbitrary mail from the company's verified domain. The preview is the real email fetched back from a dry run, so there is no second renderer to drift.",
      run: function (src) {
        var need = [
          ["the receipt document comes from the database", /sb\.rpc\("payment_receipt", \{ p_payment: paymentId \}\)/],
          ["a receipt is numbered, once", /sb\.rpc\("payment_receipt_issue", \{ p_payment: paymentId \}\)/],
          ["money received has a receipt to print", /id="pv-rcpt"/],
          ["and one to email", /id="pv-mail"/],
          ["the printed receipt is on the company letterhead", /return '<div class="pinv">' \+ pdocHead\("Receipt", p\.receipt_no \|\| ""\)/],
          ["a statement can be emailed", /id="rp-mail"/],
          ["the statement send names the contact, the period and the book", /payload: \{ kind: "statement", partner_id: partnerId, from: fromD \|\| null, to_date: toD \|\| null, book: \(S\.book && S\.book\.id\) \|\| null \}/],
          ["both go through one endpoint", /fetch\("\/api\/send-document", \{ method: "POST"/],
          ["the preview is the email itself, fetched back", /var j = await call\(\{ dry_run: true \}\);/],
          ["and is shown as the server rendered it", /if \(j && j\.html\) \{ fr\.srcdoc = j\.html; return; \}/],
          ["an address the company does not hold is no longer a dead end", /payload\.save_email = true;/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        // The browser must post ids and let the server render. If it ever posts a body,
        // the endpoint becomes a way to send any HTML from a verified domain.
        var i = src.indexOf("function openSendDocModal(spec)");
        if (i < 0) return bad("the send box is gone");
        var block = src.slice(i, i + 3200);
        if (/(^|[\s,{])html\s*:/m.test(block)) return bad("the send box posts HTML to the server, which it must never do");
        return ok(need.length + " parts present, and the browser posts ids rather than markup");
      } },

    { name: "a statement reads the same on the screen, on paper and in the email",
      why: "The statement exists three times over: the report on the screen, the sheet the printer gets, and the email the customer opens. They are only worth having if they agree. Two ways they did not. A title passed to the letterhead as an <h1> printed as its own tag, because buildPrintHeader escapes what it is given, as it must - the customer read a line of HTML at the top of their statement. And on one date the payment sorted above the invoice it settled, so the running balance dipped into a credit that never existed; that was fixed in partner_statement and the screen kept its own sort, which is exactly how two renderings drift. The screen also showed the journal's entry number where the customer needs the number printed on the paper in their hand.",
      run: function (src) {
        var need = [
          ["the statement's title is text", /pdocHead\("Statement of Account", (?:"As at " \+ )?pdocDate\(asAt\)\)/],
          ["a charge is read before the payment that settles it", /var xd = \(Number\(x\.debit\) \|\| 0\) > 0 \? 0 : 1, yd = \(Number\(y\.debit\) \|\| 0\) > 0 \? 0 : 1;/],
          ["the document column shows the number the customer holds", /stDocNo\(e\) \|\| e\.entry_number/],
          ["looked up from their invoices", /STMT_DOCNO\["i:" \+ iv\.id\] = iv\.number;/],
          ["and from the receipts issued to them", /STMT_DOCNO\["e:" \+ p\.entry_id\] = p\.receipt_no;/],
          ["the emailed statement reads the book the screen is on", /book: \(S\.book && S\.book\.id\) \|\| null/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        // the letterhead escapes its title, so markup handed to it prints as a tag
        var m = src.match(/pdocHead\(\s*['"]\s*</);
        if (m) return bad("a print title is passed as markup, which the letterhead escapes and prints literally");
        return ok(need.length + " parts present, and no print title is markup");
      } },


    { name: "a document can carry the paper it came from",
      why: "Every document in Orbit began as something on paper or in an email: the supplier's quotation, the bill as it arrived, the slip from the transfer, the delivery note the driver signed. Until this existed there was nowhere on those documents to keep it, so the record said 6,000 and the only evidence of why sat in somebody's downloads folder. The panel is easy to half-add, in two ways that both fail silently. A block rendered with no wireAttach is a dead upload button: the file dialog opens and nothing happens. And a form that lets a file be chosen before the record exists must flush the staging list when it saves, or the file is dropped without a word.",
      run: function (src) {
        var need = [
          ["an order keeps its own paperwork", /attachBlockHTML\(attEnt, id === "new" \? "" : id,/],
          ["under a key that keeps buying apart from selling", /var attEnt = isSale \? "sale_order" : "purchase_order";/],
          ["an invoice or a bill keeps the document behind it", /attachBlockHTML\("invoice", id === "new" \? "" : id,/],
          ["a payment keeps the proof the money moved", /attachBlockHTML\("payment", p\.id,/],
          ["a goods receipt keeps the delivery note", /attachBlockHTML\("stock_picking", id,/]
        ];
        var gone = need.filter(function (p) { return !p[1].test(src); }).map(function (p) { return p[0]; });
        if (gone.length) return bad("missing: " + gone.join(", "));
        // a panel nobody wired is an upload button that does nothing
        var dead = ["attEnt", '"invoice"', '"payment"', '"stock_picking"'].filter(function (e) { return src.indexOf("wireAttach(" + e + ")") < 0; });
        if (dead.length) return bad("a panel with no wireAttach, so the upload button does nothing, for: " + dead.join(", "));
        // a file chosen before the record exists is only kept if the save flushes it
        if (!/await mediaFlush\(attEnt, oid\);/.test(src)) return bad("an order saved for the first time drops the file that was chosen on it");
        if (!/await mediaFlush\("invoice", invId\);/.test(src)) return bad("an invoice saved for the first time drops the file that was chosen on it");
        return ok(need.length + " documents carry their source, each wired, and a first save keeps the file");
      } },

    { name: "an openings list keeps a mark used on several floors",
      why: "Marks repeat from floor to floor. The register matched on the mark alone, so an uploaded sheet lost every opening whose mark had already been seen, with only a passing message.",
      run: function (src) {
        var m = src.match(/function openingsToAdd\([\s\S]*?\n  \}/);
        if (!m) return bad("openingsToAdd not found");
        var add = Function(m[0] + "; return openingsToAdd;")();
        var rows = [["1", "1A"], ["2", "2A"], ["2", "2A"], ["3", "3A"]].map(function (x) { return { floor: x[0], apartment: x[1], label: "W01", code: "W01" }; });
        var have = [{ code: "W01", label: "W01", floor: "1", apartment: "1A", project_id: "p" }];
        var first = add(rows, have, "p");
        if (first.ins.length !== 3 || first.already !== 1) return bad("4 rows with 1 already listed should add 3, got " + first.ins.length);
        var all = have.concat(first.ins.map(function (r) { return Object.assign({ project_id: "p" }, r); })), codes = {};
        all.forEach(function (r) { codes[r.code] = 1; });
        if (Object.keys(codes).length !== 4) return bad("two openings share one QR code");
        if (add(rows, all, "p").ins.length) return bad("loading the same list twice adds openings twice");
        return ok("each row is one opening, with its own QR code, and a second load adds nothing");
      } },

    { name: "logging out on one device leaves the others signed in",
      why: "The auth library signs a person out everywhere unless told otherwise. A log out on the office PC threw the same person out on their phone, which read as Orbit forgetting them every few days.",
      run: function (src) {
        var calls = src.match(/auth\.signOut\([^)]*\)/g) || [];
        var bare = calls.filter(function (c) { return !/scope: "(local|global)"/.test(c); });
        if (bare.length) return bad("a sign-out with no scope ends every device's session: " + bare.join(", "));
        if (!/async function signOut\(\) \{[^\n]*signOut\(\{ scope: "local" \}\)/.test(src)) return bad("Log out must end this device's session only");
        if (calls.filter(function (c) { return /global/.test(c); }).length !== 1) return bad("only Log out of all devices may end every session");
        return ok("Log out is this device only; all devices is its own menu entry");
      } },

    { name: "every list and table can be sorted",
      why: "Sorting sat behind a menu that showed on hover only, so a phone had none, and about 80 hand-drawn tables had none at all.",
      run: function (src) {
        if (!/id="o-sortbtn"/.test(src) || !/getElementById\("o-sortbtn"\)\.onclick/.test(src)) return bad("the list toolbar lost its Sort button, the only way to sort cards on a phone");
        if (!/data-hs="' \+ i \+ '"/.test(src)) return bad("a list heading no longer sorts when clicked");
        if (!/_tsWatch\.observe\(document\.documentElement/.test(src)) return bad("tables outside the list engine are no longer given sortable headings");
        // tables being typed into are saved in the order of their rows, so they must stay out
        if (fnBody(src, "tsEquip").indexOf('querySelector("input,select,textarea,[contenteditable]")') < 0) return bad("a table being edited could be re-ordered, and saved in that order");
        var keys = uniq(all(src, /pickHTML\("(\w+)"/g)), lost = keys.filter(function (k) { return src.indexOf('"' + k + '", ') < 0 || !new RegExp('wirePick\\([^;]*"' + k + '"').test(src) || !new RegExp('pickRows\\("' + k + '"').test(src); });
        if (lost.length) return bad("a Sort picker that sorts nothing: " + lost.join(", "));
        return ok(keys.length + " card screens with a Sort picker, and every table by its headings");
      } },

    { name: "a new company can be saved",
      why: "The save asked for the new row back, which the read rule on companies refuses inside the insert, so nobody could create a company, not even the owner.",
      run: function (src) {
        if (/from\("companies"\)\.insert\([^)]*\)\.select/.test(src)) return bad("the insert into companies asks for the row back, so the database refuses it");
        if (!/row\.id = uuid4\(\);\s*var ins = await sb\.from\("companies"\)\.insert\(row\);/.test(src)) return bad("the new company is not saved under an id made in the app");
        return ok("the id is made in the app and the row is not asked back");
      } },

    { name: "a raise is a dated change, made by the database",
      why: "A raise used to mean typing over the wage, which rewrote the terms behind payslips already paid, or expiring one contract and creating another by hand. pay_change (328) ends the old terms the day before and starts a copy, in one step.",
      run: function (src) {
        return /sb\.rpc\("pay_change", \{ p_contract: c\.id, p_from: d/.test(src) ? ok("the pay changes from a day, in the database") : bad("Change the pay no longer goes through pay_change");
      } },
    { name: "pay is posted and paid by the database, for the whole period",
      why: "Advances and payments used to be typed on the payslip and wrote nothing, so the accounts never showed the money that left. pay_run_post and pay_run_paid (329) do the entry and the payslip together, and the days are closed first.",
      run: function (src) {
        if (!/sb\.rpc\("pay_run_post", \{ p_run: id \}\)/.test(src)) return bad("a pay period is not posted through pay_run_post");
        if (!/sb\.rpc\("pay_run_paid"/.test(src)) return bad("payments are not recorded through pay_run_paid");
        if (!/sb\.rpc\("pay_run_attendance", \{ p_run: id, p_close: true \}\)/.test(src)) return bad("the days are not closed before the pay is posted");
        return /from\("hr_payslips"\)\.update\(\{[^}]*\b(advance|paid):/.test(src) ? bad("an advance or a payment is typed on a payslip again") : ok("posting and paying go through the database");
      } },
    { name: "project hours of the day stay apart from pay",
      why: "Kevin asked for the daily project hours of office people with no link to payroll: they are timesheets, and the pay code must never read them.",
      run: function (src) {
        if (!/sb\.rpc\("time_day_save"/.test(src)) return bad("the day is not saved through time_day_save");
        var i = src.indexOf("async function payRunBuild("), j = src.indexOf("var RUN_STEPS"), pay = src.slice(i, j) + src.slice(src.indexOf("// [pay-time:start]"), src.indexOf("// [pay-time:end]"));
        return i < 0 || j < i ? bad("the pay run code moved: point this check at it") : /timesheets|time_day|time_cost/.test(pay) ? bad("pay reads the project hours") : ok("pay does not read project hours");
      } },
    { name: "an agency bill comes only from its closed hours",
      why: "An agency's invoice used to be typed as a bill with nothing to compare it with. The database makes the bill from a closed sheet and asks for a reason when the two differ.",
      run: function (src) {
        var i = src.indexOf("async function renderAgencySheet("), body = i < 0 ? "" : src.slice(i, i + 14000);
        return !/sb\.rpc\("agency_sheet_bill"/.test(body) ? bad("the bill is not made by agency_sheet_bill")
          : /from\("invoices"\)/.test(body) ? bad("the screen writes the bill itself") : ok("made by the database from the closed sheet");
      } },
    { name: "a service provider is paid from the contract, never by payroll",
      why: "Somebody on a service contract who still gets a payslip is paid twice, and the bill for their work is somebody's pay. The database makes the bill against the period; the pay run leaves the person out.",
      run: function (src) {
        var i = src.indexOf("// ============================ SERVICE PROVIDERS (335)"), j = src.indexOf("// ============================ AGENCY WORKERS (331)"), body = i < 0 ? "" : src.slice(i, j);
        return !/sb\.rpc\("service_period_bill"/.test(body) ? bad("the bill is not made by service_period_bill")
          : /from\("(invoices|payments|service_\w+)"\)/.test(body) ? bad("the screen writes or reads the money itself")
          : !/worker_type === "provider" && !cts\.some/.test(src) ? bad("the pay run asks to pay a service provider")
          : /\bmonthly\b|per month|a month/i.test(body.replace(/\/\/.*/g, "")) ? bad("a fee is described by the month") : ok("made by the database against the period");
      } },
    { name: "a country rule acts on pay only through its switch",
      why: "Social security and tax rates come from public guides until an accountant confirms them. The app may read only the rules that are on, must stop when it cannot read them, and may not switch one on by itself.",
      run: function (src) {
        var i = src.indexOf("async function payRules("), f = i < 0 ? "" : src.slice(i, i + 900);
        return !/\.eq\("is_on", true\)/.test(f) ? bad("payRules reads rules that are off") : !/throw new Error/.test(f) ? bad("pay goes on when the rules cannot be read")
          : /from\("pay_rules"\)\.(insert|update|upsert|delete)/.test(src) ? bad("a rule is written around pay_rule_save and pay_rule_switch") : ok("only confirmed rules reach a payslip");
      } },
    { name: "attendance is one record per person per day",
      why: "The Attendances screen, payroll and the tip pool each read hr_attendances, a table nothing ever filled, while the clock wrote hr_time_days: the screen was empty with thousands of punches in the database. Everything reads and writes hr_time_days now.",
      run: function (src) {
        return /from\("hr_attendances"\)/.test(src) ? bad("something reads or writes hr_attendances again: use hr_time_days")
          : /case "hr\.att": return renderAttendance\(\)/.test(src) ? ok("one attendance record") : bad("the Attendance screen is not the one that reads hr_time_days");
      } },
    { name: "a payslip is posted by the database in one step",
      why: "The app posted the entry first and ignored the refusal that came after, so a salary was in the ledger while its payslip stayed a draft, and could be posted twice.",
      run: function (src) {
        if (!/sb\.rpc\("payslip_post"/.test(src)) return bad("payslips are not posted through payslip_post");
        if (/source_type: "payslip"/.test(src)) return bad("the app writes a payslip's journal entry itself");
        return ok("payslip_post writes, posts and confirms together");
      } },

    { name: "no em dash",
      why: "A standing house rule for all Orbit copy.",
      run: function (src, css, help) {
        // the character itself, and the entity or escape that draws the same thing on screen,
        // in the app and in every screen help file
        var text = src + "\n" + Object.keys(help || {}).map(function (k) { return help[k]; }).join("\n");
        var n = (text.match(/—|&mdash;|&#8212;|\\u2014/g) || []).length;
        return n ? bad(n + " em dash(es) present, as the character, &mdash; or &#8212;") : ok("none, as a character or an entity");
      } }
  ];

  function run(src, css, help) {
    return checks.map(function (c) {
      var r;
      try { r = c.run(src, css, help); } catch (e) { r = bad("check threw: " + e.message); }
      return { name: c.name, why: c.why, ok: r.ok, detail: r.detail };
    });
  }

  return { checks: checks, run: run };
});
