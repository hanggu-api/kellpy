import { afterEach, expect, it, vi } from "vitest";
import express from "express";
import type { AddressInfo } from "node:net";
import { createHmac } from "node:crypto";
import type { AuthUser } from "../lib/auth";

const prismaMock = vi.hoisted(() => {
  const tx = {
    serviceRequest: { updateMany: vi.fn() },
    paymentTransaction: { updateMany: vi.fn() },
  };
  return {
    tx,
    serviceRequest: { findUnique: vi.fn(), updateMany: vi.fn() },
    paymentTransaction: {
      upsert: vi.fn(),
      findFirst: vi.fn(),
      update: vi.fn(),
    },
    mercadoPagoConnection: { findUnique: vi.fn(), update: vi.fn() },
    mercadoPagoOAuthState: { findUnique: vi.fn(), updateMany: vi.fn() },
    $transaction: vi.fn(
      async (callback: (client: typeof tx) => Promise<unknown>) => callback(tx),
    ),
  };
});

const authState = vi.hoisted(() => ({
  userId: "11111111-1111-4111-8111-111111111111",
  role: "CLIENT" as AuthUser["role"],
}));
const paymentGatewayMock = vi.hoisted(() => ({ selected: "MERCADOPAGO" }));
const mercadoPagoEnvironmentMock = vi.hoisted(() => ({
  sandboxMode: false,
  accessToken: "seller-access-token",
}));
const liveHubMock = vi.hoisted(() => ({
  sendToService: vi.fn(),
  sendToUser: vi.fn(),
}));

