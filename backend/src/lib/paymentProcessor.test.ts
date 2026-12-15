import { afterEach, describe, expect, it, vi } from "vitest";
import { createPointPaymentOrder } from "./paymentProcessor";

describe("shared Point payment processor", () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("creates and validates a Point order from a normalized payment request", async () => {
    const fetcher = vi.fn().mockResolvedValue(
      Response.json({
        id: "point-order-1",
        external_reference: "ride-1",
        transactions: { payments: [{ amount: "15.50" }] },
      }),
    );

    const result = await createPointPaymentOrder({
      accessToken: "provider-token",
      idempotencyKey: "ride-point-charge-1",
      fetcher,
      intent: {
        source: "RIDE",
        referenceId: "ride-1",
        payerId: "passenger-1",
        destinationAccountId: "seller-1",
        totalAmountCents: 1550,
        currency: "BRL",
        pointTender: "CREDIT",
        allocations: [{ receiverAccountId: "seller-1", amountCents: 1550 }],
      },
      terminalId: "terminal-1",
      description: "Corrida",
      expiresIn: "PT16M",
    });

    expect(result).toMatchObject({
      kind: "created",
      order: {
        id: "point-order-1",
        external_reference: "ride-1",
      },
    });
    expect(fetcher).toHaveBeenCalledWith(
      "https://api.mercadopago.com/v1/orders",
      expect.objectContaining({
        method: "POST",
        headers: {
          Authorization: "Bearer provider-token",
          "Content-Type": "application/json",
          "X-Idempotency-Key": "ride-point-charge-1",
        },
        body: JSON.stringify({
          type: "point",
          external_reference: "ride-1",
          expiration_time: "PT16M",
          description: "Corrida",
          transactions: { payments: [{ amount: "15.50" }] },
          config: {
            point: {
              terminal_id: "terminal-1",
              print_on_terminal: "no_ticket",
            },
            payment_method: { default_type: "credit_card" },
          },
        }),
      }),
    );
  });

  it("returns only sanitized provider details for a definitive rejection", async () => {
    const result = await createPointPaymentOrder({
      accessToken: "provider-token",
      idempotencyKey: "ride-point-charge-2",
      fetcher: vi.fn().mockResolvedValue(
        Response.json(
          {
            error: "bad_request",
            message: "Invalid marketplace fee",
            cause: [{ code: "invalid_marketplace_fee", description: "Fee not allowed" }],
            access_token: "must-not-escape",
          },
          { status: 400, headers: { "x-request-id": "mp-request-2" } },
        ),
      ),
      intent: {
        source: "RIDE",
        referenceId: "ride-2",
        destinationAccountId: "seller-1",
        totalAmountCents: 1550,
        currency: "BRL",
        pointTender: "PIX",
        allocations: [{ receiverAccountId: "seller-1", amountCents: 1550 }],
      },
      terminalId: "terminal-1",
      description: "Corrida",
      expiresIn: "PT16M",
    });

    expect(result).toMatchObject({
      kind: "rejected",
      httpStatus: 400,
      requestId: "mp-request-2",
      diagnostic: {
        error: "bad_request",
        cause: [{ code: "invalid_marketplace_fee", description: "Fee not allowed" }],
      },
    });
    expect(JSON.stringify(result)).not.toContain("must-not-escape");
  });

  it.each(["STANDALONE", "PARTNER_APP", "MERCHANT_POS", "KIOSK"] as const)(
    "does not add platform commission to %s charges",
    async (source) => {
      const fetcher = vi.fn().mockResolvedValue(
        Response.json({
          id: "point-order-no-fee",
          external_reference: "external-charge",
          transactions: { payments: [{ amount: "12.00" }] },
        }),
      );

      const result = await createPointPaymentOrder({
        accessToken: "provider-token",
        idempotencyKey: `external-point-${source.toLowerCase()}`,
        fetcher,
        intent: {
          source,
          referenceId: "external-charge",
          destinationAccountId: "seller-1",
          totalAmountCents: 1200,
          currency: "BRL",
          pointTender: "PIX",
          allocations: [{ receiverAccountId: "seller-1", amountCents: 1200 }],
        },
        terminalId: "terminal-1",
        description: "Cobrança",
        expiresIn: "PT5M",
      });

      expect(result.kind).toBe("created");
      const init = fetcher.mock.calls[0]?.[1] as RequestInit;
      expect(JSON.parse(String(init.body))).not.toHaveProperty("marketplace_fee");
    },
  );

  it("keeps the R$ 0.50 commission for delivery orders", async () => {
    const fetcher = vi.fn().mockResolvedValue(
      Response.json({
        id: "delivery-point-order-1",
        external_reference: "delivery-1",
        transactions: { payments: [{ amount: "10.50" }] },
      }),
    );
    const result = await createPointPaymentOrder({
      accessToken: "provider-token",
      idempotencyKey: "delivery-point-charge-2",
      fetcher,
      intent: {
        source: "DELIVERY",
        referenceId: "delivery-1",
        destinationAccountId: "seller-1",
        totalAmountCents: 1050,
        currency: "BRL",
        pointTender: "PIX",
        allocations: [{ receiverAccountId: "seller-1", amountCents: 1000 }],
      },
      terminalId: "terminal-1",
      description: "Entrega",
      expiresIn: "PT16M",
    });

    expect(result.kind).toBe("created");
    const init = fetcher.mock.calls[0]?.[1] as RequestInit;
    expect(JSON.parse(String(init.body))).toMatchObject({
      transactions: { payments: [{ amount: "10.50" }] },
      marketplace_fee: 0.5,
    });
  });

  it("does not accept an order whose external reference or amount differs", async () => {
    const result = await createPointPaymentOrder({
      accessToken: "provider-token",
      idempotencyKey: "store-point-charge-1",
      fetcher: vi.fn().mockResolvedValue(
        Response.json({
          id: "point-order-3",
          external_reference: "another-charge",
          transactions: { payments: [{ amount: "12.00" }] },
        }),
      ),
      intent: {
        source: "STANDALONE",
        referenceId: "charge-3",
        destinationAccountId: "seller-1",
        totalAmountCents: 1200,
        currency: "BRL",
        pointTender: "PIX",
        allocations: [{ receiverAccountId: "seller-1", amountCents: 1200 }],
      },
      terminalId: "terminal-1",
      description: "Venda",
      expiresIn: "PT5M",
    });

    expect(result).toEqual({ kind: "invalid_response" });
  });

  it("treats provider server errors and network failures as uncertain", async () => {
    const serverError = await createPointPaymentOrder({
      accessToken: "provider-token",
      idempotencyKey: "store-point-charge-2",
      fetcher: vi.fn().mockResolvedValue(new Response(null, { status: 503 })),
      intent: {
        source: "MERCHANT_POS",
        referenceId: "charge-4",
        destinationAccountId: "seller-1",
        totalAmountCents: 1200,
        currency: "BRL",
        pointTender: "PIX",
        allocations: [{ receiverAccountId: "seller-1", amountCents: 1200 }],
      },
      terminalId: "terminal-1",
      description: "Venda balcão",
      expiresIn: "PT5M",
    });
    const networkError = await createPointPaymentOrder({
      accessToken: "provider-token",
      idempotencyKey: "kiosk-point-charge-1",
      fetcher: vi.fn().mockRejectedValue(new Error("network unavailable")),
      intent: {
        source: "KIOSK",
        referenceId: "charge-5",
        destinationAccountId: "seller-1",
        totalAmountCents: 1200,
        currency: "BRL",
        pointTender: "PIX",
        allocations: [{ receiverAccountId: "seller-1", amountCents: 1200 }],
      },
      terminalId: "terminal-1",
      description: "Autoatendimento",
      expiresIn: "PT5M",
    });

    expect(serverError).toEqual({ kind: "uncertain", httpStatus: 503 });
    expect(networkError).toEqual({ kind: "uncertain" });
  });

  it("rejects malformed or unsafe normalized requests before calling the provider", async () => {
    const fetcher = vi.fn();

    const result = await createPointPaymentOrder({
      accessToken: "provider-token",
      idempotencyKey: "short",
      fetcher,
      intent: {
        source: "DELIVERY",
        referenceId: "delivery-1",
        destinationAccountId: "seller-1",
        totalAmountCents: 50,
        currency: "BRL",
        pointTender: "PIX",
        allocations: [],
      },
      terminalId: "terminal-1",
      description: "Entrega",
      expiresIn: "PT16M",
    });

    expect(result).toEqual({ kind: "invalid_request" });
    expect(fetcher).not.toHaveBeenCalled();
  });

  it("rejects ride allocations that do not send the full fare to the driver", async () => {
    const fetcher = vi.fn();
    const result = await createPointPaymentOrder({
      accessToken: "provider-token",
      idempotencyKey: "ride-point-charge-3",
      fetcher,
      intent: {
        source: "RIDE",
        referenceId: "ride-3",
        destinationAccountId: "driver-account",
        totalAmountCents: 1550,
        currency: "BRL",
        pointTender: "PIX",
        allocations: [{ receiverAccountId: "driver-account", amountCents: 1500 }],
      },
      terminalId: "terminal-1",
      description: "Corrida",
      expiresIn: "PT16M",
    });

    expect(result).toEqual({ kind: "invalid_request" });
    expect(fetcher).not.toHaveBeenCalled();
  });

  it("does not send multi-beneficiary delivery splits to a single-recipient Point order", async () => {
    const fetcher = vi.fn();
    const result = await createPointPaymentOrder({
      accessToken: "provider-token",
      idempotencyKey: "delivery-point-charge-1",
      fetcher,
      intent: {
        source: "DELIVERY",
        referenceId: "delivery-2",
        destinationAccountId: "restaurant-account",
        totalAmountCents: 1550,
        currency: "BRL",
        pointTender: "PIX",
        allocations: [
          { receiverAccountId: "restaurant-account", amountCents: 1000 },
          { receiverAccountId: "courier-account", amountCents: 500 },
        ],
      },
      terminalId: "terminal-1",
      description: "Entrega",
      expiresIn: "PT16M",
    });

    expect(result).toEqual({ kind: "unsupported_split" });
    expect(fetcher).not.toHaveBeenCalled();
  });
});
