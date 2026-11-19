import { describe, expect, it } from "vitest";
import { mercadoPagoOAuthCallbackPage } from "./mercadoPagoOAuthCallbackPage";

describe("Mercado Pago OAuth callback page", () => {
  it("shows a successful result and returns to the selected store in the app", async () => {
    const response = mercadoPagoOAuthCallbackPage({
      title: "Conta conectada",
      message: "A conta Mercado Pago foi conectada.",
      status: 200,
      storeId: "store-123",
    });
    const html = await response.text();

    expect(response.status).toBe(200);
    expect(html).toContain('class="status success"');
    expect(html).toContain(">✓</span>");
    expect(html).toContain("id=\"seconds\">5</strong>");
    expect(html).toContain('href="flowai:///provider/storefront?');
    expect(html).toContain("mercadopago_result=success");
    expect(html).toContain("store_id=store-123");
    expect(html).toContain("Voltar ao app agora");
    expect(response.headers.get("Content-Security-Policy")).toContain(
      "script-src 'nonce-",
    );
  });

  it("shows a failure result and safely escapes callback messages", async () => {
    const response = mercadoPagoOAuthCallbackPage({
      title: "<Falha>",
      message: "A autorização não foi concluída.",
      status: 502,
    });
    const html = await response.text();

    expect(response.status).toBe(502);
    expect(html).toContain('class="status failure"');
    expect(html).toContain(">×</span>");
    expect(html).toContain("&lt;Falha&gt;");
    expect(html).toContain("mercadopago_result=failure");
  });
});
