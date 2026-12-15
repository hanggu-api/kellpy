import type { D1Database } from "@cloudflare/workers-types";
import {
  paymentStatusFromOrder,
  type MercadoPagoOrder,
} from "./lib/mercadoPagoOrders";
import {
  createPointPaymentOrder,
  pointPlatformFeeCentsForSource,
  type PaymentIntent,
} from "./lib/paymentProcessor";
import {
  isPointTender,
  type PointPaymentSource,
  type PointTender,
} from "./lib/mercadoPagoPointOrder";
import {
  persistPointPayment,
  pointPaymentOrderStatement,
  pointPaymentStatusStatement,
  type PointPaymentStatus,
} from "./lib/pointPaymentLedger";

type IntegrationOwnerType = "PROVIDER" | "STORE";
export type IntegrationSource = Exclude<PointPaymentSource, "RIDE">;
type IntegrationUser = { id: string; role: string };
type PaymentIntegrationEnvironment = { DB: D1Database };
type PointAccessContext = {
  accessToken: string;
  destinationAccountId: string;
  terminalId: string;
};
type IntegrationServices = {
  providerPointContext: (providerId: string) => Promise<PointAccessContext>;
  storePointContext: (storeId: string) => Promise<PointAccessContext>;
};
type JsonResponse = (body: unknown, status?: number) => Response;
type IntegrationOwner = {
  ownerType: IntegrationOwnerType;
  providerId: string | null;
  storeId: string | null;
};
type PaymentIntegrationRow = {
  id: string;
  ownerType: IntegrationOwnerType;
  providerId: string | null;
  storeId: string | null;
  name: string;
  sources: string;
  createdAt: string;
  lastUsedAt: string | null;
  revokedAt: string | null;
};
type IntegrationPointCharge = {
  id: string;
  integrationId: string;
  source: IntegrationSource;
  referenceId: string;
  payerId: string | null;
  destinationAccountId: string;
  terminalId: string;
  totalAmountCents: number;
  platformFeeCents: number;
  receiverAmountCents: number;
  pointTender: PointTender;
  description: string | null;
  idempotencyKey: string;
  providerIdempotencyKey: string;
  providerOrderId: string | null;
  status: PointPaymentStatus;
  paidAt: string | null;
  createdAt: string;
  updatedAt: string;
};

const integrationSources: Record<IntegrationOwnerType, readonly IntegrationSource[]> = {
  PROVIDER: ["STANDALONE", "PARTNER_APP"],
  STORE: ["DELIVERY", "MERCHANT_POS", "KIOSK"],
};
const paymentIntegrationPath = "/payments/integrations";
const pointChargesPath = `${paymentIntegrationPath}/point-charges`;

