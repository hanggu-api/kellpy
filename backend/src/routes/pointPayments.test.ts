import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { createHmac } from "node:crypto";
import express from "express";
import type { AddressInfo } from "node:net";
import type { AuthUser } from "../lib/auth";
import logger from "../lib/logger";

const mocks = vi.hoisted(() => {
  const tx = {
    serviceRequest: { updateMany: vi.fn() },
    paymentTransaction: {
      update: vi.fn(),
      updateMany: vi.fn(),
      upsert: vi.fn(),
    },
    provider: { update: vi.fn() },
    mercadoPagoOAuthState: { deleteMany: vi.fn() },
    pointCharge: {
      create: vi.fn(),
      findFirst: vi.fn(),
      findUnique: vi.fn(),
      findMany: vi.fn(),
      update: vi.fn(),
    },
    auditLog: { create: vi.fn() },
  };
  return {
    auth: { userId: "driver-user-1", role: "PROVIDER" as AuthUser["role"] },
    tx,
    prisma: {
      auditLog: { create: vi.fn() },
      serviceRequest: {
        findFirst: vi.fn(),
        findUnique: vi.fn(),
        updateMany: vi.fn(),
      },
      paymentTransaction: {
        create: vi.fn(),
        findFirst: vi.fn(),
        findUnique: vi.fn(),
        update: vi.fn(),
      },
      provider: { findUnique: vi.fn(), update: vi.fn(), updateMany: vi.fn() },
      mercadoPagoOAuthState: {
        findUnique: vi.fn(),
        deleteMany: vi.fn(),
        create: vi.fn(),
        updateMany: vi.fn(),
        update: vi.fn(),
      },
      pointCharge: {
        create: vi.fn(),
        findFirst: vi.fn(),
        findUnique: vi.fn(),
        findMany: vi.fn(),
        update: vi.fn(),
        updateMany: vi.fn(),
      },
      $transaction: vi.fn(
        async (callback: (client: typeof tx) => Promise<unknown>) =>
          callback(tx),
      ),
    },
    paymentEvents: { sendToService: vi.fn(), sendToUser: vi.fn() },
  };
});

vi.mock("../lib/prisma", () => ({ prisma: mocks.prisma }));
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
vi.mock("../lib/mercadoPagoCredentials", () => ({
  decryptMercadoPagoSecret: () => ({
    accessToken: "seller-access-token",
    refreshToken: "seller-refresh-token",
    expiresAt: new Date(Date.now() + 60 * 60_000).toISOString(),
  }),
  encryptMercadoPagoSecret: () => "encrypted",
}));
vi.mock("../lib/logger", () => ({
  default: { info: vi.fn(), warn: vi.fn(), error: vi.fn() },
}));
vi.mock("../lib/ws", () => ({ liveHub: mocks.paymentEvents }));
vi.mock("../lib/config", () => ({
  config: {
    mercadoPagoClientId: "client-id",
    mercadoPagoClientSecret: "client-secret",
    mercadoPagoPointClientId: "point-client-id",
    mercadoPagoPointClientSecret: "point-client-secret",
    mercadoPagoPointRedirectUri: "https://api.example.test/callback",
    mercadoPagoPointWebhookUrl: "https://api.example.test/webhook",
    mercadoPagoPointWebhookSecret: "point-webhook-secret",
    mercadoPagoEncryptionKey: "a".repeat(64),
    mercadoPagoWebhookSecret: "webhook-secret",
    mercadoPagoEnvironment: "production",
    mercadoPagoPointEnvironment: "production",
  },
}));

import router, {
  reconcileStaleStandalonePointCharges,
} from "./pointPayments";

const service = {
  id: "service-1",
  clientId: "client-1",
  providerId: "provider-1",
  provider: {
    id: "provider-1",
    userId: "driver-user-1",
    mercadoPagoPointAccountId: "seller-1",
    mercadoPagoPointCredentialsEncrypted: "encrypted",
    mercadoPagoPointConnectedAt: new Date(),
    mercadoPagoPointDeviceId: "point-1",
  },
  status: "IN_PROGRESS",
  paymentMethod: "MERCADOPAGO_POINT",
  pointTender: "PIX",
  paymentStatus: "PENDING",
  finalAmount: 20,
};

function order(status: string) {
  return {
    id: "order-1",
    status,
    external_reference: service.id,
    currency_id: "BRL",
    transactions: { payments: [{ amount: "20.00" }] },
  };
}

function standaloneOrder(
  chargeId: string,
  status: string,
  amount = "20.00",
  paymentStatus?: string,
) {
  return {
    id: "order-standalone-1",
    status,
    external_reference: chargeId,
    currency_id: "BRL",
    transactions: {
      payments: [{ amount, ...(paymentStatus ? { status: paymentStatus } : {}) }],
    },
  };
}

function pointDevices(operatingMode = "PDV") {
  return new Response(
    JSON.stringify({
      devices: [{ id: "point-1", operating_mode: operatingMode }],
    }),
  );
}

function stubMercadoPagoFetch(
  responses: Response[],
): ReturnType<typeof vi.fn> {
  const appFetch = globalThis.fetch.bind(globalThis);
  const mercadoPagoFetch = vi.fn(
    async (_input: RequestInfo | URL, _init?: RequestInit) => responses.shift(),
  );
  vi.stubGlobal(
    "fetch",
    (input: RequestInfo | URL, init?: RequestInit) => {
      if (String(input).startsWith("http://127.0.0.1:")) {
        return appFetch(input, init);
      }
      return mercadoPagoFetch(input, init);
    },
  );
  return mercadoPagoFetch;
}

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json());
  app.use("/payments/mercadopago-point", router);
  const server = app.listen(0, "127.0.0.1");
  await new Promise<void>((resolve) => server.once("listening", resolve));
  try {
    await run(
      `http://127.0.0.1:${(server.address() as AddressInfo).port}/payments/mercadopago-point`,
    );
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) =>
      server.close((error) => (error ? reject(error) : resolve())),
    );
  }
}

