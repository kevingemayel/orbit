// Finds the offer total in the text of an ALGECO offer PDF.
// Tried in order (first hit wins):
//   1. "$ 144,747.17 / +VAT"            the priced line of "Pricing and Payment method"
//   2. "TOTAL excl. V.A.T $144,747"     the last line of the BOQ
//   3. "amounts to USD 12,000"
// Returns { total, currency } or null.
const CUR = "(\\$|€|USD|EUR|XOF|XAF|FCFA|F\\s?CFA|AED|SAR|LBP|GBP)";
const NUM = "(\\d{1,3}(?:[ ,\\u00a0\\u202f]\\d{3})+(?:\\.\\d{1,2})?|\\d+(?:\\.\\d{1,2})?)";
const MAP: Record<string, string> = { "$": "USD", "€": "EUR", FCFA: "XOF", "F CFA": "XOF" };

export function offerTotal(text: string): { total: number; currency: string } | null {
  const t = String(text || "").replace(/[\u00a0\u202f]/g, " ");
  const pats = [
    new RegExp(CUR + "\\s*" + NUM + "\\s*\\/\\s*\\+?\\s*VAT", "i"),
    new RegExp(NUM + "\\s*" + CUR + "\\s*\\/\\s*\\+?\\s*VAT", "i"),
    new RegExp("TOTAL\\s*(?:excl\\.?|excluding|HT)?\\s*(?:of\\s*)?V\\.?A\\.?T\\.?\\s*" + CUR + "\\s*" + NUM, "i"),
    new RegExp("amounts?\\s+to\\s*:?\\s*" + CUR + "\\s*" + NUM, "i"),
  ];
  for (let i = 0; i < pats.length; i++) {
    const m = t.match(pats[i]);
    if (!m) continue;
    const cur = i === 1 ? m[2] : m[1], num = i === 1 ? m[1] : m[2];
    const v = Number(num.replace(/[ ,]/g, ""));
    if (!isFinite(v) || v <= 0) continue;
    const c = cur.toUpperCase().replace(/\s+/g, " ");
    let ccy = MAP[cur] || MAP[c] || c;
    // FCFA is two currencies: Central Africa (Cameroon) XAF, West Africa (Benin, Ivory Coast) XOF
    if (ccy === "XOF" && /\b(cameroun|cameroon|douala|yaound[eé]|gabon|libreville|tchad|congo)\b/i.test(t)) ccy = "XAF";
    return { total: v, currency: ccy };
  }
  return null;
}
