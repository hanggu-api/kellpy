import { afterEach, expect, it, vi } from "vitest";
import express from "express";
import type { AddressInfo } from "node:net";
import type { AuthUser } from "../lib/auth";

const prismaMock = vi.hoisted(() => ({
  mercadoPagoPixPrepayment: {
    findUnique: vi.fn(),
    create: vi.fn(),
    update: vi.fn(),
    updateMany: vi.fn(),
    findUniqueOrThrow: vi.fn(),
    findMany: vi.fn(),
  },
  user: { findUnique: vi.fn() },
}));
const authState = vi.hoisted(() => ({
  userId: "11111111-1111-4111-8111-111111111111",
  role: "CLIENT" as AuthUser["role"],
}));

vi.mock("../lib/prisma", () => ({ prisma: prismaMock }));
vi.mock("../lib/auth", () => ({
  requireAuth: (req: { auth?: AuthUser }, _res: unknown, next: () => void) => {
    req.auth = { ...authState } as AuthUser;
    next();
  },
  requireRole: (...roles: AuthUser["role"][]) =>
    (
      req: { auth?: AuthUser },
      res: { status: (code: number) => { json: (body: unknown) => void } },
      next: () => void,
    ) => {
      if (req.auth && roles.includes(req.auth.role)) next();
      else res.status(403).json({ error: "Acesso negado" });
    },
}));
vi.mock("../lib/rateLimit", () => ({
  userRateLimit: (_req: unknown, _res: unknown, next: () => void) => next(),
}));
vi.mock("../lib/config", () => ({
  config: {
    mercadoPagoClientId: "client-id",
    mercadoPagoClientSecret: "client-secret",
    mercadoPagoRedirectUri: "https://api.example.test/callback",
    mercadoPagoEncryptionKey: "a".repeat(64),
    mercadoPagoSandboxMode: false,
    mercadoPagoPlatformAccessToken: "platform-access-token",
    mercadoPagoWebhookUrl: null,
    rideFarePocCents: 50,
  },
}));
vi.mock("../lib/rideQuote", () => ({
  quoteRide: vi.fn(async () => ({
    baseFare: 18.75,
    distanceM: 5000,
    durationS: 900,
    routePolyline: "route",
    source: "test",
  })),
}));
vi.mock("../lib/mercadoPagoEncryption", () => ({
  decryptMercadoPagoSecret: vi.fn(),
  encryptMercadoPagoSecret: vi.fn(),
}));
vi.mock("../lib/ws", () => ({
  liveHub: { sendToService: vi.fn(), sendToUser: vi.fn() },
}));
vi.mock("../lib/fcm", () => ({ sendPushToUser: vi.fn(async () => undefined) }));
vi.mock("../lib/logger", () => ({
  default: { warn: vi.fn(), info: vi.fn(), error: vi.fn() },
}));

import router, { processPixRefunds } from "./mercadoPago";

const prepaymentId = "22222222-2222-4222-8222-222222222222";
const requestBody = {
  category: "carro",
  originAddress: "Rua de origem 1",
  originLat: -7.1,
  originLng: -48.2,
  destAddress: "Rua de destino 2",
  destLat: -7.2,
  destLng: -48.3,
};

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json());
  app.use("/api/v1/payments/mercadopago", router);
  const server = app.listen(0, "127.0.0.1");
  await new Promise<void>((resolve) => server.once("listening", resolve));
  try {
    await run(`http://127.0.0.1:${(server.address() as AddressInfo).port}`);
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) =>
      server.close((error) => (error ? reject(error) : resolve())),
    );
  }
}

afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  vi.clearAllMocks();
  authState.userId = "11111111-1111-4111-8111-111111111111";
  authState.role = "CLIENT";
});