beforeEach(() => {
  mocks.prisma.serviceRequest.findFirst.mockReset().mockResolvedValue(null);
  mocks.prisma.serviceRequest.findUnique.mockReset().mockResolvedValue(service);
  mocks.prisma.serviceRequest.updateMany.mockReset().mockResolvedValue({ count: 1 });
  mocks.prisma.provider.findUnique.mockReset().mockResolvedValue(service.provider);
  mocks.prisma.provider.updateMany.mockReset().mockResolvedValue({ count: 1 });
  mocks.prisma.provider.update.mockReset().mockResolvedValue({});
  mocks.prisma.auditLog.create.mockReset().mockResolvedValue({});
  mocks.prisma.mercadoPagoOAuthState.findUnique.mockReset();
  mocks.prisma.mercadoPagoOAuthState.deleteMany.mockReset();
  mocks.prisma.mercadoPagoOAuthState.create.mockReset().mockResolvedValue({});
  mocks.prisma.mercadoPagoOAuthState.updateMany.mockReset().mockResolvedValue({ count: 1 });
  mocks.prisma.mercadoPagoOAuthState.update.mockReset().mockResolvedValue({});
  mocks.prisma.paymentTransaction.findFirst.mockReset().mockResolvedValue({
    id: "point-transaction-1",
    status: "PENDING",
    externalId: "order-1",
    providerPayload: { provider: "mercadopago_point" },
  });
  mocks.prisma.paymentTransaction.findUnique.mockReset().mockResolvedValue(null);
  mocks.prisma.paymentTransaction.create.mockReset().mockResolvedValue({
    id: "point-transaction-1",
    serviceRequestId: service.id,
    method: "MERCADOPAGO_POINT",
    status: "PENDING",
    amount: 20,
    externalId: null,
  });
  mocks.prisma.paymentTransaction.update.mockReset().mockResolvedValue({});
  mocks.tx.serviceRequest.updateMany.mockReset().mockResolvedValue({ count: 1 });
  mocks.tx.paymentTransaction.update.mockReset().mockResolvedValue({});
  mocks.tx.paymentTransaction.updateMany.mockReset().mockResolvedValue({ count: 1 });
  mocks.tx.paymentTransaction.upsert.mockReset().mockResolvedValue({});
  mocks.tx.provider.update.mockReset().mockResolvedValue({});
  mocks.tx.mercadoPagoOAuthState.deleteMany.mockReset().mockResolvedValue({});
  mocks.tx.auditLog.create.mockReset().mockResolvedValue({});
  mocks.prisma.pointCharge.create.mockReset().mockImplementation(
    async ({ data }: { data: Record<string, unknown> }) => ({
      id: "charge-1",
      ...data,
      status: "PENDING",
      externalId: null,
      paidAt: null,
      canceledAt: null,
      createdAt: new Date(),
    }),
  );
  mocks.prisma.pointCharge.findFirst.mockReset().mockResolvedValue(null);
  mocks.prisma.pointCharge.findUnique.mockReset().mockResolvedValue(null);
  mocks.prisma.pointCharge.findMany.mockReset().mockResolvedValue([]);
  mocks.prisma.pointCharge.update.mockReset().mockImplementation(
    async ({ where, data }: {
      where: { id: string };
      data: Record<string, unknown>;
    }) => ({
      id: where.id,
      providerId: "provider-1",
      amount: 20,
      description: "Venda avulsa",
      status: "PENDING",
      externalId: "order-standalone-1",
      paidAt: null,
      canceledAt: null,
      createdAt: new Date(),
      ...data,
    }),
  );
  mocks.prisma.pointCharge.updateMany.mockReset().mockResolvedValue({ count: 1 });
  mocks.prisma.$transaction.mockReset().mockImplementation(
    async (callback: (client: typeof mocks.tx) => Promise<unknown>) =>
      callback(mocks.tx),
  );
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.clearAllMocks();
});

