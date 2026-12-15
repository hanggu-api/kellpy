import { describe, expect, it, vi } from "vitest";
import {
  isValidPointPaymentRecord,
  persistPointPayment,
  pointPaymentOrderStatement,
  pointPaymentStatusStatement,
  type PointPaymentRecordInput,
} from "./pointPaymentLedger";

const validInput: PointPaymentRecordInput = {
  id: "payment-1",
  ownerType: "STORE",
  ownerId: "store-1",
  source: "DELIVERY",
  referenceId: "order-1",
  payerId: "customer-1",
  destinationAccountId: "mp-account-1",
  terminalId: "terminal-1",
  totalAmountCents: 1250,
  currency: "BRL",
  platformFeeCents: 50,
  receiverAmountCents: 1200,
  pointTender: "PIX",
  description: "Pedido",
  idempotencyScope: "store:store-1:delivery",
  idempotencyKey: "order-1",
  providerIdempotencyKey: "point-order-1",
  providerOrderId: null,
  status: "PENDING",
  paidAt: null,
  createdAt: "2026-11-25T10:00:00.000Z",
  updatedAt: "2026-11-25T10:00:00.000Z",
};

describe("canonical Point payment records", () => {
  it("accepts valid payment data in integer cents and the server fee policy", () => {
    expect(isValidPointPaymentRecord(validInput)).toBe(true);
  });

  it.each([
    { totalAmountCents: 0 },
    { totalAmountCents: 1250.5 },
    { platformFeeCents: 0 },
    { receiverAmountCents: 1250 },
    { currency: "USD" },
    { pointTender: "CASH" },
    { source: "UNKNOWN" },
  ])("rejects malformed or client-controlled payment policy %#", (change) => {
    expect(
      isValidPointPaymentRecord({
        ...validInput,
        ...change,
      } as PointPaymentRecordInput),
    ).toBe(false);
  });

  it("persists one normalized record and rejects a conflicting idempotency identity", async () => {
    const stored = { ...validInput };
    const statements: Array<{ sql: string; values: unknown[] }> = [];
    const db = {
      prepare(sql: string) {
        let values: unknown[] = [];
        const statement = {
          bind(...bound: unknown[]) {
            values = bound;
            return statement;
          },
          async run() {
            statements.push({ sql, values });
            return { meta: { changes: 1 } };
          },
          async first() {
            statements.push({ sql, values });
            if (sql.includes('"destinationAccountId"=?')) return null;
            return stored;
          },
        };
        return statement;
      },
    };

    await expect(persistPointPayment(db as never, validInput)).resolves.toMatchObject({
      source: "DELIVERY",
      pointTender: "PIX",
      receiverAmountCents: 1200,
    });
    await expect(
      persistPointPayment(db as never, {
        ...validInput,
        pointTender: "CREDIT",
      }),
    ).rejects.toThrow("POINT_PAYMENT_IDEMPOTENCY_CONFLICT");
    expect(statements.some(({ sql }) => sql.includes('INSERT INTO "PointPayment"'))).toBe(true);
  });

  it("blocks a second pending charge on the same terminal", async () => {
    const run = vi.fn();
    const db = {
      prepare: vi.fn((sql: string) => ({
        bind: (...values: unknown[]) => ({
          sql,
          values,
          first: async () => ({ id: "another-payment" }),
          run,
        }),
      })),
    };

    await expect(persistPointPayment(db as never, validInput)).rejects.toThrow(
      "POINT_PAYMENT_TERMINAL_BUSY",
    );
    expect(run).not.toHaveBeenCalled();
  });

  it("maps a concurrent terminal insert race to the pending-charge conflict", async () => {
    const db = {
      prepare: vi.fn((sql: string) => ({
        bind: () => ({
          first: async () => null,
          run: async () => {
            if (sql.startsWith("INSERT")) {
              throw new Error(
                "UNIQUE constraint failed: PointPayment.destinationAccountId, PointPayment.terminalId",
              );
            }
            return { meta: { changes: 1 } };
          },
        }),
      })),
    };

    await expect(persistPointPayment(db as never, validInput)).rejects.toThrow(
      "POINT_PAYMENT_TERMINAL_BUSY",
    );
  });

  it("guards provider-order linkage and status updates by canonical payment id", () => {
    const db = {
      prepare: vi.fn((sql: string) => ({
        bind: (...values: unknown[]) => ({ sql, values }),
      })),
    };
    expect(pointPaymentOrderStatement(db as never, {
      id: "payment-1",
      providerOrderId: "mp-order-1",
      status: "PENDING",
      paidAt: null,
      updatedAt: validInput.updatedAt,
    })).toMatchObject({
      sql: expect.stringContaining('"providerOrderId" IS NULL'),
      values: expect.arrayContaining(["payment-1", "mp-order-1"]),
    });
    expect(pointPaymentStatusStatement(db as never, {
      id: "payment-1",
      status: "PAID",
      paidAt: validInput.updatedAt,
      updatedAt: validInput.updatedAt,
    })).toMatchObject({
      sql: expect.stringContaining('UPDATE "PointPayment"'),
      values: ["PAID", validInput.updatedAt, validInput.updatedAt, "payment-1"],
    });
  });
});
