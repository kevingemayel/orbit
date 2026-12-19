// Cloudflare Pages Function  ->  /api/ms-connect?state=...
// Step 1 of "Connect Outlook" in Documents > Inbox. Orbit gets a one-time state
// from public.email_connect_start() and sends the browser here; this page
// forwards it to the Microsoft sign-in, asking for delegated Mail.Read on the
// signed-in person's own mailbox (no tenant-wide admin consent needed).
// Needs MS_TENANT_ID and MS_CLIENT_ID in the Cloudflare environment.
import { page } from "./ms-page.js";
export async function onRequestGet(context) {
  const { request, env } = context;
  const url = new URL(request.url);
  const state = (url.searchParams.get("state") || "").trim();
  if (!/^[0-9a-f]{48}$/.test(state)) return page("This link is not valid. Start again from Orbit, Documents > Inbox.");
  if (!env.MS_TENANT_ID || !env.MS_CLIENT_ID || !env.MS_CLIENT_SECRET) return page("Microsoft 365 is not configured on this server yet (MS_TENANT_ID, MS_CLIENT_ID, MS_CLIENT_SECRET).");
  const q = new URLSearchParams({
    client_id: env.MS_CLIENT_ID,
    response_type: "code",
    redirect_uri: url.origin + "/api/ms-callback",
    response_mode: "query",
    scope: "offline_access https://graph.microsoft.com/Mail.Read https://graph.microsoft.com/User.Read",
    state,
    prompt: "select_account"
  });
  const hint = (url.searchParams.get("login_hint") || "").trim();
  if (hint && hint.length < 200) q.set("login_hint", hint);
  return Response.redirect("https://login.microsoftonline.com/" + encodeURIComponent(env.MS_TENANT_ID) + "/oauth2/v2.0/authorize?" + q.toString(), 302);
}