describe("Standalone Mercado Pago Point charges", () => {
  it("creates an order without a marketplace fee", async () => {
    const fetchMock = stubMercadoPagoFetch([
      pointDevices(),
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "created")),
        { status: 201 },
      ),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/charges`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "idempotency-key": "manual-charge-1",
        },
        body: JSON.stringify({
          amountCents: 2000,
          description: "Venda avulsa",
        }),
      });

      expect(response.status).toBe(201);
      expect(await response.json()).toMatchObject({
        id: "charge-1",
        amount: 20,
        description: "Venda avulsa",
        status: "PENDING",
        orderId: "order-standalone-1",
      });
    });

    expect(fetchMock).toHaveBeenCalledTimes(2);
    const orderOptions = fetchMock.mock.calls[1]?.[1];
    const payload = JSON.parse(String(orderOptions?.body));
    expect(payload).toMatchObject({
      type: "point",
      external_reference: "charge-1",
      description: "Venda avulsa",
      transactions: { payments: [{ amount: "20.00" }] },
      config: { point: { terminal_id: "point-1" } },
    });
    expect(payload).not.toHaveProperty("marketplace_fee");
    expect(payload).not.toHaveProperty("notification_url");
    expect(mocks.prisma.pointCharge.create).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({
          providerId: "provider-1",
          amount: 20,
          idempotencyKey: "provider-1:manual-charge-1",
        }),
      }),
    );
  });

  it("retries a definitive rejection with a new Mercado Pago idempotency key", async () => {
    const rejectionBody = {
      message: "terminal not eligible",
      cause: [{ code: "invalid_terminal_order", description: "Invalid order" }],
      access_token: "seller-access-token",
    };
    const fetchMock = stubMercadoPagoFetch([
      pointDevices(),
      new Response(JSON.stringify(rejectionBody), {
        status: 400,
        headers: { "x-request-id": "request-123" },
      }),
      pointDevices(),
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "created")),
        { status: 201 },
      ),
    ]);
    mocks.prisma.pointCharge.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({
        id: "charge-1",
        providerId: "provider-1",
        amount: 1.5,
        description: "Venda avulsa",
        status: "FAILED",
        externalId: null,
        providerPayload: { retryCount: 1 },
        paidAt: null,
        canceledAt: null,
        createdAt: new Date(),
      });

    await withApi(async (url) => {
      const request = () =>
        fetch(`${url}/provider/charges`, {
          method: "POST",
          headers: {
            "content-type": "application/json",
            "idempotency-key": "manual-charge-1",
          },
          body: JSON.stringify({
            amountCents: 150,
            description: "Venda avulsa",
          }),
        });
      const response = await request();

      expect(response.status).toBe(502);
      expect(await response.json()).toMatchObject({
        code: "POINT_CHARGE_REJECTED",
        error: "O Mercado Pago recusou a cobrança na maquininha.",
      });
      const retry = await request();
      expect(retry.status).toBe(200);
    });

    expect(fetchMock).toHaveBeenCalledTimes(4);
    const firstOrderOptions = fetchMock.mock.calls[1]?.[1];
    const retryOrderOptions = fetchMock.mock.calls[3]?.[1];
    expect(firstOrderOptions?.headers?.["X-Idempotency-Key"]).not.toBe(
      retryOrderOptions?.headers?.["X-Idempotency-Key"],
    );

    const failedUpdate = mocks.prisma.pointCharge.update.mock.calls[0]?.[0];
    const providerPayload = failedUpdate?.data.providerPayload as {
      provider: string;
      error: string;
      response: string;
      retryCount: number;
    };
    expect(providerPayload).toMatchObject({
      provider: "mercadopago_point",
      error: "http_400",
      retryCount: 1,
    });
    const storedDiagnostic = JSON.parse(
      providerPayload.response,
    ) as Record<string, unknown>;
    expect(storedDiagnostic.message).toBe("terminal not eligible");
    expect(storedDiagnostic.cause).toEqual([
      { code: "invalid_terminal_order", description: "Invalid order" },
    ]);
    expect(storedDiagnostic.access_token).toBe("[REDACTED]");
    expect(logger.warn).toHaveBeenCalledWith(
      "Mercado Pago standalone Point order creation rejected",
      expect.objectContaining({
        status: 400,
        requestId: "request-123",
        responseBody: expect.not.stringContaining("seller-access-token"),
      }),
    );
  });

  it("reuses the Mercado Pago idempotency key when the result is uncertain", async () => {
    const fetchMock = stubMercadoPagoFetch([
      pointDevices(),
      new Response(JSON.stringify({ message: "gateway timeout" }), {
        status: 500,
      }),
      pointDevices(),
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "created")),
        { status: 201 },
      ),
    ]);
    mocks.prisma.pointCharge.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({
        id: "charge-1",
        providerId: "provider-1",
        amount: 20,
        description: "Venda avulsa",
        status: "PENDING",
        externalId: null,
        providerPayload: null,
        paidAt: null,
        canceledAt: null,
        createdAt: new Date(),
      });

    await withApi(async (url) => {
      const request = () =>
        fetch(`${url}/provider/charges`, {
          method: "POST",
          headers: {
            "content-type": "application/json",
            "idempotency-key": "manual-charge-uncertain",
          },
          body: JSON.stringify({
            amountCents: 2000,
            description: "Venda avulsa",
          }),
        });
      const response = await request();
      expect(response.status).toBe(502);
      expect(await response.json()).toMatchObject({
        code: "POINT_CHARGE_RESULT_UNCERTAIN",
      });

      const retry = await request();
      expect(retry.status).toBe(200);
    });

    const firstOrderOptions = fetchMock.mock.calls[1]?.[1];
    const retryOrderOptions = fetchMock.mock.calls[3]?.[1];
    expect(firstOrderOptions?.headers?.["X-Idempotency-Key"]).toBe(
      retryOrderOptions?.headers?.["X-Idempotency-Key"],
    );
  });

  it("rejects amounts outside the supported range before contacting Mercado Pago", async () => {
    const fetchMock = stubMercadoPagoFetch([]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/charges`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "idempotency-key": "manual-charge-1",
        },
        body: JSON.stringify({ amountCents: 0 }),
      });

      expect(response.status).toBe(400);
      expect(await response.json()).toMatchObject({
        code: "POINT_CHARGE_INVALID",
      });
    });

    expect(fetchMock).not.toHaveBeenCalled();
    expect(mocks.prisma.pointCharge.create).not.toHaveBeenCalled();
  });

  it("confirms cancellation only after Mercado Pago reports a canceled order", async () => {
    const charge = {
      id: "charge-1",
      providerId: "provider-1",
      amount: 20,
      description: "Venda avulsa",
      status: "PENDING",
      externalId: "order-standalone-1",
      paidAt: null,
      canceledAt: null,
      createdAt: new Date(),
    };
    mocks.prisma.pointCharge.findFirst.mockResolvedValueOnce(charge);
    const fetchMock = stubMercadoPagoFetch([
      new Response(
        JSON.stringify(
          standaloneOrder("charge-1", "created"),
        ),
      ),
      new Response(null, { status: 200 }),
      new Response(
        JSON.stringify(
          standaloneOrder("charge-1", "cancelled"),
        ),
      ),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/charges/charge-1/cancel`, {
        method: "POST",
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        id: "charge-1",
        status: "FAILED",
        canceledAt: expect.any(String),
      });
    });

    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(fetchMock.mock.calls[1]?.[0]).toBe(
      "https://api.mercadopago.com/v1/orders/order-standalone-1/cancel",
    );
    expect(mocks.prisma.pointCharge.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { id: "charge-1", status: "PENDING" },
        data: expect.objectContaining({
          providerPayload: expect.objectContaining({
            cancellationRequested: true,
          }),
        }),
      }),
    );
  });

  it("explains when Mercado Pago cannot cancel after loading the order at the terminal", async () => {
    const charge = {
      id: "charge-1",
      providerId: "provider-1",
      amount: 20,
      description: "Venda avulsa",
      status: "PENDING",
      externalId: "order-standalone-1",
      paidAt: null,
      canceledAt: null,
      createdAt: new Date(),
    };
    mocks.prisma.pointCharge.findFirst.mockResolvedValueOnce(charge);
    const terminalOrder = () =>
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "at_terminal")),
      );
    const fetchMock = stubMercadoPagoFetch([
      terminalOrder(),
      new Response(
        JSON.stringify({
          errors: [
            {
              code: "cannot_cancel_order",
              message:
                "the order must be in 'created' status to be canceled",
            },
          ],
        }),
        { status: 409 },
      ),
      terminalOrder(),
      terminalOrder(),
      terminalOrder(),
      terminalOrder(),
      terminalOrder(),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/charges/charge-1/cancel`, {
        method: "POST",
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: "POINT_CHARGE_CANNOT_CANCEL_AT_TERMINAL",
        error: expect.stringContaining("até 5 minutos"),
        charge: { id: "charge-1", status: "PENDING" },
      });
    });

    expect(fetchMock).toHaveBeenCalledTimes(7);
  });

  it("automatically cancels a stale order that never reached the Point terminal", async () => {
    const charge = {
      id: "charge-1",
      providerId: "provider-1",
      amount: 20,
      description: "Venda avulsa",
      status: "PENDING",
      externalId: "order-standalone-1",
      providerPayload: {
        provider: "mercadopago_point",
        orderId: "order-standalone-1",
        orderStatus: "created",
      },
      paidAt: null,
      canceledAt: null,
      createdAt: new Date(Date.now() - 2 * 60_000),
    };
    mocks.prisma.pointCharge.findFirst.mockResolvedValueOnce(charge);
    const fetchMock = stubMercadoPagoFetch([
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "created")),
      ),
      new Response(null, { status: 200 }),
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "cancelled")),
      ),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/charges/charge-1`);

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        id: "charge-1",
        status: "FAILED",
        canceledAt: expect.any(String),
      });
    });

    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(fetchMock.mock.calls[1]?.[0]).toBe(
      "https://api.mercadopago.com/v1/orders/order-standalone-1/cancel",
    );
    expect(mocks.prisma.pointCharge.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { id: "charge-1", status: "PENDING" },
        data: {
          providerPayload: expect.objectContaining({
            cancellationRequested: true,
            cancellationReason: "terminal_not_loaded",
          }),
        },
      }),
    );
  });

  it("recovers stale terminal orders without an app request", async () => {
    const charge = {
      id: "charge-1",
      providerId: "provider-1",
      amount: 20,
      description: "Venda avulsa",
      status: "PENDING",
      externalId: "order-standalone-1",
      providerPayload: {
        provider: "mercadopago_point",
        orderId: "order-standalone-1",
        orderStatus: "created",
      },
      paidAt: null,
      canceledAt: null,
      createdAt: new Date(Date.now() - 2 * 60_000),
    };
    mocks.prisma.pointCharge.findMany.mockResolvedValueOnce([charge]);
    const fetchMock = stubMercadoPagoFetch([
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "created")),
      ),
      new Response(null, { status: 200 }),
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "cancelled")),
      ),
    ]);

    await reconcileStaleStandalonePointCharges();

    expect(mocks.prisma.pointCharge.findMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: expect.objectContaining({
          status: "PENDING",
          externalId: { not: null },
        }),
        take: 5,
      }),
    );
    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(mocks.prisma.pointCharge.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { id: "charge-1", status: "PENDING" },
        data: {
          providerPayload: expect.objectContaining({
            cancellationRequested: true,
            cancellationReason: "terminal_not_loaded",
          }),
        },
      }),
    );
  });

  it("releases an old order canceled by the Point terminal", async () => {
    const charge = {
      id: "charge-1",
      providerId: "provider-1",
      amount: 20,
      description: "Venda avulsa",
      status: "PENDING",
      externalId: "order-standalone-1",
      providerPayload: {
        provider: "mercadopago_point",
        orderId: "order-standalone-1",
        orderStatus: "canceled",
      },
      paidAt: null,
      canceledAt: null,
      createdAt: new Date(Date.now() - 2 * 60_000),
    };
    mocks.prisma.pointCharge.findMany.mockResolvedValueOnce([charge]);
    const fetchMock = stubMercadoPagoFetch([
      new Response(
        JSON.stringify(
          standaloneOrder("charge-1", "canceled", "20.00", "canceled"),
        ),
      ),
    ]);

    await reconcileStaleStandalonePointCharges();

    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(fetchMock.mock.calls[0]?.[0]).toBe(
      "https://api.mercadopago.com/v1/orders/order-standalone-1",
    );
    expect(mocks.prisma.pointCharge.updateMany).toHaveBeenLastCalledWith(
      expect.objectContaining({
        where: { id: "charge-1", status: { not: "PAID" } },
        data: expect.objectContaining({
          status: "FAILED",
          canceledAt: expect.any(Date),
          providerPayload: {
            provider: "mercadopago_point",
            orderId: "order-standalone-1",
            orderStatus: "canceled",
          },
        }),
      }),
    );
  });

  it("does not automatically cancel an order already at the Point terminal", async () => {
    const charge = {
      id: "charge-1",
      providerId: "provider-1",
      amount: 20,
      description: "Venda avulsa",
      status: "PENDING",
      externalId: "order-standalone-1",
      providerPayload: {
        provider: "mercadopago_point",
        orderId: "order-standalone-1",
        orderStatus: "at_terminal",
      },
      paidAt: null,
      canceledAt: null,
      createdAt: new Date(Date.now() - 2 * 60_000),
    };
    mocks.prisma.pointCharge.findFirst.mockResolvedValueOnce(charge);
    const fetchMock = stubMercadoPagoFetch([
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "at_terminal")),
      ),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/charges/charge-1`);

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        id: "charge-1",
        status: "PENDING",
        canceledAt: null,
      });
    });

    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(fetchMock.mock.calls[0]?.[0]).toBe(
      "https://api.mercadopago.com/v1/orders/order-standalone-1",
    );
  });

  it("retries an already requested cancellation for an order at the terminal", async () => {
    const charge = {
      id: "charge-1",
      providerId: "provider-1",
      amount: 20,
      description: "Venda avulsa",
      status: "PENDING",
      externalId: "order-standalone-1",
      providerPayload: {
        provider: "mercadopago_point",
        orderId: "order-standalone-1",
        orderStatus: "at_terminal",
        cancellationRequested: true,
      },
      paidAt: null,
      canceledAt: null,
      createdAt: new Date(Date.now() - 2 * 60_000),
    };
    mocks.prisma.pointCharge.findMany.mockResolvedValueOnce([charge]);
    const fetchMock = stubMercadoPagoFetch([
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "at_terminal")),
      ),
      new Response(null, { status: 200 }),
      new Response(
        JSON.stringify(
          standaloneOrder("charge-1", "canceled", "20.00", "canceled"),
        ),
      ),
    ]);

    await reconcileStaleStandalonePointCharges();

    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(fetchMock.mock.calls[1]?.[0]).toBe(
      "https://api.mercadopago.com/v1/orders/order-standalone-1/cancel",
    );
    expect(mocks.prisma.pointCharge.updateMany).toHaveBeenLastCalledWith(
      expect.objectContaining({
        where: { id: "charge-1", status: { not: "PAID" } },
        data: expect.objectContaining({
          status: "FAILED",
          canceledAt: expect.any(Date),
          providerPayload: expect.objectContaining({
            cancellationRequested: true,
          }),
        }),
      }),
    );
  });

  it("retries order lookup while Mercado Pago processes cancellation", async () => {
    const charge = {
      id: "charge-1",
      providerId: "provider-1",
      amount: 20,
      description: "Venda avulsa",
      status: "PENDING",
      externalId: "order-standalone-1",
      paidAt: null,
      canceledAt: null,
      createdAt: new Date(),
    };
    mocks.prisma.pointCharge.findFirst.mockResolvedValueOnce(charge);
    const fetchMock = stubMercadoPagoFetch([
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "created")),
      ),
      new Response(null, { status: 200 }),
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "created")),
      ),
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "cancelled")),
      ),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/charges/charge-1/cancel`, {
        method: "POST",
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        id: "charge-1",
        status: "FAILED",
        canceledAt: expect.any(String),
      });
    });

    expect(fetchMock).toHaveBeenCalledTimes(4);
  });

  it("keeps a canceled order pending when its payment method is still changing", async () => {
    const charge = {
      id: "charge-1",
      providerId: "provider-1",
      amount: 20,
      description: "Venda avulsa",
      status: "PENDING",
      externalId: "order-standalone-1",
      providerPayload: null,
      paidAt: null,
      canceledAt: null,
      createdAt: new Date(),
    };
    mocks.prisma.pointCharge.findFirst.mockResolvedValue(charge);
    stubMercadoPagoFetch([
      new Response(
        JSON.stringify(
          standaloneOrder("charge-1", "cancelled", "20.00", "cancelled"),
        ),
      ),
      new Response(
        JSON.stringify(
          standaloneOrder("charge-1", "cancelled", "20.00", "processed"),
        ),
      ),
    ]);

    await withApi(async (url) => {
      const pendingResponse = await fetch(
        `${url}/provider/charges/charge-1`,
      );
      expect(pendingResponse.status).toBe(200);
      expect(await pendingResponse.json()).toMatchObject({
        id: "charge-1",
        status: "PENDING",
        canceledAt: null,
      });

      const paidResponse = await fetch(`${url}/provider/charges/charge-1`);
      expect(paidResponse.status).toBe(200);
      expect(await paidResponse.json()).toMatchObject({
        id: "charge-1",
        status: "PAID",
        canceledAt: null,
      });
    });
  });

  it("reconciles an older unconfirmed canceled charge that later settled", async () => {
    const charge = {
      id: "charge-1",
      providerId: "provider-1",
      amount: 20,
      description: "Venda avulsa",
      status: "FAILED",
      externalId: "order-standalone-1",
      providerPayload: {
        provider: "mercadopago_point",
        orderStatus: "cancelled",
      },
      paidAt: null,
      canceledAt: new Date(),
      createdAt: new Date(),
    };
    mocks.prisma.pointCharge.findFirst.mockResolvedValue(charge);
    stubMercadoPagoFetch([
      new Response(
        JSON.stringify(
          standaloneOrder("charge-1", "cancelled", "20.00", "processed"),
        ),
      ),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/charges/charge-1`);

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        id: "charge-1",
        status: "PAID",
        canceledAt: null,
      });
    });
  });

  it("reconciles standalone charge status from the signed webhook", async () => {
    const charge = {
      id: "charge-1",
      providerId: "provider-1",
      amount: 20,
      status: "PENDING",
      externalId: "order-standalone-1",
    };
    mocks.prisma.pointCharge.findUnique.mockResolvedValueOnce(charge);
    const timestamp = String(Date.now());
    const requestId = "request-123";
    const dataId = "order-standalone-1";
    const manifest =
      `id:${dataId};request-id:${requestId};ts:${timestamp};`;
    const signature = createHmac("sha256", "point-webhook-secret")
      .update(manifest)
      .digest("hex");
    stubMercadoPagoFetch([
      new Response(
        JSON.stringify(
          standaloneOrder("charge-1", "processed"),
        ),
      ),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhook`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "x-request-id": requestId,
          "x-signature": `ts=${timestamp},v1=${signature}`,
        },
        body: JSON.stringify({
          type: "order",
          user_id: "seller-1",
          data: { id: dataId },
        }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ received: true });
    });

    expect(mocks.prisma.pointCharge.findUnique).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { externalId: dataId },
        select: expect.objectContaining({ providerPayload: true }),
      }),
    );
    expect(mocks.prisma.pointCharge.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { id: "charge-1", status: { not: "PAID" } },
        data: expect.objectContaining({
          status: "PAID",
          paidAt: expect.any(Date),
        }),
      }),
    );
  });

  it("releases a standalone Point charge after a confirmed cancellation webhook", async () => {
    const charge = {
      id: "charge-1",
      providerId: "provider-1",
      amount: 20,
      status: "PENDING",
      externalId: "order-standalone-1",
      providerPayload: {
        provider: "mercadopago_point",
        orderId: "order-standalone-1",
        orderStatus: "at_terminal",
        cancellationRequested: true,
      },
      paidAt: null,
      canceledAt: null,
      createdAt: new Date(),
    };
    mocks.prisma.pointCharge.findUnique.mockResolvedValueOnce(charge);
    const timestamp = String(Date.now());
    const requestId = "request-cancel-123";
    const dataId = "order-standalone-1";
    const manifest =
      `id:${dataId};request-id:${requestId};ts:${timestamp};`;
    const signature = createHmac("sha256", "point-webhook-secret")
      .update(manifest)
      .digest("hex");
    stubMercadoPagoFetch([
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "cancelled")),
      ),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhook`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "x-request-id": requestId,
          "x-signature": `ts=${timestamp},v1=${signature}`,
        },
        body: JSON.stringify({
          type: "order",
          user_id: "seller-1",
          data: { id: dataId },
        }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ received: true });
    });

    expect(mocks.prisma.pointCharge.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { id: "charge-1", status: { not: "PAID" } },
        data: expect.objectContaining({
          status: "FAILED",
          paidAt: null,
          canceledAt: expect.any(Date),
        }),
      }),
    );
  });

  it("does not downgrade a paid standalone charge from a late canceled webhook", async () => {
    const charge = {
      id: "charge-1",
      providerId: "provider-1",
      amount: 20,
      status: "PAID",
      externalId: "order-standalone-1",
      paidAt: new Date(),
      canceledAt: null,
      createdAt: new Date(),
    };
    mocks.prisma.pointCharge.findUnique.mockResolvedValue(charge);
    mocks.prisma.pointCharge.updateMany.mockResolvedValueOnce({ count: 0 });
    const timestamp = String(Date.now());
    const requestId = "request-123";
    const dataId = "order-standalone-1";
    const manifest =
      `id:${dataId};request-id:${requestId};ts:${timestamp};`;
    const signature = createHmac("sha256", "point-webhook-secret")
      .update(manifest)
      .digest("hex");
    stubMercadoPagoFetch([
      new Response(
        JSON.stringify(standaloneOrder("charge-1", "cancelled")),
      ),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhook`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "x-request-id": requestId,
          "x-signature": `ts=${timestamp},v1=${signature}`,
        },
        body: JSON.stringify({
          type: "order",
          user_id: "seller-1",
          data: { id: dataId },
        }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ received: true });
    });

    expect(mocks.prisma.pointCharge.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { id: "charge-1", status: { not: "PAID" } },
      }),
    );
  });
});

describe("Mercado Pago Point disconnect", () => {
  it("removes only the Kelpy link and preserves Mercado Pago authorization", async () => {
    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/disconnect`, {
        method: "POST",
      });

      expect(response.status).toBe(200);
      expect(response.headers.get("cache-control")).toBe("no-store, private");
      expect(await response.json()).toEqual({
        disconnected: true,
        authorizationRevoked: false,
      });
    });

    expect(mocks.prisma.provider.update).not.toHaveBeenCalled();
    expect(mocks.tx.provider.update).toHaveBeenCalledWith({
      where: { id: "provider-1" },
      data: {
        mercadoPagoPointAccountId: null,
        mercadoPagoPointCredentialsEncrypted: null,
        mercadoPagoPointConnectedAt: null,
        mercadoPagoPointDeviceId: null,
        available: false,
      },
    });
    expect(mocks.tx.mercadoPagoOAuthState.deleteMany).toHaveBeenCalledWith({
      where: { providerId: "provider-1", integration: "point" },
    });
  });

  it("blocks disconnect while a Point payment is pending", async () => {
    mocks.prisma.serviceRequest.findFirst
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({ id: "service-pending-point-payment" });

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/disconnect`, {
        method: "POST",
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toEqual({
        error: "Finalize o pagamento Point pendente antes de desconectar a conta.",
      });
    });

    expect(mocks.prisma.serviceRequest.findFirst).toHaveBeenCalledWith({
      where: {
        providerId: "provider-1",
        OR: [
          {
            paymentMethod: "MERCADOPAGO_POINT",
            paymentStatus: { in: ["PENDING", "AUTHORIZED"] },
            status: { not: "CANCELLED" },
          },
          {
            paymentTransactions: {
              some: {
                method: "MERCADOPAGO_POINT",
                status: { in: ["PENDING", "AUTHORIZED"] },
              },
            },
          },
        ],
      },
      select: { id: true },
    });
    expect(mocks.tx.provider.update).not.toHaveBeenCalled();
  });

  it("blocks disconnect while the provider has an active trip", async () => {
    mocks.prisma.serviceRequest.findFirst.mockResolvedValueOnce({
      id: "service-active",
      status: "IN_PROGRESS",
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/disconnect`, {
        method: "POST",
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toEqual({
        error: "Finalize o atendimento antes de trocar a conta Mercado Pago.",
      });
    });

    expect(mocks.prisma.serviceRequest.findFirst).toHaveBeenCalledWith({
      where: {
        status: { in: ["ACCEPTED", "MISSED_PICKUP", "ARRIVED", "IN_PROGRESS"] },
        OR: [
          { providerId: "provider-1" },
          {
            offers: {
              some: { providerId: "driver-user-1", status: "ACCEPTED" },
            },
          },
        ],
      },
      select: { id: true, status: true },
    });
    expect(mocks.tx.provider.update).not.toHaveBeenCalled();
  });

  it("returns a conflict when the account is already disconnected", async () => {
    mocks.prisma.provider.findUnique.mockResolvedValueOnce({
      id: "provider-1",
      mercadoPagoPointAccountId: null,
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/disconnect`, {
        method: "POST",
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toEqual({
        error: "Nenhuma conta Mercado Pago está conectada.",
      });
    });

    expect(mocks.prisma.serviceRequest.findFirst).not.toHaveBeenCalled();
  });
});

describe("Mercado Pago Point OAuth start", () => {
  it("uses the Point application and preserves pending online OAuth states", async () => {
    mocks.prisma.mercadoPagoOAuthState.deleteMany.mockResolvedValueOnce({
      count: 0,
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/connect`, {
        method: "POST",
      });
      expect(response.status).toBe(200);

      const body = await response.json();
      const authorizationUrl = new URL(body.authorizationUrl);
      expect(authorizationUrl.searchParams.get("client_id")).toBe(
        "point-client-id",
      );
      expect(authorizationUrl.searchParams.get("redirect_uri")).toBe(
        "https://api.example.test/callback",
      );

      expect(mocks.prisma.mercadoPagoOAuthState.deleteMany).toHaveBeenCalledWith({
        where: { providerId: "provider-1", integration: "point" },
      });
      expect(mocks.prisma.mercadoPagoOAuthState.create).toHaveBeenCalledWith({
        data: expect.objectContaining({
          providerId: "provider-1",
          integration: "point",
        }),
      });
    });
  });
});