function privateResponse(json: JsonResponse, body: unknown, status = 200): Response {
  const result = json(body, status);
  result.headers.set("Cache-Control", "private, no-store");
  return result;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

async function readJson(request: Request): Promise<Record<string, unknown> | null> {
  if (Number(request.headers.get("content-length") ?? 0) > 8192) return null;
  try {
    const value: unknown = await request.json();
    return isRecord(value) ? value : null;
  } catch (error) {
    if (error instanceof SyntaxError) return null;
    throw error;
  }
}

function encodeBase64Url(value: Uint8Array): string {
  let binary = "";
  for (const byte of value) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

async function hashToken(token: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(token));
  return [...new Uint8Array(digest)]
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

function createToken(): string {
  return `kellpy_pi_${encodeBase64Url(crypto.getRandomValues(new Uint8Array(32)))}`;
}

function parseSources(value: string): IntegrationSource[] {
  let parsed: unknown;
  try {
    parsed = JSON.parse(value);
  } catch {
    throw new Error("PAYMENT_INTEGRATION_SOURCES_INVALID");
  }
  if (
    !Array.isArray(parsed) ||
    !parsed.every((source) => typeof source === "string")
  ) {
    throw new Error("PAYMENT_INTEGRATION_SOURCES_INVALID");
  }
  return parsed as IntegrationSource[];
}

async function ownerForUser(
  env: PaymentIntegrationEnvironment,
  user: IntegrationUser,
  storeId?: string,
): Promise<IntegrationOwner | null> {
  if (storeId) {
    if (user.role !== "PROVIDER" && user.role !== "STORE_OWNER") return null;
    const store = await env.DB.prepare(
      `SELECT s."id" FROM "Store" s
       JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
       WHERE s."id"=? AND sa."userId"=? LIMIT 1`,
    )
      .bind(storeId, user.id)
      .first<{ id: string }>();
    return store
      ? { ownerType: "STORE", providerId: null, storeId: store.id }
      : null;
  }
  if (user.role !== "PROVIDER") return null;
  const provider = await env.DB.prepare(
    `SELECT "id" FROM "Provider" WHERE "userId"=? LIMIT 1`,
  )
    .bind(user.id)
    .first<{ id: string }>();
  return provider
    ? { ownerType: "PROVIDER", providerId: provider.id, storeId: null }
    : null;
}

function integrationOwnerCondition(owner: IntegrationOwner): {
  sql: string;
  id: string;
} {
  return owner.ownerType === "PROVIDER"
    ? { sql: `"ownerType"='PROVIDER' AND "providerId"=?`, id: owner.providerId! }
    : { sql: `"ownerType"='STORE' AND "storeId"=?`, id: owner.storeId! };
}

async function ownedIntegration(
  env: PaymentIntegrationEnvironment,
  owner: IntegrationOwner,
  integrationId: string,
): Promise<PaymentIntegrationRow | null> {
  const condition = integrationOwnerCondition(owner);
  return env.DB.prepare(
    `SELECT "id","ownerType","providerId","storeId","name","sources",
            "createdAt","lastUsedAt","revokedAt"
     FROM "PaymentIntegration"
     WHERE "id"=? AND ${condition.sql} LIMIT 1`,
  )
    .bind(integrationId, condition.id)
    .first<PaymentIntegrationRow>();
}

function publicIntegration(row: PaymentIntegrationRow) {
  return {
    id: row.id,
    name: row.name,
    sources: parseSources(row.sources),
    createdAt: row.createdAt,
    lastUsedAt: row.lastUsedAt,
    revokedAt: row.revokedAt,
  };
}

export async function handlePaymentIntegrationManagementRequest(
  request: Request,
  env: PaymentIntegrationEnvironment,
  path: string,
  user: IntegrationUser,
  json: JsonResponse,
): Promise<Response | null> {
  if (
    path !== paymentIntegrationPath &&
    !/^\/payments\/integrations\/[^/]+\/(?:rotate|revoke)$/.test(path)
  ) {
    return null;
  }
  const url = new URL(request.url);
  if (path === paymentIntegrationPath && request.method === "GET") {
    const owner = await ownerForUser(env, user, url.searchParams.get("storeId") ?? undefined);
    if (!owner) {
      return privateResponse(json, { error: "Estabelecimento ou motorista não encontrado." }, 404);
    }
    const condition = integrationOwnerCondition(owner);
    const rows = await env.DB.prepare(
      `SELECT "id","ownerType","providerId","storeId","name","sources",
              "createdAt","lastUsedAt","revokedAt"
       FROM "PaymentIntegration" WHERE ${condition.sql}
       ORDER BY "createdAt" DESC LIMIT 100`,
    )
      .bind(condition.id)
      .all<PaymentIntegrationRow>();
    return privateResponse(json, {
      integrations: (rows.results ?? []).map(publicIntegration),
    });
  }

  if (path === paymentIntegrationPath && request.method === "POST") {
    const input = await readJson(request);
    const storeId = typeof input?.storeId === "string" ? input.storeId.trim() : "";
    const owner = await ownerForUser(env, user, storeId || undefined);
    if (!owner) {
      return privateResponse(json, { error: "Estabelecimento ou motorista não encontrado." }, 404);
    }
    const name = typeof input?.name === "string" ? input.name.trim() : "";
    const sources = input?.sources;
    const allowedSources = integrationSources[owner.ownerType];
    if (
      name.length < 1 ||
      name.length > 100 ||
      !Array.isArray(sources) ||
      sources.length < 1 ||
      sources.some((source) => typeof source !== "string" || !allowedSources.includes(source as IntegrationSource)) ||
      new Set(sources).size !== sources.length
    ) {
      return privateResponse(
        json,
        { code: "PAYMENT_INTEGRATION_INPUT_INVALID", error: "Nome ou permissões da integração inválidos." },
        400,
      );
    }
    const token = createToken();
    const now = new Date().toISOString();
    const id = crypto.randomUUID();
    await env.DB.prepare(
      `INSERT INTO "PaymentIntegration"
        ("id","ownerType","providerId","storeId","name","tokenHash","sources","createdAt")
       VALUES (?,?,?,?,?,?,?,?)`,
    )
      .bind(
        id,
        owner.ownerType,
        owner.providerId,
        owner.storeId,
        name,
        await hashToken(token),
        JSON.stringify(sources),
        now,
      )
      .run();
    return privateResponse(
      json,
      {
        integration: {
          id,
          name,
          sources,
          createdAt: now,
          revokedAt: null,
        },
        token,
        tokenShownOnce: true,
      },
      201,
    );
  }

  const match = path.match(/^\/payments\/integrations\/([^/]+)\/(rotate|revoke)$/);
  if (!match) return privateResponse(json, { error: "Método não permitido." }, 405);
  if (request.method !== "POST") {
    return privateResponse(json, { error: "Método não permitido." }, 405);
  }
  const integrationId = decodeURIComponent(match[1]!);
  const owner = await ownerForUser(env, user, url.searchParams.get("storeId") ?? undefined);
  if (!owner) {
    return privateResponse(json, { error: "Integração não encontrada." }, 404);
  }
  const integration = await ownedIntegration(env, owner, integrationId);
  if (!integration) {
    return privateResponse(json, { error: "Integração não encontrada." }, 404);
  }
  const condition = integrationOwnerCondition(owner);
  if (match[2] === "revoke") {
    const revokedAt = new Date().toISOString();
    await env.DB.prepare(
      `UPDATE "PaymentIntegration" SET "revokedAt"=?
       WHERE "id"=? AND ${condition.sql} AND "revokedAt" IS NULL`,
    )
      .bind(revokedAt, integrationId, condition.id)
      .run();
    return privateResponse(json, { revoked: true, integrationId });
  }
  if (integration.revokedAt) {
    return privateResponse(json, { error: "Revogue a integração antes de reativá-la." }, 409);
  }
  const token = createToken();
  await env.DB.prepare(
    `UPDATE "PaymentIntegration" SET "tokenHash"=?
     WHERE "id"=? AND ${condition.sql} AND "revokedAt" IS NULL`,
  )
    .bind(await hashToken(token), integrationId, condition.id)
    .run();
  return privateResponse(json, { integrationId, token, tokenShownOnce: true });
}

async function integrationForToken(
  env: PaymentIntegrationEnvironment,
  request: Request,
): Promise<PaymentIntegrationRow | null> {
  const authorization = request.headers.get("Authorization") ?? "";
  const match = authorization.match(/^Bearer (kellpy_pi_[A-Za-z0-9_-]{43})$/);
  if (!match) return null;
  return env.DB.prepare(
    `SELECT "id","ownerType","providerId","storeId","name","sources",
            "createdAt","lastUsedAt","revokedAt"
     FROM "PaymentIntegration"
     WHERE "tokenHash"=? AND "revokedAt" IS NULL LIMIT 1`,
  )
    .bind(await hashToken(match[1]!))
    .first<PaymentIntegrationRow>();
}

function sourceAllowed(
  integration: PaymentIntegrationRow,
  source: unknown,
): source is IntegrationSource {
  if (typeof source !== "string") return false;
  return parseSources(integration.sources).includes(source as IntegrationSource);
}

function chargePayload(charge: IntegrationPointCharge) {
  return {
    chargeId: charge.id,
    referenceId: charge.referenceId,
    source: charge.source,
    totalAmountCents: charge.totalAmountCents,
    platformFeeCents: charge.platformFeeCents,
    receiverAmountCents: charge.receiverAmountCents,
    pointTender: charge.pointTender,
    currency: "BRL",
    status: charge.status,
    providerOrderId: charge.providerOrderId,
    paidAt: charge.paidAt,
    createdAt: charge.createdAt,
  };
}

async function loadCharge(
  env: PaymentIntegrationEnvironment,
  integrationId: string,
  chargeId: string,
): Promise<IntegrationPointCharge | null> {
  return env.DB.prepare(
    `SELECT "id","integrationId","source","referenceId","payerId",
            "destinationAccountId","terminalId","totalAmountCents",
            "platformFeeCents","receiverAmountCents","pointTender","description",
            "idempotencyKey","providerIdempotencyKey","providerOrderId",
            "status","paidAt","createdAt","updatedAt"
     FROM "IntegrationPointCharge" WHERE "integrationId"=? AND "id"=? LIMIT 1`,
  )
    .bind(integrationId, chargeId)
    .first<IntegrationPointCharge>();
}

function parseProviderOrder(value: unknown): MercadoPagoOrder | null {
  if (!isRecord(value) || typeof value.id !== "string" || typeof value.external_reference !== "string") {
    return null;
  }
  if (!isRecord(value.transactions) || !Array.isArray(value.transactions.payments)) return null;
  const payment = value.transactions.payments[0];
  if (!isRecord(payment) || (typeof payment.amount !== "number" && typeof payment.amount !== "string")) {
    return null;
  }
  return value as MercadoPagoOrder;
}

async function refreshCharge(
  env: PaymentIntegrationEnvironment,
  charge: IntegrationPointCharge,
  accessToken: string,
): Promise<IntegrationPointCharge | null> {
  if (!charge.providerOrderId) return charge;
  let response: Response;
  try {
    response = await fetch(
      `https://api.mercadopago.com/v1/orders/${encodeURIComponent(charge.providerOrderId)}`,
      {
        headers: { Authorization: `Bearer ${accessToken}` },
        signal: AbortSignal.timeout(15_000),
      },
    );
  } catch {
    return null;
  }
  if (!response.ok) return null;
  let order: MercadoPagoOrder | null;
  try {
    order = parseProviderOrder(await response.json());
  } catch {
    order = null;
  }
  const amount = Number(order?.transactions?.payments?.[0]?.amount);
  if (
    !order ||
    order.id !== charge.providerOrderId ||
    order.external_reference !== charge.id ||
    !Number.isFinite(amount) ||
    Math.round(amount * 100) !== charge.totalAmountCents
  ) {
    throw new Error("PAYMENT_INTEGRATION_ORDER_INTEGRITY_FAILED");
  }
  const payment = order.transactions?.payments?.[0];
  const status =
    payment?.status === "charged_back" &&
    payment.status_detail !== "settled" &&
    payment.status_detail !== "reimbursed"
      ? "DISPUTED"
      : paymentStatusFromOrder(order) === "PAID"
        ? "PAID"
        : paymentStatusFromOrder(order) === "FAILED"
          ? "FAILED"
          : paymentStatusFromOrder(order) === "REFUNDED"
            ? "REFUNDED"
            : "PENDING";
  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare(
      `UPDATE "IntegrationPointCharge"
       SET "status"=?,"paidAt"=?,"updatedAt"=?
       WHERE "id"=? AND "integrationId"=?`,
    ).bind(status, status === "PAID" ? now : null, now, charge.id, charge.integrationId),
    pointPaymentStatusStatement(env.DB, {
      id: charge.id,
      status,
      paidAt: status === "PAID" ? now : null,
      updatedAt: now,
    }),
  ]);
  return { ...charge, status, paidAt: status === "PAID" ? now : null, updatedAt: now };
}

