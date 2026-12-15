import { describe, expect, it, vi } from "vitest";
import { handlePaymentWalletRequest } from "./paymentWalletWorker";

type DatabaseOptions = {
  providerId?: string | null;
  stripeAccountId?: string | null;
  storeId?: string | null;
  entries?: Record<string, unknown>[];
  payouts?: Record<string, unknown>[];
  totals?: Record<string, number>;
};

function database(options: DatabaseOptions = {}) {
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
          if (sql.includes('SELECT "id" FROM "Provider"')) {
            return options.providerId ? { id: options.providerId } : null;
          }
          if (sql.includes('SELECT "stripeAccountId" FROM "Provider"')) {
            return { stripeAccountId: options.stripeAccountId ?? null };
          }
          if (sql.includes('SELECT s."id"') && sql.includes('FROM "Store" s')) {
            return options.storeId ? { id: options.storeId } : null;
          }
          if (sql.includes('FROM "Provider"') && sql.includes('"mercadoPagoAccountId"')) {
            return {
              mercadoPagoAccountId: null,
              mercadoPagoConnectedAt: null,
              mercadoPagoPointAccountId: null,
              mercadoPagoPointDeviceId: null,
              mercadoPagoPointConnectedAt: null,
              stripeAccountId: options.stripeAccountId ?? null,
            };
          }
          if (sql.includes('FROM "StoreMercadoPagoConnection"')) return null;
          if (sql.includes('FROM "StoreMercadoPagoPointConnection"')) return null;
          if (sql.includes('FROM "WalletEntryProjection"')) {
            return options.totals ?? {
              availableCents: 0,
              pendingCents: 0,
              blockedCents: 0,
            };
          }
          return null;
        },
        async all() {
          statements.push({ sql, values });
          if (sql.includes('FROM "WalletPayoutSnapshot"')) {
            return { results: options.payouts ?? [] };
          }
          return { results: options.entries ?? [] };
        },
        async run() {
          statements.push({ sql, values });
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
  };
  return { DB: DB as never, statements };
}

function json(body: unknown, status = 200) {
  return Response.json(body, { status });
}

function request(path: string) {
  return new Request(`https://worker.test/api/v1${path}`);
}

