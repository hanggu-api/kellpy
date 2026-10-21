import { createHmac } from "node:crypto";
import { afterEach, describe, expect, it, vi } from "vitest";
import express from "express";
import type { AuthUser } from "../lib/auth";

const marketplaceMock = vi.hoisted(() => ({
  userId: "provider-user-1",
  authRole: "PROVIDER" as AuthUser["role"],
  config: {
    mercadoPagoClientId: "test-client-id",
    mercadoPagoClientSecret: "test-client-secret",
    mercadoPagoRedirectUri:
      "https://sandbox-api.example.test/api/v1/payments/mercadopago/callback",
    mercadoPagoEncryptionKey: "b".repeat(64),
    mercadoPagoSandboxMode: true,
    mercadoPagoMarketplaceFeeCents: 50,
    mercadoPagoMarketplaceWebhookSecret: "test-webhook-secret",
    mercadoPagoMarketplaceWebhookUrl:
      "https://sandbox-api.example.test/api/v1/payments/mercadopago/webhook",
  },
  providerFindUnique: vi.fn(),
  providerUpdate: vi.fn(),
  attemptCreate: vi.fn(),
  attemptFindUnique: vi.fn(),
  attemptFindFirst: vi.fn(),
  attemptUpdate: vi.fn(),
  serviceFindUnique: vi.fn(),
  serviceUpdateMany: vi.fn(),
  customerFindUnique: vi.fn(),
  customerUpsert: vi.fn(),
  savedCardFindUnique: vi.fn(),
  savedCardUpsert: vi.fn(),
  transaction: vi.fn((input: Promise<unknown>[] | ((tx: unknown) => Promise<unknown>)) =>
    typeof input === "function"
      ? input({
          mercadoPagoSandboxAttempt: {
            update: marketplaceMock.attemptUpdate,
          },
          mercadoPagoSandboxCustomer: {
            findUnique: marketplaceMock.customerFindUnique,
            upsert: marketplaceMock.customerUpsert,
          },
          mercadoPagoSandboxSavedCard: {
            findUnique: marketplaceMock.savedCardFindUnique,
            upsert: marketplaceMock.savedCardUpsert,
          },
          serviceRequest: {
            findUnique: marketplaceMock.serviceFindUnique,
            updateMany: marketplaceMock.serviceUpdateMany,
          },
        })
      : Promise.all(input),
  ),
  oauthStateFindUnique: vi.fn(),
  oauthStateDeleteMany: vi.fn(),
  oauthStateCreate: vi.fn(),
  logger: { info: vi.fn(), warn: vi.fn(), error: vi.fn() },
}));

vi.mock("../lib/config", () => ({ config: marketplaceMock.config }));
vi.mock("../lib/prisma", () => ({
  prisma: {
    provider: {
      findUnique: marketplaceMock.providerFindUnique,
      update: marketplaceMock.providerUpdate,
    },
    mercadoPagoSandboxAttempt: {
      create: marketplaceMock.attemptCreate,
      findUnique: marketplaceMock.attemptFindUnique,
      findFirst: marketplaceMock.attemptFindFirst,
      update: marketplaceMock.attemptUpdate,
    },
    mercadoPagoSandboxCustomer: {
      findUnique: marketplaceMock.customerFindUnique,
      upsert: marketplaceMock.customerUpsert,
    },
    mercadoPagoSandboxSavedCard: {
      findUnique: marketplaceMock.savedCardFindUnique,
      upsert: marketplaceMock.savedCardUpsert,
    },
    serviceRequest: {
      findUnique: marketplaceMock.serviceFindUnique,
      updateMany: marketplaceMock.serviceUpdateMany,
    },
    $transaction: marketplaceMock.transaction,
    mercadoPagoOAuthState: {
      findUnique: marketplaceMock.oauthStateFindUnique,
      deleteMany: marketplaceMock.oauthStateDeleteMany,
      create: marketplaceMock.oauthStateCreate,
    },
  },
}));
vi.mock("../lib/logger", () => ({ default: marketplaceMock.logger }));
vi.mock("../lib/auth", () => ({
  requireAuth: (req: { auth?: AuthUser }, _res: unknown, next: () => void) => {
    req.auth = {
      userId: marketplaceMock.userId,
      role: marketplaceMock.authRole,
    };
    next();
  },
  requireRole:
    (...roles: AuthUser["role"][]) =>
    (
      req: { auth?: AuthUser },
      res: { status: (code: number) => { json: (body: unknown) => void } },
      next: () => void,
    ) => {
      if (req.auth && roles.includes(req.auth.role)) next();
      else res.status(403).json({ error: "Acesso negado" });
    },
}));

