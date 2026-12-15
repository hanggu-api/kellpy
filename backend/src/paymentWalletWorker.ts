import type { D1Database } from "@cloudflare/workers-types";

type PaymentWalletUser = { id: string; role: string };
type PaymentWalletEnvironment = {
  DB: D1Database;
  STRIPE_SECRET_KEY?: string;
};
type JsonResponse = (body: unknown, status?: number) => Response;
type PaymentContext = "driver" | "merchant";
type WalletEntryStatus =
  | "PENDING"
  | "AVAILABLE"
  | "BLOCKED"
  | "PAID_OUT"
  | "REVERSED"
  | "FAILED";
type WalletEntryKind = "RIDE_EARNING" | "POINT_CHARGE" | "STORE_SALE";
type WalletEntryRow = {
  id: string;
  kind: string;
  status: string;
  amountCents: number;
  feeCents: number;
  netCents: number;
  currency: string;
  occurredAt: string;
  referenceType: string;
  referenceId: string;
  description: string;
};
type Owner = {
  ownerType: "PROVIDER" | "STORE";
  ownerId: string;
  context: PaymentContext;
};
type StripePayoutResponse = {
  id?: unknown;
  amount?: unknown;
  currency?: unknown;
  status?: unknown;
  arrival_date?: unknown;
  created?: unknown;
  failure_code?: unknown;
};
type WalletPayoutSnapshotRow = {
  id: string;
  stripePayoutId: string;
  amountCents: number;
  currency: string;
  status: StripePayoutStatus;
  arrivalDate: string | null;
  failureCode: string | null;
  createdAt: string;
  syncedAt: string;
};
type StripePayoutStatus =
  | "PENDING"
  | "IN_TRANSIT"
  | "PAID_OUT"
  | "FAILED"
  | "CANCELED";

const walletContexts = new Set(["driver", "merchant"]);
const payoutStatuses = new Set<StripePayoutStatus>([
  "PENDING",
  "IN_TRANSIT",
  "PAID_OUT",
  "FAILED",
  "CANCELED",
]);

function privateResponse(
  json: JsonResponse,
  body: unknown,
  status = 200,
): Response {
  const response = json(body, status);
  response.headers.set("Cache-Control", "private, no-store");
  return response;
}

