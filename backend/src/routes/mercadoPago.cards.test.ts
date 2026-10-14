import { afterEach, expect, it, vi } from "vitest";
import express from "express";
import type { AddressInfo } from "node:net";
import type { AuthUser } from "../lib/auth";

const prismaMock = vi.hoisted(() => ({
  mercadoPagoCustomer: {
    findUnique: vi.fn(),
    create: vi.fn(),
    update: vi.fn(),
  },
  user: { findUnique: vi.fn() },
}));
const authState = vi.hoisted(() => ({
  userId: "11111111-1111-4111-8111-111111111111",
  role: "CLIENT" as AuthUser["role"],
}));
const featureState = vi.hoisted(() => ({
  savedCardsEnabled: false,
  sandboxMode: true,
  platformAccessToken: "platform-sandbox-access-token" as string | null,
  platformPublicKey: "platform-sandbox-public-key" as string | null,
}));
const loggerMock = vi.hoisted(() => ({
  warn: vi.fn(),
  info: vi.fn(),
  error: vi.fn(),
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
    get mercadoPagoSandboxMode() {
      return featureState.sandboxMode;
    },
    get mercadoPagoPlatformAccessToken() {
      return featureState.platformAccessToken;
    },
    get mercadoPagoPlatformPublicKey() {
      return featureState.platformPublicKey;
    },
    get mercadoPagoSavedCardsEnabled() {
      return featureState.savedCardsEnabled;
    },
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
vi.mock("../lib/logger", () => ({ default: loggerMock }));

import router from "./mercadoPago";

const customer = {
  id: "local-customer-id",
  externalCustomerId: "mp-customer-id",
};

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json());
  app.use((_req, res, next) => {
    res.setHeader("x-request-id", "test-request-id");
    next();
  });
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
  authState.role = "CLIENT";
  featureState.savedCardsEnabled = true;
  featureState.sandboxMode = true;
  featureState.platformAccessToken = "platform-sandbox-access-token";
  featureState.platformPublicKey = "platform-sandbox-public-key";
});

it("exposes only the configured public key for card tokenization", async () => {
  await withApi(async (url) => {
    const response = await fetch(`${url}/api/v1/payments/mercadopago/cards/config`);
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({
      enabled: true,
      publicKey: "platform-sandbox-public-key",
      sandboxMode: true,
      reason: null,
    });
  });
});

it("recreates a missing sandbox customer before listing saved cards", async () => {
  prismaMock.mercadoPagoCustomer.findUnique.mockResolvedValue(customer);
  prismaMock.user.findUnique.mockResolvedValue({ name: "Maria Silva" });
  prismaMock.mercadoPagoCustomer.update.mockResolvedValue({});

  const externalRequests: Array<{
    url: string;
    method: string;
    body: unknown;
  }> = [];
  const originalFetch = globalThis.fetch;
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input);
      if (!url.startsWith("https://api.mercadopago.com/")) {
        return originalFetch(input, init);
      }
      externalRequests.push({
        url,
        method: init?.method ?? "GET",
        body: init?.body ? JSON.parse(String(init.body)) : null,
      });
      if (url.includes("/v1/customers/search")) {
        return Response.json({ results: [] });
      }
      if (url.endsWith("/v1/customers")) {
        return Response.json(
          { id: "replacement-test-customer-id" },
          { status: 201 },
        );
      }
      if (url.includes("/mp-customer-id/cards")) {
        return Response.json(
          { error: "not_found", message: "customer not found" },
          { status: 404 },
        );
      }
      return Response.json([]);
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(`${url}/api/v1/payments/mercadopago/cards`);
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ cards: [] });
  });

  expect(externalRequests.map((request) => request.method)).toEqual([
    "GET",
    "GET",
    "POST",
    "GET",
  ]);
  expect(externalRequests[1].body).toEqual(null);
  expect(externalRequests[2].body).toMatchObject({
    email: expect.stringMatching(/^test_payer_\d{1,10}@testuser\.com$/),
    first_name: "Maria",
    last_name: "Silva",
    metadata: { flowai_user_id: authState.userId },
  });
  expect(externalRequests[3].url).toContain(
    "/v1/customers/replacement-test-customer-id/cards",
  );
  expect(prismaMock.mercadoPagoCustomer.update).toHaveBeenCalledWith({
    where: { id: customer.id },
    data: { externalCustomerId: "replacement-test-customer-id" },
  });
});

