type MercadoPagoOAuthCallbackPageOptions = {
  title: string;
  message: string;
  status: number;
  storeId?: string;
};

function escapeHtml(value: string): string {
  return value.replace(/[&<>"']/g, (character) => {
    const entities: Record<string, string> = {
      "&": "&amp;",
      "<": "&lt;",
      ">": "&gt;",
      '"': "&quot;",
      "'": "&#39;",
    };
    return entities[character]!;
  });
}

export function mercadoPagoOAuthCallbackPage({
  title,
  message,
  status,
  storeId,
}: MercadoPagoOAuthCallbackPageOptions): Response {
  const succeeded = status >= 200 && status < 300;
  const outcome = succeeded ? "success" : "failure";
  const returnUrl = new URL("flowai:///provider/storefront");
  returnUrl.searchParams.set("mercadopago_result", outcome);
  returnUrl.searchParams.set("oauth_refresh", crypto.randomUUID());
  if (storeId) returnUrl.searchParams.set("store_id", storeId);

  const nonce = Array.from(crypto.getRandomValues(new Uint8Array(16)))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
  const icon = succeeded ? "✓" : "×";
  const color = succeeded ? "success" : "failure";
  const safeReturnUrl = escapeHtml(returnUrl.toString());

  return new Response(
    `<!doctype html>
<html lang="pt-BR">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="referrer" content="no-referrer">
  <title>${escapeHtml(title)} | Kelpy</title>
  <style>
    :root { color-scheme: light; font-family: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; color: #172033; background: #f3f6fb; }
    * { box-sizing: border-box; }
    body { min-height: 100vh; margin: 0; display: grid; place-items: center; padding: 24px; }
    main { width: min(100%, 440px); padding: 36px 28px 28px; text-align: center; background: #fff; border: 1px solid #e1e7f0; border-radius: 20px; box-shadow: 0 16px 48px #17203314; }
    .status { width: 72px; height: 72px; margin: 0 auto 20px; display: grid; place-items: center; border-radius: 50%; }
    .status.success { color: #087443; background: #e7f7ee; }
    .status.failure { color: #b42318; background: #fff0ef; }
    .icon { font-size: 42px; font-weight: 700; line-height: 1; }
    .eyebrow { margin: 0 0 8px; color: #53627a; font-size: 14px; font-weight: 600; }
    h1 { margin: 0; font-size: clamp(24px, 7vw, 30px); line-height: 1.2; }
    .message { margin: 14px 0 24px; color: #475467; font-size: 16px; line-height: 1.55; }
    .countdown { margin: 0 0 18px; color: #475467; font-size: 15px; }
    .countdown strong { color: #172033; font-variant-numeric: tabular-nums; }
    .button { min-height: 52px; width: 100%; display: inline-flex; align-items: center; justify-content: center; padding: 12px 20px; border-radius: 12px; color: #fff; background: #0e4cbe; font-size: 16px; font-weight: 700; text-decoration: none; }
    .button:focus-visible { outline: 3px solid #84adff; outline-offset: 3px; }
    .hint { margin: 14px 0 0; color: #667085; font-size: 13px; line-height: 1.45; }
    @media (prefers-reduced-motion: reduce) { *, *::before, *::after { scroll-behavior: auto !important; } }
  </style>
</head>
<body>
  <main>
    <div class="status ${color}" aria-hidden="true"><span class="icon">${icon}</span></div>
    <p class="eyebrow">Conexão Mercado Pago</p>
    <h1>${escapeHtml(title)}</h1>
    <p class="message">${escapeHtml(message)}</p>
    <p class="countdown" role="status" aria-live="polite">Voltando ao app em <strong id="seconds">5</strong> segundos</p>
    <a class="button" id="return-to-app" href="${safeReturnUrl}">Voltar ao app agora</a>
    <p class="hint">Se o app não abrir automaticamente, toque no botão acima.</p>
  </main>
  <script nonce="${nonce}">
    (() => {
      const seconds = document.getElementById("seconds");
      const returnLink = document.getElementById("return-to-app");
      if (!seconds || !returnLink) return;
      let remaining = 5;
      const timer = window.setInterval(() => {
        remaining -= 1;
        seconds.textContent = String(remaining);
        if (remaining <= 0) {
          window.clearInterval(timer);
          window.location.assign(returnLink.href);
        }
      }, 1000);
    })();
  </script>
</body>
</html>`,
    {
      status,
      headers: {
        "Cache-Control": "no-store",
        "Content-Type": "text/html; charset=utf-8",
        "Content-Security-Policy":
          `default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-${nonce}'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`,
        "Referrer-Policy": "no-referrer",
        "X-Content-Type-Options": "nosniff",
      },
    },
  );
}