it("creates the R$ 0.50 Pix prepayment in the platform account", async () => {
  const originalFetch = globalThis.fetch;
  prismaMock.mercadoPagoPixPrepayment.findUnique.mockResolvedValue(null);
  prismaMock.user.findUnique.mockResolvedValue({
    email: "passageiro@example.test",
    pendingCancellationFee: 3,
    pendingCardFareBalance: 4,
  });
  prismaMock.mercadoPagoPixPrepayment.create.mockResolvedValue({
    id: prepaymentId,
    clientId: authState.userId,
    amount: 0.5,
    requestHash: "ride-hash",
    status: "PENDING",
    externalPaymentId: null,
    expiresAt: new Date(Date.now() + 600_000),
  });
  prismaMock.mercadoPagoPixPrepayment.update.mockResolvedValue({});
  let request: Record<string, unknown> | undefined;
  let authorization: string | null = null;
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (String(input).startsWith("https://api.mercadopago.com/")) {
        request = JSON.parse(String(init?.body)) as Record<string, unknown>;
        authorization = new Headers(init?.headers).get("Authorization");
        return new Response(
          JSON.stringify({
            id: "mp-payment-123",
            status: "pending",
            payment_method_id: "pix",
            point_of_interaction: {
              transaction_data: {
                qr_code: "000201pix",
                qr_code_base64: "aW1hZ2U=",
                ticket_url: "https://mp.example.test/pix",
              },
            },
          }),
          { status: 201, headers: { "Content-Type": "application/json" } },
        );
      }
      return originalFetch(input, init);
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/rides/pix-prepayments`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "ride-request-key-1",
        },
        body: JSON.stringify(requestBody),
      },
    );
    expect(response.status).toBe(201);
    expect(await response.json()).toMatchObject({
      prepaymentId,
      status: "PENDING",
      amount: 0.5,
      qrCode: "000201pix",
    });
  });

  expect(authorization).toBe("Bearer platform-access-token");
  expect(request).toMatchObject({
    transaction_amount: 0.5,
    payment_method_id: "pix",
    external_reference: prepaymentId,
    payer: { email: "passageiro@example.test" },
  });
  expect(prismaMock.mercadoPagoPixPrepayment.create).toHaveBeenCalledWith(
    expect.objectContaining({
      data: expect.objectContaining({
        clientId: authState.userId,
        amount: 0.5,
      }),
    }),
  );
});

it("only reports a prepayment paid after server-side Mercado Pago approval", async () => {
  const originalFetch = globalThis.fetch;
  prismaMock.mercadoPagoPixPrepayment.findUnique.mockResolvedValue({
    id: prepaymentId,
    clientId: authState.userId,
    serviceRequestId: null,
    status: "PENDING",
    amount: 0.5,
    currency: "brl",
    externalPaymentId: "mp-payment-123",
    expiresAt: new Date(Date.now() + 600_000),
  });
  prismaMock.mercadoPagoPixPrepayment.updateMany.mockResolvedValue({ count: 1 });
  prismaMock.mercadoPagoPixPrepayment.findUniqueOrThrow.mockResolvedValue({
    status: "PAID",
    serviceRequestId: null,
  });
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (String(input).startsWith("https://api.mercadopago.com/")) {
        return new Response(
          JSON.stringify({
            id: "mp-payment-123",
            status: "approved",
            payment_method_id: "pix",
            external_reference: prepaymentId,
            transaction_amount: 0.5,
            currency_id: "BRL",
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      return originalFetch(input, init);
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/rides/pix-prepayments/${prepaymentId}/status`,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({
      status: "PAID",
      serviceRequestId: null,
    });
  });

  expect(prismaMock.mercadoPagoPixPrepayment.updateMany).toHaveBeenCalledWith(
    expect.objectContaining({
      where: { id: prepaymentId, status: "PENDING" },
      data: expect.objectContaining({ status: "PAID" }),
    }),
  );
});

it("does not expose another passenger's prepayment", async () => {
  prismaMock.mercadoPagoPixPrepayment.findUnique.mockResolvedValue({
    id: prepaymentId,
    clientId: "33333333-3333-4333-8333-333333333333",
    status: "PAID",
  });

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/rides/pix-prepayments/${prepaymentId}/status`,
    );
    expect(response.status).toBe(404);
  });
});

it("retries pending refunds and records the approved Mercado Pago refund", async () => {
  const originalFetch = globalThis.fetch;
  prismaMock.mercadoPagoPixPrepayment.findMany
    .mockResolvedValueOnce([])
    .mockResolvedValueOnce([])
    .mockResolvedValueOnce([])
    .mockResolvedValueOnce([{
      id: prepaymentId,
      amount: 0.5,
      externalPaymentId: "mp-payment-123",
      attempts: 0,
    }]);
  prismaMock.mercadoPagoPixPrepayment.updateMany.mockResolvedValue({ count: 1 });
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL) => {
      if (String(input).includes("/v1/payments/mp-payment-123/refunds")) {
        return new Response(JSON.stringify({ id: "mp-refund-123", status: "approved" }), {
          status: 201,
          headers: { "Content-Type": "application/json" },
        });
      }
      return originalFetch(input);
    }),
  );

  await processPixRefunds();

  expect(prismaMock.mercadoPagoPixPrepayment.updateMany).toHaveBeenCalledWith(
    expect.objectContaining({
      where: { id: prepaymentId, status: "REFUND_PENDING" },
      data: expect.objectContaining({
        status: "REFUNDED",
        refundExternalId: "mp-refund-123",
        refundedAt: expect.any(Date),
      }),
    }),
  );
});
