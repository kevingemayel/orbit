/* Orbit application form: renders a company's job application form (set up in
 * Orbit > Recruitment > Application forms) on any website, and sends the answers
 * and CV straight into Orbit's Applicants list.
 *
 *   <div data-orbit-apply data-company="<company id>" data-form="apply"></div>
 *   <script src="https://orbit.spacework.ai/js/orbit-apply.js" defer></script>
 *
 * Optional attributes on the div:
 *   data-unstyled          use the host site's CSS only (no built-in styles)
 *   data-hide-title        do not print the form title (the page has its own)
 *   data-class-grid / -field / -full / -button / -button-back / -alert-ok / -alert-err
 *                          extra classes so the form picks up the site's own look
 *   data-one-page          show every section at once (default: one page per section,
 *                          and the next page opens only once this one is complete)
 *   data-no-autosave       do not keep unsent answers on this device
 * Answers are kept in this browser's storage as they are typed (never the CV), so an
 * applicant who leaves the page finds them again; they are deleted once the form is sent.
 * Only public, anonymous calls: the published form, file uploads into a one-time
 * folder, and one submit. Nothing else in Orbit is reachable from here.
 */
(function () {
  "use strict";
  var SB = "https://hlkwzbkgkwywomuvilwe.supabase.co";
  var KEY = "sb_publishable_lp-wGR9RM2Ws-BvA-Z5XpQ_F_YZk1SW";
  // where this script was loaded from; the country, state and city lists sit beside it in /geo
  var BASE = ((document.currentScript && document.currentScript.src) || "https://orbit.spacework.ai/js/orbit-apply.js").replace(/\/js\/[^\/]*$/, "");
  var GEO = {};
  function geo(name) { return GEO[name] || (GEO[name] = fetch(BASE + "/geo/" + name + ".json").then(function (r) { if (!r.ok) throw new Error("geo"); return r.json(); }).catch(function (e) { delete GEO[name]; throw e; })); }
  var ADDR_CSS = ".oa-addr{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:8px}.oa-addr>*{min-width:0;width:100%;box-sizing:border-box}.oa-addr>[hidden]{display:none}@media(max-width:560px){.oa-addr{grid-template-columns:1fr}}";
  // a phone answer is three boxes in a row: country code, area code, number
  // (boxes may shrink, so the row never pushes a phone screen wider than itself)
  var TEL_CSS = ".oa-q{min-width:0}.oa-tel{display:flex;gap:8px;align-items:stretch;max-width:34em;min-width:0}.oa-tel>*{min-width:0}.oa-tel .oa-cc{flex:0 1 10.5em;width:auto}.oa-tel .oa-area{flex:0 1 5.5em;width:auto}.oa-tel .oa-num{flex:1 1 6em;width:auto}";
  // a photo question (capture) on a computer: the camera shows in the page and one press takes the picture
  var CAM_CSS = ".oa-cam{display:flex;flex-direction:column;gap:8px;max-width:22em;margin-top:8px}.oa-cam video,.oa-cam img{width:100%;border-radius:6px;background:#111}.oa-cam-row{display:flex;gap:8px;flex-wrap:wrap}" +
    ".oa-cam-btn{padding:8px 14px;border:1px solid currentColor;border-radius:6px;background:transparent;color:inherit;font:inherit;cursor:pointer}";
  // country calling codes offered in the first box; the form's question can set its own default with country_code
  var CC = [["+961", "Lebanon"], ["+971", "UAE"], ["+966", "Saudi Arabia"], ["+974", "Qatar"], ["+965", "Kuwait"], ["+968", "Oman"], ["+973", "Bahrain"],
    ["+962", "Jordan"], ["+963", "Syria"], ["+964", "Iraq"], ["+20", "Egypt"], ["+90", "Turkey"], ["+357", "Cyprus"], ["+33", "France"], ["+49", "Germany"],
    ["+39", "Italy"], ["+34", "Spain"], ["+44", "United Kingdom"], ["+1", "USA / Canada"], ["+61", "Australia"], ["+229", "Benin"], ["+237", "Cameroon"],
    ["+225", "Ivory Coast"], ["+221", "Senegal"], ["+234", "Nigeria"], ["+243", "DR Congo"], ["+241", "Gabon"], ["+228", "Togo"], ["+233", "Ghana"],
    ["+91", "India"], ["+92", "Pakistan"], ["+63", "Philippines"], ["+94", "Sri Lanka"], ["+880", "Bangladesh"], ["+7", "Russia"], ["+86", "China"]];
  // page buttons and the saved-answers note; kept even when the host site styles the rest
  var NAV_CSS = ".oa-nav{display:flex;flex-wrap:wrap;gap:12px;align-items:center;margin-top:22px}.oa-nav .oa-btn{margin-top:0}" +
    ".oa-back{background:transparent!important;color:inherit!important;border:1px solid currentColor!important}" +
    ".oa-step{margin:0 0 4px;font-size:.9em;opacity:.75}" +
    ".oa-page>.oa-secw:first-child .oa-sec{margin-top:12px}";
  var CSS = ".oa [hidden]{display:none!important}.oa{font:inherit;color:inherit}.oa *{box-sizing:border-box}.oa-intro{margin:0 0 18px;white-space:pre-line}" +
    ".oa-sec{margin:28px 0 6px;font-size:1.15em;font-weight:700}.oa-sec-h{margin:0 0 12px;opacity:.75;white-space:pre-line}" +
    ".oa-grid{display:grid;grid-template-columns:1fr;gap:18px}.oa-q{display:flex;flex-direction:column;gap:6px}" +
    ".oa-l{font-weight:600}.oa-req{color:#c0392b;margin-left:2px}.oa-h{font-size:.9em;opacity:.7;white-space:pre-line}" +
    ".oa input[type=text],.oa input[type=email],.oa input[type=tel],.oa input[type=number],.oa input[type=date],.oa select,.oa textarea{width:100%;padding:10px 12px;border:1px solid #c9c9c9;border-radius:6px;font:inherit;background:#fff;color:inherit}" +
    ".oa textarea{min-height:110px;resize:vertical}.oa-opts{display:flex;flex-direction:column;gap:8px}.oa-opt{display:flex;gap:10px;align-items:flex-start;font-weight:400;cursor:pointer}" +
    ".oa-opt input{margin-top:3px;flex:none;width:18px;height:18px}.oa-other{margin-left:28px;max-width:420px}" +
    ".oa-stars{display:flex;gap:4px}.oa-stars label{cursor:pointer;font-size:26px;line-height:1;color:#c9c9c9}.oa-stars label.on{color:#f5a623}.oa-stars input{position:absolute;opacity:0;width:1px;height:1px}" +
    ".oa-err{color:#c0392b;font-size:.9em}.oa-q.bad input,.oa-q.bad select,.oa-q.bad textarea{border-color:#c0392b}" +
    ".oa-btn{margin-top:22px;padding:12px 22px;border:0;border-radius:6px;background:#1e1c1d;color:#fff;font:inherit;font-weight:600;cursor:pointer}.oa-btn[disabled]{opacity:.6;cursor:wait}" +
    ".oa-alert{padding:14px 16px;border-radius:6px;margin:14px 0}.oa-ok{background:#e8f6ee;color:#14532d}.oa-no{background:#fdecea;color:#7f1d1d}" +
    ".oa-hp{position:absolute!important;left:-9999px!important;width:1px;height:1px;overflow:hidden}" +
    ".oa input:focus-visible,.oa select:focus-visible,.oa textarea:focus-visible,.oa-btn:focus-visible{outline:2px solid #2f6bff;outline-offset:2px}" + TEL_CSS + NAV_CSS + CAM_CSS + ADDR_CSS;

  function esc(s) { return String(s == null ? "" : s).replace(/[&<>"']/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]; }); }
  function rpc(fn, body) {
    return fetch(SB + "/rest/v1/rpc/" + fn, { method: "POST", headers: { apikey: KEY, "Content-Type": "application/json" }, body: JSON.stringify(body) })
      .then(function (r) { return r.json().then(function (j) { if (!r.ok) throw j; return j; }); });
  }
  function safeName(n) {
    var m = /^(.*?)(\.[A-Za-z0-9]{1,8})?$/.exec(String(n || "file")), base = (m[1] || "file").normalize("NFKD").replace(/[^\w.-]+/g, "_").replace(/_+/g, "_").slice(0, 80);
    return (base || "file") + (m[2] || "").toLowerCase();
  }
  function upload(path, file) {
    return fetch(SB + "/storage/v1/object/attachments/" + path.split("/").map(encodeURIComponent).join("/"), {
      method: "POST", headers: { apikey: KEY, "Content-Type": file.type || "application/octet-stream", "x-upsert": "false" }, body: file
    }).then(function (r) {
      if (r.ok) return;
      // the same file sent again (a retry after a dropped connection) is already there: that is fine
      return r.text().then(function (t) {
        if ((r.status === 400 || r.status === 409) && /duplicate|already exists/i.test(t)) return;
        throw { msg: "Your file could not be uploaded. Please check your connection and press Submit again." };
      });
    }, function () { throw { msg: "We could not reach our server. Please check your connection and press Submit again. Your answers are kept." }; });
  }

  // a photo straight from a phone is 2 to 5 MB and is shown the size of a passport photo:
  // send it at 1600px. Anything else (a CV, a small picture, one that cannot be read) goes as it is.
  function lighter(file) {
    if (file.type !== "image/jpeg" || file.size < 600000) return Promise.resolve(file);
    return new Promise(function (ok) {
      var img = new Image(), url = URL.createObjectURL(file);
      img.onerror = function () { URL.revokeObjectURL(url); ok(file); };
      img.onload = function () {
        try {
          var k = Math.min(1, 1600 / Math.max(img.naturalWidth, img.naturalHeight)), c = document.createElement("canvas");
          c.width = Math.max(1, Math.round(img.naturalWidth * k)); c.height = Math.max(1, Math.round(img.naturalHeight * k));
          c.getContext("2d").drawImage(img, 0, 0, c.width, c.height);
          c.toBlob(function (b) { URL.revokeObjectURL(url); ok(b && b.size < file.size ? b : file); }, "image/jpeg", 0.85);
        } catch (e) { URL.revokeObjectURL(url); ok(file); }
      };
      img.src = url;
    });
  }

  function mount(el) {
    if (el.getAttribute("data-oa-on")) return; el.setAttribute("data-oa-on", "1");
    var company = el.getAttribute("data-company"), key = el.getAttribute("data-form") || "apply";
    var cls = function (k) { return el.getAttribute("data-class-" + k) || ""; };
    var unstyled = el.hasAttribute("data-unstyled"), sid = unstyled ? "oa-css-min" : "oa-css";
    if (!document.getElementById(sid)) {
      // unstyled still needs hidden questions to stay hidden and the spam trap off screen
      var st = document.createElement("style"); st.id = sid;
      st.textContent = unstyled ? ".oa [hidden]{display:none!important}.oa-hp{position:absolute!important;left:-9999px!important;width:1px;height:1px;overflow:hidden}" + TEL_CSS + NAV_CSS + CAM_CSS + ADDR_CSS : CSS;
      document.head.appendChild(st);
    }
    el.innerHTML = '<p class="oa-load" role="status">Loading the application form...</p>';
    rpc("applicant_form_public", { p_company: company, p_key: key }).then(function (f) {
      if (!f || !f.ok) { el.innerHTML = '<div class="oa-alert oa-no ' + cls("alert-err") + '" role="alert">' + esc((f && f.error) || "This form is not available.") + '</div>'; return; }
      render(el, f, company, key, cls);
    }).catch(function () { el.innerHTML = '<div class="oa-alert oa-no ' + cls("alert-err") + '" role="alert">The application form could not load. Please refresh the page.</div>'; });
  }

  function render(el, f, company, key, cls) {
    var qs = (f.questions || []).filter(function (q) { return q && !q.retired; }), uid = "oa" + Math.random().toString(36).slice(2, 7);
    var h = '<form class="oa" novalidate>' + (el.hasAttribute("data-hide-title") ? "" : '<h2 class="oa-title">' + esc(f.title) + '</h2>') +
      (f.intro ? '<p class="oa-intro">' + esc(f.intro) + '</p>' : "") +
      '<div class="oa-hp" aria-hidden="true"><label>Leave this empty<input type="text" name="oa_hp" tabindex="-1" autocomplete="off"></label></div>';
    var paged = !el.hasAttribute("data-one-page") && qs.some(function (q) { return q.type === "section"; });
    var pageOf = {}, pg = 0, pgUsed = false;
    h += '<p class="oa-step" aria-live="polite"' + (paged ? "" : " hidden") + '></p><div class="oa-page" data-page="0">';
    var open = false;
    function openGrid() { if (!open) { h += '<div class="oa-grid ' + cls("grid") + '">'; open = true; } }
    function closeGrid() { if (open) { h += '</div>'; open = false; } }
    qs.forEach(function (q) {
      var id = uid + "-" + q.id, req = !!q.required, hid = q.help ? ' aria-describedby="' + id + '-h"' : "";
      if (q.type === "section" && paged && pgUsed) { closeGrid(); pg++; h += '</div><div class="oa-page" data-page="' + pg + '">'; }
      pageOf[q.id] = pg; pgUsed = true;
      if (q.type === "section") { closeGrid(); h += '<div class="oa-secw" data-q="' + esc(q.id) + '"><h3 class="oa-sec">' + esc(q.label) + '</h3>' + (q.help ? '<p class="oa-sec-h">' + esc(q.help) + '</p>' : "") + '</div>'; return; }
      openGrid();
      var wide = /^(textarea|choice|multi|file|rating|phone|address)$/.test(q.type) || q.wide;
      var lab = '<span class="oa-l">' + esc(q.label) + (req ? '<span class="oa-req" aria-hidden="true">*</span>' : "") + '</span>';
      var help = q.help ? '<span class="oa-h" id="' + id + '-h">' + esc(q.help) + '</span>' : "";
      var ctl = "", ra = req ? " required aria-required=\"true\"" : "";
      var t = q.type || "text";
      if (t === "textarea") ctl = '<textarea id="' + id + '" name="' + esc(q.id) + '"' + ra + hid + ' maxlength="8000"></textarea>';
      else if (t === "dropdown") ctl = '<select id="' + id + '" name="' + esc(q.id) + '"' + ra + hid + '><option value="">Select...</option>' + (q.options || []).map(function (o) { return '<option>' + esc(o) + '</option>'; }).join("") + (q.other ? '<option value="__other">Other</option>' : "") + '</select>' +
        (q.other ? '<input type="text" class="oa-other" data-other="' + esc(q.id) + '" aria-label="Other: ' + esc(q.label) + '" placeholder="Please specify" hidden maxlength="300">' : "");
      else if (t === "choice" || t === "multi") {
        var it = t === "choice" ? "radio" : "checkbox";
        ctl = '<div class="oa-opts" role="' + (t === "choice" ? "radiogroup" : "group") + '" aria-labelledby="' + id + '-l"' + hid + '>' + (q.options || []).map(function (o, i) {
          return '<label class="oa-opt"><input type="' + it + '" name="' + esc(q.id) + '" value="' + esc(o) + '"> <span>' + esc(o) + '</span></label>';
        }).join("") + (q.other ? '<label class="oa-opt"><input type="' + it + '" name="' + esc(q.id) + '" value="__other"> <span>Other</span></label><input type="text" class="oa-other" data-other="' + esc(q.id) + '" aria-label="Other: ' + esc(q.label) + '" placeholder="Please specify" hidden maxlength="300">' : "") + '</div>';
      } else if (t === "rating") {
        var n = q.max || 5; ctl = '<div class="oa-stars" role="radiogroup" aria-labelledby="' + id + '-l">';
        for (var i = 1; i <= n; i++) ctl += '<label title="' + i + '"><input type="radio" name="' + esc(q.id) + '" value="' + i + '"><span aria-hidden="true">&#9733;</span><span style="position:absolute;left:-9999px">' + i + ' of ' + n + '</span></label>';
        ctl += '</div>';
      } else if (t === "file") {
        var acc = (q.accept || "pdf,doc,docx").split(",").map(function (x) { return "." + x.trim().toLowerCase(); }).join(",");
        // capture: a phone opens its front camera at once; a computer gets a Use my camera button below
        ctl = '<input type="file" id="' + id + '" name="' + esc(q.id) + '" accept="' + esc(acc) + '"' + (q.capture ? ' capture="user"' : "") + ((q.max_files || 1) > 1 ? " multiple" : "") + ra + hid + '>' +
          (q.capture ? '<div class="oa-cam" data-cam="' + esc(q.id) + '"><div class="oa-cam-row"><button type="button" class="oa-cam-btn oa-cam-on">Use my camera</button></div></div>' : "");
        if (!q.help) help = '<span class="oa-h" id="' + id + '-h">' + esc((q.accept || "pdf,doc,docx").toUpperCase().replace(/,/g, ", ")) + ', up to ' + (q.max_mb || 10) + ' MB</span>';
      } else if (t === "address") {
        // country, then its states, then the state's cities (type to search, or type a place that is not listed), then street, building and floor
        var nm = esc(q.id);
        ctl = '<div class="oa-addr" role="group" aria-labelledby="' + id + '-l"' + hid + ' data-addr="' + nm + '" data-country="' + esc(String(q.country || "").toUpperCase()) + '">' +
          '<select id="' + id + '" name="' + nm + '__country" aria-label="Country" autocomplete="country"' + ra + '><option value="">Country...</option></select>' +
          '<select name="' + nm + '__state" aria-label="State, province or governorate"' + ra + ' disabled><option value="">State...</option></select>' +
          // a country whose lists have districts (Lebanon: Matn, Keserwan, Koura...) asks for the district too
          '<select name="' + nm + '__district" aria-label="District" disabled hidden><option value="">District...</option></select>' +
          '<input type="text" name="' + nm + '__city" aria-label="City or town" placeholder="City or town" list="' + id + '-cities" maxlength="200" autocomplete="off"' + ra + ' disabled><datalist id="' + id + '-cities"></datalist>' +
          '<input type="text" name="' + nm + '__street" aria-label="Street" placeholder="Street" maxlength="200" autocomplete="address-line1">' +
          '<input type="text" name="' + nm + '__building" aria-label="Building" placeholder="Building" maxlength="200" autocomplete="off">' +
          '<input type="text" name="' + nm + '__floor" aria-label="Floor" placeholder="Floor" maxlength="50" autocomplete="off">' +
          '</div>';
      } else if (t === "phone") {
        // grey examples in each box; the label points at the area code, the other two carry their own names
        var dcc = q.country_code || "+961", list = CC.some(function (c) { return c[0] === dcc; }) ? CC : [[dcc, ""]].concat(CC);
        ctl = '<div class="oa-tel" role="group" aria-labelledby="' + id + '-l"' + hid + '>' +
          '<select class="oa-cc" name="' + esc(q.id) + '__cc" aria-label="Country code" autocomplete="tel-country-code">' + list.map(function (c) { return '<option value="' + c[0] + '"' + (c[0] === dcc ? " selected" : "") + '>' + c[0] + (c[1] ? " " + esc(c[1]) : "") + '</option>'; }).join("") + '</select>' +
          '<input type="tel" class="oa-area" id="' + id + '" name="' + esc(q.id) + '__area" inputmode="numeric" maxlength="5" placeholder="' + esc(q.area_example || "03") + '" aria-label="Area code"' + ra + ' autocomplete="off">' +
          '<input type="tel" class="oa-num" name="' + esc(q.id) + '__num" inputmode="numeric" maxlength="14" placeholder="' + esc(q.number_example || "123 456") + '" aria-label="Number"' + ra + ' autocomplete="off">' +
          '</div>';
      } else {
        var ty = t === "phone" ? "tel" : (t === "email" || t === "number" || t === "date") ? t : "text";
        var ac = q.maps === "email" ? "email" : q.maps === "phone" ? "tel" : q.maps === "name" ? "name" : q.maps === "first_name" ? "given-name" : q.maps === "last_name" ? "family-name" : "off";
        ctl = '<input type="' + ty + '" id="' + id + '" name="' + esc(q.id) + '"' + ra + hid + ' autocomplete="' + ac + '"' + (t === "number" ? (q.min != null ? ' min="' + q.min + '"' : "") + (q.max != null ? ' max="' + q.max + '"' : "") + ' step="any" inputmode="decimal"' : ' maxlength="500"') + '>';
      }
      var isGroup = /^(choice|multi|rating)$/.test(t);
      h += '<div class="oa-q ' + cls("field") + (wide ? " " + cls("full") : "") + '" data-q="' + esc(q.id) + '">' +
        (isGroup ? '<span class="oa-lab" id="' + id + '-l">' + lab + '</span>' : '<label class="oa-lab" for="' + id + '" id="' + id + '-l">' + lab + '</label>') + help + ctl +
        '<span class="oa-err" role="alert" hidden></span></div>';
    });
    closeGrid();
    var autosave = !el.hasAttribute("data-no-autosave");
    h += '</div><div class="oa-msg"></div><div class="oa-nav">' +
      (paged ? '<button type="button" class="oa-btn oa-back ' + (cls("button-back") || cls("button")) + '" hidden>Back</button>' +
        '<button type="button" class="oa-btn oa-next ' + cls("button") + '">Next</button>' : "") +
      '<button type="submit" class="oa-btn oa-send ' + cls("button") + '">Submit application</button></div>' +
      '</form>';
    el.innerHTML = h;
    var form = el.querySelector("form"), byId = {};
    camSetup(form);
    addrSetup(form);
    var secOf = {}, curSec = null;
    qs.forEach(function (q) { byId[q.id] = q; if (q.type === "section") curSec = q.id; else if (curSec) secOf[q.id] = curSec; });
    function shown(q) { return (!secOf[q.id] || visible(byId[secOf[q.id]])) && visible(q); }

    function val(q) {
      var t = q.type || "text";
      if (t === "file") { var fi = form.querySelector('[name="' + q.id + '"]'); return fi && fi.files.length ? fi.files : null; }
      if (t === "choice" || t === "multi" || t === "rating") {
        var picked = Array.prototype.map.call(form.querySelectorAll('[name="' + q.id + '"]:checked'), function (x) {
          if (x.value === "__other") { var o = form.querySelector('[data-other="' + q.id + '"]'); return o ? o.value.trim() : ""; }
          return x.value;
        }).filter(Boolean);
        return t === "multi" ? (picked.length ? picked : null) : (picked[0] || null);
      }
      if (t === "phone") return telVal(q);
      if (t === "address") return addrVal(form, q);
      var e = form.querySelector('[name="' + q.id + '"]'); var v = e ? e.value.trim() : "";
      if (v === "__other") { var oo = form.querySelector('[data-other="' + q.id + '"]'); v = oo ? oo.value.trim() : ""; }
      return v || null;
    }
    // the three phone boxes as one international number: "+961 3 123456" (an area code's leading 0 is
    // dropped after a country code, as it is when dialling from abroad); null when area and number are empty
    function telParts(q) {
      var g = function (s) { var e = form.querySelector('[name="' + q.id + '__' + s + '"]'); return e ? e.value : ""; };
      return { cc: g("cc"), area: g("area").replace(/\D/g, ""), num: g("num").replace(/\D/g, "") };
    }
    // the number in groups of three, the last group taking what is left: 123 456, 123 4567, 1234 5678
    function telGroup(n) {
      if (n.length <= 4) return n;
      if (n.length === 8) return n.slice(0, 4) + " " + n.slice(4);
      var out = []; while (n.length > 4) { out.push(n.slice(0, 3)); n = n.slice(3); } out.push(n); return out.join(" ");
    }
    function telVal(q) {
      var p = telParts(q); if (!p.area && !p.num) return null;
      return (p.cc ? p.cc + " " : "") + (p.cc ? p.area.replace(/^0+/, "") : p.area) + (p.area ? " " : "") + telGroup(p.num);
    }
    function visible(q, seen) {
      var r = q.show_if; if (!r || !r.q) return true;
      seen = seen || {}; if (seen[q.id]) return true; seen[q.id] = 1;
      var dep = byId[r.q]; if (dep && !visible(dep, seen)) return false;
      var v = dep ? val(dep) : null, want = r["in"] || [];
      if (v == null) return false;
      return Array.isArray(v) ? v.some(function (x) { return want.indexOf(x) >= 0; }) : want.indexOf(String(v)) >= 0;
    }
    // a section is shown while at least one question under it is
    function refresh() {
      var sec = null, secOn = true, secAny = false;
      function endSec() { if (sec) sec.hidden = !(secOn && secAny); }
      qs.forEach(function (q) {
        var w = form.querySelector('[data-q="' + q.id + '"]'); if (!w) return;
        if (q.type === "section") { endSec(); sec = w; secOn = visible(q); secAny = false; return; }
        var on = secOn && visible(q); w.hidden = !on; if (on) secAny = true;
      });
      endSec();
      form.querySelectorAll("[data-other]").forEach(function (o) {
        var nm = o.getAttribute("data-other"), sel = form.querySelector('select[name="' + nm + '"]');
        var pick = form.querySelector('input[name="' + nm + '"][value="__other"]'); o.hidden = sel ? sel.value !== "__other" : !(pick && pick.checked);
      });
      form.querySelectorAll(".oa-stars").forEach(function (s) {
        var c = s.querySelector("input:checked"), n = c ? +c.value : 0;
        s.querySelectorAll("label").forEach(function (l, i) { l.classList.toggle("on", i < n); });
      });
    }
    // an answer being fixed loses its error message straight away
    function touched(e) { var w = e.target.closest && e.target.closest(".oa-q"); if (w && w.classList.contains("bad") && byId[w.getAttribute("data-q")]) setErr(byId[w.getAttribute("data-q")], ""); refresh(); }
    form.addEventListener("change", touched); form.addEventListener("input", touched); refresh();

    function setErr(q, msg) {
      var w = form.querySelector('[data-q="' + q.id + '"]'); if (!w) return;
      var e = w.querySelector(".oa-err"); w.classList.toggle("bad", !!msg); e.hidden = !msg; e.textContent = msg || "";
    }
    // checks one page (or the whole form when page is null); returns the first question needing a fix
    function check(page) {
      var first = null;
      qs.forEach(function (q) {
        if (q.type === "section" || (page != null && pageOf[q.id] !== page)) return;
        var msg = "", on = shown(q), v = on ? val(q) : null;
        if (on) {
          if (q.required && (v == null || (q.type === "file" && !v.length))) msg = "This question is required.";
          else if (v != null && q.type === "phone" && (function (p) { return !p.area || p.area.length > 5 || p.num.length < 5 || p.num.length > 10; })(telParts(q))) msg = "Enter the area code and the number, for example 03 and 123 456.";
          else if (q.type === "address" && (q.required || v != null) && (function (a) { return !a || !a.country || (!a.state && addrHasStates(form, q)) || (!a.district && addrHasDistricts(form, q)) || !a.city; })(v))
            msg = addrHasDistricts(form, q) ? "Choose the country, the state and the district, then type or pick the city or town." : "Choose the country and the state, then type or pick the city.";
          else if (v != null && q.type === "email" && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v)) msg = "Enter a valid email address.";
          else if (v != null && q.type === "number" && (!/^-?\d+(\.\d+)?$/.test(v) || (q.min != null && +v < q.min) || (q.max != null && +v > q.max)))
            msg = "Enter a number" + (q.min != null && q.max != null ? " between " + q.min + " and " + q.max : q.min != null ? " of at least " + q.min : q.max != null ? " up to " + q.max : "") + ".";
          else if (v != null && q.type === "file") {
            var ok = (q.accept || "pdf,doc,docx").split(",").map(function (x) { return x.trim().toLowerCase(); }), mb = q.max_mb || 10, mx = q.max_files || 1;
            if (v.length > mx) msg = "Attach up to " + mx + " file" + (mx > 1 ? "s" : "") + ".";
            Array.prototype.forEach.call(v, function (fl) {
              var ext = (fl.name.split(".").pop() || "").toLowerCase();
              if (ok.indexOf(ext) < 0) msg = "Allowed files: " + ok.join(", ").toUpperCase() + ".";
              else if (fl.size > mb * 1048576) msg = "Each file must be " + mb + " MB or less.";
            });
          }
        }
        setErr(q, msg); if (msg && !first) first = q;
      });
      return first;
    }
    function focusQ(q) { var w = form.querySelector('[data-q="' + q.id + '"]'); var inp = w && w.querySelector("input,select,textarea"); if (inp) inp.focus(); }

    // ---- pages: one per section, like the Microsoft Form; a page is skipped while none of its questions apply
    var pageEls = form.querySelectorAll(".oa-page"), cur = 0;
    function livePages() {
      var on = {};
      qs.forEach(function (q) { if (q.type !== "section" && shown(q)) on[pageOf[q.id]] = 1; });
      var out = []; for (var i = 0; i < pageEls.length; i++) if (on[i]) out.push(i);
      return out.length ? out : [0];
    }
    function lastPage() { var l = livePages(); return l[l.length - 1]; }
    function navState() {
      if (!paged) return;
      var l = livePages(), at = l.indexOf(cur);
      if (at < 0) { at = 0; for (var i = 0; i < l.length; i++) if (l[i] <= cur) at = i; cur = l[at]; }
      for (var j = 0; j < pageEls.length; j++) pageEls[j].hidden = j !== cur;
      form.querySelector(".oa-back").hidden = at === 0;
      form.querySelector(".oa-next").hidden = at === l.length - 1;
      form.querySelector(".oa-send").hidden = at !== l.length - 1;
      var sec = pageEls[cur].querySelector(".oa-sec");
      form.querySelector(".oa-step").textContent = "Page " + (at + 1) + " of " + l.length + (sec ? ": " + sec.textContent.trim() : "");
    }
    function go(i, toTop) {
      cur = i; navState(); save();
      if (toTop) {
        var top = form.getBoundingClientRect().top + (window.pageYOffset || 0) - 110;
        if (form.getBoundingClientRect().top < 0) window.scrollTo(0, Math.max(0, top));
        var st = form.querySelector(".oa-step"); st.setAttribute("tabindex", "-1"); st.focus({ preventScroll: true });
      }
    }
    function next() {
      var bad = check(cur); if (bad) { focusQ(bad); return; }
      var l = livePages(), at = l.indexOf(cur); if (at < l.length - 1) go(l[at + 1], true);
    }
    if (paged) {
      form.querySelector(".oa-next").addEventListener("click", next);
      form.querySelector(".oa-back").addEventListener("click", function () { var l = livePages(), at = l.indexOf(cur); if (at > 0) go(l[at - 1], true); });
      form.addEventListener("change", navState); form.addEventListener("input", navState);
    }

    // ---- autosave: every box except files, in this browser only, for 30 days
    var store = null, sk = "orbit-apply:" + company + ":" + key, sent = false, tmr = 0;
    try { if (autosave) { store = window.localStorage; store.getItem(sk); } } catch (e) { store = null; }
    function boxKey(e) { return e.name ? e.name : e.getAttribute("data-other") ? "other:" + e.getAttribute("data-other") : ""; }
    function snap() {
      var d = {}, any = false;
      Array.prototype.forEach.call(form.querySelectorAll("input,select,textarea"), function (e) {
        var k = boxKey(e); if (!k || e.type === "file" || k === "oa_hp") return;
        if (e.type === "radio" || e.type === "checkbox") { d[k] = d[k] || []; if (e.checked) { d[k].push(e.value); any = true; } }
        else { d[k] = e.value; if (e.value && !/__(cc|country)$/.test(k)) any = true; }
      });
      return any ? d : null;
    }
    function save() {
      if (!store || sent) return;
      try { var d = snap(); if (d) store.setItem(sk, JSON.stringify({ v: 1, t: Date.now(), page: cur, a: d })); else store.removeItem(sk); } catch (e) { /* storage full or blocked */ }
    }
    function drop() { clearTimeout(tmr); try { if (store) store.removeItem(sk); } catch (e) { } }
    function later() { clearTimeout(tmr); tmr = setTimeout(save, 400); }
    var restored = false;
    if (store) {
      var saved = null; try { saved = JSON.parse(store.getItem(sk) || "null"); } catch (e) { }
      if (saved && saved.a && Date.now() - (saved.t || 0) < 30 * 864e5) {
        Array.prototype.forEach.call(form.querySelectorAll("input,select,textarea"), function (e) {
          var k = boxKey(e); if (!k || e.type === "file" || !(k in saved.a)) return;
          var v = saved.a[k];
          if (e.type === "radio" || e.type === "checkbox") e.checked = Array.isArray(v) && v.indexOf(e.value) >= 0;
          else if (typeof v === "string") { e.value = v; if (e.tagName === "SELECT" && e.value !== v) e.setAttribute("data-want", v); }
        });
        addrSetup(form, true);
        restored = true; refresh();
        if (paged && saved.page > 0 && saved.page < pageEls.length) cur = saved.page;
      } else if (saved) drop();
      form.addEventListener("input", later); form.addEventListener("change", later);
      window.addEventListener("pagehide", save);
      document.addEventListener("visibilitychange", function () { if (document.visibilityState === "hidden") save(); });
    }
    navState();
    if (restored) form.querySelector(".oa-step").insertAdjacentHTML("beforebegin", '<div class="oa-alert oa-ok oa-back-note ' + cls("alert-ok") + '" role="status">Welcome back. We restored the answers you had saved on this device' +
      (qs.some(function (q) { return q.type === "file"; }) ? ". Files are not saved, so please attach your CV again before you submit." : ".") + '</div>');

    var sentFiles = {};   // storage path -> the file sent there from this page
    form.addEventListener("submit", function (ev) {
      ev.preventDefault();
      var msgBox = form.querySelector(".oa-msg"); msgBox.innerHTML = "";
      // Enter in a box on an earlier page means Next, not Submit
      if (paged && cur !== lastPage()) { next(); return; }
      var bad = check();
      if (bad) { if (paged) go(pageOf[bad.id]); focusQ(bad); return; }
      var btn = form.querySelector(".oa-send"); btn.disabled = true; btn.textContent = "Sending...";
      var answers = {}, ups = [];
      qs.forEach(function (q) {
        if (q.type === "section" || !shown(q)) return;
        var v = val(q); if (v == null) return;
        if (q.type === "file") {
          Array.prototype.forEach.call(v, function (fl, i) {
            // a file already sent from this page is not sent again on a retry; a different file
            // with the same name gets its own name so it does not clash with the first one
            var path = f.upload_prefix + q.id + "-" + (i ? i + "-" : "") + safeName(fl.name), n = 1;
            while (sentFiles[path] && sentFiles[path] !== fl) path = f.upload_prefix + q.id + "-" + (i ? i + "-" : "") + (++n) + "-" + safeName(fl.name);
            if (sentFiles[path] === fl) return;
            ups.push(lighter(fl).then(function (body) { return upload(path, body); }).then(function () { sentFiles[path] = fl; }));
          });
          return;
        }
        answers[q.id] = v;
      });
      var hp = (form.querySelector('[name="oa_hp"]') || {}).value || "";
      Promise.all(ups).then(function () {
        return rpc("applicant_submit", { p_company: company, p_key: key, p_ticket: f.ticket, p_answers: answers, p_hp: hp });
      }).then(function (r) {
        if (!r || !r.ok) {
          // point at the question the server asked about
          var fq = r && r.field && qs.filter(function (q) { return q.label === r.field || q.id === r.field; })[0];
          if (fq) { if (paged) go(pageOf[fq.id]); setErr(fq, r.error); focusQ(fq); }
          throw { msg: (r && r.error) || "" };
        }
        sent = true; drop();
        el.innerHTML = '<div class="oa-alert oa-ok ' + cls("alert-ok") + '" role="status" tabindex="-1">' + esc(r.thanks || f.thanks || "Thank you. Your application was received.") + '</div>';
        var a = el.querySelector(".oa-alert"); if (a) a.focus();
      }).catch(function (e) {
        btn.disabled = false; btn.textContent = "Submit application"; save();
        msgBox.innerHTML = '<div class="oa-alert oa-no ' + cls("alert-err") + '" role="alert">' + esc((e && e.msg) || (e instanceof TypeError ? "We could not reach our server. Please check your connection and press Submit again. Your answers are kept." : "Sorry, your application could not be sent. Please try again.")) + '</div>';
      });
    });
  }

  function run() { document.querySelectorAll("[data-orbit-apply]").forEach(mount); }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", run); else run();
  // ---- address: lists load from /geo (countries.json, then one file per country)
  function addrBox(form, q) { return form.querySelector('[data-addr="' + q.id + '"]'); }
  function addrHasDistricts(form, q) { var b = addrBox(form, q), s = b && b.querySelector('[name$="__district"]'); return !!(s && !s.hidden && s.options.length > 1); }
  function addrHasStates(form, q) { var b = addrBox(form, q), s = b && b.querySelector('[name$="__state"]'); return !!(s && s.options.length > 1); }
  function addrVal(form, q) {
    var b = addrBox(form, q); if (!b) return null;
    var g = function (k) { var e = b.querySelector('[name="' + q.id + '__' + k + '"]'); return e ? e.value.trim() : ""; };
    var ds = b.querySelector('[name$="__district"]');
    var a = { country: "", state: g("state"), district: ds && !ds.hidden ? ds.value : "", city: g("city"), street: g("street"), building: g("building"), floor: g("floor") };
    var cs = b.querySelector('[name$="__country"]'), co = cs && cs.selectedOptions[0];
    if (co && co.value) { a.country = co.textContent; a.iso = co.value; }
    var hit = b._findCity ? b._findCity(a.city) : null;
    if (hit) { a.city = hit[0]; if (hit[1] != null) { a.lat = hit[1]; a.lng = hit[2]; } if (!a.district && b._cityDistrict) a.district = b._cityDistrict(hit) || ""; }
    if (!a.state && !a.city && !a.street && !a.building && !a.floor) return null;
    Object.keys(a).forEach(function (k) { if (a[k] === "") delete a[k]; });
    return a;
  }
  function addrSetup(form, again) {
    Array.prototype.forEach.call(form.querySelectorAll(".oa-addr"), function (b) {
      var cs = b.querySelector('[name$="__country"]'), ss = b.querySelector('[name$="__state"]'), ds = b.querySelector('[name$="__district"]'), ci = b.querySelector('[name$="__city"]'), dl = b.querySelector("datalist");
      if (again) { if (b._ready) b._ready(); return; }
      var data = null;
      function want(sel) { var w = sel.getAttribute("data-want"); if (w != null) { sel.value = w; sel.removeAttribute("data-want"); } }
      // towns: [name, lat, lng, district index, [other spellings]]; typing any spelling finds the town
      function cityKey(t) { return String(t || "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z0-9]/g, ""); }
      function curState() { return data && data.s.filter(function (x) { return x.n === ss.value; })[0]; }
      b._findCity = function (t) {
        var k = cityKey(t), hits = (b._cities || {})[k]; if (!hits || !hits.length) return null;
        var st = curState(), dn = ds && !ds.hidden ? ds.value : "";
        if (dn && st && st.d) { var di = st.d.indexOf(dn); for (var i = 0; i < hits.length; i++) if (hits[i][3] === di) return hits[i]; }
        return hits[0];
      };
      b._cityDistrict = function (c) { var st = curState(); return st && st.d && c[3] != null ? st.d[c[3]] : ""; };
      function fillList() {
        var st = curState(), list = st ? st.c : [], di = st && st.d && ds && !ds.hidden && ds.value ? st.d.indexOf(ds.value) : -1;
        dl.innerHTML = "";
        var frag = document.createDocumentFragment();
        list.forEach(function (c) { if (di >= 0 && c[3] != null && c[3] !== di) return; var o = document.createElement("option"); o.value = c[0]; frag.appendChild(o); });
        dl.appendChild(frag);
      }
      function fillCities() {
        var st = curState(), list = st ? st.c : [];
        b._cities = {};
        list.forEach(function (c) { [c[0]].concat(c[4] || []).forEach(function (n) { var k = cityKey(n); if (!k) return; (b._cities[k] = b._cities[k] || []).push(c); }); });
        ci.disabled = !ss.value && !!(data && data.s.length);
        fillDistricts(st);
        fillList();
      }
      function fillDistricts(st) {
        var list = (st && st.d) || [];
        ds.innerHTML = '<option value="">District...</option>';
        list.forEach(function (n) { var o = document.createElement("option"); o.value = n; o.textContent = n; ds.appendChild(o); });
        var has = !!(data && data.s.some(function (x) { return x.d && x.d.length; }));
        ds.hidden = !has; ds.disabled = !list.length; ds.required = !!list.length && cs.required;
        if (list.length === 1) ds.value = list[0];   // a state with one district (Beirut, Akkar) needs no choice
        if (list.length) want(ds);
      }
      function fillStates() {
        ss.innerHTML = '<option value="">State...</option>'; data = null; b._cities = {}; dl.innerHTML = ""; fillDistricts(null);
        if (!cs.value) { ss.disabled = true; ci.disabled = true; return; }
        ss.disabled = true; ci.disabled = true;
        var iso = cs.value;
        geo(iso).then(function (d) {
          if (cs.value !== iso) return;
          data = d;
          d.s.forEach(function (x) { var o = document.createElement("option"); o.value = x.n; o.textContent = x.n; ss.appendChild(o); });
          ss.disabled = !d.s.length; ss.required = !!d.s.length && cs.required; want(ss); fillCities();
        }).catch(function () { ss.disabled = true; ss.required = false; ci.disabled = false; });
      }
      b._ready = function () { if (b._loaded) { want(cs); fillStates(); } };
      cs.addEventListener("change", function () { ci.value = ""; fillStates(); });
      ss.addEventListener("change", function () { ci.value = ""; fillCities(); });
      // a district narrows the town list; a known town fills in its district
      ds.addEventListener("change", function () { var h = ci.value && b._findCity(ci.value); if (h && b._cityDistrict(h) && ds.value && b._cityDistrict(h) !== ds.value) ci.value = ""; fillList(); });
      ci.addEventListener("change", function () {
        var h = b._findCity(ci.value); if (!h) return;
        ci.value = h[0];
        var dn = b._cityDistrict(h); if (dn && !ds.hidden && ds.value !== dn) { ds.value = dn; fillList(); }
      });
      geo("countries").then(function (list) {
        var frag = document.createDocumentFragment();
        list.forEach(function (c) { var o = document.createElement("option"); o.value = c[0]; o.textContent = c[1]; frag.appendChild(o); });
        cs.appendChild(frag); b._loaded = true;
        var w = cs.getAttribute("data-want"); cs.value = w != null ? w : (b.getAttribute("data-country") || ""); cs.removeAttribute("data-want");
        fillStates();
      });
    });
  }
  // the in-page camera for photo questions, where the browser has one; phones use their own camera through capture
  function camSetup(form) {
    var boxes = form.querySelectorAll(".oa-cam");
    var touch = window.matchMedia && window.matchMedia("(pointer:coarse)").matches;
    var can = !!(navigator.mediaDevices && navigator.mediaDevices.getUserMedia && window.DataTransfer);
    Array.prototype.forEach.call(boxes, function (box) {
      if (touch || !can) { box.remove(); return; }
      var input = form.querySelector('input[type="file"][name="' + box.getAttribute("data-cam") + '"]'), stream = null;
      function stop() { if (stream) stream.getTracks().forEach(function (t) { t.stop(); }); stream = null; }
      function idle(note) { stop(); box.innerHTML = (note || "") + '<div class="oa-cam-row"><button type="button" class="oa-cam-btn oa-cam-on">' + (note ? "Take it again" : "Use my camera") + '</button></div>'; }
      box.addEventListener("click", function (ev) {
        var b = ev.target.closest ? ev.target.closest("button") : null; if (!b) return;
        if (b.classList.contains("oa-cam-on")) {
          navigator.mediaDevices.getUserMedia({ video: { facingMode: "user" }, audio: false }).then(function (st) {
            stream = st;
            box.innerHTML = '<video autoplay playsinline muted></video><div class="oa-cam-row"><button type="button" class="oa-cam-btn oa-cam-snap">Take photo</button><button type="button" class="oa-cam-btn oa-cam-off">Cancel</button></div>';
            box.querySelector("video").srcObject = st;
          }).catch(function () { idle('<p class="oa-h">The camera could not be opened. Allow camera access in your browser, or choose a photo above.</p>'); box.querySelector(".oa-cam-on").textContent = "Try again"; });
        } else if (b.classList.contains("oa-cam-off")) idle();
        else if (b.classList.contains("oa-cam-snap")) {
          var v = box.querySelector("video"), c = document.createElement("canvas"), w = v.videoWidth || 640, h = v.videoHeight || 480, k = Math.min(1, 1280 / Math.max(w, h));
          c.width = Math.round(w * k); c.height = Math.round(h * k); c.getContext("2d").drawImage(v, 0, 0, c.width, c.height);
          c.toBlob(function (blob) {
            if (!blob) return;
            var dt = new DataTransfer(); dt.items.add(new File([blob], "live-photo.jpg", { type: "image/jpeg" }));
            input.files = dt.files; input.dispatchEvent(new Event("change", { bubbles: true }));
            idle('<img alt="Your photo" src="' + c.toDataURL("image/jpeg", 0.7) + '">');
          }, "image/jpeg", 0.88);
        }
      });
    });
  }
})();