async function persistCanonicalCharge(
  env: PaymentIntegrationEnvironment,
  integration: PaymentIntegrationRow,
  charge: IntegrationPointCharge,
): Promise<void> {
  const ownerId = integration.ownerType === "PROVIDER"
    ? integration.providerId
    : integration.storeId;
  if (!ownerId) throw new Error("PAYMENT_INTEGRATION_OWNER_INVALID");
  await persistPointPayment(env.DB, {
    id: charge.id,
    ownerType: integration.ownerType,
    ownerId,
    source: charge.source,
    referenceId: charge.referenceId,
    payerId: charge.payerId,
    destinationAccountId: charge.destinationAccountId,
    terminalId: charge.terminalId,
    totalAmountCents: charge.totalAmountCents,
    currency: "BRL",
    platformFeeCents: charge.platformFeeCents,
    receiverAmountCents: charge.receiverAmountCents,
    pointTender: charge.pointTender,
    description: charge.description,
    idempotencyScope: `integration:${integration.id}`,
    idempotencyKey: charge.idempotencyKey,
    providerIdempotencyKey: charge.providerIdempotencyKey,
    providerOrderId: charge.providerOrderId,
    status: charge.status,
    paidAt: charge.paidAt,
    createdAt: charge.createdAt,
    updatedAt: charge.updatedAt,
  });
}

