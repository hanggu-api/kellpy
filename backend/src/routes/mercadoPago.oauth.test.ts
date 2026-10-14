import { afterEach, expect, it, vi } from "vitest";
import { createHash } from "node:crypto";
import express from "express";
import type { AddressInfo } from "node:net";
import router from "./mercadoPago";
import logger from "../lib/logger";

const prismaMock = vi.hoisted(() => ({
  mercadoPagoOAuthState: {
    findUnique: vi.fn(),
    updateMany: vi.fn(),
  },
  mercadoPagoConnection: { upsert: vi.fn() },
}));
const mercadoPagoEnvironmentMock = vi.hoisted(() => ({
  sandboxMode: false,
}));

vi.mock("../lib/prisma", () => ({
  prisma: prismaMock,
}));
vi.mock("../lib/rateLimit", () => ({
  userRateLimit: (_req: unknown, _res: unknown, next: () => void) => next(),
}));
vi.mock("../lib/config", () => ({
  config: {
    mercadoPagoClientId: "client-id",
    mercadoPagoClientSecret: "client-secret",
    mercadoPagoRedirectUri:
      "https://api.example.test/api/v1/payments/mercadopago/callback",
    mercadoPagoEncryptionKey: "a".repeat(64),
    get mercadoPagoSandboxMode() {
      return mercadoPagoEnvironmentMock.sandboxMode;
    },
  },
}));
vi.mock("../lib/mercadoPagoEncryption", () => ({
  decryptMercadoPagoSecret: vi.fn(() => "code-verifier"),
  encryptMercadoPagoSecret: vi.fn(() => "encrypted-token"),
}));

afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  vi.clearAllMocks();
  mercadoPagoEnvironmentMock.sandboxMode = false;
});

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use("/api/v1/payments/mercadopago", router);
  app.use(
    (
      error: Error,
      _req: express.Request,
      res: express.Response,
      _next: express.NextFunction,
    ) => {
      res.status(502).json({ error: error.message });
    },
  );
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

it("serves configured and legacy OAuth callback paths without requiring an API token", async () => {
  await withApi(async (url) => {
    for (const path of ["/callback", "/oauth/callback"]) {
      const response = await fetch(`${url}/api/v1/payments/mercadopago${path}`);
      expect(response.status).toBe(400);
      expect(response.headers.get("content-type")).toContain("text/html");
      expect(await response.text()).toContain("Autorização inválida");
    }
  });
});