vi.mock("../lib/prisma", () => ({ prisma: prismaMock }));
vi.mock("../lib/auth", () => ({
  requireAuth: (req: { auth?: AuthUser }, _res: unknown, next: () => void) => {
    req.auth = { ...authState } as AuthUser;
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
vi.mock("../lib/rateLimit", () => ({
  userRateLimit: (_req: unknown, _res: unknown, next: () => void) => next(),
}));
vi.mock("../lib/paymentGateway", () => ({
  getOnlinePaymentGateway: vi.fn(async () => paymentGatewayMock.selected),
}));
vi.mock("../lib/config", () => ({
  config: {
    mercadoPagoClientId: "client-id",
    mercadoPagoClientSecret: "client-secret",
    mercadoPagoRedirectUri:
      "https://api.example.test/api/v1/payments/mercadopago/oauth/callback",
    mercadoPagoEncryptionKey: "a".repeat(64),
    get mercadoPagoSandboxMode() {
      return mercadoPagoEnvironmentMock.sandboxMode;
    },
    mercadoPagoWebhookSecret: "test-webhook-secret",
    rideFarePocCents: 50,
  },
}));
vi.mock("../lib/mercadoPagoEncryption", () => ({
  decryptMercadoPagoSecret: vi.fn(() => mercadoPagoEnvironmentMock.accessToken),
  encryptMercadoPagoSecret: vi.fn(() => "encrypted-token"),
}));
vi.mock("../lib/ws", () => ({ liveHub: liveHubMock }));
vi.mock("../lib/fcm", () => ({ sendPushToUser: vi.fn(async () => undefined) }));
vi.mock("../lib/logger", () => ({
  default: { warn: vi.fn(), info: vi.fn(), error: vi.fn() },
}));

import router, { mercadoPagoWebhookRoutes } from "./mercadoPago";

const serviceId = "22222222-2222-4222-8222-222222222222";
const service = {
  id: serviceId,
  status: "COMPLETED",
  paymentMethod: "MP_CHECKOUT",
  paymentStatus: "PENDING",
  providerId: "33333333-3333-4333-8333-333333333333",
  clientId: authState.userId,
  finalAmount: 0.5,
  baseFare: 0.5,
  suggestedPrice: 0.5,
  provider: {
    userId: "44444444-4444-4444-8444-444444444444",
    mercadoPagoConnection: {
      accessTokenEncrypted: "encrypted-access-token",
      refreshTokenEncrypted: "encrypted-refresh-token",
      expiresAt: new Date(Date.now() + 60 * 60_000),
    },
  },
  client: { email: "passageiro@example.test" },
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

async function withWebhookApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json());
  app.use("/api/v1/payments", mercadoPagoWebhookRoutes);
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

it("creates an in-app transparent card payment and confirms only the matching payment", async () => {
  prismaMock.serviceRequest.findUnique.mockResolvedValue({
    ...service,
    provider: {
      ...service.provider,
      mercadoPagoConnection: {
        ...service.provider.mercadoPagoConnection,
        publicKey: "seller-public-key",
      },
    },
  });
  prismaMock.paymentTransaction.upsert.mockResolvedValue({
    id: "55555555-5555-4555-8555-555555555555",
    status: "PENDING",
    amount: 0.5,
    idempotencyKey: "transparent-card-key",
    externalId: null,
  });
  mockLiveProviderConnection();
  prismaMock.tx.serviceRequest.updateMany.mockResolvedValue({ count: 1 });
  prismaMock.tx.paymentTransaction.updateMany.mockResolvedValue({ count: 1 });
  let paymentBody: Record<string, unknown> | undefined;
  const originalFetch = globalThis.fetch;
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (!String(input).startsWith("https://api.mercadopago.com/")) {
        return originalFetch(input, init);
      }
      if (String(input).endsWith("/users/me")) {
        return Response.json({ id: 987, tags: ["normal"] });
      }
      paymentBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
      return Response.json(
        {
          id: 888123,
          status: "approved",
          status_detail: "accredited",
          transaction_amount: 0.5,
          currency_id: "BRL",
          external_reference: serviceId,
          payment_method_id: "visa",
          payment_type_id: "credit_card",
        },
        { status: 201 },
      );
    }),
  );

  await withApi(async (url) => {
    const configResponse = await fetch(
      `${url}/api/v1/payments/mercadopago/rides/${serviceId}/card-config`,
    );
    expect(configResponse.status).toBe(200);
    expect(await configResponse.json()).toEqual({
      publicKey: "seller-public-key",
      amount: 0.5,
    });

    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/rides/${serviceId}/card`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "transparent-card-attempt",
        },
        body: JSON.stringify({
          token: "card-token-from-mercado-pago",
          paymentMethodId: "visa",
          issuerId: "123",
          taxId: "12345678901",
        }),
      },
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      paymentId: "888123",
      paymentStatus: "PAID",
      providerStatus: "approved",
      amount: 0.5,
    });
  });

  expect(paymentBody).toMatchObject({
    transaction_amount: 0.5,
    token: "card-token-from-mercado-pago",
    installments: 1,
    payment_method_id: "visa",
    issuer_id: "123",
    external_reference: serviceId,
    application_fee: 0.01,
    payer: {
      email: "passageiro@example.test",
      identification: { type: "CPF", number: "12345678901" },
    },
  });
  expect(paymentBody).not.toHaveProperty("marketplace_fee");
  expect(prismaMock.paymentTransaction.update).toHaveBeenCalledWith({
    where: { id: "55555555-5555-4555-8555-555555555555" },
    data: {
      externalId: "888123",
      providerPayload: {
        type: "checkout_transparent",
        statusDetail: "accredited",
      },
    },
  });
  expect(JSON.stringify(prismaMock.paymentTransaction.update.mock.calls)).not.toContain(
    "card-token-from-mercado-pago",
  );
});

function mockLiveProviderConnection() {
  prismaMock.mercadoPagoConnection.findUnique.mockResolvedValue({
    mercadoPagoUserId: "987",
    accessTokenEncrypted: "encrypted-access-token",
    refreshTokenEncrypted: "encrypted-refresh-token",
    expiresAt: new Date(Date.now() + 60 * 60_000),
  });
}

afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  vi.clearAllMocks();
  authState.userId = "11111111-1111-4111-8111-111111111111";
  authState.role = "CLIENT";
  paymentGatewayMock.selected = "MERCADOPAGO";
  mercadoPagoEnvironmentMock.sandboxMode = false;
  mercadoPagoEnvironmentMock.accessToken = "seller-access-token";
});

it("accepts only a correctly signed Mercado Pago webhook", async () => {
  const dataId = "123456";
  const requestId = "mercadopago-request-id";
  const timestamp = "1700000000";
  const manifest = `id:${dataId};request-id:${requestId};ts:${timestamp};`;
  const signature = createHmac("sha256", "test-webhook-secret")
    .update(manifest)
    .digest("hex");

  await withWebhookApi(async (url) => {
    const accepted = await fetch(`${url}/api/v1/payments/webhooks/mercadopago`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-request-id": requestId,
        "x-signature": `ts=${timestamp},v1=${signature}`,
      },
      body: JSON.stringify({ type: "merchant_order", data: { id: dataId } }),
    });
    expect(accepted.status).toBe(200);

    const rejected = await fetch(`${url}/api/v1/payments/webhooks/mercadopago`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-request-id": requestId,
        "x-signature": `ts=${timestamp},v1=${"0".repeat(64)}`,
      },
      body: JSON.stringify({ type: "payment", data: { id: dataId } }),
    });
    expect(rejected.status).toBe(401);
  });
});

it("disables Mercado Pago payment options when another gateway is selected", async () => {
  paymentGatewayMock.selected = "PAGBANK";

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/public-config`,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      enabled: false,
      checkoutTransparentEnabled: false,
      gateway: "PAGBANK",
    });
  });
});