function isContext(value: string | null): value is PaymentContext {
  return value !== null && walletContexts.has(value);
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function parseLimit(value: string | null): number | null {
  if (value === null) return 20;
  if (!/^\d{1,3}$/.test(value)) return null;
  const limit = Number(value);
  return limit >= 1 && limit <= 100 ? limit : null;
}

function parseCursor(value: string | null): { occurredAt: string; id: string } | null | false {
  if (value === null) return null;
  const separator = value.indexOf("|");
  if (separator <= 0 || separator === value.length - 1) return false;
  const occurredAt = value.slice(0, separator);
  const id = value.slice(separator + 1);
  if (!Number.isFinite(Date.parse(occurredAt)) || id.length > 255) return false;
  return { occurredAt, id };
}

function entryStatus(value: string): WalletEntryStatus {
  if (
    value === "PENDING" ||
    value === "AVAILABLE" ||
    value === "BLOCKED" ||
    value === "PAID_OUT" ||
    value === "REVERSED" ||
    value === "FAILED"
  ) {
    return value;
  }
  return "BLOCKED";
}

function entryKind(value: string): WalletEntryKind {
  if (value === "RIDE_EARNING" || value === "POINT_CHARGE" || value === "STORE_SALE") {
    return value;
  }
  throw new Error("WALLET_ENTRY_KIND_INVALID");
}

function payoutStatus(value: unknown): StripePayoutStatus {
  switch (value) {
    case "pending":
      return "PENDING";
    case "in_transit":
      return "IN_TRANSIT";
    case "paid":
      return "PAID_OUT";
    case "failed":
      return "FAILED";
    case "canceled":
      return "CANCELED";
    default:
      throw new Error("STRIPE_PAYOUT_STATUS_INVALID");
  }
}

function payoutDate(value: unknown): string | null {
  if (typeof value !== "number" || !Number.isSafeInteger(value) || value <= 0) {
    return null;
  }
  const date = new Date(value * 1000);
  return Number.isNaN(date.getTime()) ? null : date.toISOString();
}

async function ownerForContext(
  env: PaymentWalletEnvironment,
  user: PaymentWalletUser,
  context: PaymentContext,
  storeId: string | null,
): Promise<Owner | null> {
  if (context === "merchant") {
    if (
      (user.role !== "PROVIDER" && user.role !== "STORE_OWNER") ||
      !storeId
    ) {
      return null;
    }
    const store = await env.DB.prepare(
      `SELECT s."id"
       FROM "Store" s
       JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
       WHERE s."id"=? AND sa."userId"=? LIMIT 1`,
    )
      .bind(storeId, user.id)
      .first<{ id: string }>();
    return store
      ? { ownerType: "STORE", ownerId: store.id, context }
      : null;
  }
  if (user.role !== "PROVIDER") return null;
  const provider = await env.DB.prepare(
    `SELECT "id" FROM "Provider" WHERE "userId"=? LIMIT 1`,
  )
    .bind(user.id)
    .first<{ id: string }>();
  return provider
    ? { ownerType: "PROVIDER", ownerId: provider.id, context }
    : null;
}

async function paymentAccounts(
  env: PaymentWalletEnvironment,
  owner: Owner,
): Promise<Record<string, unknown>[]> {
  if (owner.ownerType === "PROVIDER") {
    const provider = await env.DB.prepare(
      `SELECT "mercadoPagoAccountId","mercadoPagoConnectedAt",
              "mercadoPagoPointAccountId","mercadoPagoPointDeviceId",
              "mercadoPagoPointConnectedAt","stripeAccountId"
       FROM "Provider" WHERE "id"=? LIMIT 1`,
    )
      .bind(owner.ownerId)
      .first<{
        mercadoPagoAccountId: string | null;
        mercadoPagoConnectedAt: string | null;
        mercadoPagoPointAccountId: string | null;
        mercadoPagoPointDeviceId: string | null;
        mercadoPagoPointConnectedAt: string | null;
        stripeAccountId: string | null;
      }>();
    if (!provider) return [];
    const accounts: Record<string, unknown>[] = [
      {
        accountId: "mercadopago-online",
        context: owner.context,
        provider: "mercadopago",
        capabilities: provider.mercadoPagoAccountId ? ["RECEIVE"] : [],
        status: provider.mercadoPagoAccountId ? "READY" : "NOT_CONNECTED",
        requirements: [],
        actions: [],
        updatedAt: provider.mercadoPagoConnectedAt,
      },
      {
        accountId: "mercadopago-point",
        context: owner.context,
        provider: "mercadopago",
        capabilities: provider.mercadoPagoPointAccountId
          ? ["CHARGE", "RECEIVE", "POINT"]
          : [],
        status: provider.mercadoPagoPointAccountId
          ? provider.mercadoPagoPointDeviceId
            ? "READY"
            : "ACTION_REQUIRED"
          : "NOT_CONNECTED",
        requirements: provider.mercadoPagoPointAccountId && !provider.mercadoPagoPointDeviceId
          ? [{ id: "point_terminal", label: "Selecione uma maquininha", status: "PENDING", action: "SELECT_TERMINAL" }]
          : [],
        actions: !provider.mercadoPagoPointAccountId
          ? ["CONNECT"]
          : !provider.mercadoPagoPointDeviceId
            ? ["SELECT_TERMINAL"]
            : [],
        updatedAt: provider.mercadoPagoPointConnectedAt,
      },
    ];
    if (provider.stripeAccountId) {
      accounts.push({
        accountId: "stripe-connect",
        context: owner.context,
        provider: "stripe",
        capabilities: ["RECEIVE", "PAYOUT"],
        status: "PENDING_VERIFICATION",
        requirements: [],
        actions: [],
        updatedAt: null,
      });
    }
    return accounts;
  }

  const [online, point] = await Promise.all([
    env.DB.prepare(
      `SELECT "connectedAt" FROM "StoreMercadoPagoConnection"
       WHERE "storeId"=? LIMIT 1`,
    )
      .bind(owner.ownerId)
      .first<{ connectedAt: string }>(),
    env.DB.prepare(
      `SELECT "accountId","deviceId","connectedAt"
       FROM "StoreMercadoPagoPointConnection"
       WHERE "storeId"=? LIMIT 1`,
    )
      .bind(owner.ownerId)
      .first<{
        accountId: string;
        deviceId: string | null;
        connectedAt: string;
      }>(),
  ]);
  return [
    {
      accountId: "mercadopago-online",
      context: owner.context,
      provider: "mercadopago",
      capabilities: online ? ["CHARGE", "RECEIVE"] : [],
      status: online ? "READY" : "NOT_CONNECTED",
      requirements: [],
      actions: [],
      updatedAt: online?.connectedAt ?? null,
    },
    {
      accountId: "mercadopago-point",
      context: owner.context,
      provider: "mercadopago",
      capabilities: point ? ["CHARGE", "RECEIVE", "POINT"] : [],
      status: point ? (point.deviceId ? "READY" : "ACTION_REQUIRED") : "NOT_CONNECTED",
      requirements: point && !point.deviceId
        ? [{ id: "point_terminal", label: "Selecione uma maquininha", status: "PENDING", action: "SELECT_TERMINAL" }]
        : [],
      actions: !point ? ["CONNECT"] : !point.deviceId ? ["SELECT_TERMINAL"] : [],
      updatedAt: point?.connectedAt ?? null,
    },
  ];
}

function normalizeEntry(row: WalletEntryRow) {
  if (
    !Number.isSafeInteger(Number(row.amountCents)) ||
    Number(row.amountCents) < 0 ||
    !Number.isSafeInteger(Number(row.feeCents)) ||
    Number(row.feeCents) < 0 ||
    !Number.isSafeInteger(Number(row.netCents)) ||
    Number(row.netCents) < 0 ||
    row.currency !== "BRL" ||
    !Number.isFinite(Date.parse(row.occurredAt))
  ) {
    throw new Error("WALLET_ENTRY_DATA_INVALID");
  }
  return {
    id: row.id,
    occurredAt: row.occurredAt,
    kind: entryKind(row.kind),
    status: entryStatus(row.status),
    amountCents: Number(row.amountCents),
    feeCents: Number(row.feeCents),
    netCents: Number(row.netCents),
    currency: row.currency,
    reference: { type: row.referenceType, id: row.referenceId },
    description: row.description,
  };
}

async function walletSnapshot(
  env: PaymentWalletEnvironment,
  owner: Owner,
): Promise<{
  availableCents: number;
  pendingCents: number;
  blockedCents: number;
}> {
  const totals = await env.DB.prepare(
    `SELECT
       COALESCE(SUM(CASE WHEN "status"='AVAILABLE' THEN "netCents" ELSE 0 END),0) AS "availableCents",
       COALESCE(SUM(CASE WHEN "status"='PENDING' THEN "netCents" ELSE 0 END),0) AS "pendingCents",
       COALESCE(SUM(CASE WHEN "status"='BLOCKED' THEN "netCents" ELSE 0 END),0) AS "blockedCents"
     FROM "WalletEntryProjection"
     WHERE "ownerType"=? AND "ownerId"=?`,
  )
    .bind(owner.ownerType, owner.ownerId)
    .first<{
      availableCents: number;
      pendingCents: number;
      blockedCents: number;
    }>();
  const snapshot = {
    availableCents: Number(totals?.availableCents ?? 0),
    pendingCents: Number(totals?.pendingCents ?? 0),
    blockedCents: Number(totals?.blockedCents ?? 0),
  };
  if (
    !Object.values(snapshot).every(
      (value) => Number.isSafeInteger(value) && value >= 0,
    )
  ) {
    throw new Error("WALLET_SNAPSHOT_DATA_INVALID");
  }
  return snapshot;
}

function stripePayoutFromResponse(
  value: unknown,
  providerId: string,
  syncedAt: string,
) {
  if (!isRecord(value)) throw new Error("STRIPE_PAYOUT_RESPONSE_INVALID");
  const payout = value as StripePayoutResponse;
  if (
    typeof payout.id !== "string" ||
    !/^po_[A-Za-z0-9]+$/.test(payout.id) ||
    typeof payout.amount !== "number" ||
    !Number.isSafeInteger(payout.amount) ||
    payout.amount < 0 ||
    typeof payout.currency !== "string" ||
    !/^[a-z]{3}$/.test(payout.currency) ||
    typeof payout.created !== "number" ||
    !Number.isSafeInteger(payout.created) ||
    payout.created <= 0 ||
    (payout.failure_code !== null &&
      payout.failure_code !== undefined &&
      typeof payout.failure_code !== "string")
  ) {
    throw new Error("STRIPE_PAYOUT_RESPONSE_INVALID");
  }
  const status = payoutStatus(payout.status);
  if (!payoutStatuses.has(status)) throw new Error("STRIPE_PAYOUT_STATUS_INVALID");
  const createdAt = payoutDate(payout.created);
  if (!createdAt) throw new Error("STRIPE_PAYOUT_RESPONSE_INVALID");
  return {
    id: payout.id,
    providerId,
    stripePayoutId: payout.id,
    amountCents: payout.amount,
    currency: payout.currency,
    status,
    arrivalDate: payoutDate(payout.arrival_date),
    failureCode: typeof payout.failure_code === "string" ? payout.failure_code : null,
    createdAt,
    syncedAt,
  };
}

async function storedStripePayoutPage(
  env: PaymentWalletEnvironment,
  providerId: string,
  cursor: string | null,
  limit: number,
  json: JsonResponse,
): Promise<Response | null> {
  let cursorCreatedAt: string | null = null;
  if (cursor) {
    const cursorRow = await env.DB.prepare(
      `SELECT "createdAt" FROM "WalletPayoutSnapshot"
       WHERE "providerId"=? AND "stripePayoutId"=? LIMIT 1`,
    )
      .bind(providerId, cursor)
      .first<{ createdAt: string }>();
    if (!cursorRow) return null;
    cursorCreatedAt = cursorRow.createdAt;
  }
  const result = await env.DB.prepare(
    `SELECT "id","stripePayoutId","amountCents","currency","status",
            "arrivalDate","failureCode","createdAt","syncedAt"
     FROM "WalletPayoutSnapshot"
     WHERE "providerId"=?
       AND (? IS NULL OR "createdAt"<? OR ("createdAt"=? AND "stripePayoutId"<?))
     ORDER BY "createdAt" DESC,"stripePayoutId" DESC
     LIMIT ?`,
  )
    .bind(
      providerId,
      cursorCreatedAt,
      cursorCreatedAt,
      cursorCreatedAt,
      cursor,
      limit + 1,
    )
    .all<WalletPayoutSnapshotRow>();
  const rows = result.results ?? [];
  const hasMore = rows.length > limit;
  const page = rows.slice(0, limit);
  if (page.length === 0) return null;
  const last = page.at(-1)!;
  const updatedAt = page.reduce(
    (latest, payout) => payout.syncedAt > latest ? payout.syncedAt : latest,
    page[0]!.syncedAt,
  );
  return privateResponse(json, {
    schemaVersion: 1,
    trackingAvailable: true,
    trackingSource: "STRIPE",
    stale: true,
    syncWarning: "Não foi possível atualizar os repasses; exibindo o último snapshot salvo.",
    payouts: page.map(({ id, ...payout }) => ({ id, ...payout })),
    nextCursor: hasMore ? last.stripePayoutId : null,
    hasMore,
    updatedAt,
  });
}

async function stripePayoutSyncFailure(
  env: PaymentWalletEnvironment,
  providerId: string,
  cursor: string | null,
  limit: number,
  json: JsonResponse,
  code: string,
  error: string,
  status: number,
): Promise<Response> {
  const stored = await storedStripePayoutPage(
    env,
    providerId,
    cursor,
    limit,
    json,
  );
  return stored ?? privateResponse(json, { code, error }, status);
}

async function listStripePayouts(
  request: Request,
  env: PaymentWalletEnvironment,
  providerId: string,
  stripeAccountId: string,
  fetcher: typeof fetch,
  json: JsonResponse,
): Promise<Response> {
  const secret = env.STRIPE_SECRET_KEY?.trim();
  const url = new URL(request.url);
  const limit = parseLimit(url.searchParams.get("limit"));
  const cursor = url.searchParams.get("cursor");
  if (!limit || (cursor !== null && !/^po_[A-Za-z0-9]+$/.test(cursor))) {
    return privateResponse(json, { error: "Paginação inválida." }, 400);
  }
  if (!secret) {
    return stripePayoutSyncFailure(
      env,
      providerId,
      cursor,
      limit,
      json,
      "STRIPE_PAYOUT_SYNC_NOT_CONFIGURED",
      "O acompanhamento de repasses Stripe ainda não está configurado.",
      503,
    );
  }
  if (!/^acct_[A-Za-z0-9]+$/.test(stripeAccountId)) {
    return stripePayoutSyncFailure(
      env,
      providerId,
      cursor,
      limit,
      json,
      "STRIPE_ACCOUNT_INVALID",
      "Conta Stripe inválida.",
      503,
    );
  }
  const stripeUrl = new URL("https://api.stripe.com/v1/payouts");
  stripeUrl.searchParams.set("limit", String(limit));
  if (cursor) stripeUrl.searchParams.set("starting_after", cursor);
  let response: Response;
  try {
    response = await fetcher(stripeUrl.toString(), {
      headers: {
        Authorization: `Basic ${btoa(`${secret}:`)}`,
        "Stripe-Account": stripeAccountId,
      },
      signal: AbortSignal.timeout(15_000),
    });
  } catch {
    return stripePayoutSyncFailure(
      env,
      providerId,
      cursor,
      limit,
      json,
      "STRIPE_PAYOUT_SYNC_FAILED",
      "Não foi possível consultar os repasses Stripe.",
      502,
    );
  }
  if (!response.ok) {
    return stripePayoutSyncFailure(
      env,
      providerId,
      cursor,
      limit,
      json,
      "STRIPE_PAYOUT_SYNC_FAILED",
      "Não foi possível consultar os repasses Stripe.",
      502,
    );
  }
  let payload: unknown;
  try {
    payload = await response.json();
  } catch (error) {
    if (!(error instanceof SyntaxError)) throw error;
    return stripePayoutSyncFailure(
      env,
      providerId,
      cursor,
      limit,
      json,
      "STRIPE_PAYOUT_RESPONSE_INVALID",
      "Resposta inválida do Stripe.",
      502,
    );
  }
  if (
    !isRecord(payload) ||
    !Array.isArray(payload.data) ||
    typeof payload.has_more !== "boolean"
  ) {
    return stripePayoutSyncFailure(
      env,
      providerId,
      cursor,
      limit,
      json,
      "STRIPE_PAYOUT_RESPONSE_INVALID",
      "Resposta inválida do Stripe.",
      502,
    );
  }

  const syncedAt = new Date().toISOString();
  let payouts: ReturnType<typeof stripePayoutFromResponse>[];
  try {
    payouts = payload.data.map((item) =>
      stripePayoutFromResponse(item, providerId, syncedAt),
    );
  } catch (error) {
    if (
      error instanceof Error &&
      (error.message === "STRIPE_PAYOUT_RESPONSE_INVALID" ||
        error.message === "STRIPE_PAYOUT_STATUS_INVALID")
    ) {
      return stripePayoutSyncFailure(
        env,
        providerId,
        cursor,
        limit,
        json,
        error.message,
        "O Stripe retornou um estado de repasse inválido.",
        502,
      );
    }
    throw error;
  }
  for (const payout of payouts) {
    await env.DB.prepare(
      `INSERT INTO "WalletPayoutSnapshot"
       ("id","providerId","stripePayoutId","amountCents","currency","status",
        "arrivalDate","failureCode","createdAt","syncedAt")
       VALUES (?,?,?,?,?,?,?,?,?,?)
       ON CONFLICT ("providerId","stripePayoutId") DO UPDATE SET
         "amountCents"=excluded."amountCents",
         "currency"=excluded."currency",
         "status"=excluded."status",
         "arrivalDate"=excluded."arrivalDate",
         "failureCode"=excluded."failureCode",
         "syncedAt"=excluded."syncedAt"`,
    )
      .bind(
        crypto.randomUUID(),
        payout.providerId,
        payout.stripePayoutId,
        payout.amountCents,
        payout.currency,
        payout.status,
        payout.arrivalDate,
        payout.failureCode,
        payout.createdAt,
        payout.syncedAt,
      )
      .run();
  }
  const last = payouts.at(-1);
  return privateResponse(json, {
    schemaVersion: 1,
    payouts: payouts.map(({ providerId: _providerId, ...payout }) => payout),
    nextCursor: payload.has_more && last ? last.stripePayoutId : null,
    hasMore: payload.has_more,
    stale: false,
    updatedAt: syncedAt,
  });
}

export async function handlePaymentWalletRequest(
  request: Request,
  env: PaymentWalletEnvironment,
  path: string,
  user: PaymentWalletUser,
  json: JsonResponse,
  fetcher: typeof fetch = fetch,
): Promise<Response | null> {
  const url = new URL(request.url);
  if (
    path !== "/payment-accounts/me" &&
    path !== "/wallets/me" &&
    path !== "/wallets/me/entries" &&
    path !== "/wallets/me/payouts"
  ) {
    return null;
  }
  if (request.method !== "GET") {
    return privateResponse(json, { error: "Método não permitido." }, 405);
  }
  const contextValue = url.searchParams.get("context");
  if (!isContext(contextValue)) {
    return privateResponse(json, { error: "Contexto financeiro inválido." }, 400);
  }
  const storeId = url.searchParams.get("storeId");
  const owner = await ownerForContext(env, user, contextValue, storeId);
  if (!owner) {
    return privateResponse(
      json,
      { code: "PAYMENT_CONTEXT_FORBIDDEN", error: "Acesso financeiro não autorizado." },
      403,
    );
  }

  if (path === "/payment-accounts/me") {
    const accounts = await paymentAccounts(env, owner);
    return privateResponse(json, {
      schemaVersion: 1,
      context: owner.context,
      accounts,
      updatedAt: new Date().toISOString(),
    });
  }

  if (path === "/wallets/me/payouts") {
    if (owner.ownerType === "STORE") {
      return privateResponse(json, {
        schemaVersion: 1,
        trackingAvailable: false,
        trackingSource: "MERCADOPAGO",
        message: "Os pagamentos da loja são liquidados pela conta Mercado Pago conectada; o Kelpy não mantém repasses bancários da loja.",
        payouts: [],
        nextCursor: null,
        hasMore: false,
        updatedAt: new Date().toISOString(),
      });
    }
    const provider = await env.DB.prepare(
      `SELECT "stripeAccountId" FROM "Provider" WHERE "id"=? LIMIT 1`,
    )
      .bind(owner.ownerId)
      .first<{ stripeAccountId: string | null }>();
    if (!provider?.stripeAccountId) {
      return privateResponse(json, {
        schemaVersion: 1,
        trackingAvailable: false,
        trackingSource: "STRIPE",
        message: "Nenhuma conta Stripe conectada para acompanhar repasses.",
        payouts: [],
        nextCursor: null,
        hasMore: false,
        updatedAt: new Date().toISOString(),
      });
    }
    return listStripePayouts(
      request,
      env,
      owner.ownerId,
      provider.stripeAccountId,
      fetcher,
      json,
    );
  }

  if (path === "/wallets/me") {
    const totals = await walletSnapshot(env, owner);
    const stripeAccount =
      owner.ownerType === "PROVIDER"
        ? await env.DB.prepare(
            `SELECT "stripeAccountId" FROM "Provider" WHERE "id"=? LIMIT 1`,
          )
            .bind(owner.ownerId)
            .first<{ stripeAccountId: string | null }>()
        : null;
    return privateResponse(json, {
      schemaVersion: 1,
      walletId: `wallet_${owner.context}_${owner.ownerType.toLowerCase()}_${owner.ownerId}`,
      currency: "BRL",
      ...totals,
      balanceMeaning: "CONFIRMED_DOMAIN_RECEIPTS_NOT_PAYOUT_ELIGIBILITY",
      actions: [],
      payoutTracking: owner.ownerType === "STORE"
        ? "PROVIDER_MANAGED"
        : stripeAccount?.stripeAccountId
          ? "STRIPE"
          : "NOT_CONNECTED",
      updatedAt: new Date().toISOString(),
    });
  }

  const limit = parseLimit(url.searchParams.get("limit"));
  const cursor = parseCursor(url.searchParams.get("cursor"));
  if (!limit || cursor === false) {
    return privateResponse(json, { error: "Paginação inválida." }, 400);
  }
  const entries = await env.DB.prepare(
    `SELECT "id","kind","status","amountCents","feeCents","netCents",
            "currency","occurredAt","referenceType","referenceId","description"
     FROM "WalletEntryProjection"
     WHERE "ownerType"=? AND "ownerId"=?
       AND (? IS NULL OR "occurredAt"<? OR ("occurredAt"=? AND "id"<?))
     ORDER BY "occurredAt" DESC,"id" DESC
     LIMIT ?`,
  )
    .bind(
      owner.ownerType,
      owner.ownerId,
      cursor?.occurredAt ?? null,
      cursor?.occurredAt ?? null,
      cursor?.occurredAt ?? null,
      cursor?.id ?? null,
      limit + 1,
    )
    .all<WalletEntryRow>();
  const rows = entries.results ?? [];
  const hasMore = rows.length > limit;
  const page = rows.slice(0, limit).map(normalizeEntry);
  const last = rows[limit - 1];
  return privateResponse(json, {
    schemaVersion: 1,
    entries: page,
    nextCursor: hasMore && last ? `${last.occurredAt}|${last.id}` : null,
    hasMore,
  });
}
