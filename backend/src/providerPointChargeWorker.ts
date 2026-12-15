import type { D1Database } from "@cloudflare/workers-types";
import {
  paymentStatusFromOrder,
  type MercadoPagoOrder,
} from "./lib/mercadoPagoOrders";
import {
  isPointTender,
  isValidStandalonePointChargeAmount,
  type PointTender,
} from "./lib/mercadoPagoPointOrder";
import { createPointPaymentOrder } from "./lib/paymentProcessor";
import {
  persistPointPayment,
  pointPaymentOrderStatement,
  pointPaymentStatusStatement,
  type PointPaymentStatus,
} from "./lib/pointPaymentLedger";

type ProviderPointChargeEnvironment = { DB: D1Database };
type ProviderPointChargeUser = { id: string; role: string };
type PointAccessContext = {
  accessToken: string;
  destinationAccountId: string;
  terminalId: string;
};
type ProviderPointChargeServices = {
  pointContext: (providerId: string) => Promise<PointAccessContext>;
  fetcher?: (url: string, init?: RequestInit) => Promise<Response>;
};
type JsonResponse = (body: unknown, status?: number) => Response;
type ProviderPointCharge = {
  id: string;
  providerId: string;
  amount: number;
  pointTender: PointTender;
  description: string | null;
  status: PointPaymentStatus;
  idempotencyKey: string;
  externalId: string | null;
  providerPayload: string | null;
  paidAt: string | null;
  canceledAt: string | null;
  createdAt: string;
  updatedAt: string;
};

const mercadoPagoApi = "https://api.mercadopago.com";
type PointOrder = MercadoPagoOrder & { currency_id?: string };