import router from "./mercadoPagoMarketplace";
import { encryptMercadoPagoSecret } from "../lib/mercadoPagoCredentials";

function stubMercadoPagoFetch(response: Response | Response[]) {
  const localFetch = globalThis.fetch.bind(globalThis);
  const responses = Array.isArray(response) ? [...response] : [response];
  const mercadoPagoFetch = vi.fn().mockImplementation(async () => {
    const next = responses.shift();
    if (!next) throw new Error("Unexpected Mercado Pago API request");
    return next;
  });
  vi.stubGlobal("fetch", (input: RequestInfo | URL, init?: RequestInit) => {
    if (String(input).startsWith("https://api.mercadopago.com/")) {
      return mercadoPagoFetch(input, init);
    }
    return localFetch(input, init);
  });
  return mercadoPagoFetch;
}

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json());
  app.use("/mercadopago", router);
  app.use(
    (error: Error, _req: express.Request, res: express.Response, _next: express.NextFunction) => {
      res.status(500).json({ error: error.message });
    },
  );
  const server = app.listen(0, "127.0.0.1");
  await new Promise<void>((resolve) => server.once("listening", resolve));
  try {
    const address = server.address();
    if (!address || typeof address === "string") throw new Error("No server address");
    await run(`http://127.0.0.1:${address.port}/mercadopago`);
  } finally {
    if (server.listening) {
      await new Promise<void>((resolve, reject) =>
        server.close((error) => (error ? reject(error) : resolve())),
      );
    }
  }
}

afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  marketplaceMock.userId = "provider-user-1";
  marketplaceMock.authRole = "PROVIDER";
  marketplaceMock.config.mercadoPagoSandboxMode = true;
  marketplaceMock.config.mercadoPagoMarketplaceWebhookSecret = "test-webhook-secret";
  marketplaceMock.config.mercadoPagoMarketplaceWebhookUrl =
    "https://sandbox-api.example.test/api/v1/payments/mercadopago/webhook";
  marketplaceMock.providerFindUnique.mockReset();
  marketplaceMock.providerUpdate.mockReset();
  marketplaceMock.attemptCreate.mockReset();
  marketplaceMock.attemptFindUnique.mockReset();
  marketplaceMock.attemptFindFirst.mockReset();
  marketplaceMock.attemptUpdate.mockReset();
  marketplaceMock.serviceFindUnique.mockReset();
  marketplaceMock.serviceUpdateMany.mockReset();
  marketplaceMock.customerFindUnique.mockReset();
  marketplaceMock.customerUpsert.mockReset();
  marketplaceMock.savedCardFindUnique.mockReset();
  marketplaceMock.savedCardUpsert.mockReset();
  marketplaceMock.transaction.mockClear();
  marketplaceMock.oauthStateFindUnique.mockReset();
  marketplaceMock.oauthStateDeleteMany.mockReset();
  marketplaceMock.oauthStateCreate.mockReset();
});

