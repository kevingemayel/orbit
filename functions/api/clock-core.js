// Reading punches from HikCentral Connect / Hik-Connect for Teams (OpenAPI).
// No database here, so tests/clock.test.mjs can run it against a stand-in clock.
const PAGE = 200, MAX_PAGES = 100;

// The clock's cloud answers with the address of the region the account lives in. Follow it
// only inside Hikvision's own domains: the token goes there.
export function hikHost(u) {
  try {
    const x = new URL(/^https?:/i.test(u) ? u : "https://" + u);
    return x.protocol === "https:" && /(^|\.)(hikcentralconnect|hik-connect)\.com$/i.test(x.hostname) ? x.origin : null;
  } catch { return null; }
}

async function call(fetcher, base, path, headers, body) {
  const c = new AbortController(), t = setTimeout(() => c.abort(), 20000);
  let r, j;
  try {
    r = await fetcher(base + path, { method: "POST", headers: { "Content-Type": "application/json", ...headers }, body: JSON.stringify(body), signal: c.signal, redirect: "manual" });
    j = await r.json().catch(() => null);
  } catch { throw new Error("The clock service did not answer. Check the address."); }
  finally { clearTimeout(t); }
  if (!j) throw new Error("The clock service answered " + r.status + " without data. Check the address.");
  const code = String(j.errorCode == null ? "0" : j.errorCode);
  if (!r.ok || code !== "0") throw new Error("The clock service refused: " + String(j.errorMsg || j.message || r.status).slice(0, 200) + " (" + (code === "0" ? r.status : code) + ")");
  return j.data || {};
}

export async function hikToken(fetcher, src) {
  const base = hikHost(src.base_url);
  if (!base) throw new Error("The address is not a HikCentral Connect address.");
  const d = await call(fetcher, base, "/api/hccgw/platform/v1/token/get", {}, { appKey: src.app_key, secretKey: src.app_secret });
  if (!d.accessToken) throw new Error("The clock service gave no access token. Check the app key and the secret key.");
  return { token: d.accessToken, base: (d.areaDomain && hikHost(d.areaDomain)) || base };
}

// "2026-12-01T08:03:11" on a wall clock in the zone
export function wallClock(date, zone) {
  const p = {};
  new Intl.DateTimeFormat("en-GB", { timeZone: zone, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23" })
    .formatToParts(date).forEach((x) => { p[x.type] = x.value; });
  return p.year + "-" + p.month + "-" + p.day + "T" + p.hour + ":" + p.minute + ":" + p.second;
}
function withOffset(date, zone) {
  const w = wallClock(date, zone), min = Math.round((Date.parse(w + "Z") - Math.floor(date.getTime() / 1000) * 1000) / 60000), a = Math.abs(min);
  return w + (min < 0 ? "-" : "+") + String(Math.floor(a / 60)).padStart(2, "0") + ":" + String(a % 60).padStart(2, "0");
}
// A time that carries an offset is already the wall clock where the person stood (a site in
// another country punches in its own time). UTC and epoch times are moved to the zone.
export function punchTime(v, zone) {
  if (v == null || v === "") return null;
  if (typeof v === "number" || /^\d{10}(\d{3})?$/.test(v)) { const n = Number(v); return wallClock(new Date(n < 1e11 ? n * 1000 : n), zone); }
  const m = /^(\d{4}-\d\d-\d\d)[T ](\d\d:\d\d)(:\d\d)?(?:\.\d+)?\s*(Z|[+-]\d\d:?\d\d)?$/i.exec(String(v).trim());
  if (!m) return null;
  if (/^(Z|[+-]00:?00)$/i.test(m[4] || "")) { const d = new Date(m[1] + "T" + m[2] + (m[3] || ":00") + "Z"); return isNaN(d) ? null : wallClock(d, zone); }
  return m[1] + "T" + m[2] + (m[3] || ":00");
}

const NAMES = ["personname", "fullname", "employeename", "name"], TIMES = ["devicetime", "occurrencetime", "occurtime", "swipetime", "eventtime", "recordtime", "time"], DEVICES = ["devicename", "elementname", "doorname"], CODES = ["personcode", "employeeno", "employeeid"];
function flat(o, out, depth) {
  if (o && typeof o === "object" && !Array.isArray(o) && depth < 5) for (const k of Object.keys(o)) {
    const v = o[k];
    if (v && typeof v === "object") flat(v, out, depth + 1);
    else { const l = k.toLowerCase(); if (out[l] == null || out[l] === "") out[l] = v; }
  }
  return out;
}
const first = (f, keys) => { for (const k of keys) if (f[k] != null && f[k] !== "") return f[k]; return null; };
export function readPunch(rec, zone) {
  const f = flat(rec, {}, 0);
  let name = first(f, NAMES.slice(0, 3)) || [f.firstname, f.lastname].filter(Boolean).join(" ").trim() || f.name || "";
  const at = TIMES.map((k) => punchTime(f[k], zone)).find(Boolean) || null;
  const code = first(f, CODES);   // the staff number typed on the clock
  return { name: String(name).trim(), at, device: first(f, DEVICES), code: code == null ? null : String(code).trim() || null };
}
// what the answer looks like, without anybody's data: field names and kinds only
export function shape(v, depth) {
  if (Array.isArray(v)) return v.length ? [shape(v[0], (depth || 0) + 1)] : [];
  if (v && typeof v === "object") { if ((depth || 0) > 5) return "object"; const o = {}; Object.keys(v).slice(0, 60).forEach((k) => { o[k] = shape(v[k], (depth || 0) + 1); }); return o; }
  if (typeof v === "string") return /^\d{4}-\d\d-\d\d[T ]/.test(v) ? "time " + v.replace(/\d/g, "9") : "text";
  return v === null ? "empty" : typeof v;
}

export async function hikPunches(fetcher, auth, src, now) {
  const rows = [], zone = src.time_zone || "UTC";
  let sample = null, seen = 0, unreadable = 0;
  const criteria = { beginTime: withOffset(new Date(src.since), zone), endTime: withOffset(now, zone) };
  for (let page = 1; page <= MAX_PAGES; page++) {
    const d = await call(fetcher, auth.base, "/api/hccgw/acs/v1/event/certificaterecords/search", { Token: auth.token }, { pageIndex: page, pageSize: PAGE, searchCriteria: criteria });
    const list = d.recordList || d.list || d.records || [];
    if (page === 1) sample = shape(d);
    for (const rec of list) {
      const p = readPunch(rec, zone); seen++;
      if (!p.at) unreadable++;
      else if (!p.name) continue;             // a face or card the clock did not know
      else rows.push(p);
    }
    const total = Number(d.totalNum != null ? d.totalNum : d.total);
    if (!list.length || (Number.isFinite(total) ? seen >= total : list.length < PAGE)) break;
    if (page === MAX_PAGES) return { rows, sample, error: "Too many punches at once. The rest comes with the next check." };
  }
  if (seen && !rows.length) return { rows, sample, error: "The clock sent " + seen + " records but Orbit could not read a name and a time in them." };
  return { rows, sample, error: unreadable ? unreadable + " of " + seen + " records had no time Orbit could read." : null };
}