function privateResponse(
  json: JsonResponse,
  body: unknown,
  status = 200,
): Response {
  const response = json(body, status);
  response.headers.set("Cache-Control", "private, no-store");
  return response;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

async function readJson(
  request: Request,
): Promise<Record<string, unknown> | null> {
  if (Number(request.headers.get("content-length") ?? 0) > 8192) return null;
  try {
    const body: unknown = await request.json();
    return isRecord(body) ? body : null;
  } catch (error) {
    if (error instanceof SyntaxError) return null;
    throw error;
  }
}

function chargePayload(charge: ProviderPointCharge) {
  return {
    id: charge.id,
    amount: Number(charge.amount),
    amountCents: Math.round(Number(charge.amount) * 100),
    pointTender: charge.pointTender,
    currency: "BRL",
    description: charge.description,
    status: charge.status,
    orderId: charge.externalId,
    paidAt: charge.paidAt,
    canceledAt: charge.canceledAt,
    createdAt: charge.createdAt,
  };
}

async function providerForUser(
  env: ProviderPointChargeEnvironment,
  userId: string,
): Promise<{ id: string } | null> {
  return env.DB.prepare(
    `SELECT "id" FROM "Provider" WHERE "userId"=? LIMIT 1`,
  )
    .bind(userId)
    .first<{ id: string }>();
}

async function loadCharge(
  env: ProviderPointChargeEnvironment,
  providerId: string,
  chargeId: string,
): Promise<ProviderPointCharge | null> {
  return env.DB.prepare(
    `SELECT "id","providerId","amount","pointTender","description","status",
            "idempotencyKey","externalId","providerPayload","paidAt",
            "canceledAt","createdAt","updatedAt"
     FROM "PointCharge" WHERE "providerId"=? AND "id"=? LIMIT 1`,
  )
    .bind(providerId, chargeId)
    .first<ProviderPointCharge>();
}

async function loadChargeByIdempotencyKey(
  env: ProviderPointChargeEnvironment,
  providerId: string,
  idempotencyKey: string,
): Promise<ProviderPointCharge | null> {
  return env.DB.prepare(
    `SELECT "id","providerId","amount","pointTender","description","status",
            "idempotencyKey","externalId","providerPayload","paidAt",
            "canceledAt","createdAt","updatedAt"
     FROM "PointCharge"
     WHERE "providerId"=? AND "idempotencyKey"=? LIMIT 1`,
  )
    .bind(providerId, idempotencyKey)
    .first<ProviderPointCharge>();
}

function parseProviderOrder(value: unknown): PointOrder | null {
  if (
    !isRecord(value) ||
    typeof value.id !== "string" ||
    typeof value.external_reference !== "string" ||
    !isRecord(value.transactions) ||
    !Array.isArray(value.transactions.payments)
  ) {
    return null;
  }
  const payment = value.transactions.payments[0];
  if (
    !isRecord(payment) ||
    (typeof payment.amount !== "number" &&
      typeof payment.amount !== "string")
  ) {
    return null;
  }
  return value as PointOrder;
}

function payloadHasCancellationRequest(value: string | null): boolean {
  if (!value) return false;
  try {
    const parsed: unknown = JSON.parse(value);
    return isRecord(parsed) && parsed.cancellationRequested === true;
  } catch (error) {
    if (error instanceof SyntaxError) return false;
    throw error;
  }
}

async function refreshCharge(
  env: ProviderPointChargeEnvironment,
  charge: ProviderPointCharge,
  accessToken: string,
  fetcher: ProviderPointChargeServices["fetcher"] = fetch,
  confirmCancellation = false,
): Promise<ProviderPointCharge> {
  if (!charge.externalId) return charge;
  const response = await fetcher(
    `${mercadoPagoApi}/v1/orders/${encodeURIComponent(charge.externalId)}`,
    {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal: AbortSignal.timeout(15_000),
    },
  );
  if (!response.ok) throw new Error("POINT_CHARGE_STATUS_UNAVAILABLE");
  let order: PointOrder | null;
  try {
    order = parseProviderOrder(await response.json());
  } catch (error) {
    if (!(error instanceof SyntaxError)) throw error;
    order = null;
  }
  const amount = Number(order?.transactions?.payments?.[0]?.amount);
  if (
    !order ||
    order.id !== charge.externalId ||
    order.external_reference !== charge.id ||
    !Number.isFinite(amount) ||
    Math.round(amount * 100) !== Math.round(Number(charge.amount) * 100) ||
    (order.currency_id && order.currency_id !== "BRL")
  ) {
    console.error("Integridade da cobrança avulsa Point inválida", {
      chargeId: charge.id,
      orderId: charge.externalId,
    });
    throw new Error("POINT_CHARGE_INTEGRITY_FAILED");
  }

  const canceled = ["canceled", "cancelled"].includes(
    (order.status ?? "").toLowerCase(),
  );
  const cancellationRequested =
    confirmCancellation || payloadHasCancellationRequest(charge.providerPayload);
  const paymentStatus = paymentStatusFromOrder(order);
  const status: PointPaymentStatus =
    paymentStatus === "PAID"
      ? "PAID"
      : paymentStatus === "FAILED" && canceled && !cancellationRequested
        ? "PENDING"
        : paymentStatus === "FAILED" || paymentStatus === "REFUNDED"
          ? paymentStatus
          : "PENDING";
  const now = new Date().toISOString();
  const canceledAt =
    canceled && cancellationRequested && status !== "PAID"
      ? now
      : charge.canceledAt;
  const providerPayload = JSON.stringify({
    provider: "mercadopago_point",
    orderId: order.id,
    orderStatus: order.status,
    ...(cancellationRequested ? { cancellationRequested: true } : {}),
  });
  await env.DB.batch([
    env.DB.prepare(
      `UPDATE "PointCharge"
       SET "status"=?,"paidAt"=CASE WHEN ?='PAID' THEN COALESCE("paidAt",?) ELSE "paidAt" END,
           "canceledAt"=COALESCE(?,"canceledAt"),"providerPayload"=?,"updatedAt"=?
       WHERE "id"=? AND "providerId"=? AND "status"!='PAID'`,
    ).bind(
      status,
      status,
      now,
      canceledAt,
      providerPayload,
      now,
      charge.id,
      charge.providerId,
    ),
    pointPaymentStatusStatement(env.DB, {
      id: charge.id,
      status,
      paidAt: status === "PAID" ? now : null,
      updatedAt: now,
    }),
  ]);
  const updated = await loadCharge(env, charge.providerId, charge.id);
  if (!updated) throw new Error("POINT_CHARGE_RECONCILIATION_RECORD_NOT_FOUND");
  return updated;
}

async function persistCanonicalCharge(
  env: ProviderPointChargeEnvironment,
  providerId: string,
  context: PointAccessContext,
  charge: ProviderPointCharge,
): Promise<void> {
  const totalAmountCents = Math.round(Number(charge.amount) * 100);
  await persistPointPayment(env.DB, {
    id: charge.id,
    ownerType: "PROVIDER",
    ownerId: providerId,
    source: "STANDALONE",
    referenceId: charge.id,
    payerId: null,
    destinationAccountId: context.destinationAccountId,
    terminalId: context.terminalId,
    totalAmountCents,
    currency: "BRL",
    platformFeeCents: 0,
    receiverAmountCents: totalAmountCents,
    pointTender: charge.pointTender,
    description: charge.description,
    idempotencyScope: `provider:${providerId}:standalone`,
    idempotencyKey: charge.idempotencyKey,
    providerIdempotencyKey: `point-charge:${charge.id}`,
    providerOrderId: charge.externalId,
    status: charge.status,
    paidAt: charge.paidAt,
    createdAt: charge.createdAt,
    updatedAt: charge.updatedAt,
  });
}

function accessFailure(
  json: JsonResponse,
  error: unknown,
): Response | null {
  if (!(error instanceof Error)) return null;
  const failures: Record<string, { message: string; status: number }> = {
    MERCADOPAGO_PROVIDER_NOT_CONNECTED: {
      message: "Conecte sua conta Mercado Pago e selecione uma maquininha Point.",
      status: 409,
    },
    MERCADOPAGO_NOT_CONFIGURED: {
      message: "A integração Mercado Pago Point não está configurada.",
      status: 503,
    },
    MERCADOPAGO_PROVIDER_CREDENTIALS_INVALID: {
      message: "As credenciais Mercado Pago do motorista são inválidas.",
      status: 502,
    },
    MERCADOPAGO_TOKEN_REFRESH_FAILED: {
      message: "Não foi possível renovar a conexão Mercado Pago.",
      status: 502,
    },
    MERCADOPAGO_TOKEN_REFRESH_INVALID: {
      message: "O Mercado Pago retornou dados inválidos ao renovar a conexão.",
      status: 502,
    },
    POINT_TERMINAL_NOT_CONFIGURED: {
      message: "Selecione uma maquininha Point antes de cobrar.",
      status: 409,
    },
  };
  const failure = failures[error.message];
  return failure
    ? privateResponse(json, { code: error.message, error: failure.message }, failure.status)
    : null;
}

async function getPointContext(
  services: ProviderPointChargeServices,
  providerId: string,
  json: JsonResponse,
): Promise<PointAccessContext | Response> {
  try {
    const context = await services.pointContext(providerId);
    if (!context.terminalId) throw new Error("POINT_TERMINAL_NOT_CONFIGURED");
    return context;
  } catch (error) {
    const failure = accessFailure(json, error);
    if (failure) return failure;
    throw error;
  }
}

async function validateTerminal(
  context: PointAccessContext,
  services: ProviderPointChargeServices,
  providerId: string,
  json: JsonResponse,
): Promise<Response | null> {
  let response: Response;
  try {
    response = await (services.fetcher ?? fetch)(
      `${mercadoPagoApi}/point/integration-api/devices`,
      {
        headers: { Authorization: `Bearer ${context.accessToken}` },
        signal: AbortSignal.timeout(15_000),
      },
    );
  } catch (error) {
    console.error("Falha ao validar a maquininha Point", {
      providerId,
      error: error instanceof Error ? error.name : "unknown",
    });
    return privateResponse(
      json,
      {
        code: "POINT_TERMINAL_VALIDATION_FAILED",
        error: "Não foi possível validar a maquininha Point. Atualize a conexão e tente novamente.",
      },
      502,
    );
  }
  if (!response.ok) {
    return privateResponse(
      json,
      {
        code: "POINT_TERMINAL_VALIDATION_FAILED",
        error: "Não foi possível validar a maquininha Point. Atualize a conexão e tente novamente.",
      },
      502,
    );
  }
  let payload: unknown;
  try {
    payload = await response.json();
  } catch (error) {
    if (!(error instanceof SyntaxError)) throw error;
    payload = null;
  }
  const devices =
    isRecord(payload) && Array.isArray(payload.devices) ? payload.devices : null;
  if (
    !devices ||
    !devices.every(
      (device) =>
        isRecord(device) &&
        typeof device.id === "string" &&
        (device.operating_mode == null ||
          typeof device.operating_mode === "string"),
    )
  ) {
    return privateResponse(
      json,
      {
        code: "POINT_DEVICE_RESPONSE_INVALID",
        error: "O Mercado Pago retornou uma lista de terminais inválida.",
      },
      502,
    );
  }
  const selectedDevice = devices.find(
    (device) => isRecord(device) && device.id === context.terminalId,
  );
  if (!selectedDevice) {
    return privateResponse(
      json,
      {
        code: "POINT_TERMINAL_NOT_OWNED",
        error: "A maquininha selecionada não está vinculada à conta Mercado Pago.",
      },
      409,
    );
  }
  if (!isRecord(selectedDevice) || selectedDevice.operating_mode !== "PDV") {
    return privateResponse(
      json,
      {
        code: "POINT_TERMINAL_NOT_PDV",
        error: "Ative o modo PDV e reinicie a maquininha antes de cobrar.",
      },
      409,
    );
  }
  return null;
}

async function listCharges(
  env: ProviderPointChargeEnvironment,
  providerId: string,
  services: ProviderPointChargeServices,
  json: JsonResponse,
): Promise<Response> {
  const result = await env.DB.prepare(
    `SELECT "id","providerId","amount","pointTender","description","status",
            "idempotencyKey","externalId","providerPayload","paidAt",
            "canceledAt","createdAt","updatedAt"
     FROM "PointCharge" WHERE "providerId"=?
     ORDER BY "createdAt" DESC LIMIT 50`,
  )
    .bind(providerId)
    .all<ProviderPointCharge>();
  const charges = result.results ?? [];
  let statusSyncError = false;
  const pending = charges.find(
    (charge) => charge.status === "PENDING" && charge.externalId,
  );
  if (pending) {
    try {
      const context = await services.pointContext(providerId);
      const refreshed = await refreshCharge(
        env,
        pending,
        context.accessToken,
        services.fetcher,
      );
      const index = charges.findIndex((charge) => charge.id === refreshed.id);
      if (index >= 0) charges[index] = refreshed;
    } catch (error) {
      statusSyncError = true;
      console.warn("Não foi possível atualizar o histórico de cobranças Point", {
        providerId,
        chargeId: pending.id,
        error: error instanceof Error ? error.message : "unknown",
      });
    }
  }
  const response = privateResponse(json, {
    charges: charges.map(chargePayload),
    statusSyncError,
  });
  return response;
}

async function createCharge(
  request: Request,
  env: ProviderPointChargeEnvironment,
  providerId: string,
  services: ProviderPointChargeServices,
  json: JsonResponse,
): Promise<Response> {
  const input = await readJson(request);
  const amountCents = input?.amountCents;
  const idempotencyKey = request.headers.get("Idempotency-Key")?.trim() ?? "";
  const description =
    typeof input?.description === "string" ? input.description.trim() : "";
  const pointTender = input && "pointTender" in input
    ? input.pointTender
    : "PIX";
  if (
    typeof amountCents !== "number" ||
    !isValidStandalonePointChargeAmount(amountCents) ||
    !isPointTender(pointTender)
  ) {
    return privateResponse(
      json,
      {
        code: "POINT_CHARGE_AMOUNT_INVALID",
        error: "Informe um valor entre R$ 0,01 e R$ 100.000,00.",
      },
      400,
    );
  }
  if (!/^[A-Za-z0-9._:-]{16,128}$/.test(idempotencyKey)) {
    return privateResponse(
      json,
      {
        code: "POINT_CHARGE_IDEMPOTENCY_KEY_INVALID",
        error: "Não foi possível identificar esta tentativa de cobrança.",
      },
      400,
    );
  }
  if (
    (input && "description" in input && typeof input.description !== "string") ||
    description.length > 250
  ) {
    return privateResponse(
      json,
      {
        code: "POINT_CHARGE_DESCRIPTION_INVALID",
        error: "A descrição da cobrança deve ter até 250 caracteres.",
      },
      400,
    );
  }

  const context = await getPointContext(services, providerId, json);
  if (context instanceof Response) return context;
  const scopedIdempotencyKey = `${providerId}:${idempotencyKey}`;
  const normalizedDescription = description || null;
  let charge = await loadChargeByIdempotencyKey(
    env,
    providerId,
    scopedIdempotencyKey,
  );
  if (charge) {
    if (
      Math.round(Number(charge.amount) * 100) !== amountCents ||
      charge.pointTender !== pointTender ||
      charge.description !== normalizedDescription
    ) {
      return privateResponse(
        json,
        {
          code: "POINT_CHARGE_IDEMPOTENCY_CONFLICT",
          error: "Esta chave já foi usada para outra cobrança.",
        },
        409,
      );
    }
    if (charge.status !== "PENDING") {
      return privateResponse(json, chargePayload(charge));
    }
    if (charge.externalId) {
      try {
        charge = await refreshCharge(
          env,
          charge,
          context.accessToken,
          services.fetcher,
        );
      } catch (error) {
        if (error instanceof Error && error.message === "POINT_CHARGE_INTEGRITY_FAILED") {
          return privateResponse(
            json,
            {
              code: error.message,
              error: "Não foi possível validar a cobrança na maquininha.",
            },
            502,
          );
        }
        return privateResponse(
          json,
          {
            code: "POINT_CHARGE_STATUS_UNAVAILABLE",
            error: "Consulte o status antes de tentar novamente.",
          },
          502,
        );
      }
      return privateResponse(json, chargePayload(charge));
    }
    const terminalFailure = await validateTerminal(
      context,
      services,
      providerId,
      json,
    );
    if (terminalFailure) return terminalFailure;
  } else {
    const active = await env.DB.prepare(
      `SELECT "id","providerId","amount","pointTender","description","status",
              "idempotencyKey","externalId","providerPayload","paidAt",
              "canceledAt","createdAt","updatedAt"
       FROM "PointCharge" WHERE "providerId"=? AND "status"='PENDING'
       ORDER BY "createdAt" DESC LIMIT 1`,
    )
      .bind(providerId)
      .first<ProviderPointCharge>();
    if (active) {
      if (active.externalId) {
        try {
          const refreshed = await refreshCharge(
            env,
            active,
            context.accessToken,
            services.fetcher,
          );
          if (refreshed.status === "PENDING") {
            return privateResponse(
              json,
              {
                code: "POINT_CHARGE_PENDING",
                error: "Já existe uma cobrança aguardando pagamento na maquininha.",
              },
              409,
            );
          }
        } catch (error) {
          if (error instanceof Error && error.message === "POINT_CHARGE_INTEGRITY_FAILED") {
            return privateResponse(
              json,
              {
                code: error.message,
                error: "Não foi possível validar a cobrança anterior.",
              },
              502,
            );
          }
          return privateResponse(
            json,
            {
              code: "POINT_CHARGE_STATUS_UNAVAILABLE",
              error: "Consulte o status da cobrança pendente antes de tentar novamente.",
            },
            502,
          );
        }
      } else {
        return privateResponse(
          json,
          {
            code: "POINT_CHARGE_PENDING",
            error: "Já existe uma cobrança aguardando pagamento na maquininha.",
          },
          409,
        );
      }
    }

    const terminalFailure = await validateTerminal(
      context,
      services,
      providerId,
      json,
    );
    if (terminalFailure) return terminalFailure;

    const id = crypto.randomUUID();
    const now = new Date().toISOString();
    await env.DB.prepare(
      `INSERT INTO "PointCharge"
        ("id","providerId","amount","pointTender","description","status","idempotencyKey",
         "createdAt","updatedAt")
       SELECT ?,?,?,?,?, 'PENDING',?,?,?
       WHERE NOT EXISTS (
         SELECT 1 FROM "PointCharge"
         WHERE "providerId"=? AND "status"='PENDING'
       )
       ON CONFLICT DO NOTHING`,
    )
      .bind(
        id,
        providerId,
        amountCents / 100,
        pointTender,
        normalizedDescription,
        scopedIdempotencyKey,
        now,
        now,
        providerId,
      )
      .run();
    charge = await loadChargeByIdempotencyKey(
      env,
      providerId,
      scopedIdempotencyKey,
    );
    if (!charge) {
      return privateResponse(
        json,
        {
          code: "POINT_CHARGE_PENDING",
          error: "Já existe uma cobrança aguardando pagamento na maquininha.",
        },
        409,
      );
    }
  }

  try {
    await persistCanonicalCharge(env, providerId, context, charge);
  } catch (error) {
    if (error instanceof Error && error.message === "POINT_PAYMENT_TERMINAL_BUSY") {
      return privateResponse(
        json,
        {
          code: "POINT_CHARGE_PENDING",
          error: "Já existe uma cobrança pendente nesta maquininha.",
        },
        409,
      );
    }
    throw error;
  }
  const result = await createPointPaymentOrder({
    accessToken: context.accessToken,
    idempotencyKey: `point-charge:${charge.id}`,
    intent: {
      source: "STANDALONE",
      referenceId: charge.id,
      destinationAccountId: context.destinationAccountId,
      totalAmountCents: amountCents,
      currency: "BRL",
      pointTender: charge.pointTender,
      allocations: [
        {
          receiverAccountId: context.destinationAccountId,
          amountCents,
        },
      ],
    },
    terminalId: context.terminalId,
    description: charge.description ?? "Cobrança avulsa Kelpy",
    expiresIn: "PT5M",
    fetcher: services.fetcher,
  });
  if (result.kind === "rejected") {
    const now = new Date().toISOString();
    await env.DB.batch([
      env.DB.prepare(
        `UPDATE "PointCharge" SET "status"='FAILED',"updatedAt"=?
         WHERE "id"=? AND "status"='PENDING' AND "externalId" IS NULL`,
      ).bind(now, charge.id),
      pointPaymentStatusStatement(env.DB, {
        id: charge.id,
        status: "FAILED",
        paidAt: null,
        updatedAt: now,
      }),
    ]);
    console.error("Falha ao criar cobrança avulsa Point", {
      status: result.httpStatus,
      requestId: result.requestId,
      diagnostic: result.diagnostic,
      chargeId: charge.id,
      providerId,
    });
    return privateResponse(
      json,
      {
        code: "POINT_CHARGE_REJECTED",
        error: "O Mercado Pago recusou a cobrança na maquininha.",
      },
      502,
    );
  }
  if (
    result.kind === "uncertain" ||
    result.kind === "invalid_response"
  ) {
    console.error("Resultado da cobrança avulsa Point incerto", {
      chargeId: charge.id,
      providerId,
      httpStatus: result.kind === "uncertain" ? result.httpStatus : undefined,
    });
    return privateResponse(
      json,
      {
        code: "POINT_CHARGE_RESULT_UNCERTAIN",
        error: "Não foi possível confirmar a cobrança. Consulte o status antes de tentar novamente.",
      },
      502,
    );
  }
  if (result.kind !== "created") {
    console.error("Não foi possível preparar a cobrança avulsa Point", {
      chargeId: charge.id,
      providerId,
      result: result.kind,
    });
    return privateResponse(
      json,
      {
        code: "POINT_CHARGE_PROCESSING_FAILED",
        error: "Não foi possível preparar a cobrança na maquininha.",
      },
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
      `UPDATE "PointCharge"
       SET "externalId"=?,"providerPayload"=?,"updatedAt"=?
       WHERE "id"=? AND "providerId"=? AND "externalId" IS NULL`,
    ).bind(
      result.order.id,
      JSON.stringify({
        provider: "mercadopago_point",
        orderId: result.order.id,
        orderStatus: result.order.status,
      }),
      now,
      charge.id,
      providerId,
    ),
    pointPaymentOrderStatement(env.DB, {
      id: charge.id,
      providerOrderId: result.order.id,
      status: canonicalStatus,
      paidAt: canonicalStatus === "PAID" ? now : null,
      updatedAt: now,
    }),
  ]);
  const persisted = await loadCharge(env, providerId, charge.id);
  if (!persisted) throw new Error("POINT_CHARGE_PERSIST_FAILED");
  return privateResponse(json, chargePayload(persisted), 201);
}