it("returns to the mobile app after saving a successful OAuth connection", async () => {
  const originalFetch = globalThis.fetch;
  const state = "valid-oauth-state";
  prismaMock.mercadoPagoOAuthState.findUnique.mockResolvedValue({
    id: "oauth-state-1",
    providerId: "provider-1",
    stateHash: createHash("sha256").update(state).digest("hex"),
    codeVerifierEncrypted: "encrypted-verifier",
    consumedAt: null,
    expiresAt: new Date(Date.now() + 60_000),
  });
  prismaMock.mercadoPagoOAuthState.updateMany.mockResolvedValue({ count: 1 });
  prismaMock.mercadoPagoConnection.upsert.mockResolvedValue({});
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (String(input).startsWith("https://api.mercadopago.com/")) {
        if (String(input).endsWith("/users/me")) {
          return new Response(
            JSON.stringify({ id: 123, tags: ["normal"] }),
            { status: 200, headers: { "Content-Type": "application/json" } },
          );
        }
        return new Response(
          JSON.stringify({
            access_token: "access-token",
            refresh_token: "refresh-token",
            user_id: 123,
            expires_in: 3600,
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      return originalFetch(input, init);
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/callback?code=oauth-code&state=${state}`,
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toBe("no-store");
    const html = await response.text();
    expect(html).toContain(
      "flowai:///provider/connect-onboarding?mercadopago=connected",
    );
    expect(html).toContain("window.location.replace(");
    expect(html).toContain('class="button"');
    expect(html).toContain("Conta Mercado Pago conectada");
    expect(prismaMock.mercadoPagoConnection.upsert).toHaveBeenCalledOnce();
  });
});

it("logs only safe OAuth rejection details when the token exchange fails", async () => {
  const originalFetch = globalThis.fetch;
  const state = "oauth-rejected-state";
  prismaMock.mercadoPagoOAuthState.findUnique.mockResolvedValue({
    id: "oauth-state-rejected",
    providerId: "provider-rejected",
    stateHash: createHash("sha256").update(state).digest("hex"),
    codeVerifierEncrypted: "encrypted-verifier",
    consumedAt: null,
    expiresAt: new Date(Date.now() + 60_000),
  });
  prismaMock.mercadoPagoOAuthState.updateMany.mockResolvedValue({ count: 1 });
  const warnSpy = vi.spyOn(logger, "warn").mockImplementation(() => logger);
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (String(input) === "https://api.mercadopago.com/oauth/token") {
        return Response.json(
          {
            error: "invalid_client",
            access_token: "must-not-be-logged",
            client_secret: "must-not-be-logged",
          },
          { status: 401 },
        );
      }
      return originalFetch(input, init);
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/callback?code=oauth-code&state=${state}`,
    );
    expect(response.status).toBe(502);
  });

  expect(warnSpy).toHaveBeenCalledWith(
    "Mercado Pago OAuth authorization-code exchange failed",
    {
      operation: "oauth_token_exchange",
      status: 401,
      upstreamCode: "invalid_client",
    },
  );
  expect(prismaMock.mercadoPagoConnection.upsert).not.toHaveBeenCalled();
});

it("connects a Mercado Pago test seller only in sandbox mode", async () => {
  const originalFetch = globalThis.fetch;
  const state = "valid-sandbox-oauth-state";
  mercadoPagoEnvironmentMock.sandboxMode = true;
  prismaMock.mercadoPagoOAuthState.findUnique.mockResolvedValue({
    id: "oauth-state-sandbox",
    providerId: "provider-test",
    stateHash: createHash("sha256").update(state).digest("hex"),
    codeVerifierEncrypted: "encrypted-verifier",
    consumedAt: null,
    expiresAt: new Date(Date.now() + 60_000),
  });
  prismaMock.mercadoPagoOAuthState.updateMany.mockResolvedValue({ count: 1 });
  prismaMock.mercadoPagoConnection.upsert.mockResolvedValue({});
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
        return new Response(
          JSON.stringify({
            access_token: "APP_USR-test-seller-access-token",
            refresh_token: "test-refresh-token",
            user_id: 987,
            expires_in: 3600,
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      return originalFetch(input, init);
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/callback?code=sandbox-code&state=${state}`,
    );
    expect(response.status).toBe(200);
    expect(await response.text()).toContain("Conta Mercado Pago conectada");
  });

  expect(prismaMock.mercadoPagoConnection.upsert).toHaveBeenCalledWith(
    expect.objectContaining({
      create: expect.objectContaining({ mercadoPagoUserId: "987" }),
    }),
  );
});

it("rejects a live seller login while Mercado Pago sandbox mode is enabled", async () => {
  const originalFetch = globalThis.fetch;
  const state = "live-seller-in-sandbox-state";
  mercadoPagoEnvironmentMock.sandboxMode = true;
  prismaMock.mercadoPagoOAuthState.findUnique.mockResolvedValue({
    id: "oauth-state-live",
    providerId: "provider-test",
    stateHash: createHash("sha256").update(state).digest("hex"),
    codeVerifierEncrypted: "encrypted-verifier",
    consumedAt: null,
    expiresAt: new Date(Date.now() + 60_000),
  });
  prismaMock.mercadoPagoOAuthState.updateMany.mockResolvedValue({ count: 1 });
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
            access_token: "APP_USR-live-access-token",
            refresh_token: "live-refresh-token",
            user_id: 987,
            expires_in: 3600,
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      return originalFetch(input, init);
    }),
  );

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/api/v1/payments/mercadopago/callback?code=live-code&state=${state}`,
    );
    expect(response.status).toBe(409);
    expect(await response.text()).toContain(
      "Autorize uma conta de vendedor de teste do Mercado Pago",
    );
  });

  expect(prismaMock.mercadoPagoConnection.upsert).not.toHaveBeenCalled();
});