it("does not recreate a missing customer when listing production cards", async () => {
  featureState.sandboxMode = false;
  prismaMock.mercadoPagoCustomer.findUnique.mockResolvedValue(customer);

  const externalRequests: string[] = [];
  const originalFetch = globalThis.fetch;
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input);
      if (!url.startsWith("https://api.mercadopago.com/")) {
        return originalFetch(input, init);
      }
      externalRequests.push(url);
      return Response.json(
        { error: "not_found", message: "customer not found" },
        { status: 404 },
      );
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(`${url}/api/v1/payments/mercadopago/cards`);
    expect(response.status).toBe(502);
  });

  expect(externalRequests).toHaveLength(1);
  expect(prismaMock.user.findUnique).not.toHaveBeenCalled();
  expect(prismaMock.mercadoPagoCustomer.update).not.toHaveBeenCalled();
});

it("creates or reuses the passenger customer and stores only a Mercado Pago token", async () => {
  featureState.platformAccessToken = "save-card-platform-access-token";
  prismaMock.user.findUnique.mockResolvedValue({
    email: "passageiro@example.test",
    name: "Maria Silva",
  });
  prismaMock.mercadoPagoCustomer.findUnique
    .mockResolvedValueOnce(null)
    .mockResolvedValueOnce(customer);
  prismaMock.mercadoPagoCustomer.create.mockResolvedValue(customer);
  prismaMock.mercadoPagoCustomer.update.mockResolvedValue({});

  const externalRequests: Array<{
    url: string;
    method: string;
    authorization: string | null;
    body: unknown;
  }> = [];
  const originalFetch = globalThis.fetch;
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input);
      if (!url.startsWith("https://api.mercadopago.com/")) {
        return originalFetch(input, init);
      }
      externalRequests.push({
        url,
        method: init?.method ?? "GET",
        authorization: new Headers(init?.headers).get("Authorization"),
        body: init?.body ? JSON.parse(String(init.body)) : null,
      });
      if (url.includes("/v1/customers/search")) {
        return Response.json({ results: [] });
      }
      if (url.endsWith("/v1/customers")) {
        return Response.json({ id: "mp-customer-id" }, { status: 201 });
      }
      return Response.json(
        {
          id: "mp-card-id",
          last_four_digits: "4242",
          expiration_month: 12,
          expiration_year: 2030,
          payment_method: { name: "Visa" },
        },
        { status: 201 },
      );
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(`${url}/api/v1/payments/mercadopago/cards`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token: "mp-single-use-card-token", consent: true }),
    });
    expect(response.status).toBe(201);
    expect(await response.json()).toEqual({
      card: {
        id: "mp-card-id",
        brand: "Visa",
        last4: "4242",
        expMonth: 12,
        expYear: 2030,
      },
    });
  });

  expect(externalRequests.map((request) => request.method)).toEqual([
    "GET",
    "POST",
    "POST",
  ]);
  expect(
    externalRequests.every((request) =>
      request.authorization?.startsWith("Bearer "),
    ),
  ).toBe(true);
  const sandboxCustomerEmail = new URL(externalRequests[0].url).searchParams.get(
    "email",
  );
  expect(sandboxCustomerEmail).toMatch(/^test_payer_\d{1,10}@testuser\.com$/);
  expect(externalRequests[1].body).toEqual({
    email: sandboxCustomerEmail,
    first_name: "Maria",
    last_name: "Silva",
    metadata: { flowai_user_id: authState.userId },
  });
  expect(JSON.stringify(externalRequests)).not.toContain(
    "passageiro@example.test",
  );
  expect(externalRequests[2].body).toEqual({
    token: "mp-single-use-card-token",
  });
  expect(JSON.stringify(externalRequests)).not.toContain("4242424242424242");
  expect(prismaMock.mercadoPagoCustomer.update).toHaveBeenCalledWith({
    where: { id: customer.id },
    data: {
      cardStorageConsentAt: expect.any(Date),
      cardStorageConsentVersion: "2026-10-13",
    },
  });
});