async function cancelCharge(
  env: ProviderPointChargeEnvironment,
  providerId: string,
  chargeId: string,
  services: ProviderPointChargeServices,
  json: JsonResponse,
): Promise<Response> {
  let charge = await loadCharge(env, providerId, chargeId);
  if (!charge) {
    return privateResponse(json, { error: "Cobrança não encontrada." }, 404);
  }
  if (charge.status !== "PENDING") {
    return privateResponse(json, chargePayload(charge));
  }
  if (!charge.externalId) {
    return privateResponse(
      json,
      {
        code: "POINT_CHARGE_CANCELLATION_UNAVAILABLE",
        error: "Ainda não é possível cancelar esta cobrança. Consulte o status.",
      },
      409,
    );
  }
  const orderId = charge.externalId;

  const context = await getPointContext(services, providerId, json);
  if (context instanceof Response) return context;
  try {
    charge = await refreshCharge(
      env,
      charge,
      context.accessToken,
      services.fetcher,
    );
  } catch (error) {
    if (error instanceof Error && error.message === "POINT_CHARGE_INTEGRITY_FAILED") {
      return privateResponse(
        json,
        {
          code: error.message,
          error: "Não foi possível validar a cobrança na maquininha.",
        },
        502,
      );
    }
    return privateResponse(
      json,
      {
        code: "POINT_CHARGE_STATUS_UNAVAILABLE",
        error: "Não foi possível consultar a cobrança antes de cancelar.",
      },
      502,
    );
  }
  if (charge.status !== "PENDING") {
    return privateResponse(json, chargePayload(charge), 409);
  }

  const now = new Date().toISOString();
  const providerPayload = JSON.stringify({
    provider: "mercadopago_point",
    orderId,
    cancellationRequested: true,
  });
  await env.DB.prepare(
    `UPDATE "PointCharge" SET "providerPayload"=?,"updatedAt"=?
     WHERE "id"=? AND "providerId"=? AND "status"='PENDING'`,
  )
    .bind(providerPayload, now, charge.id, providerId)
    .run();

  let cancelError: unknown = null;
  try {
    const cancelResponse = await (services.fetcher ?? fetch)(
      `${mercadoPagoApi}/v1/orders/${encodeURIComponent(orderId)}/cancel`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${context.accessToken}`,
          "X-Idempotency-Key": await sha256Hex(
            `${providerId}:standalone:cancel:${charge.id}`,
          ),
        },
        signal: AbortSignal.timeout(15_000),
      },
    );
    if (!cancelResponse.ok) cancelError = new Error("POINT_CANCEL_REQUEST_FAILED");
  } catch (error) {
    cancelError = error;
  }
  if (cancelError) {
    console.warn("Cancelamento Point não confirmado pelo Mercado Pago", {
      providerId,
      chargeId: charge.id,
      error: cancelError instanceof Error ? cancelError.message : "unknown",
    });
  }

  for (let attempt = 0; attempt < 5; attempt += 1) {
    if (attempt > 0) await new Promise((resolve) => setTimeout(resolve, 500));
    try {
      charge = await refreshCharge(
        env,
        charge,
        context.accessToken,
        services.fetcher,
        true,
      );
    } catch (error) {
      console.warn("Falha ao reconciliar o cancelamento Point", {
        providerId,
        chargeId,
        error: error instanceof Error ? error.message : "unknown",
      });
      return privateResponse(
        json,
        {
          code: "POINT_CHARGE_CANCELLATION_UNCONFIRMED",
          error: "Não foi possível confirmar o cancelamento na maquininha.",
        },
        502,
      );
    }
    if (charge.status !== "PENDING") {
      return privateResponse(json, chargePayload(charge));
    }
  }
  return privateResponse(
    json,
    {
      code: "POINT_CHARGE_CANCELLATION_UNCONFIRMED",
      error: "O Mercado Pago ainda não confirmou o cancelamento.",
      charge: chargePayload(charge),
    },
    409,
  );
}

async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return [...new Uint8Array(digest)]
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

export async function handleProviderPointChargeRequest(
  request: Request,
  env: ProviderPointChargeEnvironment,
  path: string,
  user: ProviderPointChargeUser,
  services: ProviderPointChargeServices,
  json: JsonResponse,
): Promise<Response | null> {
  const match = path.match(
    /^\/payments\/mercadopago-point\/provider\/charges(?:\/([^/]+))?(?:\/(cancel))?$/,
  );
  if (!match) return null;
  if (user.role !== "PROVIDER") {
    return privateResponse(json, { error: "Acesso negado." }, 403);
  }
  const provider = await providerForUser(env, user.id);
  if (!provider) {
    return privateResponse(
      json,
      { error: "Perfil de motorista não encontrado." },
      404,
    );
  }

  let chargeId: string | null = null;
  try {
    chargeId = match[1] ? decodeURIComponent(match[1]) : null;
  } catch (error) {
    if (error instanceof URIError) {
      return privateResponse(json, { error: "Identificador de cobrança inválido." }, 400);
    }
    throw error;
  }
  const cancel = match[2] === "cancel";
  if (request.method === "GET" && !chargeId) {
    return listCharges(env, provider.id, services, json);
  }
  if (request.method === "GET" && chargeId && !cancel) {
    const charge = await loadCharge(env, provider.id, chargeId);
    if (!charge) {
      return privateResponse(json, { error: "Cobrança não encontrada." }, 404);
    }
    if (charge.status !== "PENDING" || !charge.externalId) {
      return privateResponse(json, chargePayload(charge));
    }
    const context = await getPointContext(services, provider.id, json);
    if (context instanceof Response) return context;
    try {
      const refreshed = await refreshCharge(
        env,
        charge,
        context.accessToken,
        services.fetcher,
      );
      return privateResponse(json, chargePayload(refreshed));
    } catch (error) {
      if (error instanceof Error && error.message === "POINT_CHARGE_INTEGRITY_FAILED") {
        return privateResponse(
          json,
          {
            code: error.message,
            error: "Não foi possível validar a cobrança na maquininha.",
          },
          502,
        );
      }
      return privateResponse(
        json,
        {
          code: "POINT_CHARGE_STATUS_UNAVAILABLE",
          error: "Não foi possível confirmar o pagamento na maquininha.",
        },
        502,
      );
    }
  }
  if (request.method === "POST" && !chargeId) {
    return createCharge(request, env, provider.id, services, json);
  }
  if (request.method === "POST" && chargeId && cancel) {
    return cancelCharge(env, provider.id, chargeId, services, json);
  }
  return privateResponse(
    json,
    { error: "Método não permitido para cobranças Point avulsas." },
    405,
  );
}