describe("Mercado Pago Marketplace sandbox", () => {
  it("accepts a signed payment webhook and stores only verified payment fields", async () => {
    const dataId = "123456789";
    const requestId = "mp-request-123";
    const timestamp = "1700000000";
    const manifest = `id:${dataId};request-id:${requestId};ts:${timestamp};`;
    const signature = createHmac(
      "sha256",
      marketplaceMock.config.mercadoPagoMarketplaceWebhookSecret,
    )
      .update(manifest)
      .digest("hex");
    marketplaceMock.providerFindUnique.mockResolvedValue({
      id: "provider-1",
      mercadoPagoAccountId: "123456",
      mercadoPagoCredentialsEncrypted: encryptMercadoPagoSecret({
        accessToken: "seller-test-token",
        refreshToken: "seller-test-refresh",
        expiresAt: new Date(Date.now() + 60_000).toISOString(),
      }),
    });
    marketplaceMock.attemptFindFirst.mockResolvedValue({
      id: "attempt-1",
      amountCents: 1000,
      currencyId: "BRL",
    });
    marketplaceMock.attemptUpdate.mockResolvedValue({});
    stubMercadoPagoFetch(
      Response.json({
        id: dataId,
        status: "approved",
        status_detail: "accredited",
        external_reference: "sandbox-split:provider-1:nonce",
        collector_id: 123456,
        transaction_amount: 10,
        currency_id: "BRL",
        payment_method_id: "visa",
        payer: { email: "must-not-be-stored@example.test" },
      }),
    );

    await withApi(async (url) => {
      const response = await fetch(
        `${url}/webhook?type=payment&data.id=${dataId}`,
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-request-id": requestId,
            "x-signature": `ts=${timestamp},v1=${signature}`,
          },
          body: JSON.stringify({ user_id: "123456" }),
        },
      );

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ received: true });
      expect(marketplaceMock.attemptFindFirst).toHaveBeenCalledWith({
        where: {
          providerId: "provider-1",
          externalReference: "sandbox-split:provider-1:nonce",
        },
        select: {
          id: true,
          amountCents: true,
          currencyId: true,
          serviceRequestId: true,
        },
      });
      expect(marketplaceMock.attemptUpdate).toHaveBeenCalledWith({
        where: { id: "attempt-1" },
        data: {
          paymentId: dataId,
          status: "APPROVED",
          statusDetail: "accredited",
          paymentMethodId: "visa",
        },
      });
    });
  });

  it("rejects an invalid webhook signature before calling Mercado Pago", async () => {
    const mercadoPagoFetch = stubMercadoPagoFetch(Response.json({}));

    await withApi(async (url) => {
      const response = await fetch(
        `${url}/webhook?type=payment&data.id=123&user_id=456`,
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-request-id": "request-123",
            "x-signature": "ts=1700000000,v1=" + "0".repeat(64),
          },
          body: "{}",
        },
      );

      expect(response.status).toBe(401);
      expect(mercadoPagoFetch).not.toHaveBeenCalled();
      expect(marketplaceMock.providerFindUnique).not.toHaveBeenCalled();
    });
  });

  it("acknowledges app-authorization events without treating them as payments", async () => {
    marketplaceMock.config.mercadoPagoMarketplaceWebhookSecret = "";

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhook`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          action: "application.authorized",
          type: "mp-connect",
          data: { id: "3746389454" },
          user_id: 3746389454,
        }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ received: true, ignored: true });
      expect(marketplaceMock.providerFindUnique).not.toHaveBeenCalled();
    });
  });

  it("disconnects only the authenticated provider's Mercado Pago account", async () => {
    marketplaceMock.providerFindUnique.mockResolvedValue({ id: "provider-1" });
    marketplaceMock.providerUpdate.mockResolvedValue({});
    marketplaceMock.oauthStateDeleteMany.mockResolvedValue({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/disconnect`, { method: "POST" });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ connected: false });
      expect(marketplaceMock.providerUpdate).toHaveBeenCalledWith({
        where: { id: "provider-1" },
        data: {
          mercadoPagoAccountId: null,
          mercadoPagoCredentialsEncrypted: null,
          mercadoPagoConnectedAt: null,
        },
      });
      expect(marketplaceMock.oauthStateDeleteMany).toHaveBeenCalledWith({
        where: { providerId: "provider-1", integration: "online" },
      });
      expect(marketplaceMock.transaction).toHaveBeenCalledTimes(1);
    });
  });

  it("blocks disconnect when sandbox mode is disabled", async () => {
    marketplaceMock.config.mercadoPagoSandboxMode = false;

    await withApi(async (url) => {
      const response = await fetch(`${url}/disconnect`, { method: "POST" });

      expect(response.status).toBe(503);
      expect(marketplaceMock.providerFindUnique).not.toHaveBeenCalled();
      expect(marketplaceMock.providerUpdate).not.toHaveBeenCalled();
    });
  });

  it("creates a PKCE OAuth URL and stores only an encrypted verifier", async () => {
    marketplaceMock.providerFindUnique.mockResolvedValue({ id: "provider-1" });
    marketplaceMock.oauthStateDeleteMany.mockResolvedValue({ count: 0 });
    marketplaceMock.oauthStateCreate.mockImplementation(async ({ data }) => data);

    await withApi(async (url) => {
      const response = await fetch(`${url}/connect`, { method: "POST" });
      expect(response.status).toBe(200);
      const body = await response.json();
      const authorizationUrl = new URL(body.authorizationUrl);
      expect(authorizationUrl.origin).toBe("https://auth.mercadopago.com.br");
      expect(authorizationUrl.searchParams.get("platform_id")).toBe("mp");
      expect(authorizationUrl.searchParams.get("code_challenge_method")).toBe("S256");
      expect(authorizationUrl.searchParams.get("state")).toHaveLength(43);
      expect(authorizationUrl.searchParams.get("code_challenge")).toHaveLength(43);

      const savedState = marketplaceMock.oauthStateCreate.mock.calls[0][0].data;
      expect(savedState.integration).toBe("online");
      expect(savedState.codeVerifierEncrypted).not.toContain("verifier");
      expect(savedState.expiresAt.getTime()).toBeGreaterThan(Date.now());
    });
  });

  it("exchanges OAuth code once and encrypts returned credentials", async () => {
    const state = "s".repeat(43);
    marketplaceMock.oauthStateFindUnique.mockResolvedValue({
      id: "oauth-state-1",
      providerId: "provider-1",
      integration: "online",
      state,
      codeVerifierEncrypted: encryptMercadoPagoSecret({
        verifier: "v".repeat(64),
      }),
      expiresAt: new Date(Date.now() + 60_000),
    });
    marketplaceMock.oauthStateDeleteMany.mockResolvedValue({ count: 1 });
    marketplaceMock.providerUpdate.mockResolvedValue({});
    const mercadoPagoFetch = stubMercadoPagoFetch(
      Response.json({
        access_token: "test-access-secret",
        refresh_token: "test-refresh-secret",
        public_key: "TEST-public-key",
        user_id: 123456,
        expires_in: 15_552_000,
      }),
    );

    await withApi(async (url) => {
      const response = await fetch(
        `${url}/callback?state=${state}&code=auth-code`,
        { redirect: "manual" },
      );
      expect(response.status).toBe(303);
      expect(response.headers.get("location")).toBe(
        "flowai:///provider/profile?mercadopago=connected",
      );

      const tokenRequest = mercadoPagoFetch.mock.calls[0][1];
      const tokenBody = JSON.parse(String(tokenRequest?.body));
      expect(tokenBody.code_verifier).toBe("v".repeat(64));
      expect(tokenBody.test_token).toBe(true);

      const persisted = marketplaceMock.providerUpdate.mock.calls[0][0].data;
      expect(persisted.mercadoPagoAccountId).toBe("123456");
      expect(persisted.mercadoPagoCredentialsEncrypted).not.toContain(
        "test-access-secret",
      );
      expect(persisted.mercadoPagoCredentialsEncrypted).not.toContain(
        "test-refresh-secret",
      );
      expect(persisted.mercadoPagoCredentialsEncrypted).not.toContain(
        "TEST-public-key",
      );
    });
  });

  it("stores a tokenized card in the passenger's wallet for this seller only", async () => {
    marketplaceMock.authRole = "CLIENT";
    marketplaceMock.userId = "client-1";
    marketplaceMock.serviceFindUnique.mockResolvedValue({
      id: "ride-1",
      clientId: "client-1",
      status: "COMPLETED",
      paymentMethod: "MERCADOPAGO_SANDBOX",
      client: { id: "client-1", email: "passenger@example.test" },
      provider: {
        id: "provider-1",
        mercadoPagoAccountId: "123456",
        mercadoPagoCredentialsEncrypted: encryptMercadoPagoSecret({
          accessToken: "seller-test-token",
          refreshToken: "seller-test-refresh",
          publicKey: "TEST-public-key",
          expiresAt: new Date(Date.now() + 60_000).toISOString(),
        }),
      },
    });
    marketplaceMock.customerFindUnique.mockResolvedValue(null);
    marketplaceMock.customerUpsert.mockResolvedValue({
      id: "local-customer-1",
      sellerCustomerId: "seller-customer-1",
    });
    marketplaceMock.savedCardUpsert.mockResolvedValue({
      sellerCardId: "seller-card-1",
      paymentMethodId: "visa",
      lastFourDigits: "4242",
      expirationMonth: 12,
      expirationYear: 2030,
    });
    const mercadoPagoFetch = stubMercadoPagoFetch([
      Response.json({ id: "seller-customer-1" }),
        Response.json({
          id: "seller-card-1",
          last_four_digits: "4242",
          expiration_month: 12,
          expiration_year: 2030,
          payment_method: { id: "visa" },
        }),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/sandbox/ride/ride-1/cards`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "save-card-attempt-1",
        },
        body: JSON.stringify({
          token: "mp-card-token-value",
          paymentMethodId: "visa",
        }),
      });
      const result = await response.json();
      expect({ status: response.status, result }).toMatchObject({
        status: 201,
        result: {
        card: {
          id: "seller-card-1",
          paymentMethodId: "visa",
          last4: "4242",
          expMonth: 12,
          expYear: 2030,
          securityCodeLength: 3,
        },
        },
      });
      expect(mercadoPagoFetch).toHaveBeenCalledTimes(2);
      expect(mercadoPagoFetch.mock.calls[0][0]).toBe(
        "https://api.mercadopago.com/v1/customers",
      );
      expect(JSON.parse(String(mercadoPagoFetch.mock.calls[1][1]?.body))).toEqual({
        token: "mp-card-token-value",
      });
      expect(marketplaceMock.savedCardUpsert).toHaveBeenCalledWith(
        expect.objectContaining({
          create: expect.objectContaining({
            sellerCardId: "seller-card-1",
            paymentMethodId: "visa",
            lastFourDigits: "4242",
          }),
        }),
      );
    });
  });

  it("charges a seller-scoped saved card with the server fare and marketplace fee", async () => {
    marketplaceMock.authRole = "CLIENT";
    marketplaceMock.userId = "client-1";
    marketplaceMock.serviceFindUnique.mockResolvedValue({
        id: "ride-1",
        clientId: "client-1",
        status: "COMPLETED",
        paymentMethod: "MERCADOPAGO_SANDBOX",
        paymentStatus: "PENDING",
        finalAmount: 24.37,
        category: "moto",
        client: { id: "client-1", email: "passenger@example.test" },
        provider: {
          id: "provider-1",
          mercadoPagoAccountId: "123456",
          mercadoPagoCredentialsEncrypted: encryptMercadoPagoSecret({
            accessToken: "seller-test-token",
            refreshToken: "seller-test-refresh",
            publicKey: "TEST-public-key",
            expiresAt: new Date(Date.now() + 60_000).toISOString(),
          }),
        },
      });
    marketplaceMock.customerFindUnique.mockResolvedValue({
      id: "local-customer-1",
      clientId: "client-1",
      providerId: "provider-1",
      sellerCustomerId: "seller-customer-1",
    });
    marketplaceMock.savedCardFindUnique.mockResolvedValue({
      id: "local-card-1",
      customerId: "local-customer-1",
      sellerCardId: "seller-card-1",
      paymentMethodId: "visa",
    });
    marketplaceMock.attemptFindUnique.mockResolvedValue(null);
    marketplaceMock.attemptCreate.mockResolvedValue({ id: "attempt-1" });
    marketplaceMock.attemptUpdate.mockResolvedValue({});
    marketplaceMock.serviceUpdateMany.mockResolvedValue({ count: 1 });
    const mercadoPagoFetch = stubMercadoPagoFetch(
      Response.json({
        id: 987654321,
        status: "approved",
        status_detail: "accredited",
        collector_id: 123456,
        transaction_amount: 24.37,
        currency_id: "BRL",
        payment_method_id: "visa",
      }),
    );

    await withApi(async (url) => {
      const response = await fetch(`${url}/sandbox/ride/ride-1/payment`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "ride-1-payment-attempt-1",
        },
        body: JSON.stringify({
          method: "card",
          cardId: "seller-card-1",
          cardToken: "mp-card-token-for-payment",
          paymentMethodId: "visa",
          identificationNumber: "12345678909",
        }),
      });
      const result = await response.json();
      expect({ status: response.status, result }).toMatchObject({
        status: 201,
        result: {
          attemptId: "attempt-1",
          paymentId: "987654321",
          paymentStatus: "PAID",
          amount: 24.37,
        },
      });
      const [, requestInit] = mercadoPagoFetch.mock.calls[0];
      expect(JSON.parse(String(requestInit?.body))).toMatchObject({
        transaction_amount: 24.37,
        payment_method_id: "visa",
        token: "mp-card-token-for-payment",
        installments: 1,
        application_fee: 0.5,
        external_reference:
          "sandbox-ride:ride-1:ride-1-payment-attempt-1",
        payer: {
          id: "seller-customer-1",
          email: "passenger@example.test",
          identification: { type: "CPF", number: "12345678909" },
        },
      });
      expect(marketplaceMock.attemptCreate).toHaveBeenCalledWith(
        expect.objectContaining({
          data: expect.objectContaining({
            serviceRequestId: "ride-1",
            amountCents: 2437,
            marketplaceFeeCents: 50,
          }),
        }),
      );
      expect(marketplaceMock.serviceUpdateMany).toHaveBeenCalledWith(
        expect.objectContaining({
          data: expect.objectContaining({
            paymentStatus: "PAID",
            paymentExternalId: "987654321",
            paidAt: expect.any(Date),
          }),
        }),
      );
    });
  });

  it("creates a marketplace-split Pix payment for the completed sandbox ride", async () => {
    marketplaceMock.authRole = "CLIENT";
    marketplaceMock.userId = "client-1";
    marketplaceMock.serviceFindUnique.mockResolvedValue({
      id: "ride-1",
      clientId: "client-1",
      status: "COMPLETED",
      paymentMethod: "MERCADOPAGO_SANDBOX",
      paymentStatus: "PENDING",
      finalAmount: 24.37,
      category: "moto",
      client: { id: "client-1", email: "passenger@example.test" },
      provider: {
        id: "provider-1",
        mercadoPagoAccountId: "123456",
        mercadoPagoCredentialsEncrypted: encryptMercadoPagoSecret({
          accessToken: "seller-test-token",
          refreshToken: "seller-test-refresh",
          publicKey: "TEST-public-key",
          expiresAt: new Date(Date.now() + 60_000).toISOString(),
        }),
      },
    });
    marketplaceMock.attemptFindUnique.mockResolvedValue(null);
    marketplaceMock.attemptCreate.mockResolvedValue({ id: "pix-attempt-1" });
    marketplaceMock.attemptUpdate.mockResolvedValue({});
    marketplaceMock.serviceUpdateMany.mockResolvedValue({ count: 1 });
    const mercadoPagoFetch = stubMercadoPagoFetch(
      Response.json({
        id: 987654322,
        status: "pending",
        status_detail: "pending_waiting_payment",
        collector_id: 123456,
        transaction_amount: 24.37,
        currency_id: "BRL",
        payment_method_id: "pix",
        point_of_interaction: {
          transaction_data: {
            qr_code: "pix-copy-paste",
            qr_code_base64: "cGl4LWltYWdl",
          },
        },
      }),
    );

    await withApi(async (url) => {
      const response = await fetch(`${url}/sandbox/ride/ride-1/payment`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "ride-1-pix-attempt-1",
        },
        body: JSON.stringify({ method: "pix" }),
      });
      expect(response.status).toBe(201);
      expect(await response.json()).toMatchObject({
        paymentId: "987654322",
        paymentStatus: "PENDING",
        amount: 24.37,
        pix: {
          qr_code: "pix-copy-paste",
          qr_code_base64: "cGl4LWltYWdl",
        },
      });
      const [, requestInit] = mercadoPagoFetch.mock.calls[0];
      expect(JSON.parse(String(requestInit?.body))).toMatchObject({
        transaction_amount: 24.37,
        payment_method_id: "pix",
        application_fee: 0.5,
        payer: { email: "passenger@example.test" },
      });
      expect(JSON.parse(String(requestInit?.body))).not.toHaveProperty("token");
    });
  });

  it("updates the completed ride when a signed Mercado Pago test payment is approved", async () => {
      const dataId = "987654321";
      const requestId = "mp-ride-request";
      const timestamp = "1700000000";
      const signature = createHmac(
        "sha256",
        marketplaceMock.config.mercadoPagoMarketplaceWebhookSecret,
      )
        .update(`id:${dataId};request-id:${requestId};ts:${timestamp};`)
        .digest("hex");
      marketplaceMock.providerFindUnique.mockResolvedValue({
        id: "provider-1",
        mercadoPagoAccountId: "123456",
        mercadoPagoCredentialsEncrypted: encryptMercadoPagoSecret({
          accessToken: "seller-test-token",
          refreshToken: "seller-test-refresh",
          expiresAt: new Date(Date.now() + 60_000).toISOString(),
        }),
      });
      marketplaceMock.attemptFindFirst.mockResolvedValue({
        id: "ride-attempt-1",
        serviceRequestId: "ride-1",
        amountCents: 2437,
        currencyId: "BRL",
      });
      marketplaceMock.serviceFindUnique.mockResolvedValue({
        paymentStatus: "PENDING",
      });
      marketplaceMock.attemptUpdate.mockResolvedValue({});
      marketplaceMock.serviceUpdateMany.mockResolvedValue({ count: 1 });
      stubMercadoPagoFetch(
        Response.json({
          id: dataId,
          status: "approved",
          status_detail: "accredited",
          external_reference: "sandbox-ride:ride-1:attempt",
          collector_id: 123456,
          transaction_amount: 24.37,
          currency_id: "BRL",
          payment_method_id: "visa",
        }),
      );

      await withApi(async (url) => {
        const response = await fetch(
          `${url}/webhook?type=payment&data.id=${dataId}&user_id=123456`,
          {
            method: "POST",
            headers: {
              "Content-Type": "application/json",
              "x-request-id": requestId,
              "x-signature": `ts=${timestamp},v1=${signature}`,
            },
            body: "{}",
          },
        );

        expect(response.status).toBe(200);
        expect(marketplaceMock.serviceUpdateMany).toHaveBeenCalledWith({
          where: {
            id: "ride-1",
            paymentMethod: "MERCADOPAGO_SANDBOX",
            paymentStatus: { not: "PAID" },
          },
          data: {
            paymentStatus: "PAID",
            paymentExternalId: dataId,
            paidAt: expect.any(Date),
          },
        });
      });
    });

    it("does not expose retired Checkout Pro test routes", async () => {
      await withApi(async (url) => {
        const post = await fetch(`${url}/sandbox/split-test`, { method: "POST" });
        const latest = await fetch(`${url}/sandbox/split-test/latest`);
        const checkoutPro = await fetch(`${url}/sandbox/ride-checkout/ride-1`, {
          method: "POST",
        });
        expect(post.status).toBe(404);
        expect(latest.status).toBe(404);
        expect(checkoutPro.status).toBe(404);
      });
    });

  it("blocks connect when sandbox mode is disabled", async () => {
    marketplaceMock.config.mercadoPagoSandboxMode = false;

    await withApi(async (url) => {
      const connect = await fetch(`${url}/connect`, { method: "POST" });
      expect(connect.status).toBe(503);
      expect(marketplaceMock.providerFindUnique).not.toHaveBeenCalled();
    });
  });
});
