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
 *   data-class-grid / -field / -full / -button / -alert-ok / -alert-err
 *                          extra classes so the form picks up the site's own look
 * Only public, anonymous calls: the published form, file uploads into a one-time
 * folder, and one submit. Nothing else in Orbit is reachable from here.
 */
(function () {
  "use strict";
  var SB = "https://hlkwzbkgkwywomuvilwe.supabase.co";
  var KEY = "sb_publishable_lp-wGR9RM2Ws-BvA-Z5XpQ_F_YZk1SW";
  // a phone answer is three boxes in a row: country code, area code, number
  var TEL_CSS = ".oa-tel{display:flex;gap:8px;align-items:stretch;max-width:34em}.oa-tel>*{min-width:0}.oa-tel .oa-cc{flex:0 0 10.5em;width:auto}.oa-tel .oa-area{flex:0 0 5.5em;width:auto}.oa-tel .oa-num{flex:1 1 auto;width:auto}";
  // country calling codes offered in the first box; the form's question can set its own default with country_code
  var CC = [["+961", "Lebanon"], ["+971", "UAE"], ["+966", "Saudi Arabia"], ["+974", "Qatar"], ["+965", "Kuwait"], ["+968", "Oman"], ["+973", "Bahrain"],
    ["+962", "Jordan"], ["+963", "Syria"], ["+964", "Iraq"], ["+20", "Egypt"], ["+90", "Turkey"], ["+357", "Cyprus"], ["+33", "France"], ["+49", "Germany"],
    ["+39", "Italy"], ["+34", "Spain"], ["+44", "United Kingdom"], ["+1", "USA / Canada"], ["+61", "Australia"], ["+229", "Benin"], ["+237", "Cameroon"],
    ["+225", "Ivory Coast"], ["+221", "Senegal"], ["+234", "Nigeria"], ["+243", "DR Congo"], ["+241", "Gabon"], ["+228", "Togo"], ["+233", "Ghana"],
    ["+91", "India"], ["+92", "Pakistan"], ["+63", "Philippines"], ["+94", "Sri Lanka"], ["+880", "Bangladesh"], ["+7", "Russia"], ["+86", "China"]];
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
    ".oa input:focus-visible,.oa select:focus-visible,.oa textarea:focus-visible,.oa-btn:focus-visible{outline:2px solid #2f6bff;outline-offset:2px}" + TEL_CSS;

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
    }).then(function (r) { if (!r.ok) throw new Error("upload"); });
  }

  function mount(el) {
    if (el.getAttribute("data-oa-on")) return; el.setAttribute("data-oa-on", "1");
    var company = el.getAttribute("data-company"), key = el.getAttribute("data-form") || "apply";
    var cls = function (k) { return el.getAttribute("data-class-" + k) || ""; };
    var unstyled = el.hasAttribute("data-unstyled"), sid = unstyled ? "oa-css-min" : "oa-css";
    if (!document.getElementById(sid)) {
      // unstyled still needs hidden questions to stay hidden and the spam trap off screen
      var st = document.createElement("style"); st.id = sid;
      st.textContent = unstyled ? ".oa [hidden]{display:none!important}.oa-hp{position:absolute!important;left:-9999px!important;width:1px;height:1px;overflow:hidden}" + TEL_CSS : CSS;
      document.head.appendChild(st);
    }
    el.innerHTML = '<p class="oa-load" role="status">Loading the application form...</p>';
    rpc("applicant_form_public", { p_company: company, p_key: key }).then(function (f) {
      if (!f || !f.ok) { el.innerHTML = '<div class="oa-alert oa-no ' + cls("alert-err") + '" role="alert">' + esc((f && f.error) || "This form is not available.") + '</div>'; return; }
      render(el, f, company, key, cls);
    }).catch(function () { el.innerHTML = '<div class="oa-alert oa-no ' + cls("alert-err") + '" role="alert">The application form could not load. Please refresh the page.</div>'; });
  }

  function render(el, f, company, key, cls) {
    var qs = f.questions || [], uid = "oa" + Math.random().toString(36).slice(2, 7);
    var h = '<form class="oa" novalidate>' + (el.hasAttribute("data-hide-title") ? "" : '<h2 class="oa-title">' + esc(f.title) + '</h2>') +
      (f.intro ? '<p class="oa-intro">' + esc(f.intro) + '</p>' : "") +
      '<div class="oa-hp" aria-hidden="true"><label>Leave this empty<input type="text" name="oa_hp" tabindex="-1" autocomplete="off"></label></div>';
    var open = false;
    function openGrid() { if (!open) { h += '<div class="oa-grid ' + cls("grid") + '">'; open = true; } }
    function closeGrid() { if (open) { h += '</div>'; open = false; } }
    qs.forEach(function (q) {
      var id = uid + "-" + q.id, req = !!q.required, hid = q.help ? ' aria-describedby="' + id + '-h"' : "";
      if (q.type === "section") { closeGrid(); h += '<div class="oa-secw" data-q="' + esc(q.id) + '"><h3 class="oa-sec">' + esc(q.label) + '</h3>' + (q.help ? '<p class="oa-sec-h">' + esc(q.help) + '</p>' : "") + '</div>'; return; }
      openGrid();
      var wide = /^(textarea|choice|multi|file|rating|phone)$/.test(q.type) || q.wide;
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
        ctl = '<input type="file" id="' + id + '" name="' + esc(q.id) + '" accept="' + esc(acc) + '"' + ((q.max_files || 1) > 1 ? " multiple" : "") + ra + hid + '>';
        if (!q.help) help = '<span class="oa-h" id="' + id + '-h">' + esc((q.accept || "pdf,doc,docx").toUpperCase().replace(/,/g, ", ")) + ', up to ' + (q.max_mb || 10) + ' MB</span>';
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
    h += '<div class="oa-msg"></div><button type="submit" class="oa-btn ' + cls("button") + '">Submit application</button></form>';
    el.innerHTML = h;
    var form = el.querySelector("form"), byId = {};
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
    function telVal(q) {
      var p = telParts(q); if (!p.area && !p.num) return null;
      return (p.cc ? p.cc + " " : "") + (p.cc ? p.area.replace(/^0+/, "") : p.area) + (p.area ? " " : "") + p.num;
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
    function check() {
      var first = null;
      qs.forEach(function (q) {
        if (q.type === "section") return;
        var msg = "", on = shown(q), v = on ? val(q) : null;
        if (on) {
          if (q.required && (v == null || (q.type === "file" && !v.length))) msg = "This question is required.";
          else if (v != null && q.type === "phone" && (function (p) { return !p.area || p.area.length > 5 || p.num.length < 5 || p.num.length > 10; })(telParts(q))) msg = "Enter the area code and the number, for example 03 and 123 456.";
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
    form.addEventListener("submit", function (ev) {
      ev.preventDefault();
      var msgBox = form.querySelector(".oa-msg"); msgBox.innerHTML = "";
      var bad = check();
      if (bad) { var w = form.querySelector('[data-q="' + bad.id + '"]'); var inp = w && w.querySelector("input,select,textarea"); if (inp) inp.focus(); return; }
      var btn = form.querySelector(".oa-btn"); btn.disabled = true; btn.textContent = "Sending...";
      var answers = {}, ups = [];
      qs.forEach(function (q) {
        if (q.type === "section" || !shown(q)) return;
        var v = val(q); if (v == null) return;
        if (q.type === "file") { Array.prototype.forEach.call(v, function (fl, i) { ups.push(upload(f.upload_prefix + q.id + "-" + (i ? i + "-" : "") + safeName(fl.name), fl)); }); return; }
        answers[q.id] = v;
      });
      var hp = (form.querySelector('[name="oa_hp"]') || {}).value || "";
      Promise.all(ups).then(function () {
        return rpc("applicant_submit", { p_company: company, p_key: key, p_ticket: f.ticket, p_answers: answers, p_hp: hp });
      }).then(function (r) {
        if (!r || !r.ok) throw { msg: (r && r.error) || "" };
        el.innerHTML = '<div class="oa-alert oa-ok ' + cls("alert-ok") + '" role="status" tabindex="-1">' + esc(r.thanks || f.thanks || "Thank you. Your application was received.") + '</div>';
        var a = el.querySelector(".oa-alert"); if (a) a.focus();
      }).catch(function (e) {
        btn.disabled = false; btn.textContent = "Submit application";
        msgBox.innerHTML = '<div class="oa-alert oa-no ' + cls("alert-err") + '" role="alert">' + esc((e && e.msg) || "Sorry, your application could not be sent. Please try again.") + '</div>';
      });
    });
  }

  function run() { document.querySelectorAll("[data-orbit-apply]").forEach(mount); }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", run); else run();
})();
