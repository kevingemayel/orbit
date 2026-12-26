// Cloudflare Pages Function  ->  /api/web/lead
// A form on a company's website becomes a lead in Orbit's CRM. Sending the same
// submission_id again is safe: it answers duplicate:true and saves nothing twice.
import { intake } from "./intake-core.js";

export const onRequest = (context) => intake(context, { fn: "web_lead_submit", max: 32768 });