describe("Mercado Pago Point device listing diagnostics", () => {
  it("returns and logs the provider error body without exposing credential fields", async () => {
    const fetchMock = stubMercadoPagoFetch([
      new Response(
        JSON.stringify({
          error: "unauthorized",
          message: "Seller authorization was rejected",
          cause: [
            {
              code: "invalid_scope",
              description: "The application does not have Point permission",
            },
          ],
          access_token: "APP_USR-this-must-not-leak",
        }),
        {
          status: 403,
          headers: { "x-request-id": "mp-request-123" },
        },
      ),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/devices`);
      expect(response.status).toBe(502);
      const body = await response.json();
      expect(body).toMatchObject({
        code: "POINT_DEVICE_LIST_FAILED",
        error: expect.stringContaining("HTTP 403"),
        mercadoPago: {
          status: 403,
          requestId: "mp-request-123",
        },
      });
      expect(body.error).toContain("invalid_scope");
      expect(body.error).toContain(
        "The application does not have Point permission",
      );
      expect(body.error).not.toContain("APP_USR-this-must-not-leak");
      expect(body.mercadoPago.response).toContain('"access_token":"[REDACTED]"');
    });

    expect(fetchMock).toHaveBeenCalledWith(
      "https://api.mercadopago.com/point/integration-api/devices",
      expect.objectContaining({
        signal: expect.any(AbortSignal),
      }),
    );
    expect(logger.warn).toHaveBeenCalledWith(
      "Mercado Pago Point device list failed",
      expect.objectContaining({
        status: 403,
        providerId: "provider-1",
        requestId: "mp-request-123",
        responseBody: expect.stringContaining("[REDACTED]"),
      }),
    );
  });
});

describe("Mercado Pago Point device setup", () => {
  it("reactivates PDV from standalone mode", async () => {
    const fetchMock = stubMercadoPagoFetch([
      pointDevices("STANDALONE"),
      new Response(JSON.stringify({ operating_mode: "PDV" })),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/device`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ deviceId: "point-1", consent: true }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        deviceId: "point-1",
        operatingMode: "PDV",
        restartMayBeRequired: true,
      });
    });

    expect(fetchMock).toHaveBeenNthCalledWith(
      2,
      expect.any(String),
      expect.objectContaining({
        method: "PATCH",
        body: JSON.stringify({ operating_mode: "PDV" }),
      }),
    );
    expect(mocks.prisma.provider.update).toHaveBeenCalledWith({
      where: { id: "provider-1" },
      data: { mercadoPagoPointDeviceId: "point-1" },
    });
  });

  it("returns a sanitized Mercado Pago reason when PDV activation is rejected", async () => {
    const fetchMock = stubMercadoPagoFetch([
      pointDevices("NORMAL"),
      new Response(
        JSON.stringify({
          message: "Terminal cannot change mode",
          access_token: "APP_USR-this-must-not-leak",
        }),
        { status: 400, headers: { "x-request-id": "mp-activate-123" } },
      ),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/device`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ deviceId: "point-1", consent: true }),
      });

      expect(response.status).toBe(502);
      const body = await response.json();
      expect(body).toMatchObject({
        code: "POINT_DEVICE_ACTIVATION_FAILED",
        error: expect.stringContaining("HTTP 400"),
        mercadoPago: {
          status: 400,
          requestId: "mp-activate-123",
        },
      });
      expect(body.error).toContain("Terminal cannot change mode");
      expect(body.error).not.toContain("APP_USR-this-must-not-leak");
      expect(body.mercadoPago.response).toContain(
        '"access_token":"[REDACTED]"',
      );
    });

    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(logger.warn).toHaveBeenCalledWith(
      "Mercado Pago Point device activation failed",
      expect.objectContaining({
        status: 400,
        providerId: "provider-1",
        deviceId: "point-1",
        requestId: "mp-activate-123",
        responseBody: expect.stringContaining("[REDACTED]"),
      }),
    );
  });

  it("saves the selected terminal without activating PDV", async () => {
    const fetchMock = stubMercadoPagoFetch([
      new Response(JSON.stringify({ devices: [{ id: "point-1" }, { id: "point-2" }] })),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/device/selection`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ deviceId: "point-2" }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ deviceId: "point-2" });
    });

    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(mocks.prisma.provider.updateMany).toHaveBeenCalledWith({
      where: { id: "provider-1", available: true },
      data: { available: false },
    });
    expect(mocks.prisma.provider.update).toHaveBeenCalledWith({
      where: { id: "provider-1" },
      data: { mercadoPagoPointDeviceId: "point-2" },
    });
  });

  it("sets the driver offline before asking Mercado Pago to disable PDV", async () => {
    const fetchMock = stubMercadoPagoFetch([
      new Response(JSON.stringify({ devices: [{ id: "point-1" }] })),
      new Response(JSON.stringify({ operating_mode: "STANDALONE" })),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/device/deactivate`, {
        method: "POST",
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        deviceId: "point-1",
        operatingMode: "STANDALONE",
        available: false,
        restartMayBeRequired: true,
      });
    });

    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(fetchMock).toHaveBeenNthCalledWith(
      2,
      expect.any(String),
      expect.objectContaining({
        method: "PATCH",
        body: JSON.stringify({ operating_mode: "STANDALONE" }),
      }),
    );
    expect(
      mocks.prisma.provider.updateMany.mock.invocationCallOrder[0],
    ).toBeLessThan(fetchMock.mock.invocationCallOrder[1]);
  });

  it("does not deactivate PDV during an active ride", async () => {
    const fetchMock = stubMercadoPagoFetch([
      new Response(JSON.stringify({ devices: [{ id: "point-1" }] })),
    ]);
    mocks.prisma.serviceRequest.findFirst.mockResolvedValueOnce({
      id: "active-ride",
      status: "IN_PROGRESS",
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/device/deactivate`, {
        method: "POST",
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toEqual({
        error: "Você está em atendimento. Finalize a corrida antes de desativar o PDV.",
      });
    });

    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(mocks.prisma.provider.updateMany).not.toHaveBeenCalled();
  });

  it("does not deactivate PDV while a Point payment is pending", async () => {
    const fetchMock = stubMercadoPagoFetch([
      new Response(JSON.stringify({ devices: [{ id: "point-1" }] })),
    ]);
    mocks.prisma.serviceRequest.findFirst
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({ id: "pending-point-payment" });

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/device/deactivate`, {
        method: "POST",
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toEqual({
        error: "Finalize o pagamento Point pendente antes de desativar o PDV.",
      });
    });

    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(mocks.prisma.provider.updateMany).not.toHaveBeenCalled();
  });

  it("reports when Mercado Pago does not confirm standalone mode", async () => {
    stubMercadoPagoFetch([
      new Response(JSON.stringify({ devices: [{ id: "point-1" }] })),
      new Response(JSON.stringify({ operating_mode: "PDV" })),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/device/deactivate`, {
        method: "POST",
      });

      expect(response.status).toBe(502);
      expect(await response.json()).toEqual({
        error:
          "Você ficou offline, mas o Mercado Pago não confirmou o modo STANDALONE da maquininha. Atualize e tente novamente.",
      });
    });

    expect(mocks.prisma.provider.updateMany).toHaveBeenCalledWith({
      where: { id: "provider-1", available: true },
      data: { available: false },
    });
  });

  it("returns a sanitized Mercado Pago reason when STANDALONE mode is rejected", async () => {
    const fetchMock = stubMercadoPagoFetch([
      pointDevices(),
      new Response(
        JSON.stringify({
          message: "Terminal cannot change mode",
          access_token: "APP_USR-this-must-not-leak",
        }),
        { status: 400, headers: { "x-request-id": "mp-deactivate-123" } },
      ),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/device/deactivate`, {
        method: "POST",
      });

      expect(response.status).toBe(502);
      const body = await response.json();
      expect(body).toMatchObject({
        code: "POINT_DEVICE_DEACTIVATION_FAILED",
        error: expect.stringContaining("HTTP 400"),
        mercadoPago: {
          status: 400,
          requestId: "mp-deactivate-123",
        },
      });
      expect(body.error).toContain("Terminal cannot change mode");
      expect(body.error).not.toContain("APP_USR-this-must-not-leak");
      expect(body.mercadoPago.response).toContain(
        '"access_token":"[REDACTED]"',
      );
    });

    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(logger.warn).toHaveBeenCalledWith(
      "Mercado Pago Point device deactivation failed",
      expect.objectContaining({
        status: 400,
        providerId: "provider-1",
        deviceId: "point-1",
        requestId: "mp-deactivate-123",
        responseBody: expect.stringContaining("[REDACTED]"),
      }),
    );
  });
});

describe("Mercado Pago Point OAuth callback", () => {
  it("treats a duplicate callback after successful authorization as complete", async () => {
    const pendingState = {
      id: "oauth-state-1",
      providerId: "provider-1",
      integration: "point",
      state: "a".repeat(48),
      codeVerifierEncrypted: "encrypted-verifier",
      expiresAt: new Date(Date.now() + 60_000),
      consumedAt: null,
      completedAt: null,
    };
    const completedState = {
      ...pendingState,
      consumedAt: new Date(),
      completedAt: new Date(),
    };
    mocks.prisma.mercadoPagoOAuthState.findUnique
      .mockResolvedValueOnce(pendingState)
      .mockResolvedValueOnce(completedState);
    const fetchMock = stubMercadoPagoFetch([
      new Response(
        JSON.stringify({
          access_token: "seller-access-token",
          refresh_token: "seller-refresh-token",
          user_id: "seller-1",
          expires_in: 21_600,
        }),
      ),
    ]);

    await withApi(async (url) => {
      const callback =
        `${url}/provider/callback?state=${pendingState.state}&code=authorization-code`;
      const firstResponse = await fetch(callback, { redirect: "manual" });
      expect(firstResponse.status).toBe(303);
      expect(firstResponse.headers.get("location")).toBe(
        "flowai:///provider/profile?mercadopago=connected",
      );

      const duplicateResponse = await fetch(callback);
      expect(duplicateResponse.status).toBe(200);
      expect(await duplicateResponse.text()).toContain("Conta conectada");
    });

    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(mocks.prisma.mercadoPagoOAuthState.updateMany).toHaveBeenCalledTimes(1);
    expect(mocks.prisma.mercadoPagoOAuthState.update).toHaveBeenCalledWith(
      expect.objectContaining({
        data: { completedAt: expect.any(Date) },
      }),
    );
    expect(mocks.prisma.provider.update).toHaveBeenCalledWith({
      where: { id: "provider-1" },
      data: expect.objectContaining({
        mercadoPagoPointAccountId: "seller-1",
        mercadoPagoPointCredentialsEncrypted: "encrypted",
        mercadoPagoPointConnectedAt: expect.any(Date),
        mercadoPagoPointDeviceId: null,
      }),
    });
  });
});

describe("Point cash fallback", () => {
  it("creates the Point order while the ride is in progress", async () => {
    const pointTransaction = {
      id: "point-transaction-1",
      serviceRequestId: service.id,
      method: "MERCADOPAGO_POINT",
      status: "PENDING",
      amount: 20,
      externalId: null,
    };
    mocks.prisma.paymentTransaction.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({ ...pointTransaction, externalId: "order-1" });
    mocks.prisma.paymentTransaction.findFirst.mockResolvedValueOnce(null);
    mocks.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(service)
      .mockResolvedValueOnce({ providerId: service.providerId })
      .mockResolvedValueOnce({
        clientId: service.clientId,
        paymentStatus: "PENDING",
        paymentMethod: "MERCADOPAGO_POINT",
      });
    mocks.prisma.paymentTransaction.create.mockResolvedValueOnce(
      pointTransaction,
    );
    const fetchMock = stubMercadoPagoFetch([
      pointDevices(),
      new Response(JSON.stringify(order("created")), { status: 201 }),
      new Response(JSON.stringify(order("created"))),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/rides/service-1/point-order`, {
        method: "POST",
      });

      const responseText = await response.text();
      const responseBody = responseText.startsWith("{")
        ? JSON.parse(responseText)
        : responseText;
      expect(response.status, String(responseBody)).toBe(201);
      expect(responseBody).toMatchObject({
        paymentStatus: "PENDING",
        orderId: "order-1",
      });
    });

    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(fetchMock.mock.calls[0]?.[0]).toBe(
      "https://api.mercadopago.com/point/integration-api/devices",
    );
    expect(fetchMock.mock.calls[1]?.[0]).toBe(
      "https://api.mercadopago.com/v1/orders",
    );
    const createOptions = fetchMock.mock.calls[1]?.[1];
    expect(JSON.parse(String(createOptions?.body))).toMatchObject({
      external_reference: service.id,
      config: {
        point: { terminal_id: "point-1" },
        payment_method: { default_type: "qr" },
      },
    });
    expect(JSON.parse(String(createOptions?.body))).not.toHaveProperty("marketplace_fee");
  });

  it("retries an uncertain creation with the same Mercado Pago idempotency key", async () => {
    const pointTransaction = {
      id: "point-transaction-1",
      serviceRequestId: service.id,
      method: "MERCADOPAGO_POINT",
      status: "PENDING",
      amount: 20,
      externalId: null,
    };
    mocks.prisma.paymentTransaction.findFirst
      .mockResolvedValueOnce(null)
      .mockImplementationOnce(async () => ({
        ...pointTransaction,
        idempotencyKey:
          mocks.prisma.paymentTransaction.create.mock.calls[0]?.[0].data
            .idempotencyKey,
      }));
    mocks.prisma.paymentTransaction.findUnique
      .mockResolvedValueOnce(null)
      .mockImplementationOnce(async () => ({
        ...pointTransaction,
        idempotencyKey:
          mocks.prisma.paymentTransaction.create.mock.calls[0]?.[0].data
            .idempotencyKey,
      }))
      .mockResolvedValueOnce({
        ...pointTransaction,
        externalId: "order-1",
      });
    mocks.prisma.paymentTransaction.create.mockResolvedValueOnce(
      pointTransaction,
    );
    const fetchMock = stubMercadoPagoFetch([
      pointDevices(),
      new Response("upstream error", { status: 500 }),
      pointDevices(),
      new Response(JSON.stringify(order("created")), { status: 201 }),
      new Response(JSON.stringify(order("created"))),
    ]);

    await withApi(async (url) => {
      const firstResponse = await fetch(`${url}/rides/service-1/point-order`, {
        method: "POST",
      });
      expect(firstResponse.status).toBe(502);
      expect(await firstResponse.json()).toMatchObject({
        code: "POINT_ORDER_RESULT_UNCERTAIN",
      });

      const retryResponse = await fetch(`${url}/rides/service-1/point-order`, {
        method: "POST",
      });
      const retryBody = await retryResponse.text();
      expect(retryResponse.status, retryBody).toBe(201);
    });

    expect(fetchMock).toHaveBeenCalledTimes(5);
    const firstAttemptHeaders = fetchMock.mock.calls[1]?.[1]?.headers as
      | Record<string, string>
      | undefined;
    const retryHeaders = fetchMock.mock.calls[3]?.[1]?.headers as
      | Record<string, string>
      | undefined;
    expect(retryHeaders?.["X-Idempotency-Key"]).toBe(
      firstAttemptHeaders?.["X-Idempotency-Key"],
    );
  });

  it("does not create a charge if the selected Point terminal is no longer in PDV mode", async () => {
    mocks.prisma.paymentTransaction.findFirst.mockResolvedValueOnce(null);
    const fetchMock = stubMercadoPagoFetch([pointDevices("NORMAL")]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/rides/service-1/point-order`, {
        method: "POST",
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: "POINT_TERMINAL_NOT_READY",
      });
    });

    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(mocks.prisma.paymentTransaction.create).not.toHaveBeenCalled();
  });

  it("records cash only after Mercado Pago confirms the Point order was canceled", async () => {
    const fetchMock = stubMercadoPagoFetch([
      new Response(JSON.stringify(order("created"))),
      new Response(null, { status: 200 }),
      new Response(JSON.stringify(order("cancelled"))),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/rides/service-1/cash-fallback`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ cashTendered: 50 }),
      });

      expect(response.status).toBe(202);
      expect(await response.json()).toMatchObject({
        serviceId: "service-1",
        pointCashFallbackStatus: "REQUESTED",
      });
    });

    expect(fetchMock).not.toHaveBeenCalled();
    expect(mocks.tx.paymentTransaction.upsert).not.toHaveBeenCalled();
  });

  it("refuses cash when Mercado Pago reports the Point order as processed", async () => {
    const fetchMock = stubMercadoPagoFetch([
      new Response(JSON.stringify(order("processed"))),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/rides/service-1/cash-fallback`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ cashTendered: 20 }),
      });

      expect(response.status).toBe(202);
      expect(await response.json()).toMatchObject({
        pointCashFallbackStatus: "REQUESTED",
      });
    });

    expect(fetchMock).not.toHaveBeenCalled();
    expect(mocks.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
    expect(mocks.tx.paymentTransaction.upsert).not.toHaveBeenCalled();
  });

  it("does not record cash if cancellation cannot be verified", async () => {
    const fetchMock = stubMercadoPagoFetch([
      new Response(JSON.stringify(order("created"))),
      new Response(null, { status: 502 }),
      new Response(JSON.stringify(order("created"))),
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/rides/service-1/cash-fallback`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ cashTendered: 20 }),
      });

      expect(response.status).toBe(202);
      expect(await response.json()).toMatchObject({
        pointCashFallbackStatus: "REQUESTED",
      });
    });

    expect(fetchMock).not.toHaveBeenCalled();
    expect(mocks.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
    expect(mocks.tx.paymentTransaction.upsert).not.toHaveBeenCalled();
  });
});

