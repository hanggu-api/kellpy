import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import express from "express";
import type { AddressInfo } from "node:net";
import type { AuthUser } from "../lib/auth";

const mocks = vi.hoisted(() => {
  const tx = {
    paymentTransaction: { update: vi.fn() },
    serviceRequest: { updateMany: vi.fn() },
  };
  return {
    auth: { userId: "client-1", role: "CLIENT" as AuthUser["role"] },
    config: {
      mercadoPagoCardPaymentsAvailable: true,
      mercadoPagoPlatformPublicKey: "platform-public-key",
      mercadoPagoWebhookSecret: "webhook-secret",
      mercadoPagoWebhookUrl: "https://api.example.test/webhook",
    },
    tx,
    prisma: {
      serviceRequest: { findUnique: vi.fn(), updateMany: vi.fn() },
      paymentTransaction: {
        findFirst: vi.fn(),
        findUnique: vi.fn(),
        create: vi.fn(),
        update: vi.fn(),
      },
      mercadoPagoCustomer: { findUnique: vi.fn(), upsert: vi.fn() },
      mercadoPagoSavedCard: { create: vi.fn(), delete: vi.fn() },
      user: { findUnique: vi.fn() },
      $transaction: vi.fn(
        async (callback: (client: typeof tx) => Promise<unknown>) =>
          callback(tx),
      ),
    },
    accessTokenForOnlineProvider: vi.fn(),
    verifyWebhook: vi.fn(),
    logger: { info: vi.fn(), warn: vi.fn(), error: vi.fn() },
  };
});

vi.mock("../lib/prisma", () => ({ prisma: mocks.prisma }));
vi.mock("../lib/config", () => ({ config: mocks.config }));
vi.mock("../lib/logger", () => ({ default: mocks.logger }));
vi.mock("../lib/auth", () => ({
  requireAuth: (
    req: { auth?: AuthUser },
    _res: unknown,
    next: () => void,
  ) => {
    req.auth = { ...mocks.auth } as AuthUser;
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
vi.mock("./pointPayments", () => ({
  accessTokenForOnlineProvider: mocks.accessTokenForOnlineProvider,
}));
vi.mock("../lib/mercadoPagoWebhookSignature", () => ({
  verifyMercadoPagoWebhookSignature: mocks.verifyWebhook,
}));

import router from "./mercadoPagoCard";

const service = {
  id: "service-1",
  clientId: "client-1",
  status: "COMPLETED",
  paymentMethod: "MERCADOPAGO_CARD",
  paymentStatus: "PENDING",
  finalAmount: 20,
  client: { email: "client@example.test" },
  provider: {
    id: "provider-1",
    userId: "driver-1",
    mercadoPagoAccountId: "seller-account-1",
    mercadoPagoCredentialsEncrypted: "encrypted-seller-credentials",
    mercadoPagoConnectedAt: new Date(),
    mercadoPagoPointDeviceId: null,
  },
};

const savedCustomer = {
  id: "customer-db-1",
  externalCustomerId: "mp-customer-1",
  card: {
    id: "saved-card-db-1",
    externalCardId: "mp-card-1",
    paymentMethodId: "visa",
  },
};

function stubMercadoPagoFetch(response: Response) {
  const appFetch = globalThis.fetch.bind(globalThis);
  const mercadoPagoFetch = vi.fn(
    async (_input: RequestInfo | URL, _init?: RequestInit) => response,
  );
  vi.stubGlobal(
    "fetch",
    (input: RequestInfo | URL, init?: RequestInit) =>
      String(input).startsWith("http://127.0.0.1:")
        ? appFetch(input, init)
        : mercadoPagoFetch(input, init),
  );
  return mercadoPagoFetch;
}

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json());
  app.use("/payments/mercadopago-card", router);
  const server = app.listen(0, "127.0.0.1");
  await new Promise<void>((resolve) => server.once("listening", resolve));
  try {
    await run(
      `http://127.0.0.1:${(server.address() as AddressInfo).port}/payments/mercadopago-card`,
    );
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) =>
      server.close((error) => (error ? reject(error) : resolve())),
    );
  }
}