it("exposes sandbox mode without enabling live credentials", async () => {
  mercadoPagoEnvironmentMock.sandboxMode = true;

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/public-config`,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      enabled: true,
      checkoutTransparentEnabled: true,
      sandboxMode: true,
      gateway: "MERCADOPAGO",
    });
  });
});

it("does not allow a production seller token in sandbox mode", async () => {
  mercadoPagoEnvironmentMock.sandboxMode = true;
  prismaMock.serviceRequest.findUnique.mockResolvedValue(service);
  prismaMock.paymentTransaction.upsert.mockResolvedValue({
    id: "55555555-5555-4555-8555-555555555555",
    status: "PENDING",
    amount: 0.5,
    idempotencyKey: "stable-checkout-key",
    externalId: null,
  });
  mockLiveProviderConnection();
  const originalFetch = globalThis.fetch;
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (String(input).endsWith("/users/me")) {
        return new Response(
          JSON.stringify({ id: 987, tags: ["normal"] }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      return originalFetch(input, init);
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/rides/${serviceId}/checkout-pro`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "sandbox-reject-live-token",
        },
      },
    );
    expect(response.status).toBe(409);
    expect(await response.json()).toMatchObject({
      error: "Conecte uma conta de vendedor de teste do Mercado Pago",
    });
  });
});

it("creates a seller Checkout Pro preference for exactly R$ 0,50", async () => {
  const originalFetch = globalThis.fetch;
  prismaMock.serviceRequest.findUnique.mockResolvedValue(service);
  prismaMock.paymentTransaction.upsert.mockResolvedValue({
    id: "55555555-5555-4555-8555-555555555555",
    status: "PENDING",
    amount: 0.5,
    idempotencyKey: "stable-checkout-key",
    externalId: null,
  });
  mockLiveProviderConnection();
  let preferenceBody: Record<string, unknown> | undefined;
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (String(input).startsWith("https://api.mercadopago.com/")) {
        if (String(input).endsWith("/users/me")) {
          return new Response(
            JSON.stringify({ id: 987, tags: ["normal"] }),
            { status: 200, headers: { "Content-Type": "application/json" } },
          );
        }
        preferenceBody = JSON.parse(String(init?.body)) as Record<
          string,
          unknown
        >;
        return new Response(
          JSON.stringify({
            id: "preference-123",
            init_point:
              "https://www.mercadopago.com.br/checkout/v1/redirect?pref_id=preference-123",
          }),
          { status: 201, headers: { "Content-Type": "application/json" } },
        );
      }
      return originalFetch(input, init);
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/rides/${serviceId}/checkout-pro`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "ride-checkout-attempt-1",
        },
      },
    );
    expect(response.status).toBe(201);
    expect(await response.json()).toMatchObject({
      preferenceId: "preference-123",
      amount: 0.5,
      status: "PENDING",
    });
  });

  expect(preferenceBody).toMatchObject({
    external_reference: serviceId,
    marketplace_fee: 0.01,
    items: [
      {
        title: "Corrida VeloDireto",
        quantity: 1,
        currency_id: "BRL",
        unit_price: 0.5,
      },
    ],
    payment_methods: {
      excluded_payment_types: [
        { id: "debit_card" },
        { id: "ticket" },
        { id: "bank_transfer" },
        { id: "atm" },
        { id: "prepaid_card" },
      ],
    },
    payer: { email: "passageiro@example.test" },
    auto_return: "approved",
  });
  expect(JSON.stringify(preferenceBody?.payment_methods)).not.toContain(
    '"account_money"',
  );
  expect(preferenceBody?.back_urls).toEqual({
    success: `https://api.example.test/api/v1/payments/mercadopago/checkout-return?serviceId=${serviceId}&status=success`,
    failure: `https://api.example.test/api/v1/payments/mercadopago/checkout-return?serviceId=${serviceId}&status=failure`,
    pending: `https://api.example.test/api/v1/payments/mercadopago/checkout-return?serviceId=${serviceId}&status=pending`,
  });
  expect(prismaMock.paymentTransaction.update).toHaveBeenCalledWith({
    where: { id: "55555555-5555-4555-8555-555555555555" },
    data: expect.objectContaining({
      externalId: "preference-123",
      checkoutUrl:
        "https://www.mercadopago.com.br/checkout/v1/redirect?pref_id=preference-123",
    }),
  });
});