describe("Point ride cash fallback consent", () => {
  it("requests passenger consent without registering a cash payment", async () => {
    mocks.prisma.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    const fetchMock = stubMercadoPagoFetch([]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/rides/service-1/cash-fallback`, {
        method: "POST",
      });

      expect(response.status).toBe(202);
      expect(await response.json()).toMatchObject({
        serviceId: "service-1",
        pointCashFallbackStatus: "REQUESTED",
      });
    });

    expect(mocks.prisma.serviceRequest.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: expect.objectContaining({
          id: "service-1",
          paymentMethod: "MERCADOPAGO_POINT",
          pointCashFallbackStatus: null,
        }),
        data: expect.objectContaining({
          pointCashFallbackStatus: "REQUESTED",
        }),
      }),
    );
    expect(mocks.tx.paymentTransaction.upsert).not.toHaveBeenCalled();
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("switches to pending cash only after the passenger accepts and Point cancellation is confirmed", async () => {
    mocks.auth.role = "CLIENT";
    mocks.auth.userId = "client-1";
    mocks.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      pointCashFallbackStatus: "REQUESTED",
    });
    mocks.prisma.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    const fetchMock = stubMercadoPagoFetch([
      new Response(JSON.stringify(order("created"))),
      new Response(null, { status: 200 }),
      new Response(JSON.stringify(order("cancelled"))),
    ]);

    await withApi(async (url) => {
      const response = await fetch(
        `${url}/rides/service-1/cash-fallback-response`,
        {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ accept: true }),
        },
      );

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        serviceId: "service-1",
        paymentMethod: "CASH",
        paymentStatus: "PENDING",
        pointCashFallbackStatus: "ACCEPTED",
      });
    });

    expect(fetchMock).toHaveBeenNthCalledWith(
      2,
      "https://api.mercadopago.com/v1/orders/order-1/cancel",
      expect.objectContaining({ method: "POST" }),
    );
    expect(mocks.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({
          paymentMethod: "CASH",
          paymentStatus: "PENDING",
          pointCashFallbackStatus: "ACCEPTED",
        }),
      }),
    );
    expect(mocks.tx.paymentTransaction.upsert).not.toHaveBeenCalled();
  });

  it("keeps the ride on Point if the cancellation cannot be verified", async () => {
    mocks.auth.role = "CLIENT";
    mocks.auth.userId = "client-1";
    mocks.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      pointCashFallbackStatus: "REQUESTED",
    });
    mocks.prisma.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    stubMercadoPagoFetch([
      new Response(JSON.stringify(order("created"))),
      new Response(null, { status: 502 }),
      new Response(JSON.stringify(order("created"))),
    ]);

    await withApi(async (url) => {
      const response = await fetch(
        `${url}/rides/service-1/cash-fallback-response`,
        {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ accept: true }),
        },
      );

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: "POINT_ORDER_CANCELLATION_UNCONFIRMED",
      });
    });

    expect(mocks.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
    expect(mocks.tx.paymentTransaction.upsert).not.toHaveBeenCalled();
  });

  it("does not allow another cash request after the passenger declines", async () => {
    mocks.auth.role = "CLIENT";
    mocks.auth.userId = "client-1";
    mocks.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce({
        ...service,
        pointCashFallbackStatus: "REQUESTED",
      })
      .mockResolvedValueOnce({
        ...service,
        pointCashFallbackStatus: "DECLINED",
      });
    mocks.prisma.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const declined = await fetch(
        `${url}/rides/service-1/cash-fallback-response`,
        {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ accept: false }),
        },
      );
      expect(declined.status).toBe(200);

      mocks.auth.role = "PROVIDER";
      mocks.auth.userId = "driver-user-1";
      const repeated = await fetch(`${url}/rides/service-1/cash-fallback`, {
        method: "POST",
      });
      expect(repeated.status).toBe(409);
      expect(await repeated.json()).toMatchObject({
        code: "POINT_CASH_FALLBACK_UNAVAILABLE",
      });
    });

    expect(mocks.prisma.serviceRequest.updateMany).toHaveBeenCalledOnce();
  });
});