beforeEach(() => {
  mocks.auth.userId = "client-1";
  mocks.auth.role = "CLIENT";
  mocks.config.mercadoPagoCardPaymentsAvailable = true;
  mocks.prisma.serviceRequest.findUnique.mockReset().mockResolvedValue(service);
  mocks.prisma.paymentTransaction.findUnique.mockReset().mockResolvedValue(null);
  mocks.prisma.paymentTransaction.findFirst.mockReset().mockResolvedValue(null);
  mocks.prisma.paymentTransaction.create.mockReset().mockResolvedValue({
    id: "payment-transaction-1",
    serviceRequestId: service.id,
    method: "MERCADOPAGO_CARD",
    status: "PENDING",
    amount: 20,
    externalId: null,
  });
  mocks.prisma.paymentTransaction.update.mockReset().mockResolvedValue({});
  mocks.prisma.mercadoPagoCustomer.findUnique
    .mockReset()
    .mockResolvedValue(savedCustomer);
  mocks.prisma.$transaction.mockClear();
  mocks.tx.paymentTransaction.update.mockReset().mockResolvedValue({});
  mocks.tx.serviceRequest.updateMany
    .mockReset()
    .mockResolvedValue({ count: 1 });
  mocks.accessTokenForOnlineProvider.mockReset().mockResolvedValue({
    accessToken: "seller-oauth-access-token",
    provider: {
      id: service.provider.id,
      mercadoPagoAccountId: service.provider.mercadoPagoAccountId,
    },
  });
  mocks.verifyWebhook.mockReset().mockReturnValue(true);
});

afterEach(() => {
  vi.unstubAllGlobals();
});

describe("Mercado Pago card ride payments", () => {
  it("charges with the driver's OAuth token and a fixed R$ 0.50 marketplace fee", async () => {
    const mercadoPagoFetch = stubMercadoPagoFetch(
      new Response(
        JSON.stringify({
          id: 123456,
          status: "approved",
          collector_id: "seller-account-1",
          transaction_amount: 20,
          currency_id: "BRL",
          external_reference: "ride:service-1",
          payment_method_id: "visa",
        }),
        { status: 201, headers: { "Content-Type": "application/json" } },
      ),
    );

    await withApi(async (url) => {
      const response = await fetch(`${url}/rides/service-1/payment`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "idempotency-key": "ride-service-1-charge",
        },
        body: JSON.stringify({
          cardId: "mp-card-1",
          cardToken: "token-generated-after-cvv",
          paymentMethodId: "visa",
          identificationNumber: "12345678901",
        }),
      });

      expect(response.status).toBe(201);
      expect(await response.json()).toMatchObject({
        paymentId: "123456",
        paymentStatus: "PAID",
        amount: 20,
      });
    });

    const [requestUrl, requestInit] = mercadoPagoFetch.mock.calls[0] ?? [];
    expect(requestUrl).toBe("https://api.mercadopago.com/v1/payments");
    expect(requestInit?.headers).toMatchObject({
      Authorization: "Bearer seller-oauth-access-token",
      "X-Idempotency-Key": expect.any(String),
    });
    const payload = JSON.parse(String(requestInit?.body)) as {
      application_fee: number;
      external_reference: string;
      token: string;
      payer: { id: string };
    };
    expect(payload.application_fee).toBe(0.50);
    expect(payload.external_reference).toBe("ride:service-1");
    expect(payload.token).toBe("token-generated-after-cvv");
    expect(payload.payer.id).toBe("mp-customer-1");
  });

  it("does not charge a ride owned by another passenger", async () => {
    mocks.auth.userId = "another-client";
    const mercadoPagoFetch = stubMercadoPagoFetch(
      new Response(null, { status: 201 }),
    );

    await withApi(async (url) => {
      const response = await fetch(`${url}/rides/service-1/payment`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "idempotency-key": "ride-service-1-charge",
        },
        body: JSON.stringify({
          cardId: "mp-card-1",
          cardToken: "token-generated-after-cvv",
          paymentMethodId: "visa",
          identificationNumber: "12345678901",
        }),
      });

      expect(response.status).toBe(404);
    });

    expect(mercadoPagoFetch).not.toHaveBeenCalled();
  });
});