async function pointContext(
  integration: PaymentIntegrationRow,
  services: IntegrationServices,
): Promise<PointAccessContext> {
  if (integration.ownerType === "PROVIDER" && integration.providerId) {
    return services.providerPointContext(integration.providerId);
  }
  if (integration.ownerType === "STORE" && integration.storeId) {
    return services.storePointContext(integration.storeId);
  }
  throw new Error("PAYMENT_INTEGRATION_OWNER_INVALID");
}

export async function handleIntegrationPointChargeRequest(
  request: Request,
  env: PaymentIntegrationEnvironment,
  path: string,
  services: IntegrationServices,
  json: JsonResponse,
): Promise<Response | null> {
  if (path !== pointChargesPath && !path.startsWith(`${pointChargesPath}/`)) return null;
  const integration = await integrationForToken(env, request);
  if (!integration) {
    return privateResponse(json, { code: "PAYMENT_INTEGRATION_UNAUTHORIZED", error: "Credencial de integração inválida." }, 401);
  }
  await env.DB.prepare(
    `UPDATE "PaymentIntegration" SET "lastUsedAt"=?
     WHERE "id"=? AND "revokedAt" IS NULL`,
  )
    .bind(new Date().toISOString(), integration.id)
    .run();

  const chargeIdPath = path.startsWith(`${pointChargesPath}/`)
    ? decodeURIComponent(path.slice(pointChargesPath.length + 1))
    : null;
  if (request.method === "GET" && chargeIdPath) {
    const charge = await loadCharge(env, integration.id, chargeIdPath);
    if (!charge) return privateResponse(json, { error: "Cobrança não encontrada." }, 404);
    if (charge.status !== "PENDING" || !charge.providerOrderId) {
      return privateResponse(json, { charge: chargePayload(charge) });
    }
    const context = await pointContext(integration, services);
    const refreshed = await refreshCharge(env, charge, context.accessToken);
    if (!refreshed) {
      return privateResponse(json, { code: "POINT_ORDER_STATUS_UNAVAILABLE", error: "Não foi possível consultar o status da cobrança." }, 502);
    }
    return privateResponse(json, { charge: chargePayload(refreshed) });
  }
  if (request.method !== "POST" || chargeIdPath) {
    return privateResponse(json, { error: "Método não permitido para esta cobrança." }, 405);
  }
  const input = await readJson(request);
  const source = input?.source;
  const referenceId = typeof input?.referenceId === "string" ? input.referenceId.trim() : "";
  const payerId = typeof input?.payerId === "string" ? input.payerId.trim() : undefined;
  const pointTender = input && "pointTender" in input
    ? input.pointTender
    : "PIX";
  const amountCents = input?.amountCents;
  const description = typeof input?.description === "string" ? input.description.trim() : "";
  const idempotencyKey = request.headers.get("Idempotency-Key")?.trim() ?? "";
  if (
    !sourceAllowed(integration, source) ||
    referenceId.length < 1 ||
    referenceId.length > 200 ||
    (payerId !== undefined && (payerId.length < 1 || payerId.length > 200)) ||
    !isPointTender(pointTender) ||
    !Number.isSafeInteger(amountCents) ||
    (amountCents as number) < 1 ||
    (amountCents as number) > 10_000_000 ||
    description.length > 250 ||
    !/^[A-Za-z0-9._:-]{16,128}$/.test(idempotencyKey)
  ) {
    return privateResponse(json, { code: "PAYMENT_INTEGRATION_INPUT_INVALID", error: "Dados da cobrança inválidos ou não autorizados." }, 400);
  }
  const typedSource = source as IntegrationSource;
  const totalAmountCents = amountCents as number;
  const platformFeeCents = pointPlatformFeeCentsForSource(typedSource);
  if (totalAmountCents <= platformFeeCents) {
    return privateResponse(json, { code: "POINT_CHARGE_AMOUNT_INVALID", error: "O valor deve ser maior que a comissão da plataforma." }, 400);
  }
  let context: PointAccessContext;
  try {
    context = await pointContext(integration, services);
  } catch (error) {
    console.error("Falha ao carregar conta Point da integração", {
      integrationId: integration.id,
      ownerType: integration.ownerType,
      error: error instanceof Error ? error.message : "unknown",
    });
    return privateResponse(json, { code: "POINT_ACCOUNT_UNAVAILABLE", error: "A conta ou o terminal Point não está disponível." }, 409);
  }

  let charge = await env.DB.prepare(
    `SELECT "id","integrationId","source","referenceId","payerId",
            "destinationAccountId","terminalId","totalAmountCents",
            "platformFeeCents","receiverAmountCents","pointTender","description",
            "idempotencyKey","providerIdempotencyKey","providerOrderId",
            "status","paidAt","createdAt","updatedAt"
     FROM "IntegrationPointCharge"
     WHERE "integrationId"=? AND "idempotencyKey"=? LIMIT 1`,
  )
    .bind(integration.id, idempotencyKey)
    .first<IntegrationPointCharge>();
  const normalizedDescription = description || null;
  if (charge) {
    if (
      charge.source !== typedSource ||
      charge.referenceId !== referenceId ||
      charge.payerId !== (payerId ?? null) ||
      charge.totalAmountCents !== totalAmountCents ||
      charge.pointTender !== pointTender ||
      charge.description !== normalizedDescription
    ) {
      return privateResponse(json, { code: "PAYMENT_INTEGRATION_IDEMPOTENCY_CONFLICT", error: "Esta chave já foi usada para outra cobrança." }, 409);
    }
    if (charge.status !== "PENDING") {
      return privateResponse(json, { charge: chargePayload(charge) });
    }
    if (charge.providerOrderId) {
      const refreshed = await refreshCharge(env, charge, context.accessToken);
      if (!refreshed) {
        return privateResponse(json, { code: "POINT_ORDER_STATUS_UNAVAILABLE", error: "Consulte o status antes de tentar novamente." }, 502);
      }
      if (refreshed.status !== "PENDING") {
        return privateResponse(json, { charge: chargePayload(refreshed) });
      }
      charge = refreshed;
    }
  } else {
    const activeTerminalCharge = await env.DB.prepare(
      `SELECT "id" FROM "IntegrationPointCharge"
       WHERE "destinationAccountId"=? AND "terminalId"=? AND "status"='PENDING'
       LIMIT 1`,
    )
      .bind(context.destinationAccountId, context.terminalId)
      .first<{ id: string }>();
    if (activeTerminalCharge) {
      return privateResponse(
        json,
        {
          code: "POINT_CHARGE_PENDING",
          error: "Já existe uma cobrança pendente neste terminal.",
        },
        409,
      );
    }
    const id = crypto.randomUUID();
    const now = new Date().toISOString();
    const providerIdempotencyKey = `integration-point:${id}`;
    await env.DB.prepare(
      `INSERT INTO "IntegrationPointCharge"
        ("id","integrationId","source","referenceId","payerId",
         "destinationAccountId","terminalId","totalAmountCents",
         "platformFeeCents","receiverAmountCents","pointTender","description",
         "idempotencyKey","providerIdempotencyKey","status","createdAt","updatedAt")
       VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,'PENDING',?,?)
       ON CONFLICT DO NOTHING`,
    )
      .bind(
        id,
        integration.id,
        typedSource,
        referenceId,
        payerId ?? null,
        context.destinationAccountId,
        context.terminalId,
        totalAmountCents,
        platformFeeCents,
        totalAmountCents - platformFeeCents,
        pointTender,
        normalizedDescription,
        idempotencyKey,
        providerIdempotencyKey,
        now,
        now,
      )
      .run();
    charge = await env.DB.prepare(
      `SELECT "id","integrationId","source","referenceId","payerId",
              "destinationAccountId","terminalId","totalAmountCents",
             "platformFeeCents","receiverAmountCents","pointTender","description",
              "idempotencyKey","providerIdempotencyKey","providerOrderId",
              "status","paidAt","createdAt","updatedAt"
       FROM "IntegrationPointCharge"
       WHERE "integrationId"=? AND "idempotencyKey"=? LIMIT 1`,
    )
      .bind(integration.id, idempotencyKey)
      .first<IntegrationPointCharge>();
    if (!charge) {
      const activeCharge = await env.DB.prepare(
        `SELECT "id" FROM "IntegrationPointCharge"
         WHERE "destinationAccountId"=? AND "terminalId"=? AND "status"='PENDING'
         LIMIT 1`,
      )
        .bind(context.destinationAccountId, context.terminalId)
        .first<{ id: string }>();
      if (activeCharge) {
        return privateResponse(
          json,
          {
            code: "POINT_CHARGE_PENDING",
            error: "Já existe uma cobrança pendente neste terminal.",
          },
          409,
        );
      }
      throw new Error("PAYMENT_INTEGRATION_CHARGE_PERSIST_FAILED");
    }
    if (
      charge.source !== typedSource ||
      charge.referenceId !== referenceId ||
      charge.payerId !== (payerId ?? null) ||
      charge.totalAmountCents !== totalAmountCents ||
      charge.pointTender !== pointTender ||
      charge.description !== normalizedDescription
    ) {
      return privateResponse(json, { code: "PAYMENT_INTEGRATION_IDEMPOTENCY_CONFLICT", error: "Esta chave já foi usada para outra cobrança." }, 409);
    }
    if (charge.providerOrderId) {
      const refreshed = await refreshCharge(env, charge, context.accessToken);
      if (!refreshed) {
        return privateResponse(json, { code: "POINT_ORDER_STATUS_UNAVAILABLE", error: "Consulte o status antes de tentar novamente." }, 502);
      }
      return privateResponse(json, { charge: chargePayload(refreshed) });
    }
  }

  if (!charge.providerOrderId) {
    try {
      await persistCanonicalCharge(env, integration, charge);
    } catch (error) {
      if (error instanceof Error && error.message === "POINT_PAYMENT_TERMINAL_BUSY") {
        return privateResponse(
          json,
          {
            code: "POINT_CHARGE_PENDING",
            error: "Já existe outra cobrança pendente nesta maquininha.",
          },
          409,
        );
      }
      throw error;
    }
  }
  const intent: PaymentIntent = {
    source: typedSource,
    referenceId: charge.id,
    payerId: charge.payerId ?? undefined,
    destinationAccountId: charge.destinationAccountId,
    totalAmountCents: charge.totalAmountCents,
    currency: "BRL",
    pointTender: charge.pointTender,
    allocations: [{
      receiverAccountId: charge.destinationAccountId,
      amountCents: charge.receiverAmountCents,
    }],
  };
  const result = await createPointPaymentOrder({
    accessToken: context.accessToken,
    idempotencyKey: charge.providerIdempotencyKey,
    intent,
    terminalId: charge.terminalId,
    description: charge.description ?? "Cobrança integrada",
    expiresIn: "PT5M",
  });
  if (result.kind === "rejected") {
    const now = new Date().toISOString();
    await env.DB.batch([
      env.DB.prepare(
        `UPDATE "IntegrationPointCharge" SET "status"='FAILED',"updatedAt"=?
         WHERE "id"=? AND "providerOrderId" IS NULL`,
      ).bind(now, charge.id),
      pointPaymentStatusStatement(env.DB, {
        id: charge.id,
        status: "FAILED",
        paidAt: null,
        updatedAt: now,
      }),
    ]);
    return privateResponse(
      json,
      {
        code: "POINT_ORDER_REJECTED",
        error: "O Mercado Pago recusou a cobrança.",
        chargeId: charge.id,
        httpStatus: result.httpStatus,
        requestId: result.requestId,
      },
      502,
    );
  }
  if (result.kind === "uncertain" || result.kind === "invalid_response") {
    return privateResponse(
      json,
      {
        code: "POINT_ORDER_RESULT_UNCERTAIN",
        error: "Não foi possível confirmar a cobrança; consulte o status antes de repetir.",
        charge: chargePayload(charge),
      },
      202,
    );
  }
  if (result.kind !== "created") {
    console.error("Intenção de cobrança integrada inválida", {
      integrationId: integration.id,
      chargeId: charge.id,
      result: result.kind,
    });
    const now = new Date().toISOString();
    await env.DB.batch([
      env.DB.prepare(
        `UPDATE "IntegrationPointCharge" SET "status"='FAILED',"updatedAt"=?
         WHERE "id"=? AND "providerOrderId" IS NULL`,
      ).bind(now, charge.id),
      pointPaymentStatusStatement(env.DB, {
        id: charge.id,
        status: "FAILED",
        paidAt: null,
        updatedAt: now,
      }),
    ]);
    return privateResponse(
      json,
      { code: "POINT_ORDER_PROCESSING_FAILED", error: "Não foi possível preparar a cobrança." },
      500,
    );
  }
  const now = new Date().toISOString();
  const providerStatus = paymentStatusFromOrder(result.order);
  const canonicalStatus: PointPaymentStatus =
    providerStatus === "PAID" ||
    providerStatus === "FAILED" ||
    providerStatus === "REFUNDED"
      ? providerStatus
      : "PENDING";
  await env.DB.batch([
    env.DB.prepare(
      `UPDATE "IntegrationPointCharge"
       SET "providerOrderId"=?,"updatedAt"=?
       WHERE "id"=? AND "providerOrderId" IS NULL`,
    ).bind(result.order.id, now, charge.id),
    pointPaymentOrderStatement(env.DB, {
      id: charge.id,
      providerOrderId: result.order.id,
      status: canonicalStatus,
      paidAt: canonicalStatus === "PAID" ? now : null,
      updatedAt: now,
    }),
  ]);
  const persisted = await loadCharge(env, integration.id, charge.id);
  if (!persisted) throw new Error("PAYMENT_INTEGRATION_CHARGE_PERSIST_FAILED");
  return privateResponse(json, { charge: chargePayload(persisted) }, 201);
}
