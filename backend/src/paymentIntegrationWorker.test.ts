import { afterEach, describe, expect, it, vi } from "vitest";
import {
  handleIntegrationPointChargeRequest,
  type IntegrationSource,
} from "./paymentIntegrationWorker";

const integrationToken = `kellpy_pi_${"a".repeat(43)}`;

function integration(ownerType: "PROVIDER" | "STORE", sources: IntegrationSource[]) {
  return {
    id: "integration-1",
    ownerType,
    providerId: ownerType === "PROVIDER" ? "provider-1" : null,
    storeId: ownerType === "STORE" ? "store-1" : null,
    name: "Teste",
    sources: JSON.stringify(sources),
    createdAt: "2026-11-19T00:00:00.000Z",
    lastUsedAt: null,
    revokedAt: null,
  };
}

function paymentDatabase(
  paymentIntegration: ReturnType<typeof integration>,
  pendingTerminalCharge: { id: string } | null = null,
  initialCharge: Record<string, unknown> | null = null,
) {
  let charge: Record<string, unknown> | null = initialCharge;
  let canonicalPayment: Record<string, unknown> | null = null;
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const DB = {
    prepare(sql: string) {
      let values: unknown[] = [];
      const statement = {
        bind(...bound: unknown[]) {
          values = bound;
          return statement;
        },
        async first() {
          statements.push({ sql, values });
          if (sql.includes('FROM "PaymentIntegration"')) return paymentIntegration;
          if (sql.includes('FROM "PointPayment"')) return canonicalPayment;
          if (
            sql.includes('FROM "IntegrationPointCharge"') &&
            sql.includes('"destinationAccountId"=?')
          ) {
            return pendingTerminalCharge;
          }
          if (sql.includes('FROM "IntegrationPointCharge"')) return charge;
          return null;
        },
        async all() {
          statements.push({ sql, values });
          return { results: [] };
        },
        async run() {
          statements.push({ sql, values });
          if (sql.includes('INSERT INTO "IntegrationPointCharge"')) {
            charge = {
              id: values[0],
              integrationId: values[1],
              source: values[2],
              referenceId: values[3],
              payerId: values[4],
              destinationAccountId: values[5],
              terminalId: values[6],
              totalAmountCents: values[7],
              platformFeeCents: values[8],
              receiverAmountCents: values[9],
              pointTender: values[10],
              description: values[11],
              idempotencyKey: values[12],
              providerIdempotencyKey: values[13],
              providerOrderId: null,
              status: "PENDING",
              paidAt: null,
              createdAt: values[14],
              updatedAt: values[15],
            };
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
              canonicalPayment.updatedAt = values[3];
              canonicalPayment.paidAt = values[2];
            }
          } else if (sql.includes('SET "providerOrderId"')) {
            if (charge) {
              charge.providerOrderId = values[0];
              charge.updatedAt = values[1];
            }
          }
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
    async batch(batchStatements: Array<{ run: () => Promise<unknown> }>) {
      return Promise.all(batchStatements.map((statement) => statement.run()));
    },
  };
  return { DB: DB as never, statements, getCharge: () => charge };
}

function chargeRequest(source: string) {
  return new Request("https://api.example.test/payments/integrations/point-charges", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${integrationToken}`,
      "Content-Type": "application/json",
      "Idempotency-Key": "integration-charge-001",
    },
    body: JSON.stringify({
      source,
      referenceId: "external-order-1",
      amountCents: 1200,
      description: "Venda",
    }),
  });
}

describe("payment integration Point charges", () => {
  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it.each([
    ["PARTNER_APP", "PROVIDER", 0, 1200, false],
    ["MERCHANT_POS", "STORE", 0, 1200, false],
    ["KIOSK", "STORE", 0, 1200, false],
    ["DELIVERY", "STORE", 50, 1150, true],
  ] as const)(
    "applies the server-owned fee policy for %s",
    async (source, ownerType, feeCents, receiverCents, hasProviderFee) => {
      const db = paymentDatabase(integration(ownerType, [source]));
      const fetcher = vi.fn(async (_url: string, init?: RequestInit) => {
        const orderInput = JSON.parse(String(init?.body)) as {
          external_reference: string;
        };
        return Response.json({
          id: "point-order-1",
          external_reference: orderInput.external_reference,
          transactions: { payments: [{ amount: "12.00" }] },
        });
      });
      vi.stubGlobal("fetch", fetcher);

      const result = await handleIntegrationPointChargeRequest(
        chargeRequest(source),
        { DB: db.DB },
        "/payments/integrations/point-charges",
        {
          providerPointContext: async () => ({
            accessToken: "provider-token",
            destinationAccountId: "provider-account",
            terminalId: "provider-terminal",
          }),
          storePointContext: async () => ({
            accessToken: "store-token",
            destinationAccountId: "store-account",
            terminalId: "store-terminal",
          }),
        },
        (body, status = 200) =>
          Response.json(body, { status }),
      );

      expect(result?.status).toBe(201);
      expect(db.getCharge()).toMatchObject({
        source,
        totalAmountCents: 1200,
        platformFeeCents: feeCents,
        receiverAmountCents: receiverCents,
      });
      const requestBody = JSON.parse(String(fetcher.mock.calls[0]?.[1]?.body)) as Record<string, unknown>;
      expect(requestBody.marketplace_fee).toBe(hasProviderFee ? 0.5 : undefined);
    },
  );

  it("rejects a source that is outside the integration's granted scope", async () => {
    const db = paymentDatabase(integration("STORE", ["MERCHANT_POS"]));
    const response = await handleIntegrationPointChargeRequest(
      chargeRequest("DELIVERY"),
      { DB: db.DB },
      "/payments/integrations/point-charges",
      {
        providerPointContext: async () => {
          throw new Error("unexpected provider access");
        },
        storePointContext: async () => {
          throw new Error("unexpected store access");
        },
      },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(400);
    expect(db.getCharge()).toBeNull();
    expect(db.statements.some(({ sql }) => sql.includes('INSERT INTO "IntegrationPointCharge"'))).toBe(false);
  });

  it("does not start a second pending order on the same terminal", async () => {
    const db = paymentDatabase(
      integration("STORE", ["MERCHANT_POS"]),
      { id: "another-pending-charge" },
    );
    const response = await handleIntegrationPointChargeRequest(
      chargeRequest("MERCHANT_POS"),
      { DB: db.DB },
      "/payments/integrations/point-charges",
      {
        providerPointContext: async () => {
          throw new Error("unexpected provider access");
        },
        storePointContext: async () => ({
          accessToken: "store-token",
          destinationAccountId: "store-account",
          terminalId: "store-terminal",
        }),
      },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(409);
    expect(db.statements.some(({ sql }) => sql.includes('INSERT INTO "IntegrationPointCharge"'))).toBe(false);
  });

  it("reports a provider status outage as retryable instead of a server error", async () => {
    const pendingCharge = {
      id: "charge-1",
      integrationId: "integration-1",
      source: "PARTNER_APP",
      referenceId: "external-order-1",
      payerId: null,
      destinationAccountId: "provider-account",
      terminalId: "provider-terminal",
      totalAmountCents: 1200,
      platformFeeCents: 0,
      receiverAmountCents: 1200,
      pointTender: "PIX",
      description: "Venda",
      idempotencyKey: "integration-charge-001",
      providerIdempotencyKey: "integration-point:charge-1",
      providerOrderId: "point-order-1",
      status: "PENDING",
      paidAt: null,
      createdAt: "2026-11-19T00:00:00.000Z",
      updatedAt: "2026-11-19T00:00:00.000Z",
    };
    const db = paymentDatabase(
      integration("PROVIDER", ["PARTNER_APP"]),
      null,
      pendingCharge,
    );
    vi.stubGlobal("fetch", vi.fn().mockRejectedValue(new Error("network unavailable")));
    const request = new Request(
      "https://api.example.test/payments/integrations/point-charges/charge-1",
      {
        headers: { Authorization: `Bearer ${integrationToken}` },
      },
    );

    const response = await handleIntegrationPointChargeRequest(
      request,
      { DB: db.DB },
      "/payments/integrations/point-charges/charge-1",
      {
        providerPointContext: async () => ({
          accessToken: "provider-token",
          destinationAccountId: "provider-account",
          terminalId: "provider-terminal",
        }),
        storePointContext: async () => {
          throw new Error("unexpected store access");
        },
      },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(502);
    await expect(response?.json()).resolves.toMatchObject({
      code: "POINT_ORDER_STATUS_UNAVAILABLE",
    });
  });
});
