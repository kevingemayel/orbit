// Supabase Edge Function: email-attachment-url (migration 289)
// Called by Orbit's /api/mail-sync (Cloudflare) for each email attachment it is
// about to store. Checks the shared cron secret through the database, then
// returns a one-time signed upload URL in the private 'attachments' bucket.
// The service key stays inside Supabase; the caller only ever gets the URL.
// Request:  POST { "att": "<email_attachments.id>" }  header x-cron-secret
// Response: 200 { ok: true, path, mime, upload_url } or { ok: false, error }
Deno.serve(async (req: Request) => {
  const out = (o: unknown) => new Response(JSON.stringify(o), { headers: { "Content-Type": "application/json" } });
  try {
    if (req.method !== "POST") return out({ ok: false, error: "POST only" });
    const secret = (req.headers.get("x-cron-secret") || "").trim();
    const { att } = await req.json().catch(() => ({ att: "" }));
    if (!secret || !att || !/^[0-9a-f-]{36}$/i.test(String(att))) return out({ ok: false, error: "bad request" });
    const url = Deno.env.get("SUPABASE_URL")!;
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const h = { apikey: key, Authorization: "Bearer " + key, "Content-Type": "application/json" };
    const t = await fetch(url + "/rest/v1/rpc/email_attachment_target", { method: "POST", headers: h, body: JSON.stringify({ p_secret: secret, p_att: att }) });
    const tj = await t.json().catch(() => null);
    if (!t.ok) return out({ ok: false, error: (tj && (tj.message || tj.error)) || "target " + t.status });
    if (!tj || !tj.path) return out({ ok: false, error: "already stored or unknown" });
    const path = String(tj.path).split("/").map(encodeURIComponent).join("/");
    const s = await fetch(url + "/storage/v1/object/upload/sign/attachments/" + path, { method: "POST", headers: { ...h, "x-upsert": "true" }, body: "{}" });
    const sj = await s.json().catch(() => null);
    if (!s.ok || !sj || !sj.url) return out({ ok: false, error: (sj && (sj.message || sj.error)) || "sign " + s.status });
    return out({ ok: true, path: tj.path, mime: tj.mime, upload_url: url + "/storage/v1" + sj.url });
  } catch (e) {
    return out({ ok: false, error: String((e as Error)?.message || e) });
  }
});
