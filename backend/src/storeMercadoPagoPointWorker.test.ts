import type { D1Database } from "@cloudflare/workers-types";
import { afterEach, describe, expect, it, vi } from "vitest";
import {
  handleStoreMercadoPagoPointCallback,
  handleStoreMercadoPagoPointManagementRequest,
  handleStoreOrderPointPaymentRequest,
  handleStorePointPaymentWebhook,
  handleStoreStandalonePointChargeRequest,
} from "./storeMercadoPagoPointWorker";
import { mercadoPagoSignatureManifest } from "./lib/mercadoPagoSignature";

const encryptionKey = "a".repeat(64);

type TestConnection = {
  storeId: string;
  accountId: string;
  credentialsEncrypted: string;
  deviceId: string | null;
  connectedAt: string;
  updatedAt: string;
};

type TestPayment = {
  orderId: string;
  storeId: string;
  providerOrderId: string | null;
  idempotencyKey: string;
  amountCents: number;
  applicationFeeCents: number;
  pointTender: string;
  payerId: string | null;
  status: string;
  paidAt: string | null;
  createdAt: string;
  updatedAt: string;
};

type TestStandaloneCharge = {
  id: string;
  storeId: string;
  providerOrderId: string | null;
  idempotencyKey: string;
  amountCents: number;
  pointTender: string;
  description: string | null;
  status: string;
  paidAt: string | null;
  createdAt: string;
  updatedAt: string;
};

