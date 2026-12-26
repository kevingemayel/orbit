// Cloudflare Pages Function  ->  /api/web/visit
// The summary of one page view, sent with navigator.sendBeacon as text/plain when the page
// is hidden or closed. The same view_id can arrive several times; the latest is kept.
// Cloudflare names the country, so the address it was worked out from is not needed.
import { intake } from "./intake-core.js";

export const onRequest = (context) => intake(context, {
  fn: "web_visit_submit", max: 32768,
  args: (request) => ({ p_country: (request.cf && request.cf.country) || request.headers.get("cf-ipcountry") || null })
});
