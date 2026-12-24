# Orbit tests

Orbit is one large IIFE with no build step, no module system and no npm
dependencies. That is a deliberate choice, but it means there is nothing to
`import` and unit-test in the usual way. So the suite tests what has actually
broken here: structure, wiring and behaviour of the shared layers.

Nothing in this folder requires an install step.

## 1. Structural checks - run on every push

```bash
node --test tests/
```

Reads `js/app.js` and asserts invariants. No network, no secrets, no database,
finishes in seconds. Runs in CI via `.github/workflows/ci.yml`.

Every check exists because of a real bug:

| Check | The bug it prevents |
|---|---|
| app.js parses | A double-quoted string closed with a single quote shipped a blank app. |
| every icon name exists | `hSvg` falls back to a grey dot for an unknown name, so a typo never errors. |
| every menu action is routed | A menu entry pointing at a removed screen is a dead button. |
| no duplicate route labels | A second `case` for one action silently shadows the first. |
| no manual chapter is orphaned | Property had a full chapter no user could open, because `APP_HELP` had no entry. |
| every screen grid belongs to a chapter | `MAN_MAPS` is attached by key; a mismatch renders nothing. |
| every tutorial has a chapter and routed steps | Dead back-link, or a step that opens nothing. |
| every image has alt text | An `<img>` with no `alt` is announced as its filename. |
| the accessibility layer is wired | If the onclick interceptor is removed, 1,000 controls silently become mouse-only and nothing else fails. |
| the allowed-networks rule belongs to the database | An address rule enforced in app.js is advice, and a screen showing an address fetched in the browser instead of the one the database sees lets somebody arm the rule against the wrong address. |
| every list and table can be sorted | Sorting sat behind a menu shown on hover only, so a phone had none, and about 80 hand-drawn tables had none at all. |
| no em dash | House style. |

**The suite also tests the tests.** Each check is re-run against deliberately
broken source and must fail. Two checks were written wrong the first time and
only that caught it: one compared app keys to chapter keys when the real bug was
`plot` -> `property`, and one had a mutation that changed nothing so the check
was never exercised. A check that has never failed has not been verified.

## 2. Accessibility layer - browser

Open `tests/a11y.html` over http (not `file://`). It stubs the Supabase client,
loads the real `js/app.js`, and drives the accessibility layer: a plain div given
an `onclick` must become a keyboard-operable button, Enter and Space must
activate it, a real `<button>` must be left alone, typing inside a promoted
container must not be hijacked, and a modal must get a dialog role and close on
Escape.

Not in CI, because it needs a DOM. The static "accessibility layer is wired"
check guards against deletion; this page proves it behaves.

`tests/browser.html` runs the structural checks in a browser too, for when Node
is not installed locally. It also reads the mutations out of `static.test.js` and
shows that every check fails on its broken source, so "tests the tests" works
without Node as well.

## 2a. Rich text on a document - browser

`tests/richtext.html` drives the terms sanitiser directly, through the test seam
`window.__rt`, because "does it actually drop a script tag" is not a question the
source text can answer. It asserts what must never get through (a script, a style
sheet, an event handler, an image, an svg, a `javascript:` or `data:` link, a
made-up indent class), what must arrive intact out of Odoo or Word (the span and
font wrappers unwrapped, the payment schedule as a table with a header row, a
`colspan` within range, the indents), and that the plain text every note held
before still reads the same.

`tests/richtext-import.html` is the agreement test for the import.
`supabase/244-odoo-terms-as-rich-text.sql` was written by
`supabase/odoo-notes-to-rich-text.pl`, which had to reimplement the
sanitiser's rules because there is no DOM in perl, and two implementations of one
set of rules are two sets of rules unless something checks. The page reads every
literal back out of that SQL, puts it through the app's own sanitiser, and
requires it back unchanged. Run it before running the migration: 27 of 27.

## 2b. Screen smoke test - browser

Serve the repo root over http and open `tests/smoke.html`, for example
`http://127.0.0.1:8871/tests/smoke.html`. It needs no database and sends nothing
anywhere.

What it does:

