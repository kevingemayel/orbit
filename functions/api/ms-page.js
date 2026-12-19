// Small HTML result page for the Outlook connect round trip.
// Imported by functions/api/ms-connect.js and ms-callback.js.
export function page(msg, ok) {
  const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
  const html = '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Orbit mailbox</title>' +
    '<style>body{font:15px/1.5 system-ui,sans-serif;background:#f6f6f8;color:#1d1d24;display:flex;min-height:100vh;align-items:center;justify-content:center;margin:0}' +
    'main{background:#fff;border-radius:12px;padding:28px 32px;max-width:440px;box-shadow:0 2px 12px rgba(0,0,0,.08)}h1{font-size:18px;margin:0 0 8px}a{color:#5b3df5;font-weight:600}</style></head><body><main>' +
    '<h1>' + (ok ? "Mailbox connected" : "Mailbox not connected") + '</h1><p>' + esc(msg) + '</p><p><a href="/app#/documents/mail.inbox">Back to the Inbox</a></p></main></body></html>';
  return new Response(html, { status: 200, headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" } });
}