function createEnvironment(options: {
  connection?: TestConnection | null;
  assignment?: Record<string, unknown> | null;
  payment?: TestPayment | null;
  charge?: TestStandaloneCharge | null;
  storeManaged?: boolean;
} = {}) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  let state: Record<string, unknown> | null = null;
  let connection = options.connection ?? null;
  let payment = options.payment ?? null;
  let charge = options.charge ?? null;
  let canonicalPayment: Record<string, unknown> | null = null;
  let paymentStatus = String(options.assignment?.paymentStatus ?? "UNPAID");

  const apply = (sql: string, values: unknown[]) => {
    statements.push({ sql, values });
    if (sql.includes('INSERT INTO "StoreMercadoPagoPointOAuthState"')) {
      state = {
        stateHash: values[0],
        storeId: values[1],
        userId: values[2],
        codeVerifierEncrypted: values[3],
        expiresAt: values[4],
      };
    } else if (sql.includes('DELETE FROM "StoreMercadoPagoPointOAuthState"')) {
      state = null;
    } else if (sql.includes('INSERT INTO "StoreMercadoPagoPointConnection"')) {
      connection = {
        storeId: values[0],
        accountId: values[1],
        credentialsEncrypted: values[2],
        deviceId: null,
        connectedAt: values[3],
        updatedAt: values[4],
      } as TestConnection;
    } else if (sql.includes('INSERT INTO "StoreOrderPointPayment"')) {
      payment = {
        orderId: values[0],
        storeId: values[1],
        providerOrderId: null,
        idempotencyKey: values[2],
        amountCents: values[3],
        applicationFeeCents: values[4],
        pointTender: String(values[5]),
        payerId: (values[6] as string | null) ?? null,
        status: "PENDING",
        paidAt: null,
        createdAt: values[7],
        updatedAt: values[7],
      };
      paymentStatus = "PENDING";
    } else if (sql.includes('INSERT INTO "PointPayment"')) {
      canonicalPayment = {
        id: values[0],
        ownerType: values[1],
        ownerId: values[2],
        source: values[3],
        referenceId: values[4],
        payerId: values[5],
        destinationAccountId: values[6],
        terminalId: values[7],
        totalAmountCents: values[8],
        currency: values[9],
        platformFeeCents: values[10],
        receiverAmountCents: values[11],
        pointTender: values[12],
        description: values[13],
        idempotencyScope: values[14],
        idempotencyKey: values[15],
        providerIdempotencyKey: values[16],
        providerOrderId: values[17],
        status: values[18],
        paidAt: values[19],
        createdAt: values[20],
        updatedAt: values[21],
      };
    } else if (sql.includes('UPDATE "PointPayment"')) {
      if (canonicalPayment) {
        if (sql.includes('"providerOrderId"=COALESCE')) {
          canonicalPayment.providerOrderId = values[0];
          canonicalPayment.status = values[1];
        } else {
          canonicalPayment.status = values[0];
        }
        canonicalPayment.paidAt = values[2];
        canonicalPayment.updatedAt = values[3];
      }
    } else if (sql.includes('INSERT INTO "StoreStandalonePointCharge"')) {
      charge = {
        id: String(values[0]),
        storeId: String(values[1]),
        idempotencyKey: String(values[2]),
        amountCents: Number(values[3]),
        pointTender: String(values[4]),
        description: (values[5] as string | null) ?? null,
        providerOrderId: null,
        status: "PENDING",
        paidAt: null,
        createdAt: String(values[6]),
        updatedAt: String(values[7]),
      };
    } else if (
      sql.includes('UPDATE "StoreStandalonePointCharge" SET "providerOrderId"=')
    ) {
      if (charge) {
        charge.providerOrderId = String(values[0]);
        charge.updatedAt = String(values[1]);
      }
    } else if (sql.includes('UPDATE "StoreStandalonePointCharge"')) {
      if (charge) {
        charge.status = String(values[0]);
        charge.paidAt = (values[1] as string | null) ?? null;
        charge.updatedAt = String(values[2]);
      }
    } else if (
      sql.includes('UPDATE "StoreOrderPointPayment" SET "providerOrderId"=')
    ) {
      if (payment) payment.providerOrderId = String(values[0]);
    } else if (sql.includes('UPDATE "StoreOrderPointPayment"')) {
      if (payment) {
        payment.status = String(values[0]);
        payment.paidAt = (values[1] as string | null) ?? null;
        payment.updatedAt = String(values[2]);
      }
    } else if (sql.includes('UPDATE "StoreOrder" SET "paymentStatus"')) {
      paymentStatus = String(values[0]);
    } else if (sql.includes('UPDATE "StoreMercadoPagoPointConnection" SET "deviceId"')) {
      if (connection) connection.deviceId = String(values[0]);
    }
    return { meta: { changes: 1 } };
  };

  const database = {
    prepare(sql: string) {
      const statement = {
        sql,
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          if (sql.includes('FROM "Store" s JOIN "StoreAdmin"')) {
            return options.storeManaged === false
              ? null
              : { id: "store-1", placeId: "place-1" };
          }
          if (sql.includes('FROM "StoreMercadoPagoPointOAuthState"')) return state;
          if (sql.includes('FROM "StoreMercadoPagoPointConnection"')) return connection;
          if (sql.includes('FROM "PointPayment"')) return canonicalPayment;
          if (sql.includes('FROM "StoreOrderPointPayment"')) return payment;
          if (sql.includes('FROM "StoreStandalonePointCharge"')) return charge;
          if (sql.includes('FROM "StoreDeliveryAssignment"')) {
            return options.assignment
              ? { ...options.assignment, paymentStatus }
              : null;
          }
          return null;
        },
        async run() {
          return apply(sql, statement.values);
        },
      };
      return statement;
    },
    async batch(batchStatements: Array<{ sql?: string; values: unknown[] }>) {
      return batchStatements.map((statement) =>
        apply(statement.sql ?? "", statement.values),
      );
    },
  };

  return {
    env: {
      DB: database as unknown as D1Database,
      MERCADOPAGO_CLIENT_ID: "marketplace-client",
      MERCADOPAGO_CLIENT_SECRET: "marketplace-secret",
      MERCADOPAGO_REDIRECT_URI:
        "https://api.example/api/v1/payments/mercadopago/store/callback",
      MERCADOPAGO_POINT_CLIENT_ID: "point-client",
      MERCADOPAGO_POINT_CLIENT_SECRET: "point-secret",
      MERCADOPAGO_POINT_REDIRECT_URI:
        "https://api.example/api/v1/payments/mercadopago-point/provider/callback",
      MERCADOPAGO_POINT_WEBHOOK_SECRET: "point-webhook-secret",
      MERCADOPAGO_ENCRYPTION_KEY: encryptionKey,
    },
    statements,
    getState: () => state,
    getConnection: () => connection,
    getPayment: () => payment,
    getCharge: () => charge,
    getPaymentStatus: () => paymentStatus,
  };
}

