import { afterEach, describe, expect, it, vi } from "vitest";
import { mercadoPagoRequest } from "./mercadoPago";

afterEach(() => {
  vi.unstubAllGlobals();
});

describe("mercadoPagoRequest", () => {
  it("includes sanitized provider diagnostics for upstream errors", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockResolvedValue(
        new Response(
          JSON.stringify({
            error: "conflict",
            message: "The terminal has a pending order",
            cause: [{ description: "Finish or cancel the active order." }],
          }),
          { status: 409 },
        ),
      ),
    );

    const request = mercadoPagoRequest("/v1/orders", "test-token");
    await expect(request).rejects.toThrow(
      "conflict — The terminal has a pending order",
    );
    await expect(request).rejects.toHaveProperty("status", 409);
  });

  it("prefers the specific cause code over the generic error code", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockResolvedValue(
        Response.json(
          {
            error: "unauthorized",
            message: "Unauthorized use of live credentials",
            cause: [{ code: 300, description: "Access denied" }],
          },
          { status: 401 },
        ),
      ),
    );

    await expect(
      mercadoPagoRequest("/v1/customers", "test-token", { method: "POST" }),
    ).rejects.toMatchObject({
      diagnostic: {
        operation: "customer_create",
        status: 401,
        code: "300",
      },
    });
  });

  it("labels Mercado Pago account identity failures for driver diagnostics", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockResolvedValue(
        Response.json(
          { error: "unauthorized" },
          { status: 401 },
        ),
      ),
    );

    await expect(
      mercadoPagoRequest("/users/me", "seller-access-token"),
    ).rejects.toMatchObject({
      diagnostic: {
        operation: "account_identity",
        status: 401,
      },
    });
  });

  it("captures request metadata and the complete sanitized upstream error body", async () => {
    const fetchMock = vi.fn(
      async (_input: RequestInfo | URL, _init?: RequestInit) =>
        Response.json(
          {
            error: "invalid_domain_user_email",
            message: "Error invalid domain user email",
            cause: [{ code: 234, description: "Email was rejected" }],
            context: {
              customer_email: "private@example.test",
              card_token: "single-use-card-token",
              diagnostic_hint: "Retry with customer id 123456789012",
            },
          },
          {
            status: 400,
            headers: { "x-request-id": "mp-customer-create-234" },
          },
        ),
    );
    vi.stubGlobal("fetch", fetchMock);

    const requestBody = {
      email: "testuser12345@testuser.com",
      first_name: "Maria",
      last_name: "Silva",
      metadata: { flowai_user_id: "user-123" },
    };
    const request = mercadoPagoRequest(
      "/v1/customers",
      "secret-access-token-that-must-not-be-logged",
      { method: "POST", body: JSON.stringify(requestBody) },
    );

    await expect(request).rejects.toMatchObject({
      diagnostic: {
        operation: "customer_create",
        status: 400,
        requestId: "mp-customer-create-234",
        code: "234",
        message: "invalid_domain_user_email — Error invalid domain user email",
        request: {
          method: "POST",
          authorizationScheme: "Bearer",
          contentType: "application/json",
          bodyKeys: ["email", "first_name", "last_name", "metadata"],
        },
      },
    });

    let diagnostic: { responseBody?: string } | undefined;
    try {
      await request;
    } catch (error) {
      diagnostic = (
        error as { diagnostic: { responseBody?: string } }
      ).diagnostic;
    }
    expect(diagnostic?.responseBody).toBeDefined();
    const responseBody = JSON.parse(diagnostic!.responseBody!);
    expect(responseBody).toEqual({
      error: "invalid_domain_user_email",
      message: "Error invalid domain user email",
      cause: [{ code: 234, description: "Email was rejected" }],
      context: {
        customer_email: "[redigido]",
        card_token: "[redigido]",
        diagnostic_hint: "Retry with customer id [número redigido]",
      },
    });
    expect(diagnostic?.responseBody).not.toContain("private@example.test");
    expect(diagnostic?.responseBody).not.toContain("single-use-card-token");
    expect(diagnostic?.responseBody).not.toContain("secret-access-token");
    const [calledUrl, calledInit] = fetchMock.mock.calls[0];
    const sentHeaders = new Headers(calledInit?.headers);
    expect(calledUrl).toEqual(
      new URL("https://api.mercadopago.com/v1/customers"),
    );
    expect(calledInit?.method).toBe("POST");
    expect(sentHeaders.get("Authorization")).toBe(
      "Bearer secret-access-token-that-must-not-be-logged",
    );
    expect(sentHeaders.get("Content-Type")).toBe("application/json");
    expect(calledInit?.body).toBe(JSON.stringify(requestBody));
  });

  it("does not include control characters in upstream diagnostics", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockResolvedValue(
        new Response(
          JSON.stringify({ message: "pending\u0000 order" }),
          { status: 409 },
        ),
      ),
    );

    await expect(mercadoPagoRequest("/v1/orders", "test-token")).rejects
      .toThrow("pending  order");
  });
});