it("uses the HTTPS init_point for a test seller connection", async () => {
  const originalFetch = globalThis.fetch;
  mercadoPagoEnvironmentMock.sandboxMode = true;
  mercadoPagoEnvironmentMock.accessToken = "TEST-seller-access-token";
  prismaMock.serviceRequest.findUnique.mockResolvedValue(service);
  prismaMock.paymentTransaction.upsert.mockResolvedValue({
    id: "55555555-5555-4555-8555-555555555555",
    status: "PENDING",
    amount: 0.5,
    idempotencyKey: "sandbox-checkout-key",
    externalId: null,
  });
  mockLiveProviderConnection();
  let preferenceBody: Record<string, unknown> | undefined;
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (String(input).startsWith("https://api.mercadopago.com/")) {
        if (String(input).endsWith("/users/me")) {
          return new Response(
            JSON.stringify({ id: 987, tags: ["test_user"] }),
            { status: 200, headers: { "Content-Type": "application/json" } },
          );
        }
        preferenceBody = JSON.parse(String(init?.body)) as Record<
          string,
          unknown
        >;
        return new Response(
          JSON.stringify({
            id: "sandbox-preference-123",
            init_point:
              "https://www.mercadopago.com.br/checkout/v1/redirect?pref_id=live",
            sandbox_init_point:
              "https://sandbox.mercadopago.com.br/checkout/v1/redirect?pref_id=test",
          }),
          { status: 201, headers: { "Content-Type": "application/json" } },
        );
      }
      return originalFetch(input, init);
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/rides/${serviceId}/checkout-pro`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "ride-sandbox-checkout",
        },
      },
    );
    expect(response.status).toBe(201);
    expect(await response.json()).toMatchObject({
      preferenceId: "sandbox-preference-123",
      checkoutUrl:
        "https://www.mercadopago.com.br/checkout/v1/redirect?pref_id=live",
      amount: 0.5,
      status: "PENDING",
    });
  });
  expect(preferenceBody?.items).toEqual([
    {
      title: "Corrida VeloDireto",
      quantity: 1,
      currency_id: "BRL",
      unit_price: 0.5,
    },
  ]);
  expect(preferenceBody).not.toHaveProperty("payer");
});

it("does not start Mercado Pago payments before the ride is completed", async () => {
  prismaMock.serviceRequest.findUnique.mockResolvedValue({
    ...service,
    status: "ARRIVED",
  });

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/rides/${serviceId}/checkout-pro`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "ride-checkout-too-early",
        },
      },
    );
    expect(response.status).toBe(409);
    expect(await response.json()).toMatchObject({
      error:
        "O pagamento online só pode ser iniciado após a conclusão da corrida",
    });
  });

  expect(prismaMock.paymentTransaction.upsert).not.toHaveBeenCalled();
});

