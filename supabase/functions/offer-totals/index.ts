// Supabase Edge Function: offer-totals (migration 291)
// Rung every 10 minutes by pg_cron ('offer-totals'). Reads the text of AV offer
// PDFs already copied from Outlook into the private 'attachments' bucket, finds
// the offer total and hands it to public.tender_offer_total_set(), which fills
// the quotation revision's amount and options. The cron secret is checked by
// the database; the service key never leaves Supabase. Nothing is posted.
// Response: 200 { ok, read, found, failed } or { ok: false, error }
import { extractText, getDocumentProxy } from "npm:unpdf@3.1.0";
import { offerTotal } from "./parse.ts";

const PER_RUN = 6;

Deno.serve(async (req: Request) => {
  const out = (o: unknown) => new Response(JSON.stringify(o), { headers: { "Content-Type": "application/json" } });
  try {
    if (req.method !== "POST") return out({ ok: false, error: "POST only" });
    const secret = (req.headers.get("x-cron-secret") || "").trim();
    if (!secret) return out({ ok: false, error: "missing secret" });
    const url = Deno.env.get("SUPABASE_URL")!;
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const h = { apikey: key, Authorization: "Bearer " + key, "Content-Type": "application/json" };
    const rpc = async (fn: string, args: unknown) => {
      const r = await fetch(url + "/rest/v1/rpc/" + fn, { method: "POST", headers: h, body: JSON.stringify(args) });
      const j = await r.json().catch(() => null);
      if (!r.ok) throw new Error(fn + ": " + ((j && (j.message || j.error)) || r.status));
      return j;
    };
    const list = await rpc("tender_offer_pdfs_pending", { p_secret: secret, p_limit: PER_RUN });
    const res = { ok: true, read: 0, found: 0, failed: 0 };
    for (const a of (Array.isArray(list) ? list : [])) {
      let total: number | null = null, currency = "", err = "";
      try {
        const path = String(a.path).split("/").map(encodeURIComponent).join("/");
        const f = await fetch(url + "/storage/v1/object/attachments/" + path, { headers: { apikey: key, Authorization: "Bearer " + key } });
        if (!f.ok) throw new Error("storage " + f.status);
        const pdf = await getDocumentProxy(new Uint8Array(await f.arrayBuffer()));
        const { text } = await extractText(pdf, { mergePages: true });
        const hit = offerTotal(String(text || ""));
        if (hit) { total = hit.total; currency = hit.currency; } else err = "no total found in the PDF";
      } catch (e) { err = String((e as Error)?.message || e).slice(0, 300); }
      await rpc("tender_offer_total_set", { p_secret: secret, p_att: a.att, p_total: total, p_currency: currency, p_error: err });
      res.read++;
      if (total != null) res.found++; else res.failed++;
    }
    return out(res);
  } catch (e) {
    return out({ ok: false, error: String((e as Error)?.message || e) });
  }
});