function jsonResponse(body: unknown, status = 200): Response {
  return Response.json(body, { status });
}

async function encryptPointCredentials(): Promise<string> {
  const keyBytes = new Uint8Array(
    encryptionKey.match(/.{2}/g)!.map((byte) => Number.parseInt(byte, 16)),
  );
  const key = await crypto.subtle.importKey("raw", keyBytes, "AES-GCM", false, [
    "encrypt",
  ]);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const encrypted = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv },
    key,
    new TextEncoder().encode(
      JSON.stringify({
        accessToken: "store-point-token",
        refreshToken: "store-point-refresh-token",
        expiresAt: new Date(Date.now() + 60 * 60_000).toISOString(),
      }),
    ),
  );
  const base64Url = (bytes: Uint8Array) => {
    let binary = "";
    for (const byte of bytes) binary += String.fromCharCode(byte);
    return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
  };
  return `${base64Url(iv)}.${base64Url(new Uint8Array(encrypted))}`;
}

const storeConnection = async (): Promise<TestConnection> => ({
  storeId: "store-1",
  accountId: "store-account-1",
  credentialsEncrypted: await encryptPointCredentials(),
  deviceId: "store-device-1",
  connectedAt: new Date().toISOString(),
  updatedAt: new Date().toISOString(),
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

describe("Store Mercado Pago Point Worker", () => {
  it("leaves callbacks without a store OAuth state for the provider flow", async () => {
    const environment = createEnvironment();
    const response = await handleStoreMercadoPagoPointCallback(
      new Request(
        "https://api.example/api/v1/payments/mercadopago-point/provider/callback",
      ),
      environment.env,
      "/payments/mercadopago-point/provider/callback",
    );

    expect(response).toBeNull();
  });

  it("uses the Point app credentials for a separate store OAuth connection", async () => {
    const environment = createEnvironment();
    const response = await handleStoreMercadoPagoPointManagementRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/mercadopago-point/connect",
        { method: "POST" },
      ),
      environment.env,
      "/provider/stores/store-1/mercadopago-point/connect",
      { id: "owner-1", role: "PROVIDER" },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    const result = await response!.json() as { authorizationUrl: string };
    const authorizationUrl = new URL(result.authorizationUrl);
    expect(authorizationUrl.searchParams.get("client_id")).toBe("point-client");
    expect(authorizationUrl.searchParams.get("redirect_uri")).toBe(
      environment.env.MERCADOPAGO_POINT_REDIRECT_URI,
    );
    expect(environment.getState()).not.toBeNull();
    expect(environment.statements[0]?.sql).toContain(
      "StoreMercadoPagoPointOAuthState",
    );
    expect(environment.statements.some(({ sql }) => sql.includes('"Provider"'))).toBe(
      false,
    );
  });

  it("lists current terminals and logs verbose responses without credentials", async () => {
    const environment = createEnvironment({
      connection: await storeConnection(),
    });
    environment.env.MERCADOPAGO_POINT_VERBOSE_LOGS = "true";
    const log = vi.spyOn(console, "info").mockImplementation(() => {});
    const fetchMock = vi.fn().mockResolvedValueOnce(
      Response.json({
        data: {
          terminals: [
            {
              id: "store-device-1",
              operating_mode: "PDV",
              store_id: "store-123",
              pos_id: 456,
              external_pos_id: "pos-1",
            },
          ],
        },
        access_token: "APP_USR-secret-diagnostic-token",
      }),
    );
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStoreMercadoPagoPointManagementRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/mercadopago-point/devices",
        { method: "GET" },
      ),
      environment.env,
      "/provider/stores/store-1/mercadopago-point/devices",
      { id: "owner-1", role: "PROVIDER" },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      devices: [
        {
          id: "store-device-1",
          operatingMode: "PDV",
          storeId: "store-123",
          posId: "456",
          externalPosId: "pos-1",
        },
      ],
    });
    expect(fetchMock.mock.calls[0]?.[0]).toBe(
      "https://api.mercadopago.com/terminals/v1/list?limit=50&offset=0",
    );
    const diagnostics = log.mock.calls.flat().join(" ");
    expect(diagnostics).toContain("GET /terminals/v1/list");
    expect(diagnostics).toContain('"pos_id":456');
    expect(diagnostics).not.toContain("APP_USR-secret-diagnostic-token");
    expect(diagnostics).not.toContain("store-point-token");
  });

  it("activates PDV only for the selected store-owned terminal with consent", async () => {
    const connection = await storeConnection();
    const environment = createEnvironment({ connection });
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(
        Response.json({
          data: {
            terminals: [
              {
                id: "store-device-1",
                operating_mode: "STANDALONE",
                store_id: "store-123",
                pos_id: 456,
              },
            ],
          },
        }),
      )
      .mockResolvedValueOnce(
        Response.json({
          terminals: [{ id: "store-device-1", operating_mode: "PDV" }],
        }),
      );
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStoreMercadoPagoPointManagementRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/mercadopago-point/device/activation",
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            deviceId: "store-device-1",
            consent: true,
          }),
        },
      ),
      environment.env,
      "/provider/stores/store-1/mercadopago-point/device/activation",
      { id: "owner-1", role: "PROVIDER" },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      deviceId: "store-device-1",
      operatingMode: "PDV",
      restartMayBeRequired: true,
    });
    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(fetchMock.mock.calls[0]?.[0]).toBe(
      "https://api.mercadopago.com/terminals/v1/list?limit=50&offset=0",
    );
    expect(fetchMock.mock.calls[1]?.[1]).toMatchObject({
      method: "PATCH",
      body: JSON.stringify({
        terminals: [{ id: "store-device-1", operating_mode: "PDV" }],
      }),
    });
    expect(fetchMock.mock.calls[1]?.[0]).toBe(
      "https://api.mercadopago.com/terminals/v1/setup",
    );
  });

  it("requires explicit consent before changing the store terminal mode", async () => {
    const environment = createEnvironment({ connection: await storeConnection() });
    const fetchMock = vi.fn();
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStoreMercadoPagoPointManagementRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/mercadopago-point/device/activation",
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ deviceId: "store-device-1" }),
        },
      ),
      environment.env,
      "/provider/stores/store-1/mercadopago-point/device/activation",
      { id: "owner-1", role: "PROVIDER" },
      jsonResponse,
    );

    expect(response?.status).toBe(400);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("sends a store-owned terminal order with a R$ 0.50 fee and leaves it pending until confirmation", async () => {
    const connection = await storeConnection();
    const environment = createEnvironment({
      connection,
      assignment: {
        assignmentId: "assignment-1",
        orderId: "order-1",
        storeId: "store-1",
        payerId: "client-1",
        storeName: "Smille Foods",
        assignmentStatus: "PICKED_UP",
        orderStatus: "OUT_FOR_DELIVERY",
        paymentMethod: "CARD_ON_DELIVERY",
        totalCents: 5500,
      },
    });
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(
        Response.json({
          data: {
            terminals: [
              {
                id: "store-device-1",
                operating_mode: "PDV",
                store_id: "store-123",
                pos_id: 456,
              },
            ],
          },
        }),
      )
      .mockResolvedValueOnce(
        Response.json({
          id: "point-order-1",
          external_reference: "order-1",
          transactions: {
            payments: [{ amount: "55.00", status: "created" }],
          },
        }),
      );
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStoreOrderPointPaymentRequest(
      new Request(
        "https://api.example/api/v1/delivery-driver/deliveries/assignment-1/point-payment",
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ pointTender: "CREDIT" }),
        },
      ),
      environment.env,
      "/delivery-driver/deliveries/assignment-1/point-payment",
      { id: "courier-1", role: "DELIVERY_DRIVER" },
      jsonResponse,
    );

    expect(response?.status).toBe(201);
    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(fetchMock.mock.calls[0]?.[1]).toMatchObject({
      headers: { Authorization: "Bearer store-point-token" },
    });
    const payload = JSON.parse(String(fetchMock.mock.calls[1]?.[1]?.body));
    expect(payload).toMatchObject({
      external_reference: "order-1",
      transactions: { payments: [{ amount: "55.00" }] },
      config: {
        point: { terminal_id: "store-device-1" },
        payment_method: { default_type: "credit_card" },
      },
      marketplace_fee: 0.5,
    });
    expect(await response!.json()).toMatchObject({
      paymentStatus: "PENDING",
      pointTender: "CREDIT",
    });
    expect(environment.getPaymentStatus()).toBe("PENDING");
    expect(environment.getPayment()?.providerOrderId).toBe("point-order-1");
    expect(environment.getPayment()?.pointTender).toBe("CREDIT");
  });

  it("rejects an unsupported Point tender before contacting Mercado Pago", async () => {
    const connection = await storeConnection();
    const environment = createEnvironment({
      connection,
      assignment: {
        assignmentId: "assignment-1",
        orderId: "order-1",
        storeId: "store-1",
        payerId: "client-1",
        storeName: "Smille Foods",
        assignmentStatus: "PICKED_UP",
        orderStatus: "OUT_FOR_DELIVERY",
        paymentMethod: "CARD_ON_DELIVERY",
        totalCents: 5500,
      },
    });
    const fetchMock = vi.fn();
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStoreOrderPointPaymentRequest(
      new Request(
        "https://api.example/api/v1/delivery-driver/deliveries/assignment-1/point-payment",
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ pointTender: "CASH" }),
        },
      ),
      environment.env,
      "/delivery-driver/deliveries/assignment-1/point-payment",
      { id: "courier-1", role: "DELIVERY_DRIVER" },
      jsonResponse,
    );

    expect(response?.status).toBe(400);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("does not change the tender of an already-pending delivery charge", async () => {
    const connection = await storeConnection();
    const environment = createEnvironment({
      connection,
      payment: {
        orderId: "order-1",
        storeId: "store-1",
        providerOrderId: "point-order-1",
        idempotencyKey: "existing-payment",
        amountCents: 5500,
        applicationFeeCents: 50,
        pointTender: "CREDIT",
        payerId: "client-1",
        status: "PENDING",
        paidAt: null,
        createdAt: "2026-11-25T00:00:00.000Z",
        updatedAt: "2026-11-25T00:00:00.000Z",
      },
      assignment: {
        assignmentId: "assignment-1",
        orderId: "order-1",
        storeId: "store-1",
        payerId: "client-1",
        storeName: "Smille Foods",
        assignmentStatus: "PICKED_UP",
        orderStatus: "OUT_FOR_DELIVERY",
        paymentMethod: "CARD_ON_DELIVERY",
        totalCents: 5500,
      },
    });
    const fetchMock = vi.fn().mockResolvedValue(
      Response.json({
        data: {
          terminals: [
            {
              id: "store-device-1",
              operating_mode: "PDV",
              store_id: "store-123",
              pos_id: 456,
            },
          ],
        },
      }),
    );
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStoreOrderPointPaymentRequest(
      new Request(
        "https://api.example/api/v1/delivery-driver/deliveries/assignment-1/point-payment",
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ pointTender: "PIX" }),
        },
      ),
      environment.env,
      "/delivery-driver/deliveries/assignment-1/point-payment",
      { id: "courier-1", role: "DELIVERY_DRIVER" },
      jsonResponse,
    );

    expect(response?.status).toBe(409);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(environment.getPayment()?.pointTender).toBe("CREDIT");
    expect(environment.getPayment()?.payerId).toBe("client-1");
  });

  it("does not send a Point charge for an assignment owned by another courier", async () => {
    const environment = createEnvironment();
    const fetchMock = vi.fn();
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStoreOrderPointPaymentRequest(
      new Request(
        "https://api.example/api/v1/delivery-driver/deliveries/assignment-1/point-payment",
        { method: "POST" },
      ),
      environment.env,
      "/delivery-driver/deliveries/assignment-1/point-payment",
      { id: "unrelated-courier", role: "DELIVERY_DRIVER" },
      jsonResponse,
    );

    expect(response?.status).toBe(404);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("creates an order-free store Point charge without a marketplace fee", async () => {
    const connection = await storeConnection();
    const environment = createEnvironment({ connection });
    let externalReference = "";
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(
        Response.json({
          data: {
            terminals: [{ id: "store-device-1", operating_mode: "PDV" }],
          },
        }),
      )
      .mockImplementationOnce(async (_input, init) => {
        const orderPayload = JSON.parse(String(init?.body));
        externalReference = orderPayload.external_reference;
        return Response.json({
          id: "manual-point-order-1",
          external_reference: externalReference,
          transactions: {
            payments: [{ amount: "32.50", status: "created" }],
          },
        });
      })
      .mockImplementationOnce(async () =>
        Response.json({
          id: "manual-point-order-1",
          external_reference: externalReference,
          transactions: {
            payments: [{ amount: "32.50", status: "created" }],
          },
        }),
      );
    vi.stubGlobal("fetch", fetchMock);

    const request = () =>
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/mercadopago-point/charges",
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "Idempotency-Key": "manual-charge-test-0001",
          },
          body: JSON.stringify({
            amountCents: 3250,
            description: "Venda balcão",
            pointTender: "DEBIT",
          }),
        },
      );
    const response = await handleStoreStandalonePointChargeRequest(
      request(),
      environment.env,
      "/provider/stores/store-1/mercadopago-point/charges",
      { id: "owner-1", role: "PROVIDER" },
      jsonResponse,
    );
    const retry = await handleStoreStandalonePointChargeRequest(
      request(),
      environment.env,
      "/provider/stores/store-1/mercadopago-point/charges",
      { id: "owner-1", role: "PROVIDER" },
      jsonResponse,
    );

    expect(response?.status).toBe(201);
    expect(retry?.status).toBe(200);
    expect(fetchMock).toHaveBeenCalledTimes(3);
    const orderPayload = JSON.parse(String(fetchMock.mock.calls[1]?.[1]?.body));
    expect(orderPayload).toMatchObject({
      transactions: { payments: [{ amount: "32.50" }] },
      config: {
        point: { terminal_id: "store-device-1" },
        payment_method: { default_type: "debit_card" },
      },
      description: "Venda balcão",
    });
    expect(orderPayload).not.toHaveProperty("marketplace_fee");
    expect(environment.getCharge()).toMatchObject({
      amountCents: 3250,
      pointTender: "DEBIT",
      description: "Venda balcão",
      providerOrderId: "manual-point-order-1",
      status: "PENDING",
    });
  });

  it("does not create a store Point order unless the terminal is in PDV mode", async () => {
    const connection = await storeConnection();
    const environment = createEnvironment({ connection });
    const fetchMock = vi.fn().mockResolvedValueOnce(
      Response.json({
        data: {
          terminals: [
            { id: "store-device-1", operating_mode: "STANDALONE" },
          ],
        },
      }),
    );
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStoreStandalonePointChargeRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/mercadopago-point/charges",
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "Idempotency-Key": "manual-charge-test-pdv-01",
          },
          body: JSON.stringify({
            amountCents: 100,
            description: "Teste Point da loja",
          }),
        },
      ),
      environment.env,
      "/provider/stores/store-1/mercadopago-point/charges",
      { id: "owner-1", role: "PROVIDER" },
      jsonResponse,
    );

    expect(response?.status).toBe(409);
    expect(await response!.json()).toMatchObject({
      code: "POINT_TERMINAL_NOT_PDV",
    });
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(environment.getCharge()?.providerOrderId).toBeNull();
  });

  it("restores the store's existing pending Point charge without creating an order", async () => {
    const connection = await storeConnection();
    const environment = createEnvironment({
      connection,
      charge: {
        id: "manual-charge-1",
        storeId: "store-1",
        providerOrderId: "manual-point-order-1",
        idempotencyKey: "manual-charge-existing-001",
        amountCents: 100,
        pointTender: "PIX",
        description: "Teste Point da loja",
        status: "PENDING",
        paidAt: null,
        createdAt: new Date().toISOString(),
        updatedAt: new Date().toISOString(),
      },
    });
    const fetchMock = vi.fn();
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStoreStandalonePointChargeRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/mercadopago-point/charges",
        { method: "GET" },
      ),
      environment.env,
      "/provider/stores/store-1/mercadopago-point/charges",
      { id: "owner-1", role: "PROVIDER" },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      charge: {
        chargeId: "manual-charge-1",
        pointOrderId: "manual-point-order-1",
        paymentStatus: "PENDING",
        amountCents: 100,
        description: "Teste Point da loja",
      },
    });
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("reports when the store has no pending Point charge", async () => {
    const environment = createEnvironment();
    const response = await handleStoreStandalonePointChargeRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/mercadopago-point/charges",
        { method: "GET" },
      ),
      environment.env,
      "/provider/stores/store-1/mercadopago-point/charges",
      { id: "owner-1", role: "PROVIDER" },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toEqual({ charge: null });
  });

  it("rejects manual store Point charges from non-owners", async () => {
    const environment = createEnvironment();
    const fetchMock = vi.fn();
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStoreStandalonePointChargeRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/mercadopago-point/charges",
        { method: "POST" },
      ),
      environment.env,
      "/provider/stores/store-1/mercadopago-point/charges",
      { id: "customer-1", role: "CLIENT" },
      jsonResponse,
    );

    expect(response?.status).toBe(403);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("does not allow another provider to charge the store terminal", async () => {
    const environment = createEnvironment({ storeManaged: false });
    const fetchMock = vi.fn();
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStoreStandalonePointChargeRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/mercadopago-point/charges",
        { method: "POST" },
      ),
      environment.env,
      "/provider/stores/store-1/mercadopago-point/charges",
      { id: "other-provider", role: "PROVIDER" },
      jsonResponse,
    );

    expect(response?.status).toBe(404);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("rejects an out-of-range manual charge before contacting Mercado Pago", async () => {
    const environment = createEnvironment();
    const fetchMock = vi.fn();
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStoreStandalonePointChargeRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/mercadopago-point/charges",
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "Idempotency-Key": "manual-charge-test-0002",
          },
          body: JSON.stringify({ amountCents: 0 }),
        },
      ),
      environment.env,
      "/provider/stores/store-1/mercadopago-point/charges",
      { id: "owner-1", role: "PROVIDER" },
      jsonResponse,
    );

    expect(response?.status).toBe(400);
    expect(fetchMock).not.toHaveBeenCalled();
    expect(environment.getCharge()).toBeNull();
  });

  it("refreshes manual charge state from Mercado Pago before reporting payment", async () => {
    const connection = await storeConnection();
    const environment = createEnvironment({
      connection,
      charge: {
        id: "manual-charge-1",
        storeId: "store-1",
        providerOrderId: "manual-point-order-1",
        idempotencyKey: "manual-charge-test-0001",
        amountCents: 3250,
        pointTender: "PIX",
        description: "Venda balcão",
        status: "PENDING",
        paidAt: null,
        createdAt: new Date().toISOString(),
        updatedAt: new Date().toISOString(),
      },
    });
    const fetchMock = vi.fn().mockResolvedValueOnce(
      Response.json({
        id: "manual-point-order-1",
        external_reference: "manual-charge-1",
        transactions: {
          payments: [{ amount: "32.50", status: "approved" }],
        },
      }),
    );
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStoreStandalonePointChargeRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/mercadopago-point/charges/manual-charge-1",
        { method: "GET" },
      ),
      environment.env,
      "/provider/stores/store-1/mercadopago-point/charges/manual-charge-1",
      { id: "owner-1", role: "PROVIDER" },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({ paymentStatus: "PAID" });
    expect(environment.getCharge()?.status).toBe("PAID");
  });

  it("reconciles a signed standalone charge webhook with Mercado Pago", async () => {
    const connection = await storeConnection();
    const environment = createEnvironment({
      connection,
      charge: {
        id: "manual-charge-1",
        storeId: "store-1",
        providerOrderId: "manual-point-order-1",
        idempotencyKey: "manual-charge-test-0001",
        amountCents: 3250,
        pointTender: "PIX",
        description: "Venda balcão",
        status: "PENDING",
        paidAt: null,
        createdAt: new Date().toISOString(),
        updatedAt: new Date().toISOString(),
      },
    });
    const timestamp = String(Math.floor(Date.now() / 1000));
    const requestId = "point-webhook-request-1";
    const manifest = mercadoPagoSignatureManifest(
      "manual-point-order-1",
      requestId,
      timestamp,
    );
    const hmacKey = await crypto.subtle.importKey(
      "raw",
      new TextEncoder().encode("point-webhook-secret"),
      { name: "HMAC", hash: "SHA-256" },
      false,
      ["sign"],
    );
    const signature = Array.from(
      new Uint8Array(
        await crypto.subtle.sign(
          "HMAC",
          hmacKey,
          new TextEncoder().encode(manifest),
        ),
      ),
    )
      .map((byte) => byte.toString(16).padStart(2, "0"))
      .join("");
    const fetchMock = vi.fn().mockResolvedValueOnce(
      Response.json({
        id: "manual-point-order-1",
        external_reference: "manual-charge-1",
        transactions: {
          payments: [{ amount: "32.50", status: "approved" }],
        },
      }),
    );
    vi.stubGlobal("fetch", fetchMock);

    const response = await handleStorePointPaymentWebhook(
      new Request(
        "https://api.example/api/v1/payments/webhooks/mercadopago/point?data.id=manual-point-order-1",
        {
          method: "POST",
          headers: {
            "x-request-id": requestId,
            "x-signature": `ts=${timestamp},v1=${signature}`,
          },
          body: JSON.stringify({ data: { id: "manual-point-order-1" } }),
        },
      ),
      environment.env,
      "/payments/webhooks/mercadopago/point",
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(environment.getCharge()?.status).toBe("PAID");
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it("rejects unsigned notifications on the dedicated Point webhook", async () => {
    const environment = createEnvironment();
    const warning = vi.spyOn(console, "warn").mockImplementation(() => {});
    const response = await handleStorePointPaymentWebhook(
      new Request(
        "https://api.example/api/v1/payments/webhooks/mercadopago/point?data.id=unknown-order",
        {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ data: { id: "unknown-order" } }),
        },
      ),
      environment.env,
      "/payments/webhooks/mercadopago/point",
      jsonResponse,
    );

    expect(response?.status).toBe(401);
    expect(warning).toHaveBeenCalledWith(
      "Point webhook signature rejected",
      { reason: "signature_header_missing" },
    );
    warning.mockRestore();
  });

  it("acknowledges signed notifications for unknown Point orders", async () => {
    const environment = createEnvironment();
    const dataId = "simulator-order";
    const requestId = "simulator-request";
    const timestamp = String(Math.floor(Date.now() / 1000));
    const manifest = mercadoPagoSignatureManifest(dataId, requestId, timestamp);
    const key = await crypto.subtle.importKey(
      "raw",
      new TextEncoder().encode(
        environment.env.MERCADOPAGO_POINT_WEBHOOK_SECRET,
      ),
      { name: "HMAC", hash: "SHA-256" },
      false,
      ["sign"],
    );
    const digest = await crypto.subtle.sign(
      "HMAC",
      key,
      new TextEncoder().encode(manifest),
    );
    const signature = Array.from(new Uint8Array(digest))
      .map((byte) => byte.toString(16).padStart(2, "0"))
      .join("");

    const response = await handleStorePointPaymentWebhook(
      new Request(
        `https://api.example/api/v1/payments/webhooks/mercadopago/point?data.id=${dataId}`,
        {
          method: "POST",
          headers: {
            "x-request-id": requestId,
            "x-signature": `ts=${timestamp},v1=${signature}`,
          },
          body: JSON.stringify({ type: "order", data: { id: dataId } }),
        },
      ),
      environment.env,
      "/payments/webhooks/mercadopago/point",
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response?.json()).toEqual({ received: true });
  });

  it("logs an HMAC mismatch without logging the signature or secret", async () => {
    const environment = createEnvironment();
    const warning = vi.spyOn(console, "warn").mockImplementation(() => {});
    const timestamp = String(Math.floor(Date.now() / 1000));
    const signature = "0".repeat(64);
    const response = await handleStorePointPaymentWebhook(
      new Request(
        "https://api.example/api/v1/payments/webhooks/mercadopago/point?data.id=unknown-order",
        {
          method: "POST",
          headers: {
            "x-request-id": "test-request",
            "x-signature": `ts=${timestamp},v1=${signature}`,
          },
          body: JSON.stringify({ data: { id: "unknown-order" } }),
        },
      ),
      environment.env,
      "/payments/webhooks/mercadopago/point",
      jsonResponse,
    );

    expect(response?.status).toBe(401);
    expect(warning).toHaveBeenCalledWith(
      "Point webhook signature rejected",
      { reason: "hmac_mismatch" },
    );
    expect(JSON.stringify(warning.mock.calls)).not.toContain(signature);
    expect(JSON.stringify(warning.mock.calls)).not.toContain(
      environment.env.MERCADOPAGO_POINT_WEBHOOK_SECRET,
    );
    warning.mockRestore();
  });
});