it("creates a split Pix payment for the final fare after completion", async () => {
  const originalFetch = globalThis.fetch;
  prismaMock.serviceRequest.findUnique.mockResolvedValue({
    ...service,
    paymentMethod: "PIX",
  });
  prismaMock.paymentTransaction.upsert.mockResolvedValue({
    id: "55555555-5555-4555-8555-555555555555",
    status: "PENDING",
    amount: 0.5,
    idempotencyKey: "stable-pix-key",
    externalId: null,
  });
  mockLiveProviderConnection();
  let paymentBody: Record<string, unknown> | undefined;
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (String(input).startsWith("https://api.mercadopago.com/")) {
        if (String(input).endsWith("/users/me")) {
          return new Response(
            JSON.stringify({ id: 987, tags: ["normal"] }),
            { status: 200, headers: { "Content-Type": "application/json" } },
          );
        }
        paymentBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
        return new Response(
          JSON.stringify({
            id: "pix-payment-123",
            status: "pending",
            point_of_interaction: {
              transaction_data: { qr_code: "000201pix" },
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
      `${url}/api/v1/payments/mercadopago/rides/${serviceId}/pix`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "ride-pix-at-dropoff",
        },
      },
    );
    expect(response.status).toBe(201);
    expect(await response.json()).toMatchObject({
      paymentId: "pix-payment-123",
      amount: 0.5,
      status: "pending",
    });
  });

  expect(paymentBody).toMatchObject({
    transaction_amount: 0.5,
    payment_method_id: "pix",
    external_reference: serviceId,
    application_fee: 0.01,
  });
});

it("marks a Checkout Pro ride paid only after matching Mercado Pago payment data", async () => {
  const originalFetch = globalThis.fetch;
  prismaMock.serviceRequest.findUnique
    .mockResolvedValueOnce(service)
    .mockResolvedValueOnce({
      clientId: authState.userId,
      paymentStatus: "PAID",
    });
  prismaMock.paymentTransaction.findFirst.mockResolvedValue({
    id: "55555555-5555-4555-8555-555555555555",
    method: "MERCADOPAGO_CHECKOUT_PRO",
    status: "PENDING",
    amount: 0.5,
    externalId: "preference-123",
    providerPayload: {
      type: "checkout_preference",
      processedPaymentIds: ["987653"],
    },
  });
  prismaMock.tx.serviceRequest.updateMany.mockResolvedValue({ count: 1 });
  prismaMock.tx.paymentTransaction.updateMany.mockResolvedValue({ count: 1 });
  mockLiveProviderConnection();
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (String(input).startsWith("https://api.mercadopago.com/")) {
        if (String(input).endsWith("/users/me")) {
          return new Response(
            JSON.stringify({ id: 987, tags: ["normal"] }),
            { status: 200, headers: { "Content-Type": "application/json" } },
          );
        }
        return new Response(
          JSON.stringify({
            results: [
              {
                id: 987653,
                status: "rejected",
                preference_id: "preference-123",
                external_reference: serviceId,
                transaction_amount: 0.5,
                payment_type_id: "credit_card",
                currency_id: "BRL",
              },
              {
                id: 987654,
                status: "approved",
                preference_id: "preference-123",
                external_reference: serviceId,
                transaction_amount: 0.5,
                payment_type_id: "credit_card",
                currency_id: "BRL",
              },
            ],
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      return originalFetch(input, init);
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/rides/${serviceId}/status`,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      paymentStatus: "PAID",
      paymentMethod: "MP_CHECKOUT",
      providerStatus: "approved",
    });
  });

  expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
    expect.objectContaining({
      where: expect.objectContaining({
        id: serviceId,
        paymentMethod: "MP_CHECKOUT",
      }),
      data: expect.objectContaining({
        paymentStatus: "PAID",
        paymentExternalId: "987654",
      }),
    }),
  );
  expect(prismaMock.tx.paymentTransaction.updateMany).toHaveBeenCalledWith(
    expect.objectContaining({
      data: {
        status: "PAID",
        providerPayload: {
          type: "checkout_preference",
          processedPaymentIds: ["987653", "987654"],
        },
      },
    }),
  );
});

it("returns to the ride in the app without treating the redirect as payment proof", async () => {
  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/checkout-return?serviceId=${serviceId}`,
      { redirect: "manual" },
    );
    expect(response.status).toBe(303);
    expect(response.headers.get("location")).toBe(
      `flowai:///client/ride-details/${serviceId}?checkout=returned`,
    );
    expect(prismaMock.serviceRequest.updateMany).not.toHaveBeenCalled();
  });
});