it.each([
  [401, { message: "customer belongs to another environment" }],
  [404, { error: "not_found", message: "customer not found" }],
])(
  "replaces a stored sandbox customer rejected with HTTP %i",
  async (upstreamStatus, upstreamBody) => {
  prismaMock.user.findUnique.mockResolvedValue({
    email: "passageiro@example.test",
    name: "Maria Silva",
  });
  prismaMock.mercadoPagoCustomer.findUnique.mockResolvedValue(customer);
  prismaMock.mercadoPagoCustomer.update.mockResolvedValue({});

  const externalRequests: Array<{
    url: string;
    method: string;
    body: unknown;
  }> = [];
  const originalFetch = globalThis.fetch;
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input);
      if (!url.startsWith("https://api.mercadopago.com/")) {
        return originalFetch(input, init);
      }
      externalRequests.push({
        url,
        method: init?.method ?? "GET",
        body: init?.body ? JSON.parse(String(init.body)) : null,
      });
      if (url.endsWith("/cards") && url.includes("mp-customer-id")) {
        return Response.json(upstreamBody, { status: upstreamStatus });
      }
      if (url.includes("/v1/customers/search")) {
        return Response.json({ results: [] });
      }
      if (url.endsWith("/v1/customers")) {
        return Response.json({ id: "replacement-test-customer-id" }, { status: 201 });
      }
      return Response.json(
        {
          id: "replacement-card-id",
          last_four_digits: "4242",
          expiration_month: 12,
          expiration_year: 2030,
          payment_method: { name: "Visa" },
        },
        { status: 201 },
      );
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(`${url}/api/v1/payments/mercadopago/cards`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token: "mp-single-use-card-token", consent: true }),
    });
    expect(response.status).toBe(201);
    expect(await response.json()).toEqual({
      card: {
        id: "replacement-card-id",
        brand: "Visa",
        last4: "4242",
        expMonth: 12,
        expYear: 2030,
      },
    });
  });

  expect(externalRequests.map((request) => request.method)).toEqual([
    "POST",
    "GET",
    "POST",
    "POST",
  ]);
  expect(externalRequests[2].body).toMatchObject({
    email: expect.stringMatching(/^test_payer_\d{1,10}@testuser\.com$/),
    metadata: { flowai_user_id: authState.userId },
  });
  expect(externalRequests[3].url).toContain(
    "/v1/customers/replacement-test-customer-id/cards",
  );
  expect(prismaMock.mercadoPagoCustomer.update).toHaveBeenCalledWith({
    where: { id: customer.id },
    data: {
      externalCustomerId: "replacement-test-customer-id",
      cardStorageConsentAt: expect.any(Date),
      cardStorageConsentVersion: "2026-10-13",
    },
  });
  },
);