1. Loads `tests/smoke-frame.html` in an iframe: `css/app.css`, then
   `tests/smoke-stub.js`, then the real `js/app.js`. The stub replaces the
   Supabase client with a chainable query builder whose awaited result is
   `{data: [], error: null, count: 0}` (`single()`/`maybeSingle()` give
   `{data: null, error: null}`), plus auth, rpc, storage, functions and channel
   stubs. A few tables and rpcs return a fake owner, organisation and company so
   boot reaches the signed-in home screen. Every other request is answered
   locally and listed in `__smokeReport.blocked`, and a Content-Security-Policy
   blocks anything the stub missed. `alert`, `confirm`, `prompt`, `print` and
   `window.open` are stubbed so nothing waits for a click.
2. A **self-check** makes the frame throw, reject a promise and console.error
   once each. If any of the three is not caught the run stops, because a pass
   would then mean nothing.
3. Opens every action in every app's menus (help chapters, tutorials and each
   app's Help page included), then clicks the screen's New button if it has one
   (`#o-new`, or a button whose label starts with "New").
4. A step fails on any exception, unhandled promise rejection or console.error
   raised while it ran. The table shows the route, what opened, the first error
   and the first stack line inside `js/app.js`; "Distinct crashes" groups them.

The app exposes one test hook for this, and only when the page sets
`window.__ORBIT_SMOKE__ = true` before `app.js` loads:
`window.__orbitSmoke = { go, home, S, apps }`. Without that flag nothing is
exposed.

Options: `?only=inv.out,po.list` runs just those routes, `?new=0` skips New
forms, `?quiet=150&cap=3000` sets how long a screen must be still (and the most
it may take). `window.__smokeReport` holds the whole result as data once
`done` is true.

Not in CI: it needs a real browser. It proves every screen renders against an
empty company without crashing; it does not click Save, and a screen that only
breaks with real rows is not covered.

Its first run found the Consolidation report crashing for everyone:
`renderConsolidation` declared `var grp` for the selected group and a nested
`function grp()` for section totals, and the var replaced the function, so
`grp("income", true)` threw. The function is now `secTotal`. Two other failures
on that run were the harness's fault (an insert answered with no row), so the
stub now returns inserted rows with ids, as the database does.

Last run: 513 of 513 passed (boot, self-check, 341 menu routes, 170 New forms).

## 3. Live audit - deliberate, not on push

```bash
SUPABASE_PROJECT_REF=xxxx \
SUPABASE_PAT=sbp_... \
PILOT_COMPANY_ID=<a real company uuid> \
bash tests/live-audit.sh
```

Creates two throwaway tenants and two auth users in the target project, signs in
as one, and tries to break into the other: cross-tenant reads and writes,
privilege escalation into another org, self-promotion to platform admin, and the
secrets tables. It also probes the real pilot company read-only, because that is
the case that actually matters. Then it deletes everything and verifies nothing
was left behind.

It finishes with read-only invariants over the whole database: RLS enabled on
every table, every `SECURITY DEFINER` function pinning `search_path`, no policy
that is unconditionally `true`, `platform_admins` not writable through the API,
and every posted journal entry balancing.

Exit code is the number of failures.

Two things worth knowing:

- The password grant is refused with `captcha_failed` because the project has
  hCaptcha enabled, so the session is minted through the admin magic-link path.
  The resulting JWT is an ordinary user session. **The captcha is
  anti-automation only and provides no authorization protection.**
- A probe "passes" when the request is refused *or* returns an empty array. RLS
  usually filters rather than erroring, so a 200 with `[]` is a successful
  denial. Always keep the control probe that proves the attacker can read its
  own data, or a broken token makes everything pass.

Last full run: 31/31, teardown clean.

## 4. Dead-schema sweep - deliberate, read-only

```bash
powershell -NoProfile -ExecutionPolicy Bypass -File tests\dead-schema.ps1
```

Answers one question with evidence instead of memory: **which tables can
nothing in the product reach?** It checks every table in `public` against the
table names `js/app.js` quotes, every database function body and view
definition, and the Cloudflare functions and the website worker.

A table with rows in it that no screen can show and nothing can write is the
most expensive kind of gap, because it looks finished from the inside: the
schema is there, the help page describes it, and a demo never touches it. The
first run, on 11 October 2026, found **36**; it is now **15**, and every one of
those is empty except `site_content`, which holds two rows left over from the old
spacework.ai site editor and belongs to nothing in Orbit. The work that closed
the others is in migrations 229 to 241.

The second list it prints, "the app cannot reach it but SQL or the edge does",
is the normal shape for a table only a posting function touches. It is not a
gap.

Run it after any build that was meant to close one, and before saying a module
is finished.