describe("PaymentAccount and Wallet Worker read API", () => {
  it("advertises shared connect action for an unconnected Point account", async () => {
    const result = await handlePaymentWalletRequest(
      request("/payment-accounts/me?context=driver"),
      database({ providerId: "provider-1" }),
      "/payment-accounts/me",
      { id: "driver-1", role: "PROVIDER" },
      json,
    );

    expect(result?.status).toBe(200);
    await expect(result?.json()).resolves.toMatchObject({
      accounts: expect.arrayContaining([
        expect.objectContaining({
          accountId: "mercadopago-point",
          actions: ["CONNECT"],
          status: "NOT_CONNECTED",
        }),
      ]),
    });
  });

  it("denies wallet access to a courier even when a provider context is requested", async () => {
    const result = await handlePaymentWalletRequest(
      request("/wallets/me?context=driver"),
      database({ providerId: "provider-1" }),
      "/wallets/me",
      { id: "courier-1", role: "DELIVERY_DRIVER" },
      json,
    );

    expect(result?.status).toBe(403);
    await expect(result?.json()).resolves.toMatchObject({
      code: "PAYMENT_CONTEXT_FORBIDDEN",
    });
  });

  it("returns confirmed and pending domain totals without payout actions", async () => {
    const result = await handlePaymentWalletRequest(
      request("/wallets/me?context=driver"),
      database({
        providerId: "provider-1",
        totals: {
          availableCents: 12400,
          pendingCents: 1800,
          blockedCents: 500,
        },
      }),
      "/wallets/me",
      { id: "driver-1", role: "PROVIDER" },
      json,
    );

    expect(result?.status).toBe(200);
    await expect(result?.json()).resolves.toMatchObject({
      availableCents: 12400,
      pendingCents: 1800,
      blockedCents: 500,
      balanceMeaning: "CONFIRMED_DOMAIN_RECEIPTS_NOT_PAYOUT_ELIGIBILITY",
      actions: [],
    });
  });

  it("returns a paginated, normalized ledger entry", async () => {
    const db = database({
      providerId: "provider-1",
      entries: [{
        id: "ride:ride-1",
        kind: "RIDE_EARNING",
        status: "AVAILABLE",
        amountCents: 10000,
        feeCents: 250,
        netCents: 9750,
        currency: "BRL",
        occurredAt: "2026-11-25T10:00:00.000Z",
        referenceType: "ride",
        referenceId: "ride-1",
        description: "Corrida",
      }],
    });
    const result = await handlePaymentWalletRequest(
      request("/wallets/me/entries?context=driver&limit=1"),
      db,
      "/wallets/me/entries",
      { id: "driver-1", role: "PROVIDER" },
      json,
    );

    expect(result?.status).toBe(200);
    await expect(result?.json()).resolves.toMatchObject({
      entries: [{
        id: "ride:ride-1",
        amountCents: 10000,
        feeCents: 250,
        netCents: 9750,
        reference: { type: "ride", id: "ride-1" },
      }],
      hasMore: false,
      nextCursor: null,
    });
    expect(db.statements.some(({ sql }) => sql.includes('FROM "WalletEntryProjection"'))).toBe(true);
  });

  it("syncs only Stripe payout reads into D1 and returns their status", async () => {
    const db = database({
      providerId: "provider-1",
      stripeAccountId: "acct_driver1",
    });
    const fetcher = vi.fn(async (_url: string, init?: RequestInit) => {
      expect(init?.method).not.toBe("POST");
      return Response.json({
        data: [{
          id: "po_123",
          amount: 5600,
          currency: "brl",
          status: "in_transit",
          arrival_date: 1795600000,
          created: 1795500000,
          failure_code: null,
        }],
        has_more: false,
      });
    });
    const result = await handlePaymentWalletRequest(
      request("/wallets/me/payouts?context=driver"),
      { ...db, STRIPE_SECRET_KEY: "sk_test_safe-test-key" },
      "/wallets/me/payouts",
      { id: "driver-1", role: "PROVIDER" },
      json,
      fetcher,
    );

    expect(result?.status).toBe(200);
    await expect(result?.json()).resolves.toMatchObject({
      payouts: [{ stripePayoutId: "po_123", amountCents: 5600, status: "IN_TRANSIT" }],
      hasMore: false,
    });
    expect(fetcher).toHaveBeenCalledWith(
      expect.stringContaining("/v1/payouts?limit=20"),
      expect.objectContaining({
        headers: expect.objectContaining({ "Stripe-Account": "acct_driver1" }),
      }),
    );
    expect(db.statements.some(({ sql }) => sql.includes('INSERT INTO "WalletPayoutSnapshot"'))).toBe(true);
    expect(fetcher.mock.calls[0]?.[1]?.method).toBeUndefined();
  });

  it("fails explicitly when Stripe payout sync is not configured", async () => {
    const result = await handlePaymentWalletRequest(
      request("/wallets/me/payouts?context=driver"),
      database({
        providerId: "provider-1",
        stripeAccountId: "acct_driver1",
      }),
      "/wallets/me/payouts",
      { id: "driver-1", role: "PROVIDER" },
      json,
      vi.fn(),
    );

    expect(result?.status).toBe(503);
    await expect(result?.json()).resolves.toMatchObject({
      code: "STRIPE_PAYOUT_SYNC_NOT_CONFIGURED",
    });
  });

  it("serves the last saved payout snapshot with an explicit stale warning", async () => {
    const result = await handlePaymentWalletRequest(
      request("/wallets/me/payouts?context=driver"),
      database({
        providerId: "provider-1",
        stripeAccountId: "acct_driver1",
        payouts: [{
          id: "snapshot-1",
          stripePayoutId: "po_older1",
          amountCents: 5600,
          currency: "brl",
          status: "PAID_OUT",
          arrivalDate: "2026-11-25T00:00:00.000Z",
          failureCode: null,
          createdAt: "2026-11-24T00:00:00.000Z",
          syncedAt: "2026-11-25T00:00:00.000Z",
        }],
      }),
      "/wallets/me/payouts",
      { id: "driver-1", role: "PROVIDER" },
      json,
    );

    expect(result?.status).toBe(200);
    await expect(result?.json()).resolves.toMatchObject({
      trackingAvailable: true,
      stale: true,
      syncWarning: expect.any(String),
      payouts: [{ stripePayoutId: "po_older1", amountCents: 5600 }],
    });
  });

  it("does not claim to track merchant bank payouts managed by Mercado Pago", async () => {
    const result = await handlePaymentWalletRequest(
      request("/wallets/me/payouts?context=merchant&storeId=store-1"),
      database({ storeId: "store-1" }),
      "/wallets/me/payouts",
      { id: "merchant-1", role: "STORE_OWNER" },
      json,
    );

    expect(result?.status).toBe(200);
    await expect(result?.json()).resolves.toMatchObject({
      trackingAvailable: false,
      trackingSource: "MERCADOPAGO",
      payouts: [],
    });
  });
});
