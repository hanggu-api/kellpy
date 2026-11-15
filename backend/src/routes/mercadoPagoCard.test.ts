import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { createHash } from "node:crypto";
import express from "express";
import type { AddressInfo } from "node:net";
import type { AuthUser } from "../lib/auth";

const mocks = vi.hoisted(() => {
  const tx = {
    paymentTransaction: { findFirst: vi.fn(), update: vi.fn() },
    serviceRequest: { updateMany: vi.fn() },
    auditLog: { create: vi.fn() },
  };
  return {
    auth: { userId: "client-1", role: "CLIENT" as AuthUser["role"] },
    config: {
      mercadoPagoCardPaymentsAvailable: true,
      mercadoPagoPlatformPublicKey: "platform-public-key",
      mercadoPagoPlatformAccessToken: "platform-access-token",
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
  requireAuth: (req: { auth?: AuthUser }, _res: unknown, next: () => void) => {
    req.auth = { ...mocks.auth } as AuthUser;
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
vi.mock("./pointPayments", () => ({
  accessTokenForOnlineProvider: mocks.accessTokenForOnlineProvider,
}));
vi.mock("../lib/mercadoPagoWebhookSignature", () => ({
  verifyMercadoPagoWebhookSignature: mocks.verifyWebhook,
}));
vi.mock("../lib/ws", () => ({
  liveHub: { sendToService: vi.fn(), sendToUser: vi.fn() },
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

function stubMercadoPagoFetch(
  response: Response | ((input: RequestInfo | URL) => Promise<Response>),
) {
  const appFetch = globalThis.fetch.bind(globalThis);
  const mercadoPagoFetch = vi.fn(
    async (input: RequestInfo | URL, _init?: RequestInit) =>
      typeof response === "function" ? response(input) : response,
  );
  vi.stubGlobal("fetch", (input: RequestInfo | URL, init?: RequestInit) =>
    String(input).startsWith("http://127.0.0.1:")
      ? appFetch(input, init)
      : mercadoPagoFetch(input, init),
  );
  return mercadoPagoFetch;
}

function stubRidePaymentFetch(
  paymentResponse: Response | ((input: RequestInfo | URL) => Promise<Response>),
) {
  return stubMercadoPagoFetch(async (input) => {
    const url = new URL(String(input));
    if (url.pathname === "/v1/customers/mp-customer-1") {
      return new Response(
        JSON.stringify({
          id: "mp-customer-1",
          identification: { type: "CPF", number: "12345678909" },
        }),
        { status: 200, headers: { "Content-Type": "application/json" } },
      );
    }
    return typeof paymentResponse === "function"
      ? paymentResponse(input)
      : paymentResponse;
  });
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
  mocks.prisma.paymentTransaction.findUnique
    .mockReset()
    .mockResolvedValue(null);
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
  mocks.prisma.mercadoPagoCustomer.upsert.mockReset();
  mocks.prisma.mercadoPagoSavedCard.create.mockReset();
  mocks.prisma.mercadoPagoSavedCard.delete.mockReset();
  mocks.prisma.user.findUnique.mockReset();
  mocks.prisma.$transaction.mockClear();
  mocks.tx.paymentTransaction.update.mockReset().mockResolvedValue({});
  mocks.tx.paymentTransaction.findFirst.mockReset().mockResolvedValue(null);
  mocks.tx.auditLog.create.mockReset().mockResolvedValue({});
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

describe("Mercado Pago saved cards", () => {
  it("identifies invalid request fields without logging their values", async () => {
    await withApi(async (url) => {
      const response = await fetch(`${url}/cards`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "idempotency-key": "mp-card-invalid-1",
        },
        body: JSON.stringify({
          token: "short",
          paymentMethodId: "visa",
          cardholderName: "Titular Teste",
          identificationNumber: "00000000000",
        }),
      });

      expect(response.status).toBe(400);
      expect(await response.json()).toEqual({
        code: "MERCADOPAGO_CARD_DATA_INVALID",
        error:
          "Não foi possível validar o token do cartão. Confira os dados e tente novamente.",
        invalidFields: ["token", "identificationNumber"],
      });
    });

    expect(mocks.logger.warn).toHaveBeenCalledWith(
      "Mercado Pago card request validation failed",
      { userId: "client-1", invalidFields: ["token", "identificationNumber"] },
    );
    expect(JSON.stringify(mocks.logger.warn.mock.calls)).not.toContain("short");
    expect(JSON.stringify(mocks.logger.warn.mock.calls)).not.toContain(
      "00000000000",
    );
    expect(mocks.prisma.user.findUnique).not.toHaveBeenCalled();
  });

  it("logs only safe provider error codes when card registration is rejected", async () => {
    mocks.prisma.user.findUnique.mockResolvedValue({
      email: "client@example.test",
    });
    mocks.prisma.mercadoPagoCustomer.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({ id: "customer-db-1" });
    mocks.prisma.mercadoPagoCustomer.upsert.mockResolvedValue({
      externalCustomerId: "mp-customer-1",
    });
    const mercadoPagoFetch = stubMercadoPagoFetch(async (input) => {
      if (new URL(String(input)).pathname === "/v1/customers") {
        return new Response(JSON.stringify({ id: "mp-customer-1" }), {
          status: 201,
          headers: { "Content-Type": "application/json" },
        });
      }
      return new Response(
        JSON.stringify({
          error: "invalid_card_owner",
          message: "invalid card owner",
          description:
            "Rejected for Titular Teste, CPF 12345678909, token card-token-value-that-must-not-be-logged",
          cause: {
            code: 140,
            description: "invalid card owner",
          },
        }),
        {
          status: 400,
          headers: {
            "Content-Type": "application/json",
            "x-request-id": "request-123",
          },
        },
      );
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/cards`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "idempotency-key": "mp-card-save-attempt-1",
        },
        body: JSON.stringify({
          token: "card-token-value-that-must-not-be-logged",
          paymentMethodId: "visa",
          cardholderName: "Titular Teste",
          identificationNumber: "12345678909",
        }),
      });
      expect(response.status).toBe(422);
      expect(await response.json()).toEqual({
        code: "MERCADOPAGO_CARD_OWNER_MISMATCH",
        error:
          "Confira se o cartão pertence ao titular e se o nome completo e CPF informados correspondem aos dados do cartão.",
      });
    });

    expect(mercadoPagoFetch).toHaveBeenCalledTimes(2);
    expect(mocks.logger.warn).toHaveBeenCalledWith(
      "Mercado Pago card save rejected",
      {
        status: 400,
        userId: "client-1",
        providerKeys: ["error", "message", "description", "cause"],
        providerError: "invalid_card_owner",
        providerMessage: "invalid card owner",
        providerDescription:
          "Rejected for [redacted], CPF [redacted], token [redacted]",
        providerCauseCodes: ["140"],
        providerCauseMessages: ["invalid card owner"],
        providerContentType: "application/json",
        providerBodyLength: expect.any(Number),
        providerRequestId: "request-123",
      },
    );
    expect(JSON.stringify(mocks.logger.warn.mock.calls)).not.toContain(
      "card-token-value",
    );
    expect(JSON.stringify(mocks.logger.warn.mock.calls)).not.toContain(
      "12345678909",
    );
    expect(JSON.stringify(mocks.logger.warn.mock.calls)).not.toContain(
      "Titular Teste",
    );
    const [customerUrl, customerRequest] = mercadoPagoFetch.mock.calls[0] ?? [];
    expect(customerUrl).toBe("https://api.mercadopago.com/v1/customers");
    expect(JSON.parse(String(customerRequest?.body))).toMatchObject({
      email: "client@example.test",
      first_name: "Titular",
      last_name: "Teste",
      identification: { type: "CPF", number: "12345678909" },
    });
  });

  it("updates the existing Mercado Pago customer before saving a card", async () => {
    mocks.prisma.user.findUnique.mockResolvedValue({
      email: "client@example.test",
    });
    mocks.prisma.mercadoPagoCustomer.findUnique
      .mockResolvedValueOnce({
        id: "customer-db-1",
        externalCustomerId: "mp-customer-existing",
        card: null,
      })
      .mockResolvedValueOnce({ id: "customer-db-1" });
    mocks.prisma.mercadoPagoSavedCard.create.mockResolvedValue({
      externalCardId: "mp-card-1",
      paymentMethodId: "visa",
      lastFourDigits: "4242",
      expirationMonth: 12,
      expirationYear: 2030,
    });
    const mercadoPagoFetch = stubMercadoPagoFetch(async (input) => {
      const url = new URL(String(input));
      if (url.pathname === "/v1/customers/mp-customer-existing") {
        return new Response("{}", {
          status: 200,
          headers: { "Content-Type": "application/json" },
        });
      }
      return new Response(
        JSON.stringify({
          id: "mp-card-1",
          last_four_digits: "4242",
          expiration_month: 12,
          expiration_year: 2030,
          payment_method: { id: "visa" },
        }),
        {
          status: 201,
          headers: { "Content-Type": "application/json" },
        },
      );
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/cards`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "idempotency-key": "mp-card-save-existing-1",
        },
        body: JSON.stringify({
          token: "card-token-value",
          paymentMethodId: "visa",
          cardholderName: "Titular Teste",
          identificationNumber: "12345678909",
        }),
      });
      expect(response.status).toBe(201);
      expect(await response.json()).toMatchObject({
        card: { id: "mp-card-1", paymentMethodId: "visa", last4: "4242" },
      });
    });

    expect(mercadoPagoFetch).toHaveBeenCalledTimes(2);
    const [updateUrl, updateRequest] = mercadoPagoFetch.mock.calls[0] ?? [];
    expect(updateUrl).toBe(
      "https://api.mercadopago.com/v1/customers/mp-customer-existing",
    );
    expect(updateRequest?.method).toBe("PUT");
    expect(updateRequest?.headers).toMatchObject({
      Authorization: "Bearer platform-access-token",
    });
    expect(JSON.parse(String(updateRequest?.body))).toEqual({
      first_name: "Titular",
      last_name: "Teste",
      identification: { type: "CPF", number: "12345678909" },
    });
    const [cardUrl, cardRequest] = mercadoPagoFetch.mock.calls[1] ?? [];
    expect(cardUrl).toBe(
      "https://api.mercadopago.com/v1/customers/mp-customer-existing/cards",
    );
    expect(JSON.parse(String(cardRequest?.body))).toEqual({
      token: "card-token-value",
    });
  });
});

describe("Mercado Pago card ride payments", () => {
  it("charges an in-progress ride with the driver's OAuth token and a fixed R$ 0.50 marketplace fee", async () => {
    mocks.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: "IN_PROGRESS",
    });
    const externalReference = `ride:service-1:${createHash("sha256")
      .update("client-1:ride-service-1-charge")
      .digest("hex")}`;
    mocks.prisma.paymentTransaction.create.mockResolvedValue({
      id: "payment-transaction-1",
      serviceRequestId: service.id,
      method: "MERCADOPAGO_CARD",
      status: "PENDING",
      amount: 20,
      externalId: null,
      providerPayload: { externalReference },
    });
    const mercadoPagoFetch = stubRidePaymentFetch(
      new Response(
        JSON.stringify({
          id: 123456,
          status: "approved",
          collector_id: "seller-account-1",
          transaction_amount: 20,
          currency_id: "BRL",
          external_reference: externalReference,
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
        }),
      });

      expect(response.status).toBe(201);
      expect(await response.json()).toMatchObject({
        paymentId: "123456",
        paymentStatus: "PAID",
        amount: 20,
      });
    });

    const [customerUrl, customerInit] = mercadoPagoFetch.mock.calls[0] ?? [];
    expect(customerUrl).toBe(
      "https://api.mercadopago.com/v1/customers/mp-customer-1",
    );
    expect(customerInit?.headers).toMatchObject({
      Authorization: "Bearer platform-access-token",
    });
    const [requestUrl, requestInit] = mercadoPagoFetch.mock.calls[1] ?? [];
    expect(requestUrl).toBe("https://api.mercadopago.com/v1/payments");
    expect(requestInit?.headers).toMatchObject({
      Authorization: "Bearer seller-oauth-access-token",
      "X-Idempotency-Key": expect.any(String),
    });
    const payload = JSON.parse(String(requestInit?.body)) as {
      application_fee: number;
      external_reference: string;
      token: string;
      payer: { id: string; identification: { type: string; number: string } };
    };
    expect(payload.application_fee).toBe(0.5);
    expect(payload.external_reference).toBe(externalReference);
    expect(payload.token).toBe("token-generated-after-cvv");
    expect(payload.payer.id).toBe("mp-customer-1");
    expect(payload.payer.identification).toEqual({
      type: "CPF",
      number: "12345678909",
    });
  });

  it("does not start a charge if Mercado Pago has no valid saved customer CPF", async () => {
    const mercadoPagoFetch = stubMercadoPagoFetch(async () =>
      new Response(
        JSON.stringify({ id: "mp-customer-1", identification: null }),
        { status: 200, headers: { "Content-Type": "application/json" } },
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
        }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: "MERCADOPAGO_SAVED_CARD_IDENTITY_UNAVAILABLE",
      });
    });

    expect(mercadoPagoFetch).toHaveBeenCalledTimes(1);
    expect(mocks.prisma.paymentTransaction.create).not.toHaveBeenCalled();
  });

  it("keeps an uncertain provider error pending so cash cannot be used prematurely", async () => {
    mocks.prisma.paymentTransaction.create.mockResolvedValue({
      id: "payment-transaction-1",
      serviceRequestId: service.id,
      method: "MERCADOPAGO_CARD",
      status: "PENDING",
      amount: 20,
      externalId: null,
    });
    stubRidePaymentFetch(
      new Response("temporary provider error", { status: 500 }),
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
        }),
      });

      expect(response.status).toBe(202);
      expect(await response.json()).toMatchObject({
        code: "MERCADOPAGO_PAYMENT_OUTCOME_UNCERTAIN",
        paymentStatus: "PENDING",
      });
    });

    expect(mocks.prisma.paymentTransaction.update).not.toHaveBeenCalled();
  });

  it("keeps an unparseable successful provider response pending", async () => {
    mocks.prisma.paymentTransaction.create.mockResolvedValue({
      id: "payment-transaction-1",
      serviceRequestId: service.id,
      method: "MERCADOPAGO_CARD",
      status: "PENDING",
      amount: 20,
      externalId: null,
    });
    stubRidePaymentFetch(
      new Response(JSON.stringify({ status: "approved" }), { status: 201 }),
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
        }),
      });

      expect(response.status).toBe(202);
      expect(await response.json()).toMatchObject({
        code: "MERCADOPAGO_PAYMENT_OUTCOME_UNCERTAIN",
        paymentStatus: "PENDING",
      });
    });

    expect(mocks.prisma.paymentTransaction.update).not.toHaveBeenCalled();
  });

  it("switches a definitively declined in-progress card ride to pending cash", async () => {
    mocks.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: "IN_PROGRESS",
    });
    mocks.tx.paymentTransaction.findFirst
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({ id: "payment-transaction-1", status: "FAILED" });

    await withApi(async (url) => {
      const response = await fetch(`${url}/rides/service-1/cash-fallback`, {
        method: "POST",
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        serviceId: "service-1",
        paymentMethod: "CASH",
        paymentStatus: "PENDING",
      });
    });

    expect(mocks.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: expect.objectContaining({
          paymentMethod: "MERCADOPAGO_CARD",
          paymentStatus: { in: ["PENDING", "FAILED"] },
        }),
        data: expect.objectContaining({
          paymentMethod: "CASH",
          paymentStatus: "PENDING",
        }),
      }),
    );
    expect(mocks.tx.auditLog.create).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({
          action: "MERCADOPAGO_CARD_FALLBACK_TO_CASH",
          entityId: "service-1",
        }),
      }),
    );
  });

  it("does not switch to cash while a card payment is still pending", async () => {
    mocks.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: "IN_PROGRESS",
    });
    mocks.tx.paymentTransaction.findFirst.mockResolvedValueOnce({
      id: "payment-transaction-1",
      status: "PENDING",
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/rides/service-1/cash-fallback`, {
        method: "POST",
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: "MERCADOPAGO_CARD_PAYMENT_PROCESSING",
      });
    });

    expect(mocks.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
  });

  it("recovers a payment accepted by Mercado Pago after the request times out", async () => {
    const externalReference = `ride:service-1:${createHash("sha256")
      .update("client-1:ride-service-1-charge")
      .digest("hex")}`;
    const transaction = {
      id: "payment-transaction-1",
      serviceRequestId: service.id,
      method: "MERCADOPAGO_CARD",
      status: "PENDING",
      amount: 20,
      externalId: null,
      providerPayload: { externalReference },
    };
    mocks.prisma.paymentTransaction.create.mockResolvedValue(transaction);
    mocks.prisma.paymentTransaction.findFirst
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce(transaction);

    const appFetch = globalThis.fetch.bind(globalThis);
    const mercadoPagoFetch = vi.fn(
      async (input: RequestInfo | URL): Promise<Response> => {
        const url = new URL(String(input));
        if (url.pathname === "/v1/customers/mp-customer-1") {
          return new Response(
            JSON.stringify({
              id: "mp-customer-1",
              identification: { type: "CPF", number: "12345678909" },
            }),
            { status: 200, headers: { "Content-Type": "application/json" } },
          );
        }
        if (url.pathname === "/v1/payments") {
          throw new TypeError("network timeout");
        }
        return new Response(
          JSON.stringify({
            results: [
              {
                id: 123456,
                status: "approved",
                collector_id: "seller-account-1",
                transaction_amount: 20,
                currency_id: "BRL",
                external_reference: externalReference,
                payment_method_id: "visa",
              },
            ],
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      },
    );
    vi.stubGlobal("fetch", (input: RequestInfo | URL, init?: RequestInit) =>
      String(input).startsWith("http://127.0.0.1:")
        ? appFetch(input, init)
        : mercadoPagoFetch(input, init),
    );

    await withApi(async (url) => {
      const paymentResponse = await fetch(`${url}/rides/service-1/payment`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "idempotency-key": "ride-service-1-charge",
        },
        body: JSON.stringify({
          cardId: "mp-card-1",
          cardToken: "token-generated-after-cvv",
          paymentMethodId: "visa",
        }),
      });
      expect(paymentResponse.status).toBe(202);
      expect(await paymentResponse.json()).toMatchObject({
        code: "MERCADOPAGO_PAYMENT_OUTCOME_UNCERTAIN",
        paymentStatus: "PENDING",
      });

      const statusResponse = await fetch(`${url}/rides/service-1/payment`);
      expect(statusResponse.status).toBe(200);
      expect(await statusResponse.json()).toMatchObject({
        paymentId: "123456",
        paymentStatus: "PAID",
      });
    });

    expect(mercadoPagoFetch).toHaveBeenCalledTimes(3);
    expect(String(mercadoPagoFetch.mock.calls[2]?.[0])).toContain(
      `/v1/payments/search?external_reference=${encodeURIComponent(externalReference)}`,
    );
    expect(mocks.tx.paymentTransaction.update).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({
          externalId: "123456",
          status: "PAID",
        }),
      }),
    );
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
        }),
      });

      expect(response.status).toBe(404);
    });

    expect(mercadoPagoFetch).not.toHaveBeenCalled();
  });
});
