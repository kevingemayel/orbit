// Cloudflare Pages Function  ->  /api/ms-callback
// Step 2 of "Connect Outlook": Microsoft sends the browser back here with a
// code. It is exchanged for tokens (client secret stays in the environment),
// the signed-in mailbox is read from /me, and public.email_connect_finish()
// stores the refresh token server-side if the one-time state is valid and the
// mailbox is one of Orbit's email_sources. Tokens never reach the browser.
import { page } from "./ms-page.js";
const SUPA = "https://hlkwzbkgkwywomuvilwe.supabase.co";
const ANON = "sb_publishable_lp-wGR9RM2Ws-BvA-Z5XpQ_F_YZk1SW";

export async function onRequestGet(context) {
  const { request, env } = context;
  const url = new URL(request.url);
  try {
    const err = url.searchParams.get("error");
    if (err) {
      const d = url.searchParams.get("error_description") || err;
      if (/AADSTS65001|AADSTS90094|admin/i.test(d)) return page("Microsoft says an administrator of your company must approve this app first. Ask your Microsoft 365 admin to grant consent for \"Orbit mail sync\".");
      return page("Microsoft did not sign you in: " + d.split("\n")[0]);
    }
    const code = url.searchParams.get("code") || "", state = url.searchParams.get("state") || "";
    if (!code || !/^[0-9a-f]{48}$/.test(state)) return page("This link is not valid. Start again from Orbit, Documents > Inbox.");
    const body = new URLSearchParams({
      client_id: env.MS_CLIENT_ID, client_secret: env.MS_CLIENT_SECRET, grant_type: "authorization_code", code,
      redirect_uri: url.origin + "/api/ms-callback",
      scope: "offline_access https://graph.microsoft.com/Mail.Read https://graph.microsoft.com/User.Read"
    });
    const tr = await tfetch("https://login.microsoftonline.com/" + encodeURIComponent(env.MS_TENANT_ID) + "/oauth2/v2.0/token", { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body }, 15000);
    const tj = await tr.json().catch(() => ({}));
    if (!tr.ok || !tj.access_token) return page("Microsoft refused the sign-in: " + String(tj.error_description || tj.error || tr.status).split("\n")[0]);
    const me = await tfetch("https://graph.microsoft.com/v1.0/me?$select=mail,userPrincipalName", { headers: { Authorization: "Bearer " + tj.access_token } }, 15000);
    const mj = await me.json().catch(() => ({}));
    const account = mj.mail || mj.userPrincipalName || "";
    const r = await tfetch((env.SUPABASE_URL || SUPA) + "/rest/v1/rpc/email_connect_finish", {
      method: "POST", headers: { apikey: env.SUPABASE_ANON_KEY || ANON, Authorization: "Bearer " + (env.SUPABASE_ANON_KEY || ANON), "Content-Type": "application/json" },
      body: JSON.stringify({ p_state: state, p_account: account, p_refresh: tj.refresh_token || "" })
    }, 15000);
    const j = await r.json().catch(() => null);
    if (!r.ok || !j || !j.ok) return page((j && (j.error || j.message)) || "Orbit could not save the connection.");
    return page(j.mailbox + " is connected. Orbit reads it every hour; the first emails appear within the hour.", true);
  } catch (e) {
    return page("Something went wrong: " + String((e && e.message) || e));
  }
}

async function tfetch(u, opts, ms) {
  const c = new AbortController(); const t = setTimeout(() => c.abort(), ms || 12000);
  try { return await fetch(u, Object.assign({}, opts, { signal: c.signal })); } finally { clearTimeout(t); }
}
