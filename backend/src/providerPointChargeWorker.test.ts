import { describe, expect, it, vi } from "vitest";
import { handleProviderPointChargeRequest } from "./providerPointChargeWorker";

function chargeDatabase() {
  let charge: Record<string, unknown> | null = null;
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
          if (sql.includes('FROM "Provider"')) return { id: "provider-1" };
          if (sql.includes('FROM "PointPayment"')) return canonicalPayment;
          if (sql.includes('FROM "PointCharge"')) {
            if (
              sql.includes('"idempotencyKey"=?') &&
              charge?.idempotencyKey === values[1]
            ) {
              return charge;
            }
            if (
              sql.includes('"id"=?') &&
              charge?.id === values[1] &&
              charge?.providerId === values[0]
            ) {
              return charge;
            }
            if (sql.includes('"status"=\'PENDING\'') && charge?.status === "PENDING") {
              return charge;
            }
          }
          return null;
        },
        async all() {
          statements.push({ sql, values });
          return { results: charge ? [charge] : [] };
        },
        async run() {
          statements.push({ sql, values });
          if (sql.includes('INSERT INTO "PointCharge"')) {
            charge = {
              id: values[0],
              providerId: values[1],
              amount: values[2],
              pointTender: values[3],
              description: values[4],
              status: "PENDING",
              idempotencyKey: values[5],
              externalId: null,
              providerPayload: null,
              paidAt: null,
              canceledAt: null,
              createdAt: values[6],
              updatedAt: values[7],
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
              canonicalPayment.paidAt = values[2];
              canonicalPayment.updatedAt = values[3];
            }
          } else if (sql.includes('SET "externalId"=?') && charge) {
            charge.externalId = values[0];
            charge.providerPayload = values[1];
            charge.updatedAt = values[2];
          } else if (sql.includes('SET "status"=\'FAILED\'') && charge) {
            charge.status = "FAILED";
            charge.updatedAt = values[0];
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

function chargeRequest() {
  return new Request(
    "https://api.example.test/payments/mercadopago-point/provider/charges",
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Idempotency-Key": "manual-charge-test-001",
      },
      body: JSON.stringify({ amountCents: 1200, description: "Venda avulsa" }),
    },
  );
}

function pointContext() {
  return {
    pointContext: async () => ({
      accessToken: "provider-token",
      destinationAccountId: "provider-account",
      terminalId: "provider-terminal",
    }),
  };
}

describe("provider standalone Point charges", () => {
  it("creates an order for the selected PDV terminal and persists its order id", async () => {
    const db = chargeDatabase();
    const fetcher = vi.fn(async (url: string, init?: RequestInit) => {
      if (url.endsWith("/point/integration-api/devices")) {
        return Response.json({
          devices: [{ id: "provider-terminal", operating_mode: "PDV" }],
        });
      }
      const orderRequest = JSON.parse(String(init?.body)) as {
        external_reference: string;
        transactions: { payments: Array<{ amount: string }> };
      };
      return Response.json({
        id: "point-order-1",
        external_reference: orderRequest.external_reference,
        transactions: { payments: [{ amount: orderRequest.transactions.payments[0]!.amount }] },
      });
    });

    const response = await handleProviderPointChargeRequest(
      chargeRequest(),
      { DB: db.DB },
      "/payments/mercadopago-point/provider/charges",
      { id: "user-1", role: "PROVIDER" },
      { ...pointContext(), fetcher },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(201);
    await expect(response?.json()).resolves.toMatchObject({
      amount: 12,
      orderId: "point-order-1",
      status: "PENDING",
    });
    expect(db.getCharge()).toMatchObject({
      providerId: "provider-1",
      amount: 12,
      externalId: "point-order-1",
    });
    expect(fetcher).toHaveBeenCalledTimes(2);
  });

  it("does not leave a pending charge when the selected terminal is not in PDV mode", async () => {
    const db = chargeDatabase();
    const fetcher = vi.fn(async () =>
      Response.json({
        devices: [{ id: "provider-terminal", operating_mode: "STANDALONE" }],
      }),
    );

    const response = await handleProviderPointChargeRequest(
      chargeRequest(),
      { DB: db.DB },
      "/payments/mercadopago-point/provider/charges",
      { id: "user-1", role: "PROVIDER" },
      { ...pointContext(), fetcher },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(409);
    expect(db.getCharge()).toBeNull();
    expect(fetcher).toHaveBeenCalledTimes(1);
  });
});