it("reports rejected platform credentials without replacing the stored customer", async () => {
  prismaMock.user.findUnique.mockResolvedValue({
    email: "passageiro@example.test",
    name: "Maria Silva",
  });
  prismaMock.mercadoPagoCustomer.findUnique.mockResolvedValue(customer);
  const originalFetch = globalThis.fetch;
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (!String(input).startsWith("https://api.mercadopago.com/")) {
        return originalFetch(input, init);
      }
      if (String(input).endsWith("/cards")) {
        return Response.json({ message: "Unauthorized" }, { status: 401 });
      }
      if (String(input).includes("/v1/customers/search")) {
        return Response.json({ results: [] });
      }
      return Response.json(
        {
          error: "unauthorized",
          message:
            "Unauthorized use of live credentials for 4111 1111 1111 1111 holder@example.test token=eyJhbGciOiJIUzI1NiJ9",
          cause: [{ code: 300, description: "Access denied" }],
        },
        {
          status: 401,
          headers: { "x-request-id": "mp-create-customer-123" },
        },
      );
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(`${url}/api/v1/payments/mercadopago/cards`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token: "mp-single-use-card-token", consent: true }),
    });
    expect(response.status).toBe(502);
    const responseBody = await response.json();
    expect(responseBody).toEqual({
      code: "MERCADOPAGO_CREDENTIALS_REJECTED",
      error: "O Mercado Pago recusou as credenciais ou a permissão desta operação.",
      diagnostics: {
        operation: "customer_create",
        upstreamStatus: 401,
        requestId: "test-request-id",
        upstreamRequestId: "mp-create-customer-123",
        upstreamCode: "300",
        upstreamMessage:
          "unauthorized — Unauthorized use of live credentials for [número redigido] [email redigido] token=[redigido]",
        sandboxCustomerEmail: expect.stringMatching(
          /^test_payer_\d{1,10}@testuser\.com$/,
        ),
        upstreamRequest: {
          endpoint: "/v1/customers",
          method: "POST",
          bodyFields: ["email", "first_name", "last_name", "metadata"],
        },
        upstreamResponse:
          '{"error":"unauthorized","message":"Unauthorized use of live credentials for [número redigido] [email redigido] token=[redigido]","cause":[{"code":300,"description":"Access denied"}]}',
      },
    });
    const serialized = JSON.stringify(responseBody);
    expect(serialized).not.toContain("4111 1111 1111 1111");
    expect(serialized).not.toContain("holder@example.test");
    expect(serialized).not.toContain("eyJhbGciOiJIUzI1NiJ9");
  });

  expect(loggerMock.error).toHaveBeenCalledWith(
    "Mercado Pago saved-card operation failed",
    expect.objectContaining({
      upstreamRequest: {
        method: "POST",
        authorizationScheme: "Bearer",
        contentType: "application/json",
        bodyKeys: ["email", "first_name", "last_name", "metadata"],
      },
      upstreamMessage:
        "unauthorized — Unauthorized use of live credentials for [número redigido] [email redigido] token=[redigido]",
      upstreamResponseBody:
        '{"error":"unauthorized","message":"Unauthorized use of live credentials for [número redigido] [email redigido] token=[redigido]","cause":[{"code":300,"description":"Access denied"}]}',
    }),
  );
  const loggedErrors = JSON.stringify(loggerMock.error.mock.calls);
  expect(loggedErrors).not.toContain("4111 1111 1111 1111");
  expect(loggedErrors).not.toContain("holder@example.test");
  expect(loggedErrors).not.toContain("******");
  expect(prismaMock.mercadoPagoCustomer.update).not.toHaveBeenCalled();
});

it("lists and removes only cards in the authenticated passenger's customer", async () => {
  prismaMock.mercadoPagoCustomer.findUnique.mockResolvedValue(customer);
  const originalFetch = globalThis.fetch;
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (!String(input).startsWith("https://api.mercadopago.com/")) {
        return originalFetch(input, init);
      }
      if (String(input).endsWith("/cards")) {
        return Response.json([
          {
            id: "mp-card-id",
            last_four_digits: "4242",
            expiration_month: 12,
            expiration_year: 2030,
            payment_method: { name: "Visa" },
          },
        ]);
      }
      return Response.json({ id: "mp-card-id" });
    }),
  );

  await withApi(async (url) => {
    const list = await fetch(`${url}/api/v1/payments/mercadopago/cards`);
    expect(await list.json()).toEqual({
      cards: [
        {
          id: "mp-card-id",
          brand: "Visa",
          last4: "4242",
          expMonth: 12,
          expYear: 2030,
        },
      ],
    });
    const removed = await fetch(
      `${url}/api/v1/payments/mercadopago/cards/mp-card-id`,
      { method: "DELETE" },
    );
    expect(removed.status).toBe(204);
  });
});

