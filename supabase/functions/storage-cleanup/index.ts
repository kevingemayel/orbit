// Supabase Edge Function: storage-cleanup (migration 323)
// Deletes the files listed in public.storage_cleanup from the private 'attachments'
// bucket, a few hundred per call. The database checks the cron secret, decides which
// paths may go at that moment, and afterwards confirms which are really gone.
// The service key never leaves Supabase. With an empty list it does nothing.
// Response: 200 { ok, asked, deleted } or { ok: false, error }
Deno.serve(async (req: Request) => {
  const out = (o: unknown) => new Response(JSON.stringify(o), { headers: { "Content-Type": "application/json" } });
  try {
    if (req.method !== "POST") return out({ ok: false, error: "POST only" });
    const secret = (req.headers.get("x-cron-secret") || "").trim();
    if (!secret) return out({ ok: false, error: "missing secret" });
    const url = Deno.env.get("SUPABASE_URL")!, key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const h = { apikey: key, Authorization: "Bearer " + key, "Content-Type": "application/json" };
    const rpc = async (fn: string, args: unknown) => {
      const r = await fetch(url + "/rest/v1/rpc/" + fn, { method: "POST", headers: h, body: JSON.stringify(args) });
      const j = await r.json().catch(() => null);
      if (!r.ok) throw new Error(fn + ": " + ((j && (j.message || j.error)) || r.status));
      return j;
    };
    const paths: string[] = await rpc("storage_cleanup_next", { p_secret: secret, p_limit: 200 });
    if (!paths.length) return out({ ok: true, asked: 0, deleted: 0 });
    const d = await fetch(url + "/storage/v1/object/attachments", { method: "DELETE", headers: h, body: JSON.stringify({ prefixes: paths }) });
    if (!d.ok) throw new Error("storage " + d.status + " " + (await d.text().catch(() => "")).slice(0, 200));
    return out({ ok: true, asked: paths.length, deleted: await rpc("storage_cleanup_done", { p_secret: secret, p_paths: paths }) });
  } catch (e) {
    return out({ ok: false, error: String((e as Error)?.message || e) });
  }
});