it("reports rejected platform credentials when removing a saved card", async () => {
  prismaMock.mercadoPagoCustomer.findUnique.mockResolvedValue(customer);
  const originalFetch = globalThis.fetch;
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (!String(input).startsWith("https://api.mercadopago.com/")) {
        return originalFetch(input, init);
      }
      expect(init?.method).toBe("DELETE");
      return Response.json(
        {
          error: "unauthorized",
          message: "Unauthorized use of live credentials",
        },
        {
          status: 401,
          headers: { "x-request-id": "mp-delete-card-456" },
        },
      );
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/cards/mp-card-id`,
      { method: "DELETE" },
    );
    expect(response.status).toBe(502);
    expect(await response.json()).toEqual({
      code: "MERCADOPAGO_CREDENTIALS_REJECTED",
      error: "O Mercado Pago recusou as credenciais ou a permissão desta operação.",
      diagnostics: {
        operation: "card_remove",
        upstreamStatus: 401,
        requestId: "test-request-id",
        upstreamRequestId: "mp-delete-card-456",
        upstreamCode: "unauthorized",
        upstreamMessage: "unauthorized — Unauthorized use of live credentials",
      },
    });
  });
});

it("does not require passenger platform credentials to belong to a Mercado Pago test user", async () => {
  featureState.platformAccessToken = "same-shaped-platform-access-token";
  featureState.platformPublicKey = "same-shaped-platform-public-key";
  prismaMock.mercadoPagoCustomer.findUnique.mockResolvedValue(customer);
  const originalFetch = globalThis.fetch;
  const externalRequest = vi.fn(
    async (input: RequestInfo | URL, init?: RequestInit) => {
      if (!String(input).startsWith("https://api.mercadopago.com/")) {
        return originalFetch(input, init);
      }
      return Response.json([
        {
          id: "mp-card-id",
          last_four_digits: "4242",
          expiration_month: 12,
          expiration_year: 2030,
          payment_method: { name: "Visa" },
        },
      ]);
    },
  );
  vi.stubGlobal("fetch", externalRequest);

  await withApi(async (url) => {
    const configResponse = await fetch(
      `${url}/api/v1/payments/mercadopago/cards/config`,
    );
    expect(await configResponse.json()).toEqual({
      enabled: true,
      publicKey: "same-shaped-platform-public-key",
      sandboxMode: true,
      reason: null,
    });

    const cardsResponse = await fetch(
      `${url}/api/v1/payments/mercadopago/cards`,
    );
    expect(cardsResponse.status).toBe(200);
    expect(await cardsResponse.json()).toEqual({
      cards: [
        {
          id: "mp-card-id",
          brand: "Visa",
          last4: "4242",
          expMonth: 12,
          expYear: 2030,
        },
      ],
    });
  });

  expect(
    externalRequest.mock.calls.filter(([input]) =>
      String(input).startsWith("https://api.mercadopago.com/"),
    ),
  ).toHaveLength(1);
  expect(
    externalRequest.mock.calls.some(([input]) =>
      String(input).endsWith("/users/me"),
    ),
  ).toBe(false);
});

it("allows sandbox credentials without a TEST prefix", async () => {
  featureState.platformAccessToken = "opaque-access-token-from-test-environment";
  featureState.platformPublicKey = "opaque-public-key-from-test-environment";

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/cards/config`,
    );
    expect(await response.json()).toEqual({
      enabled: true,
      publicKey: "opaque-public-key-from-test-environment",
      sandboxMode: true,
      reason: null,
    });
  });
});

it("reports missing public credentials without exposing configured values", async () => {
  featureState.platformPublicKey = null;

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/cards/config`,
    );
    expect(await response.json()).toEqual({
      enabled: false,
      publicKey: null,
      sandboxMode: true,
      reason: "credentials_missing",
    });
  });
});

it("rejects card registration without explicit consent", async () => {
  await withApi(async (url) => {
    const response = await fetch(`${url}/api/v1/payments/mercadopago/cards`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token: "mp-single-use-card-token", consent: false }),
    });
    expect(response.status).toBe(400);
    expect(prismaMock.user.findUnique).not.toHaveBeenCalled();
  });
});

it("keeps card saving disabled until its compliance gate is enabled", async () => {
  featureState.savedCardsEnabled = false;
  featureState.sandboxMode = false;
  featureState.platformAccessToken = "opaque-live-access-token";
  featureState.platformPublicKey = "opaque-live-public-key";
  await withApi(async (url) => {
    const configResponse = await fetch(
      `${url}/api/v1/payments/mercadopago/cards/config`,
    );
    expect(await configResponse.json()).toEqual({
      enabled: false,
      publicKey: null,
      sandboxMode: false,
      reason: "production_gate_disabled",
    });
    const response = await fetch(`${url}/api/v1/payments/mercadopago/cards`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token: "mp-single-use-card-token", consent: true }),
    });
    expect(response.status).toBe(503);
    expect(prismaMock.user.findUnique).not.toHaveBeenCalled();
  });
});

it("allows test-card registration in sandbox without enabling production storage", async () => {
  featureState.savedCardsEnabled = false;
  featureState.sandboxMode = true;
  await withApi(async (url) => {
    const configResponse = await fetch(
      `${url}/api/v1/payments/mercadopago/cards/config`,
    );
    expect(await configResponse.json()).toEqual({
      enabled: true,
      publicKey: "platform-sandbox-public-key",
      sandboxMode: true,
      reason: null,
    });
  });
});
