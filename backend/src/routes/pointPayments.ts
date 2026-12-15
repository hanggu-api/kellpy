import { createHash, randomBytes, randomUUID } from "node:crypto";
import { PaymentStatus } from "@prisma/client";
import { Router } from "express";
import { z } from "zod";
import { requireAuth, requireRole } from "../lib/auth";
import { asyncHandler } from "../lib/asyncHandler";
import { config } from "../lib/config";
import {
  buildStandalonePointOrderPayload,
  buildPointOrderPayload,
  isValidRidePointAmount,
  isValidStandalonePointChargeAmount,
} from "../lib/mercadoPagoPointOrder";
import {
  decryptMercadoPagoSecret,
  encryptMercadoPagoSecret,
} from "../lib/mercadoPagoCredentials";
import { prisma } from "../lib/prisma";
import logger from "../lib/logger";
import { verifyMercadoPagoWebhookSignature } from "../lib/mercadoPagoWebhookSignature";
import { liveHub } from "../lib/ws";

const router = Router();
const mercadoPagoApi = "https://api.mercadopago.com";
const authorizationEndpoint = "https://auth.mercadopago.com.br/authorization";
const oauthStateLifetimeMs = 10 * 60 * 1000;
const mercadoPagoErrorBodyMaxLength = 4_000;
const sensitiveDiagnosticKey =
  /token|secret|authorization|password|credential|card|cpf|email|phone|document/i;
const onlineProviderCredentialSelect = {
  id: true,
  userId: true,
  mercadoPagoAccountId: true,
  mercadoPagoCredentialsEncrypted: true,
} as const;
const providerCredentialSelect = {
  id: true,
  userId: true,
  mercadoPagoPointAccountId: true,
  mercadoPagoPointCredentialsEncrypted: true,
  mercadoPagoPointConnectedAt: true,
  mercadoPagoPointDeviceId: true,
} as const;

type MercadoPagoCredentials = {
  accessToken: string;
  refreshToken: string;
  publicKey?: string;
  expiresAt: string;
};

type PointOrder = {
  id: string;
  status: string;
  external_reference?: string;
  currency_id?: string;
  transactions?: {
    payments?: Array<{
      amount?: string | number;
      status?: string;
    }>;
  };
};

const tokenResponseSchema = z.object({
  access_token: z.string().min(1),
  refresh_token: z.string().min(1),
  public_key: z.string().min(1).optional(),
  user_id: z.union([z.string(), z.number()]).optional(),
  expires_in: z.number().int().positive(),
});

function isConfigured(): boolean {
  return Boolean(
    config.mercadoPagoPointClientId &&
      config.mercadoPagoPointClientSecret &&
      config.mercadoPagoPointRedirectUri &&
    config.mercadoPagoPointWebhookUrl &&
    config.mercadoPagoPointWebhookSecret &&
    config.mercadoPagoEncryptionKey &&
      /^[a-f\d]{64}$/i.test(config.mercadoPagoEncryptionKey),
  );
}

function isUniqueConstraintError(error: unknown): boolean {
  return (
    typeof error === "object" &&
    error !== null &&
    "code" in error &&
    error.code === "P2002"
  );
}

function htmlResult(title: string, message: string, status: number) {
  return {
    status,
    html: `<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>${title}</title><body><main><h1>${title}</h1><p>${message}</p><p>Volte ao app e atualize o status da conexão.</p></main></body></html>`,
  };
}

function sanitizeMercadoPagoDiagnostic(value: unknown): unknown {
  if (Array.isArray(value)) {
    return value.map(sanitizeMercadoPagoDiagnostic);
  }
  if (typeof value === "object" && value !== null) {
    return Object.fromEntries(
      Object.entries(value).map(([key, entry]) => [
        key,
        sensitiveDiagnosticKey.test(key)
          ? "[REDACTED]"
          : sanitizeMercadoPagoDiagnostic(entry),
      ]),
    );
  }
  if (typeof value === "string") {
    return value
      .replace(/\bBearer\s+\S+/gi, "Bearer [REDACTED]")
      .replace(/\b(?:APP_USR|TEST)-[A-Za-z0-9_-]{8,}\b/g, "[REDACTED]");
  }
  return value;
}

async function readMercadoPagoError(response: Response): Promise<{
  body: string;
  summary: string;
}> {
  const rawBody = await response.text();
  let parsedBody: unknown = rawBody;
  try {
    parsedBody = rawBody.length > 0 ? JSON.parse(rawBody) : null;
  } catch {
    // Preserve non-JSON provider errors as bounded text for diagnostics.
  }
  const sanitizedBody = sanitizeMercadoPagoDiagnostic(parsedBody);
  const serialized = JSON.stringify(sanitizedBody) ?? "null";
  const body =
    serialized.length > mercadoPagoErrorBodyMaxLength
      ? `${serialized.slice(0, mercadoPagoErrorBodyMaxLength)}…[truncated]`
      : serialized;
  const summary = body === "null" ? "" : ` Resposta Mercado Pago: ${body}`;
  return { body, summary };
}

function pointPaymentStatus(status: string): "PENDING" | "PAID" | "FAILED" | "REFUNDED" {
  switch (status.toLowerCase()) {
    case "approved":
    case "processed":
      return "PAID";
    case "refunded":
      return "REFUNDED";
    case "failed":
    case "expired":
    case "canceled":
    case "cancelled":
      return "FAILED";
    default:
      return "PENDING";
  }
}

function pointOrderPaymentStatus(order: PointOrder): "PENDING" | "PAID" | "FAILED" | "REFUNDED" {
  const paymentStatus = order.transactions?.payments?.find(
    (payment) => payment.status,
  )?.status;
  return pointPaymentStatus(paymentStatus ?? order.status);
}

function amountInCents(value: string | number | undefined): number | null {
  if (value === undefined) return null;
  const amount = typeof value === "number" ? value : Number(value);
  if (!Number.isFinite(amount) || amount < 0) return null;
  return Math.round(amount * 100);
}

function parsePointOrder(value: unknown): PointOrder | null {
  const parsed = z
    .object({
      id: z.union([z.string(), z.number()]),
      status: z.string().min(1).max(50),
      external_reference: z.string().max(200).optional(),
      currency_id: z.string().length(3).optional(),
      transactions: z
        .object({
          payments: z
            .array(
              z.object({
                amount: z.union([z.string(), z.number()]).optional(),
                status: z.string().optional(),
              }),
            )
            .optional(),
        })
        .optional(),
    })
    .safeParse(value);
  if (!parsed.success) return null;
  return {
    ...parsed.data,
    id: String(parsed.data.id),
  };
}

async function refreshProviderCredentials(
  providerId: string,
  credentials: MercadoPagoCredentials,
  clientId?: string,
  clientSecret?: string,
): Promise<MercadoPagoCredentials> {
  if (!clientId || !clientSecret) {
    throw new Error("MERCADOPAGO_NOT_CONFIGURED");
  }
  const refreshResponse = await fetch(`${mercadoPagoApi}/oauth/token`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      client_id: clientId,
      client_secret: clientSecret,
      grant_type: "refresh_token",
      refresh_token: credentials.refreshToken,
    }),
    signal: AbortSignal.timeout(15_000),
  });
  if (!refreshResponse.ok) {
    logger.warn("Mercado Pago OAuth token refresh rejected", {
      providerId,
      status: refreshResponse.status,
    });
    throw new Error("MERCADOPAGO_TOKEN_REFRESH_FAILED");
  }

  const refreshed = tokenResponseSchema.safeParse(await refreshResponse.json());
  if (!refreshed.success) {
    logger.error("Mercado Pago OAuth refresh response invalid", { providerId });
    throw new Error("MERCADOPAGO_TOKEN_REFRESH_INVALID");
  }
  const refreshedAt = new Date();
  return {
    accessToken: refreshed.data.access_token,
    refreshToken: refreshed.data.refresh_token,
    publicKey: refreshed.data.public_key ?? credentials.publicKey,
    expiresAt: new Date(
      refreshedAt.getTime() + refreshed.data.expires_in * 1000,
    ).toISOString(),
  };
}

export async function accessTokenForOnlineProvider(providerId: string): Promise<{
  provider: {
    id: string;
    userId: string;
    mercadoPagoAccountId: string | null;
    mercadoPagoCredentialsEncrypted: string | null;
  };
  accessToken: string;
}> {
  const provider = await prisma.provider.findUnique({
    where: { id: providerId },
    select: onlineProviderCredentialSelect,
  });
  if (
    !provider?.mercadoPagoAccountId ||
    !provider.mercadoPagoCredentialsEncrypted
  ) {
    throw new Error("MERCADOPAGO_PROVIDER_NOT_CONNECTED");
  }

  const credentials = decryptMercadoPagoSecret<MercadoPagoCredentials>(
    provider.mercadoPagoCredentialsEncrypted,
  );
  const expiresAt = Date.parse(credentials.expiresAt);
  if (Number.isFinite(expiresAt) && expiresAt > Date.now() + 60_000) {
    return { provider, accessToken: credentials.accessToken };
  }
  const nextCredentials = await refreshProviderCredentials(
    providerId,
    credentials,
    config.mercadoPagoClientId,
    config.mercadoPagoClientSecret,
  );
  const updated = await prisma.provider.updateMany({
    where: {
      id: providerId,
      mercadoPagoCredentialsEncrypted: provider.mercadoPagoCredentialsEncrypted,
    },
    data: {
      mercadoPagoCredentialsEncrypted:
        encryptMercadoPagoSecret(nextCredentials),
    },
  });
  if (updated.count !== 1) {
    const latest = await prisma.provider.findUnique({
      where: { id: providerId },
      select: onlineProviderCredentialSelect,
    });
    if (!latest?.mercadoPagoCredentialsEncrypted) {
      throw new Error("MERCADOPAGO_PROVIDER_NOT_CONNECTED");
    }
    const latestCredentials = decryptMercadoPagoSecret<MercadoPagoCredentials>(
      latest.mercadoPagoCredentialsEncrypted,
    );
    return { provider: latest, accessToken: latestCredentials.accessToken };
  }
  return { provider, accessToken: nextCredentials.accessToken };
}

export async function accessTokenForPointProvider(providerId: string): Promise<{
  provider: {
    id: string;
    userId: string;
    mercadoPagoPointAccountId: string | null;
    mercadoPagoPointCredentialsEncrypted: string | null;
    mercadoPagoPointDeviceId: string | null;
  };
  accessToken: string;
}> {
  const provider = await prisma.provider.findUnique({
    where: { id: providerId },
    select: providerCredentialSelect,
  });
  if (
    !provider?.mercadoPagoPointAccountId ||
    !provider.mercadoPagoPointCredentialsEncrypted
  ) {
    throw new Error("MERCADOPAGO_PROVIDER_NOT_CONNECTED");
  }

  const credentials = decryptMercadoPagoSecret<MercadoPagoCredentials>(
    provider.mercadoPagoPointCredentialsEncrypted,
  );
  const expiresAt = Date.parse(credentials.expiresAt);
  if (Number.isFinite(expiresAt) && expiresAt > Date.now() + 60_000) {
    return { provider, accessToken: credentials.accessToken };
  }
  if (!isConfigured()) throw new Error("MERCADOPAGO_NOT_CONFIGURED");
  const nextCredentials = await refreshProviderCredentials(
    providerId,
    credentials,
    config.mercadoPagoPointClientId,
    config.mercadoPagoPointClientSecret,
  );
  const updated = await prisma.provider.updateMany({
    where: {
      id: providerId,
      mercadoPagoPointCredentialsEncrypted:
        provider.mercadoPagoPointCredentialsEncrypted,
    },
    data: {
      mercadoPagoPointCredentialsEncrypted:
        encryptMercadoPagoSecret(nextCredentials),
    },
  });
  if (updated.count !== 1) {
    const latest = await prisma.provider.findUnique({
      where: { id: providerId },
      select: providerCredentialSelect,
    });
    if (!latest?.mercadoPagoPointCredentialsEncrypted) {
      throw new Error("MERCADOPAGO_PROVIDER_NOT_CONNECTED");
    }
    const latestCredentials =
      decryptMercadoPagoSecret<MercadoPagoCredentials>(
        latest.mercadoPagoPointCredentialsEncrypted,
      );
    return { provider: latest, accessToken: latestCredentials.accessToken };
  }
  return { provider, accessToken: nextCredentials.accessToken };
}

export async function pointProviderDeviceMode(
  providerId: string,
  deviceId: string,
): Promise<{ found: boolean; operatingMode: string | null }> {
  const { accessToken } = await accessTokenForPointProvider(providerId);
  const response = await fetch(
    `${mercadoPagoApi}/point/integration-api/devices`,
    {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal: AbortSignal.timeout(15_000),
    },
  );
  if (!response.ok) {
    throw new Error("MERCADOPAGO_POINT_DEVICE_CHECK_FAILED");
  }
  const result = z
    .object({
      devices: z.array(
        z.object({
          id: z.string().min(1),
          operating_mode: z.string().optional(),
        }),
      ),
    })
    .safeParse(await response.json());
  if (!result.success) {
    throw new Error("MERCADOPAGO_POINT_DEVICE_RESPONSE_INVALID");
  }
  const device = result.data.devices.find((item) => item.id === deviceId);
  return {
    found: device !== undefined,
    operatingMode: device?.operating_mode ?? null,
  };
}

async function requestPointOrder(
  accessToken: string,
  orderId: string,
): Promise<Response> {
  return fetch(`${mercadoPagoApi}/v1/orders/${encodeURIComponent(orderId)}`, {
    headers: { Authorization: `Bearer ${accessToken}` },
    signal: AbortSignal.timeout(15_000),
  });
}

function notifyPaymentUpdate(input: {
  serviceId: string;
  clientId: string;
  paymentStatus: string;
  paymentMethod: string;
}) {
  const payload = {
    serviceId: input.serviceId,
    paymentStatus: input.paymentStatus,
    paymentMethod: input.paymentMethod,
  };
  liveHub.sendToService(input.serviceId, "service:payment", payload);
  liveHub.sendToUser(input.clientId, "service:payment", payload);
}

async function applyVerifiedOrder(
  transactionId: string,
  serviceId: string,
  order: PointOrder,
  expectedAmountCents: number,
) {
  const amount = amountInCents(order.transactions?.payments?.[0]?.amount);
  if (
    order.external_reference !== serviceId ||
    amount !== expectedAmountCents ||
    (order.currency_id && order.currency_id !== "BRL")
  ) {
    logger.error("Mercado Pago Point order integrity check failed", {
      serviceId,
      orderId: order.id,
    });
    throw new Error("MERCADOPAGO_POINT_ORDER_INTEGRITY_FAILED");
  }

  const paymentStatus = pointOrderPaymentStatus(order);
  const now = new Date();
  const service = await prisma.serviceRequest.findUnique({
    where: { id: serviceId },
    select: { clientId: true, paymentStatus: true, paymentMethod: true },
  });
  if (!service || service.paymentMethod !== "MERCADOPAGO_POINT") {
    throw new Error("MERCADOPAGO_POINT_RIDE_NOT_FOUND");
  }

  await prisma.$transaction(async (tx) => {
    await tx.paymentTransaction.update({
      where: { id: transactionId },
      data: {
        status: paymentStatus,
        providerPayload: {
          provider: "mercadopago_point",
          orderId: order.id,
          orderStatus: order.status,
        },
      },
    });

    const acceptedCurrentStatuses: PaymentStatus[] =
      paymentStatus === "PAID"
        ? ["PENDING", "FAILED", "AUTHORIZED"]
        : paymentStatus === "REFUNDED"
          ? ["PAID"]
          : paymentStatus === "FAILED"
            ? ["PENDING", "FAILED", "AUTHORIZED"]
            : ["PENDING"];
    const updated = await tx.serviceRequest.updateMany({
      where: {
        id: serviceId,
        paymentMethod: "MERCADOPAGO_POINT",
        paymentStatus: { in: acceptedCurrentStatuses },
      },
      data: {
        paymentStatus,
        paymentExternalId: order.id,
        ...(paymentStatus === "PAID" ? { paidAt: now } : {}),
        ...(paymentStatus === "REFUNDED" ? { paidAt: null } : {}),
      },
    });
    if (updated.count === 1) {
      notifyPaymentUpdate({
        serviceId,
        clientId: service.clientId,
        paymentStatus,
        paymentMethod: "MERCADOPAGO_POINT",
      });
    }
  });
  return paymentStatus;
}

async function refreshPointOrder(serviceId: string, orderId: string) {
  const transaction = await prisma.paymentTransaction.findUnique({
    where: { externalId: orderId },
    select: {
      id: true,
      serviceRequestId: true,
      amount: true,
      status: true,
      method: true,
    },
  });
  if (
    !transaction ||
    transaction.serviceRequestId !== serviceId ||
    transaction.method !== "MERCADOPAGO_POINT"
  ) {
    throw new Error("MERCADOPAGO_POINT_ORDER_NOT_FOUND");
  }
  const service = await prisma.serviceRequest.findUnique({
    where: { id: serviceId },
    select: { providerId: true },
  });
  if (!service?.providerId) throw new Error("MERCADOPAGO_POINT_RIDE_NOT_FOUND");
  const { accessToken } = await accessTokenForPointProvider(service.providerId);
  const response = await requestPointOrder(accessToken, orderId);
  if (!response.ok) {
    logger.warn("Mercado Pago Point order lookup failed", {
      status: response.status,
      serviceId,
      orderId,
    });
    throw new Error("MERCADOPAGO_POINT_ORDER_LOOKUP_FAILED");
  }
  const order = parsePointOrder(await response.json());
  if (!order) throw new Error("MERCADOPAGO_POINT_ORDER_RESPONSE_INVALID");
  const paymentStatus = await applyVerifiedOrder(
    transaction.id,
    serviceId,
    order,
    Math.round(Number(transaction.amount) * 100),
  );
  return { orderId, orderStatus: order.status, paymentStatus };
}

type StandalonePointCharge = {
  id: string;
  providerId: string;
  amount: number | { toString(): string };
  status: string;
  externalId: string | null;
  providerPayload?: unknown;
  createdAt?: Date;
};

function standalonePointChargeRetryCount(providerPayload: unknown): number {
  if (
    typeof providerPayload !== "object" ||
    providerPayload === null ||
    Array.isArray(providerPayload)
  ) {
    return 0;
  }
  const retryCount = (providerPayload as Record<string, unknown>).retryCount;
  return typeof retryCount === "number" &&
    Number.isSafeInteger(retryCount) &&
    retryCount >= 0
    ? retryCount
    : 0;
}

function standalonePointChargeResponse(
  charge: StandalonePointCharge & {
    description?: string | null;
    paidAt?: Date | null;
    canceledAt?: Date | null;
    createdAt?: Date;
  },
) {
  return {
    id: charge.id,
    amount: Number(charge.amount),
    description: charge.description ?? null,
    status: charge.status,
    orderId: charge.externalId,
    paidAt: charge.paidAt ?? null,
    canceledAt: charge.canceledAt ?? null,
    createdAt: charge.createdAt,
  };
}

async function applyVerifiedStandalonePointOrder(
  charge: StandalonePointCharge,
  order: PointOrder,
  options: {
    confirmCancellation?: boolean;
    releaseTerminalCancellation?: boolean;
  } = {},
) {
  const amountCents = Math.round(Number(charge.amount) * 100);
  const orderAmountCents = amountInCents(
    order.transactions?.payments?.[0]?.amount,
  );
  if (
    order.id !== charge.externalId ||
    order.external_reference !== charge.id ||
    orderAmountCents !== amountCents ||
    (order.currency_id && order.currency_id !== "BRL")
  ) {
    logger.error("Mercado Pago standalone Point order integrity check failed", {
      chargeId: charge.id,
      orderId: order.id,
    });
    throw new Error("MERCADOPAGO_POINT_ORDER_INTEGRITY_FAILED");
  }

  const orderStatus = order.status.toLowerCase();
  const canceled =
    orderStatus === "canceled" || orderStatus === "cancelled";
  const cancellationRequested =
    options.confirmCancellation === true ||
    (typeof charge.providerPayload === "object" &&
      charge.providerPayload !== null &&
      !Array.isArray(charge.providerPayload) &&
      (charge.providerPayload as Record<string, unknown>)
        .cancellationRequested === true);
  const releaseTerminalCancellation =
    options.releaseTerminalCancellation === true;
  const paymentStatuses =
    order.transactions?.payments?.map((payment) => payment.status) ?? [];
  const paymentStatus =
    paymentStatuses.some(
      (status) => status !== undefined && pointPaymentStatus(status) === "PAID",
    )
      ? "PAID"
      : canceled && !cancellationRequested && !releaseTerminalCancellation
        ? "PENDING"
        : pointPaymentStatus(order.status);
  const now = new Date();
  const confirmedCancellation =
    canceled &&
    (cancellationRequested || releaseTerminalCancellation) &&
    paymentStatus !== "PAID";
  const updateResult = await prisma.pointCharge.updateMany({
    where: { id: charge.id, status: { not: "PAID" } },
    data: {
      status: paymentStatus,
      paidAt: paymentStatus === "PAID" ? now : null,
      canceledAt: confirmedCancellation ? now : null,
      providerPayload: {
        provider: "mercadopago_point",
        orderId: order.id,
        orderStatus: order.status,
        ...(cancellationRequested ? { cancellationRequested: true } : {}),
      },
    },
  });
  if (updateResult.count === 0) {
    const current = await prisma.pointCharge.findUnique({
      where: { id: charge.id },
      select: {
        id: true,
        providerId: true,
        amount: true,
        description: true,
        status: true,
        externalId: true,
        providerPayload: true,
        paidAt: true,
        canceledAt: true,
        createdAt: true,
      },
    });
    if (!current) {
      logger.error("Standalone Point charge disappeared during reconciliation", {
        chargeId: charge.id,
      });
      throw new Error("POINT_CHARGE_RECONCILIATION_RECORD_NOT_FOUND");
    }
    return standalonePointChargeResponse(current);
  }
  return standalonePointChargeResponse({
    ...charge,
    status: paymentStatus,
    paidAt: paymentStatus === "PAID" ? now : null,
    canceledAt: confirmedCancellation ? now : null,
    providerPayload: {
      provider: "mercadopago_point",
      orderId: order.id,
      orderStatus: order.status,
      ...(confirmedCancellation ? { cancellationRequested: true } : {}),
    },
  });
}

async function refreshStandalonePointCharge(
  charge: StandalonePointCharge,
  options: { confirmCancellation?: boolean } = {},
) {
  if (!charge.externalId) {
    return standalonePointChargeResponse(charge);
  }
  const { accessToken } = await accessTokenForPointProvider(charge.providerId);
  const response = await requestPointOrder(accessToken, charge.externalId);
  if (!response.ok) {
    logger.warn("Mercado Pago standalone Point order lookup failed", {
      status: response.status,
      providerId: charge.providerId,
      chargeId: charge.id,
      orderId: charge.externalId,
    });
    throw new Error("MERCADOPAGO_POINT_ORDER_LOOKUP_FAILED");
  }
  const order = parsePointOrder(await response.json());
  if (!order) throw new Error("MERCADOPAGO_POINT_ORDER_RESPONSE_INVALID");
  return applyVerifiedStandalonePointOrder(charge, order, options);
}

async function waitForStandalonePointCancellation(
  charge: StandalonePointCharge,
) {
  const maxAttempts = 5;
  let current = standalonePointChargeResponse(charge);
  for (let attempt = 0; attempt < maxAttempts; attempt += 1) {
    if (attempt > 0) {
      await new Promise((resolve) => setTimeout(resolve, 500));
    }
    current = await refreshStandalonePointCharge(charge, {
      confirmCancellation: true,
    });
    if (current.status !== "PENDING") return current;
  }
  return current;
}

async function releaseUnloadedStandalonePointCharge(
  charge: StandalonePointCharge,
) {
  const createdAt = charge.createdAt?.getTime();
  if (!charge.externalId) {
    return standalonePointChargeResponse(charge);
  }

  const { accessToken } = await accessTokenForPointProvider(charge.providerId);
  const orderResponse = await requestPointOrder(accessToken, charge.externalId);
  if (!orderResponse.ok) {
    logger.warn("Mercado Pago stale Point order lookup failed", {
      status: orderResponse.status,
      providerId: charge.providerId,
      chargeId: charge.id,
      orderId: charge.externalId,
    });
    return standalonePointChargeResponse(charge);
  }
  const order = parsePointOrder(await orderResponse.json());
  if (!order) throw new Error("MERCADOPAGO_POINT_ORDER_RESPONSE_INVALID");
  let current = await applyVerifiedStandalonePointOrder(charge, order);
  if (
    current.status !== "PENDING" ||
    createdAt === undefined ||
    !Number.isFinite(createdAt)
  ) {
    return current;
  }
  const oldEnoughToRelease = Date.now() - createdAt >= 60_000;
  if (!oldEnoughToRelease) return current;
  const orderStatus = order.status.toLowerCase();
  if (orderStatus === "canceled" || orderStatus === "cancelled") {
    return applyVerifiedStandalonePointOrder(charge, order, {
      releaseTerminalCancellation: true,
    });
  }
  const existingPayload =
    typeof charge.providerPayload === "object" &&
    charge.providerPayload !== null &&
    !Array.isArray(charge.providerPayload)
      ? (charge.providerPayload as Record<string, unknown>)
      : {};
  const cancellationRequested =
    existingPayload.cancellationRequested === true;
  const retryTerminalCancellation =
    orderStatus === "at_terminal" && cancellationRequested;
  if (orderStatus !== "created" && !retryTerminalCancellation) return current;

  const cancellationPayload = {
    ...existingPayload,
    provider: "mercadopago_point",
    orderId: charge.externalId,
    cancellationRequested: true,
    cancellationReason: "terminal_not_loaded",
  };
  if (!cancellationRequested) {
    const marked = await prisma.pointCharge.updateMany({
      where: { id: charge.id, status: "PENDING" },
      data: { providerPayload: cancellationPayload },
    });
    if (marked.count !== 1) {
      return refreshStandalonePointCharge(charge);
    }
  }
  const cancellationCharge = {
    ...charge,
    providerPayload: cancellationPayload,
  };
  try {
    const cancelResponse = await fetch(
      `${mercadoPagoApi}/v1/orders/${encodeURIComponent(charge.externalId)}/cancel`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "X-Idempotency-Key": createHash("sha256")
            .update(`${charge.providerId}:standalone:cancel:${charge.id}`)
            .digest("hex"),
        },
        signal: AbortSignal.timeout(15_000),
      },
    );
    if (!cancelResponse.ok) {
      logger.warn("Mercado Pago stale Point order cancellation uncertain", {
        status: cancelResponse.status,
        providerId: charge.providerId,
        chargeId: charge.id,
        orderId: charge.externalId,
      });
    }
  } catch (error) {
    logger.warn("Mercado Pago stale Point order cancellation request failed", {
      providerId: charge.providerId,
      chargeId: charge.id,
      orderId: charge.externalId,
      reason: error instanceof Error ? error.name : "unknown_error",
    });
  }
  current = await waitForStandalonePointCancellation(cancellationCharge);
  return current;
}

export async function reconcileStaleStandalonePointCharges() {
  const staleBefore = new Date(Date.now() - 60_000);
  const retryBefore = new Date(Date.now() - 30_000);
  const charges = await prisma.pointCharge.findMany({
    where: {
      status: "PENDING",
      externalId: { not: null },
      createdAt: { lte: staleBefore },
      updatedAt: { lte: retryBefore },
    },
    orderBy: { createdAt: "asc" },
    take: 5,
    select: {
      id: true,
      providerId: true,
      amount: true,
      description: true,
      status: true,
      externalId: true,
      providerPayload: true,
      paidAt: true,
      canceledAt: true,
      createdAt: true,
    },
  });

  await Promise.all(
    charges.map(async (charge) => {
      try {
        await releaseUnloadedStandalonePointCharge(charge);
      } catch (error) {
        logger.warn("Stale standalone Point charge recovery failed", {
          providerId: charge.providerId,
          chargeId: charge.id,
          orderId: charge.externalId,
          reason: error instanceof Error ? error.message : "unknown_error",
        });
      }
    }),
  );
}

const stalePointChargeRecoveryTimer = setInterval(() => {
  reconcileStaleStandalonePointCharges().catch((error) => {
    logger.warn("Stale standalone Point charge scan failed", {
      reason: error instanceof Error ? error.message : "unknown_error",
    });
  });
}, 30_000);
stalePointChargeRecoveryTimer.unref();

function isUnconfirmedCanceledPointCharge(charge: {
  status: string;
  providerPayload?: unknown;
}): boolean {
  if (
    charge.status !== "FAILED" ||
    typeof charge.providerPayload !== "object" ||
    charge.providerPayload === null ||
    Array.isArray(charge.providerPayload)
  ) {
    return false;
  }
  const payload = charge.providerPayload as Record<string, unknown>;
  const orderStatus =
    typeof payload.orderStatus === "string"
      ? payload.orderStatus.toLowerCase()
      : "";
  return (
    (orderStatus === "canceled" || orderStatus === "cancelled") &&
    payload.cancellationRequested !== true
  );
}

async function hasPendingStandalonePointCharge(providerId: string) {
  return Boolean(
    await prisma.pointCharge.findFirst({
      where: { providerId, status: "PENDING" },
      select: { id: true },
    }),
  );
}

router.get(
  "/provider/status",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: providerCredentialSelect,
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    res.set("Cache-Control", "no-store, private");
    res.json({
      configured: isConfigured(),
      environment: config.mercadoPagoPointEnvironment,
      connected: Boolean(
        provider.mercadoPagoPointAccountId &&
          provider.mercadoPagoPointCredentialsEncrypted,
      ),
      connectedAt: provider.mercadoPagoPointConnectedAt,
      pointDeviceId: provider.mercadoPagoPointDeviceId,
      pointReady: Boolean(
        provider.mercadoPagoPointAccountId &&
          provider.mercadoPagoPointCredentialsEncrypted &&
          provider.mercadoPagoPointDeviceId,
      ),
    });
  }),
);

router.post(
  "/provider/disconnect",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true, mercadoPagoPointAccountId: true },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    if (!provider.mercadoPagoPointAccountId) {
      res.status(409).json({ error: "Nenhuma conta Mercado Pago está conectada." });
      return;
    }

    const activeTrip = await prisma.serviceRequest.findFirst({
      where: {
        status: { in: ["ACCEPTED", "MISSED_PICKUP", "ARRIVED", "IN_PROGRESS"] },
        OR: [
          { providerId: provider.id },
          {
            offers: {
              some: { providerId: req.auth!.userId, status: "ACCEPTED" },
            },
          },
        ],
      },
      select: { id: true, status: true },
    });
    if (activeTrip) {
      res.status(409).json({
        error: "Finalize o atendimento antes de trocar a conta Mercado Pago.",
      });
      return;
    }

    const pendingRide = await prisma.serviceRequest.findFirst({
      where: {
        providerId: provider.id,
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
    if (pendingRide) {
      res.status(409).json({
        error: "Finalize o pagamento Point pendente antes de desconectar a conta.",
      });
      return;
    }
    if (await hasPendingStandalonePointCharge(provider.id)) {
      res.status(409).json({
        code: "POINT_CHARGE_ALREADY_PENDING",
        error: "Cancele ou finalize a cobrança avulsa antes de desconectar a conta.",
      });
      return;
    }

    await prisma.$transaction(async (tx) => {
      await tx.provider.update({
        where: { id: provider.id },
        data: {
          mercadoPagoPointAccountId: null,
          mercadoPagoPointCredentialsEncrypted: null,
          mercadoPagoPointConnectedAt: null,
          mercadoPagoPointDeviceId: null,
          available: false,
        },
      });
      await tx.mercadoPagoOAuthState.deleteMany({
        where: { providerId: provider.id, integration: "point" },
      });
    });

    res.set("Cache-Control", "no-store, private");
    res.json({ disconnected: true, authorizationRevoked: false });
  }),
);

router.post(
  "/provider/connect",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    if (!isConfigured()) {
      res.status(503).json({
        error: "Configure as credenciais OAuth e a chave de criptografia do Mercado Pago no backend",
      });
      return;
    }
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    if (await hasPendingStandalonePointCharge(provider.id)) {
      res.status(409).json({
        code: "POINT_CHARGE_ALREADY_PENDING",
        error: "Cancele ou finalize a cobrança avulsa antes de trocar a conta.",
      });
      return;
    }

    const state = randomBytes(32).toString("base64url");
    const verifier = randomBytes(48).toString("base64url");
    const challenge = createHash("sha256")
      .update(verifier)
      .digest("base64url");
    await prisma.mercadoPagoOAuthState.deleteMany({
      where: { providerId: provider.id, integration: "point" },
    });
    await prisma.mercadoPagoOAuthState.create({
      data: {
        providerId: provider.id,
        integration: "point",
        state,
        codeVerifierEncrypted: encryptMercadoPagoSecret({ verifier }),
        expiresAt: new Date(Date.now() + oauthStateLifetimeMs),
      },
    });

    const authorizationUrl = new URL(authorizationEndpoint);
    authorizationUrl.searchParams.set("response_type", "code");
    authorizationUrl.searchParams.set(
      "client_id",
      config.mercadoPagoPointClientId!,
    );
    authorizationUrl.searchParams.set("platform_id", "mp");
    authorizationUrl.searchParams.set(
      "redirect_uri",
      config.mercadoPagoPointRedirectUri!,
    );
    authorizationUrl.searchParams.set("state", state);
    authorizationUrl.searchParams.set("code_challenge", challenge);
    authorizationUrl.searchParams.set("code_challenge_method", "S256");
    res.set("Cache-Control", "no-store, private");
    res.json({ authorizationUrl: authorizationUrl.toString() });
  }),
);

router.get(
  "/provider/callback",
  asyncHandler(async (req, res) => {
    res.set("Cache-Control", "no-store, private");
    res.set("Referrer-Policy", "no-referrer");
    res.set("X-Content-Type-Options", "nosniff");
    const query = z
      .object({
        state: z.string().min(32).max(128),
        code: z.string().min(1).max(2048).optional(),
        error: z.string().max(200).optional(),
      })
      .safeParse(req.query);
    if (!query.success) {
      const result = htmlResult(
        "Não foi possível conectar",
        "A resposta de autorização é inválida ou expirou.",
        400,
      );
      res.status(result.status).type("html").send(result.html);
      return;
    }
    const pending = await prisma.mercadoPagoOAuthState.findUnique({
      where: { state: query.data.state },
    });
    if (pending && pending.integration !== "point") {
      const result = htmlResult(
        "Conexão inválida",
        "Esta tentativa de autorização pertence a outra integração Mercado Pago.",
        400,
      );
      res.status(result.status).type("html").send(result.html);
      return;
    }
    if (pending?.completedAt) {
      const result = htmlResult(
        "Conta conectada",
        "A conta Mercado Pago já foi conectada. Volte ao app para carregar os terminais.",
        200,
      );
      res.status(result.status).type("html").send(result.html);
      return;
    }
    if (pending?.consumedAt) {
      const result = htmlResult(
        "Conexão em andamento",
        "A autorização já está sendo processada. Volte ao app e atualize o status da conexão.",
        200,
      );
      res.status(result.status).type("html").send(result.html);
      return;
    }
    if (!pending || pending.expiresAt.getTime() <= Date.now()) {
      if (pending) {
        await prisma.mercadoPagoOAuthState.deleteMany({
          where: { id: pending.id, integration: "point" },
        });
      }
      const result = htmlResult(
        "Conexão expirada",
        "Inicie novamente a conexão da conta Mercado Pago pelo app.",
        400,
      );
      res.status(result.status).type("html").send(result.html);
      return;
    }
    const consumed = await prisma.mercadoPagoOAuthState.updateMany({
      where: {
        id: pending.id,
        integration: "point",
        consumedAt: null,
        expiresAt: { gt: new Date() },
      },
      data: { consumedAt: new Date() },
    });
    if (consumed.count !== 1) {
      const latest = await prisma.mercadoPagoOAuthState.findUnique({
        where: { state: query.data.state },
      });
      const result = htmlResult(
        latest?.completedAt ? "Conta conectada" : "Conexão em andamento",
        latest?.completedAt
          ? "A conta Mercado Pago já foi conectada. Volte ao app para carregar os terminais."
          : "A autorização já está sendo processada. Volte ao app e atualize o status da conexão.",
        200,
      );
      res.status(result.status).type("html").send(result.html);
      return;
    }
    if (query.data.error || !query.data.code) {
      const result = htmlResult(
        "Conexão não concluída",
        "A autorização não foi concedida. Você pode tentar novamente pelo app.",
        400,
      );
      res.status(result.status).type("html").send(result.html);
      return;
    }
    if (!isConfigured()) {
      const result = htmlResult(
        "Conexão indisponível",
        "O ambiente Mercado Pago não está configurado no servidor.",
        503,
      );
      res.status(result.status).type("html").send(result.html);
      return;
    }

    const verifier = decryptMercadoPagoSecret<{ verifier: string }>(
      pending.codeVerifierEncrypted,
    ).verifier;
    const tokenResponse = await fetch(`${mercadoPagoApi}/oauth/token`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        grant_type: "authorization_code",
        client_id: config.mercadoPagoPointClientId,
        client_secret: config.mercadoPagoPointClientSecret,
        code: query.data.code,
        redirect_uri: config.mercadoPagoPointRedirectUri,
        code_verifier: verifier,
        ...(config.mercadoPagoPointEnvironment === "sandbox"
          ? { test_token: true }
          : {}),
      }),
      signal: AbortSignal.timeout(15_000),
    });
    if (!tokenResponse.ok) {
      logger.warn("Mercado Pago OAuth token exchange rejected", {
        status: tokenResponse.status,
        providerId: pending.providerId,
      });
      const result = htmlResult(
        "Não foi possível conectar",
        "O Mercado Pago não concluiu a autorização. Inicie uma nova tentativa pelo app.",
        502,
      );
      res.status(result.status).type("html").send(result.html);
      return;
    }
    const parsedTokens = tokenResponseSchema.safeParse(
      await tokenResponse.json(),
    );
    if (
      !parsedTokens.success ||
      parsedTokens.data.user_id === undefined
    ) {
      logger.error("Mercado Pago OAuth returned an invalid token response", {
        providerId: pending.providerId,
      });
      const result = htmlResult(
        "Não foi possível conectar",
        "O Mercado Pago retornou uma resposta inválida. Tente novamente mais tarde.",
        502,
      );
      res.status(result.status).type("html").send(result.html);
      return;
    }

    if (await hasPendingStandalonePointCharge(pending.providerId)) {
      const result = htmlResult(
        "Cobrança ainda pendente",
        "Finalize ou cancele a cobrança avulsa antes de trocar a conta Mercado Pago.",
        409,
      );
      res.status(result.status).type("html").send(result.html);
      return;
    }

    const connectedAt = new Date();
    const credentials: MercadoPagoCredentials = {
      accessToken: parsedTokens.data.access_token,
      refreshToken: parsedTokens.data.refresh_token,
      publicKey: parsedTokens.data.public_key,
      expiresAt: new Date(
        connectedAt.getTime() + parsedTokens.data.expires_in * 1000,
      ).toISOString(),
    };
    try {
      await prisma.provider.update({
        where: { id: pending.providerId },
        data: {
          mercadoPagoPointAccountId: String(parsedTokens.data.user_id),
          mercadoPagoPointCredentialsEncrypted:
            encryptMercadoPagoSecret(credentials),
          mercadoPagoPointConnectedAt: connectedAt,
          mercadoPagoPointDeviceId: null,
        },
      });
      await prisma.mercadoPagoOAuthState.update({
        where: { id: pending.id },
        data: { completedAt: new Date() },
      });
    } catch (error) {
      if (isUniqueConstraintError(error)) {
        const result = htmlResult(
          "Conta já conectada",
          "Esta conta Mercado Pago já está vinculada a outro perfil de motorista.",
          409,
        );
        res.status(result.status).type("html").send(result.html);
        return;
      }
      logger.error("Mercado Pago OAuth provider account could not be saved", {
        providerId: pending.providerId,
        error: error instanceof Error ? error.name : "unknown",
      });
      throw error;
    }
    res.redirect(303, "flowai:///provider/profile?mercadopago=connected");
  }),
);

router.get(
  "/provider/devices",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    let connection: Awaited<ReturnType<typeof accessTokenForPointProvider>>;
    try {
      connection = await accessTokenForPointProvider(provider.id);
    } catch (error) {
      if (error instanceof Error && error.message === "MERCADOPAGO_PROVIDER_NOT_CONNECTED") {
        res.status(409).json({
          code: "MERCADOPAGO_PROVIDER_NOT_CONNECTED",
          error: "Conecte sua conta Mercado Pago antes de listar os terminais.",
        });
        return;
      }
      throw error;
    }
    const response = await fetch(
      `${mercadoPagoApi}/point/integration-api/devices`,
      {
        headers: {
          Authorization: ["Bearer", connection.accessToken].join(" "),
        },
        signal: AbortSignal.timeout(15_000),
      },
    );
    if (!response.ok) {
      const diagnostic = await readMercadoPagoError(response);
      const requestId = response.headers.get("x-request-id");
      logger.warn("Mercado Pago Point device list failed", {
        status: response.status,
        providerId: provider.id,
        requestId:
          requestId && /^[A-Za-z0-9._-]{1,120}$/.test(requestId)
            ? requestId
            : undefined,
        responseBody: diagnostic.body,
      });
      res.status(502).json({
        code: "POINT_DEVICE_LIST_FAILED",
        error:
          `Não foi possível listar os terminais Point (HTTP ${response.status}).` +
          diagnostic.summary,
        mercadoPago: {
          status: response.status,
          requestId:
            requestId && /^[A-Za-z0-9._-]{1,120}$/.test(requestId)
              ? requestId
              : null,
          response: diagnostic.body,
        },
      });
      return;
    }
    const result = z
      .object({
        devices: z.array(
          z.object({
            id: z.string().min(1),
            operating_mode: z.string().optional(),
            store_id: z.union([z.string(), z.number()]).nullable().optional(),
            external_pos_id: z.string().nullable().optional(),
          }),
        ),
      })
      .safeParse(await response.json());
    if (!result.success) {
      logger.error("Mercado Pago Point device response invalid", {
        providerId: provider.id,
      });
      res.status(502).json({ error: "O Mercado Pago retornou uma lista de terminais inválida" });
      return;
    }
    res.set("Cache-Control", "no-store, private");
    res.json({
      devices: result.data.devices.map((device) => ({
        id: device.id,
        operatingMode: device.operating_mode ?? null,
        storeId: device.store_id == null ? null : String(device.store_id),
        externalPosId: device.external_pos_id ?? null,
      })),
      selectedDeviceId: connection.provider.mercadoPagoPointDeviceId,
    });
  }),
);

router.post(
  "/provider/device/selection",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const body = z
      .object({ deviceId: z.string().min(1).max(200) })
      .safeParse(req.body);
    if (!body.success) {
      res.status(400).json({ error: "Selecione um terminal Point válido." });
      return;
    }
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true, mercadoPagoPointDeviceId: true },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    let connection: Awaited<ReturnType<typeof accessTokenForPointProvider>>;
    try {
      connection = await accessTokenForPointProvider(provider.id);
    } catch (error) {
      if (error instanceof Error && error.message === "MERCADOPAGO_PROVIDER_NOT_CONNECTED") {
        res.status(409).json({
          code: "MERCADOPAGO_PROVIDER_NOT_CONNECTED",
          error: "Conecte sua conta Mercado Pago antes de selecionar o terminal.",
        });
        return;
      }
      throw error;
    }
    const devicesResponse = await fetch(
      `${mercadoPagoApi}/point/integration-api/devices`,
      {
        headers: {
          Authorization: ["Bearer", connection.accessToken].join(" "),
        },
        signal: AbortSignal.timeout(15_000),
      },
    );
    if (!devicesResponse.ok) {
      logger.warn("Mercado Pago Point device selection check failed", {
        status: devicesResponse.status,
        providerId: provider.id,
      });
      res.status(502).json({ error: "Não foi possível validar o terminal Point" });
      return;
    }
    const listedDevices = z
      .object({ devices: z.array(z.object({ id: z.string().min(1) })) })
      .safeParse(await devicesResponse.json());
    if (!listedDevices.success) {
      res.status(502).json({
        error: "O Mercado Pago retornou uma lista de terminais inválida",
      });
      return;
    }
    if (!listedDevices.data.devices.some((device) => device.id === body.data.deviceId)) {
      res.status(403).json({
        code: "POINT_DEVICE_NOT_OWNED",
        error: "O terminal selecionado não pertence à conta Mercado Pago conectada.",
      });
      return;
    }

    if (provider.mercadoPagoPointDeviceId !== body.data.deviceId) {
      if (await hasPendingStandalonePointCharge(provider.id)) {
        res.status(409).json({
          code: "POINT_CHARGE_ALREADY_PENDING",
          error: "Cancele ou finalize a cobrança avulsa antes de trocar a maquininha.",
        });
        return;
      }
      const activeTrip = await prisma.serviceRequest.findFirst({
        where: {
          status: { in: ["ACCEPTED", "MISSED_PICKUP", "ARRIVED", "IN_PROGRESS"] },
          OR: [
            { providerId: provider.id },
            {
              offers: {
                some: { providerId: req.auth!.userId, status: "ACCEPTED" },
              },
            },
          ],
        },
        select: { id: true, status: true },
      });
      if (activeTrip) {
        res.status(409).json({
          error: "Finalize o atendimento antes de trocar a maquininha Point.",
        });
        return;
      }
      const pendingRide = await prisma.serviceRequest.findFirst({
        where: {
          providerId: provider.id,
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
      if (pendingRide) {
        res.status(409).json({
          error: "Finalize o pagamento Point pendente antes de trocar a maquininha.",
        });
        return;
      }
      await prisma.provider.updateMany({
        where: { id: provider.id, available: true },
        data: { available: false },
      });
    }
    await prisma.provider.update({
      where: { id: provider.id },
      data: { mercadoPagoPointDeviceId: body.data.deviceId },
    });
    res.set("Cache-Control", "no-store, private");
    res.json({ deviceId: body.data.deviceId });
  }),
);

router.post(
  "/provider/device",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const body = z
      .object({
        deviceId: z.string().min(1).max(200),
        consent: z.literal(true),
      })
      .safeParse(req.body);
    if (!body.success) {
      res.status(400).json({
        code: "POINT_DEVICE_CONSENT_REQUIRED",
        error: "Selecione o terminal e confirme a ativação do modo PDV.",
      });
      return;
    }
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    if (await hasPendingStandalonePointCharge(provider.id)) {
      res.status(409).json({
        code: "POINT_CHARGE_ALREADY_PENDING",
        error: "Cancele ou finalize a cobrança avulsa antes de alterar o modo PDV.",
      });
      return;
    }
    let connection: Awaited<ReturnType<typeof accessTokenForPointProvider>>;
    try {
      connection = await accessTokenForPointProvider(provider.id);
    } catch (error) {
      if (error instanceof Error && error.message === "MERCADOPAGO_PROVIDER_NOT_CONNECTED") {
        res.status(409).json({
          code: "MERCADOPAGO_PROVIDER_NOT_CONNECTED",
          error: "Conecte sua conta Mercado Pago antes de configurar o terminal.",
        });
        return;
      }
      throw error;
    }
    const devicesResponse = await fetch(
      `${mercadoPagoApi}/point/integration-api/devices`,
      {
        headers: {
          Authorization: ["Bearer", connection.accessToken].join(" "),
        },
        signal: AbortSignal.timeout(15_000),
      },
    );
    if (!devicesResponse.ok) {
      logger.warn("Mercado Pago Point device ownership check failed", {
        status: devicesResponse.status,
        providerId: provider.id,
      });
      res.status(502).json({ error: "Não foi possível validar o terminal Point" });
      return;
    }
    const listedDevices = z
      .object({
        devices: z.array(z.object({ id: z.string().min(1) })),
      })
      .safeParse(await devicesResponse.json());
    if (!listedDevices.success) {
      res.status(502).json({ error: "O Mercado Pago retornou uma lista de terminais inválida" });
      return;
    }
    if (!listedDevices.data.devices.some((device) => device.id === body.data.deviceId)) {
      res.status(403).json({
        code: "POINT_DEVICE_NOT_OWNED",
        error: "O terminal selecionado não pertence à conta Mercado Pago conectada.",
      });
      return;
    }

    const activation = await fetch(
      `${mercadoPagoApi}/point/integration-api/devices/${encodeURIComponent(body.data.deviceId)}`,
      {
        method: "PATCH",
        headers: {
          Authorization: ["Bearer", connection.accessToken].join(" "),
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ operating_mode: "PDV" }),
        signal: AbortSignal.timeout(15_000),
      },
    );
    const activationResult = z
      .object({ operating_mode: z.string() })
      .safeParse(activation.ok ? await activation.json() : null);
    if (!activation.ok) {
      const diagnostic = await readMercadoPagoError(activation);
      const requestId = activation.headers.get("x-request-id");
      logger.warn("Mercado Pago Point device activation failed", {
        status: activation.status,
        providerId: provider.id,
        deviceId: body.data.deviceId,
        requestId:
          requestId && /^[A-Za-z0-9._-]{1,120}$/.test(requestId)
            ? requestId
            : undefined,
        responseBody: diagnostic.body,
      });
      res.status(502).json({
        code: "POINT_DEVICE_ACTIVATION_FAILED",
        error:
          `O Mercado Pago recusou a ativação do modo PDV (HTTP ${activation.status}).` +
          diagnostic.summary,
        mercadoPago: {
          status: activation.status,
          requestId:
            requestId && /^[A-Za-z0-9._-]{1,120}$/.test(requestId)
              ? requestId
              : null,
          response: diagnostic.body,
        },
      });
      return;
    }
    if (!activation.ok || !activationResult.success || activationResult.data.operating_mode !== "PDV") {
      logger.warn("Mercado Pago Point device activation failed", {
        status: activation.status,
        providerId: provider.id,
        deviceId: body.data.deviceId,
      });
      res.status(502).json({
        error: "O Mercado Pago não confirmou a ativação do modo PDV.",
      });
      return;
    }
    await prisma.provider.update({
      where: { id: provider.id },
      data: { mercadoPagoPointDeviceId: body.data.deviceId },
    });
    res.set("Cache-Control", "no-store, private");
    res.json({
      deviceId: body.data.deviceId,
      operatingMode: activationResult.data.operating_mode,
      restartMayBeRequired: true,
    });
  }),
);

router.post(
  "/provider/device/deactivate",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true, mercadoPagoPointDeviceId: true },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    if (await hasPendingStandalonePointCharge(provider.id)) {
      res.status(409).json({
        code: "POINT_CHARGE_ALREADY_PENDING",
        error: "Cancele ou finalize a cobrança avulsa antes de desativar o PDV.",
      });
      return;
    }
    if (!provider.mercadoPagoPointDeviceId) {
      res.status(409).json({
        code: "POINT_TERMINAL_NOT_CONFIGURED",
        error: "Selecione uma maquininha Point antes de desativar o PDV.",
      });
      return;
    }
    let connection: Awaited<ReturnType<typeof accessTokenForPointProvider>>;
    try {
      connection = await accessTokenForPointProvider(provider.id);
    } catch (error) {
      if (error instanceof Error && error.message === "MERCADOPAGO_PROVIDER_NOT_CONNECTED") {
        res.status(409).json({
          code: "MERCADOPAGO_PROVIDER_NOT_CONNECTED",
          error: "Conecte sua conta Mercado Pago antes de desativar o PDV.",
        });
        return;
      }
      throw error;
    }
    const devicesResponse = await fetch(
      `${mercadoPagoApi}/point/integration-api/devices`,
      {
        headers: {
          Authorization: ["Bearer", connection.accessToken].join(" "),
        },
        signal: AbortSignal.timeout(15_000),
      },
    );
    if (!devicesResponse.ok) {
      logger.warn("Mercado Pago Point device deactivation check failed", {
        status: devicesResponse.status,
        providerId: provider.id,
      });
      res.status(502).json({ error: "Não foi possível validar o terminal Point" });
      return;
    }
    const listedDevices = z
      .object({ devices: z.array(z.object({ id: z.string().min(1) })) })
      .safeParse(await devicesResponse.json());
    if (!listedDevices.success) {
      res.status(502).json({
        error: "O Mercado Pago retornou uma lista de terminais inválida",
      });
      return;
    }
    if (!listedDevices.data.devices.some((device) => device.id === provider.mercadoPagoPointDeviceId)) {
      res.status(409).json({
        code: "POINT_DEVICE_NOT_AVAILABLE",
        error: "A maquininha selecionada não está vinculada à conta Mercado Pago.",
      });
      return;
    }
    const activeTrip = await prisma.serviceRequest.findFirst({
      where: {
        status: { in: ["ACCEPTED", "MISSED_PICKUP", "ARRIVED", "IN_PROGRESS"] },
        OR: [
          { providerId: provider.id },
          {
            offers: {
              some: { providerId: req.auth!.userId, status: "ACCEPTED" },
            },
          },
        ],
      },
      select: { id: true, status: true },
    });
    if (activeTrip) {
      res.status(409).json({
        error: "Você está em atendimento. Finalize a corrida antes de desativar o PDV.",
      });
      return;
    }
    const pendingRide = await prisma.serviceRequest.findFirst({
      where: {
        providerId: provider.id,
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
    if (pendingRide) {
      res.status(409).json({
        error: "Finalize o pagamento Point pendente antes de desativar o PDV.",
      });
      return;
    }

    await prisma.provider.updateMany({
      where: { id: provider.id, available: true },
      data: { available: false },
    });
    const deactivation = await fetch(
      `${mercadoPagoApi}/point/integration-api/devices/${encodeURIComponent(provider.mercadoPagoPointDeviceId)}`,
      {
        method: "PATCH",
        headers: {
          Authorization: ["Bearer", connection.accessToken].join(" "),
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ operating_mode: "STANDALONE" }),
        signal: AbortSignal.timeout(15_000),
      },
    );
    const deactivationResult = z
      .object({ operating_mode: z.string() })
      .safeParse(deactivation.ok ? await deactivation.json() : null);
    if (!deactivation.ok) {
      const diagnostic = await readMercadoPagoError(deactivation);
      const requestId = deactivation.headers.get("x-request-id");
      logger.warn("Mercado Pago Point device deactivation failed", {
        status: deactivation.status,
        providerId: provider.id,
        deviceId: provider.mercadoPagoPointDeviceId,
        requestId:
          requestId && /^[A-Za-z0-9._-]{1,120}$/.test(requestId)
            ? requestId
            : undefined,
        responseBody: diagnostic.body,
      });
      res.status(502).json({
        code: "POINT_DEVICE_DEACTIVATION_FAILED",
        error:
          `Você ficou offline, mas o Mercado Pago recusou a mudança para modo STANDALONE (HTTP ${deactivation.status}).` +
          diagnostic.summary,
        mercadoPago: {
          status: deactivation.status,
          requestId:
            requestId && /^[A-Za-z0-9._-]{1,120}$/.test(requestId)
              ? requestId
              : null,
          response: diagnostic.body,
        },
      });
      return;
    }
    if (
      !deactivation.ok ||
      !deactivationResult.success ||
      deactivationResult.data.operating_mode !== "STANDALONE"
    ) {
      logger.warn("Mercado Pago Point device deactivation failed", {
        status: deactivation.status,
        providerId: provider.id,
        deviceId: provider.mercadoPagoPointDeviceId,
      });
      res.status(502).json({
        error:
          "Você ficou offline, mas o Mercado Pago não confirmou o modo STANDALONE da maquininha. Atualize e tente novamente.",
      });
      return;
    }
    res.set("Cache-Control", "no-store, private");
    res.json({
      deviceId: provider.mercadoPagoPointDeviceId,
      operatingMode: deactivationResult.data.operating_mode,
      available: false,
      restartMayBeRequired: true,
    });
  }),
);

router.post(
  "/provider/charges",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const body = z
      .object({
        amountCents: z.number().int().positive().max(10_000_000),
        description: z.string().trim().max(250).optional(),
      })
      .safeParse(req.body);
    if (!body.success || !isValidStandalonePointChargeAmount(body.data.amountCents)) {
      res.status(400).json({
        code: "POINT_CHARGE_INVALID",
        error: "Informe um valor entre R$ 0,01 e R$ 100.000,00.",
      });
      return;
    }
    const requestedKey = req.header("Idempotency-Key")?.trim();
    if (!requestedKey || !/^[A-Za-z0-9._:-]{8,100}$/.test(requestedKey)) {
      res.status(400).json({
        code: "POINT_CHARGE_IDEMPOTENCY_KEY_REQUIRED",
        error: "Não foi possível identificar esta cobrança. Tente novamente.",
      });
      return;
    }

    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: {
        id: true,
        mercadoPagoPointDeviceId: true,
      },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }

    const idempotencyKey = `${provider.id}:${requestedKey}`;
    const amount = body.data.amountCents / 100;
    const description = body.data.description || null;
    let charge = await prisma.pointCharge.findUnique({
      where: { idempotencyKey },
      select: {
        id: true,
        providerId: true,
        amount: true,
        description: true,
        status: true,
        externalId: true,
        providerPayload: true,
        paidAt: true,
        canceledAt: true,
        createdAt: true,
      },
    });
    if (
      charge &&
      (charge.providerId !== provider.id ||
        Number(charge.amount) !== amount ||
        charge.description !== description)
    ) {
      res.status(409).json({
        code: "POINT_CHARGE_IDEMPOTENCY_KEY_REUSED",
        error: "Esta cobrança já foi enviada com outros dados.",
      });
      return;
    }
    if (charge?.externalId) {
      const synced =
        charge.status === "PAID" ||
        charge.status === "REFUNDED" ||
        (charge.status === "FAILED" &&
          !isUnconfirmedCanceledPointCharge(charge))
          ? standalonePointChargeResponse(charge)
          : await releaseUnloadedStandalonePointCharge(charge);
      res.set("Cache-Control", "no-store, private");
      res.json(synced);
      return;
    }

    const activeCharge = await prisma.pointCharge.findFirst({
      where: { providerId: provider.id, status: "PENDING" },
      orderBy: { createdAt: "desc" },
      select: {
        id: true,
        providerId: true,
        amount: true,
        description: true,
        status: true,
        externalId: true,
        providerPayload: true,
        paidAt: true,
        canceledAt: true,
        createdAt: true,
      },
    });
    if (activeCharge && activeCharge.id !== charge?.id) {
      const activeStatus = activeCharge.externalId
        ? (
            await releaseUnloadedStandalonePointCharge(activeCharge)
          ).status
        : "PENDING";
      if (activeStatus === "PENDING") {
        res.status(409).json({
          code: "POINT_CHARGE_ALREADY_PENDING",
          error: "Já existe uma cobrança aguardando pagamento na maquininha.",
        });
        return;
      }
    }

    let connection: Awaited<ReturnType<typeof accessTokenForPointProvider>>;
    try {
      connection = await accessTokenForPointProvider(provider.id);
    } catch (error) {
      if (
        error instanceof Error &&
        error.message === "MERCADOPAGO_PROVIDER_NOT_CONNECTED"
      ) {
        res.status(409).json({
          code: "POINT_TERMINAL_NOT_CONFIGURED",
          error: "Conecte sua conta Mercado Pago antes de cobrar na maquininha.",
        });
        return;
      }
      throw error;
    }
    const terminalId = connection.provider.mercadoPagoPointDeviceId;
    if (!terminalId || terminalId !== provider.mercadoPagoPointDeviceId) {
      res.status(409).json({
        code: "POINT_TERMINAL_NOT_CONFIGURED",
        error: "Selecione uma maquininha Point no perfil antes de cobrar.",
      });
      return;
    }

    const devicesResponse = await fetch(
      `${mercadoPagoApi}/point/integration-api/devices`,
      {
        headers: { Authorization: `Bearer ${connection.accessToken}` },
        signal: AbortSignal.timeout(15_000),
      },
    );
    if (!devicesResponse.ok) {
      logger.warn("Mercado Pago Point terminal validation failed before standalone charge", {
        status: devicesResponse.status,
        providerId: provider.id,
      });
      res.status(502).json({
        code: "POINT_TERMINAL_VALIDATION_FAILED",
        error: "Não foi possível validar a maquininha Point. Atualize a conexão e tente novamente.",
      });
      return;
    }
    const devices = z
      .object({
        devices: z.array(
          z.object({
            id: z.string().min(1),
            operating_mode: z.string().optional(),
          }),
        ),
      })
      .safeParse(await devicesResponse.json());
    if (!devices.success) {
      logger.error("Mercado Pago Point terminal validation response invalid", {
        providerId: provider.id,
      });
      res.status(502).json({
        code: "POINT_TERMINAL_VALIDATION_FAILED",
        error: "O Mercado Pago retornou um estado inválido para a maquininha.",
      });
      return;
    }
    const selectedDevice = devices.data.devices.find(
      (device) => device.id === terminalId,
    );
    if (!selectedDevice) {
      res.status(409).json({
        code: "POINT_TERMINAL_NOT_AVAILABLE",
        error: "A maquininha selecionada não está mais vinculada a esta conta.",
      });
      return;
    }
    if (selectedDevice.operating_mode !== "PDV") {
      res.status(409).json({
        code: "POINT_TERMINAL_NOT_READY",
        error: "Ative o modo PDV e reinicie a maquininha antes de cobrar.",
      });
      return;
    }

    let created = false;
    if (!charge) {
      try {
        charge = await prisma.pointCharge.create({
          data: {
            providerId: provider.id,
            amount,
            description,
            idempotencyKey,
          },
          select: {
            id: true,
            providerId: true,
            amount: true,
            description: true,
            status: true,
            externalId: true,
            providerPayload: true,
            paidAt: true,
            canceledAt: true,
            createdAt: true,
          },
        });
        created = true;
      } catch (error) {
        if (!isUniqueConstraintError(error)) throw error;
        charge = await prisma.pointCharge.findUnique({
          where: { idempotencyKey },
          select: {
            id: true,
            providerId: true,
            amount: true,
            description: true,
            status: true,
            externalId: true,
            providerPayload: true,
            paidAt: true,
            canceledAt: true,
            createdAt: true,
          },
        });
        if (
          !charge ||
          charge.providerId !== provider.id ||
          Number(charge.amount) !== amount ||
          charge.description !== description
        ) {
          res.status(409).json({
            code: "POINT_CHARGE_ALREADY_PENDING",
            error: "Já existe outra cobrança aguardando pagamento.",
          });
          return;
        }
      }
    }
    if (!charge) {
      throw new Error("POINT_CHARGE_PERSISTENCE_FAILED");
    }
    const retryCount = standalonePointChargeRetryCount(
      charge.providerPayload,
    );

    const response = await fetch(`${mercadoPagoApi}/v1/orders`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${connection.accessToken}`,
        "Content-Type": "application/json",
        "X-Idempotency-Key": createHash("sha256")
          .update(`${provider.id}:standalone:${charge.id}:${retryCount}`)
          .digest("hex"),
      },
      body: JSON.stringify(
        buildStandalonePointOrderPayload({
          chargeId: charge.id,
          amountCents: body.data.amountCents,
          terminalId,
          description: description ?? undefined,
        }),
      ),
      signal: AbortSignal.timeout(20_000),
    });
    if (!response.ok) {
      const diagnostic = await readMercadoPagoError(response);
      const requestId = response.headers.get("x-request-id");
      logger.warn("Mercado Pago standalone Point order creation rejected", {
        status: response.status,
        requestId:
          requestId && /^[A-Za-z0-9._-]{1,120}$/.test(requestId)
            ? requestId
            : null,
        responseBody: diagnostic.body,
        providerId: provider.id,
        chargeId: charge.id,
      });
      if (response.status >= 400 && response.status < 500) {
        const failed = await prisma.pointCharge.update({
          where: { id: charge.id },
          data: {
            status: "FAILED",
            providerPayload: {
              provider: "mercadopago_point",
              error: `http_${response.status}`,
              response: diagnostic.body,
              retryCount: retryCount + 1,
            },
          },
          select: {
            id: true,
            providerId: true,
            amount: true,
            description: true,
            status: true,
            externalId: true,
            providerPayload: true,
            paidAt: true,
            canceledAt: true,
            createdAt: true,
          },
        });
        res.status(502).json({
          code: "POINT_CHARGE_REJECTED",
          error: "O Mercado Pago recusou a cobrança na maquininha.",
          charge: standalonePointChargeResponse(failed),
        });
        return;
      }
      res.status(502).json({
        code: "POINT_CHARGE_RESULT_UNCERTAIN",
        error: "Não foi possível confirmar a cobrança. Tente novamente; a mesma cobrança será consultada.",
        chargeId: charge.id,
      });
      return;
    }
    const order = parsePointOrder(await response.json());
    if (!order) {
      logger.error("Mercado Pago standalone Point order response invalid", {
        providerId: provider.id,
        chargeId: charge.id,
      });
      res.status(502).json({
        code: "POINT_CHARGE_RESULT_UNCERTAIN",
        error: "O Mercado Pago retornou uma resposta inválida. Tente novamente.",
        chargeId: charge.id,
      });
      return;
    }
    charge = await prisma.pointCharge.update({
      where: { id: charge.id },
      data: { externalId: order.id },
      select: {
        id: true,
        providerId: true,
        amount: true,
        description: true,
        status: true,
        externalId: true,
        providerPayload: true,
        paidAt: true,
        canceledAt: true,
        createdAt: true,
      },
    });
    const synced = await applyVerifiedStandalonePointOrder(charge, order);
    res.set("Cache-Control", "no-store, private");
    res.status(created ? 201 : 200).json(synced);
  }),
);

router.get(
  "/provider/charges",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    const charges = await prisma.pointCharge.findMany({
      where: { providerId: provider.id },
      orderBy: { createdAt: "desc" },
      take: 50,
      select: {
        id: true,
        providerId: true,
        amount: true,
        description: true,
        status: true,
        externalId: true,
        providerPayload: true,
        paidAt: true,
        canceledAt: true,
        createdAt: true,
      },
    });
    const responseCharges = charges.map(standalonePointChargeResponse);
    let statusSyncError = false;
    const pendingIndex = charges.findIndex(
      (charge) =>
        charge.externalId &&
        (charge.status === "PENDING" ||
          isUnconfirmedCanceledPointCharge(charge)),
    );
    if (pendingIndex >= 0) {
      try {
        responseCharges[pendingIndex] = await releaseUnloadedStandalonePointCharge(
          charges[pendingIndex]!,
        );
      } catch (error) {
        logger.warn("Standalone Point charge history reconciliation failed", {
          providerId: provider.id,
          chargeId: charges[pendingIndex]!.id,
          reason: error instanceof Error ? error.message : "unknown_error",
        });
        statusSyncError = true;
      }
    }
    res.set("Cache-Control", "no-store, private");
    res.json({ charges: responseCharges, statusSyncError });
  }),
);

router.get(
  "/provider/charges/:chargeId",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    const charge = await prisma.pointCharge.findFirst({
      where: { id: req.params.chargeId, providerId: provider.id },
      select: {
        id: true,
        providerId: true,
        amount: true,
        description: true,
        status: true,
        externalId: true,
        providerPayload: true,
        paidAt: true,
        canceledAt: true,
        createdAt: true,
      },
    });
    if (!charge) {
      res.status(404).json({ error: "Cobrança avulsa não encontrada" });
      return;
    }
    const result =
      charge.externalId &&
      (charge.status === "PENDING" ||
        isUnconfirmedCanceledPointCharge(charge))
        ? await releaseUnloadedStandalonePointCharge(charge)
        : standalonePointChargeResponse(charge);
    res.set("Cache-Control", "no-store, private");
    res.json(result);
  }),
);

router.post(
  "/provider/charges/:chargeId/cancel",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    const charge = await prisma.pointCharge.findFirst({
      where: { id: req.params.chargeId, providerId: provider.id },
      select: {
        id: true,
        providerId: true,
        amount: true,
        description: true,
        status: true,
        externalId: true,
        providerPayload: true,
        paidAt: true,
        canceledAt: true,
        createdAt: true,
      },
    });
    if (!charge) {
      res.status(404).json({ error: "Cobrança avulsa não encontrada" });
      return;
    }
    if (charge.status !== "PENDING") {
      res.set("Cache-Control", "no-store, private");
      res.json(standalonePointChargeResponse(charge));
      return;
    }
    if (!charge.externalId) {
      res.status(409).json({
        code: "POINT_CHARGE_RESULT_UNCERTAIN",
        error: "A cobrança ainda está sendo confirmada. Tente atualizar o status antes de cancelar.",
      });
      return;
    }

    let current = await refreshStandalonePointCharge(charge);
    if (current.status !== "PENDING") {
      res.status(409).json({
        code: "POINT_CHARGE_NOT_PENDING",
        error: "Esta cobrança não está mais aguardando pagamento.",
        charge: current,
      });
      return;
    }
    const { accessToken } = await accessTokenForPointProvider(provider.id);
    const previousPayload =
      typeof charge.providerPayload === "object" &&
      charge.providerPayload !== null &&
      !Array.isArray(charge.providerPayload)
        ? (charge.providerPayload as Record<string, unknown>)
        : {};
    const cancellationPayload = {
      ...previousPayload,
      provider: "mercadopago_point",
      orderId: charge.externalId,
      cancellationRequested: true,
    };
    const markedForCancellation = await prisma.pointCharge.updateMany({
      where: { id: charge.id, status: "PENDING" },
      data: { providerPayload: cancellationPayload },
    });
    if (markedForCancellation.count !== 1) {
      const latest = await prisma.pointCharge.findFirst({
        where: { id: charge.id, providerId: provider.id },
        select: {
          id: true,
          providerId: true,
          amount: true,
          description: true,
          status: true,
          externalId: true,
          paidAt: true,
          canceledAt: true,
          createdAt: true,
        },
      });
      if (!latest) {
        throw new Error("POINT_CHARGE_RECONCILIATION_RECORD_NOT_FOUND");
      }
      const latestCharge = standalonePointChargeResponse(latest);
      res.status(409).json({
        code:
          latestCharge.status === "PAID"
            ? "POINT_CHARGE_ALREADY_PAID"
            : "POINT_CHARGE_NOT_PENDING",
        error:
          latestCharge.status === "PAID"
            ? "O pagamento já foi aprovado e não pode ser cancelado."
            : "Esta cobrança não está mais aguardando pagamento.",
        charge: latestCharge,
      });
      return;
    }
    const cancellationCharge = {
      ...charge,
      providerPayload: cancellationPayload,
    };
    const cancelResponse = await fetch(
      `${mercadoPagoApi}/v1/orders/${encodeURIComponent(charge.externalId)}/cancel`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "X-Idempotency-Key": createHash("sha256")
            .update(`${provider.id}:standalone:cancel:${charge.id}`)
            .digest("hex"),
        },
        signal: AbortSignal.timeout(15_000),
      },
    );
    let cancellationDiagnostic:
      | Awaited<ReturnType<typeof readMercadoPagoError>>
      | null = null;
    if (!cancelResponse.ok) {
      cancellationDiagnostic = await readMercadoPagoError(cancelResponse);
      logger.warn("Mercado Pago standalone Point order cancellation uncertain", {
        status: cancelResponse.status,
        responseBody: cancellationDiagnostic.body,
        providerId: provider.id,
        chargeId: charge.id,
        orderId: charge.externalId,
      });
    }
    current = await waitForStandalonePointCancellation(cancellationCharge);
    if (current.canceledAt == null) {
      if (current.status === "FAILED") {
        res.set("Cache-Control", "no-store, private");
        res.json(current);
        return;
      }
      if (
        current.status === "PENDING" &&
        cancelResponse.status === 409 &&
        cancellationDiagnostic?.body.includes("cannot_cancel_order")
      ) {
        res.status(409).json({
          code: "POINT_CHARGE_CANNOT_CANCEL_AT_TERMINAL",
          error:
            "A cobrança já chegou à maquininha e não pode ser cancelada nesta etapa. Ela expira em até 5 minutos desde a criação; o app continuará atualizando o status.",
          charge: current,
        });
        return;
      }
      res.status(current.status === "PAID" ? 409 : 502).json({
        code:
          current.status === "PAID"
            ? "POINT_CHARGE_ALREADY_PAID"
            : "POINT_CHARGE_CANCELLATION_UNCONFIRMED",
        error:
          current.status === "PAID"
            ? "O pagamento já foi aprovado e não pode ser cancelado."
            : cancelResponse.ok
            ? "O cancelamento foi solicitado, mas a maquininha ainda não confirmou. Aguarde alguns segundos e atualize o status."
            : "O Mercado Pago não aceitou o cancelamento. Confira a maquininha e tente novamente.",
        charge: current,
      });
      return;
    }
    res.set("Cache-Control", "no-store, private");
    res.json(current);
  }),
);

router.post(
  "/rides/:serviceId/point-order",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const service = await prisma.serviceRequest.findUnique({
      where: { id: req.params.serviceId },
      include: {
        provider: {
          select: providerCredentialSelect,
        },
      },
    });
    if (!service || service.provider?.userId !== req.auth!.userId) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (
      !["ARRIVED", "IN_PROGRESS", "COMPLETED"].includes(service.status) ||
      service.paymentMethod !== "MERCADOPAGO_POINT" ||
      service.paymentStatus === "PAID"
    ) {
      res.status(409).json({
        code: "POINT_PAYMENT_NOT_AVAILABLE",
        error: "A cobrança Point só pode ser iniciada durante ou após a corrida, enquanto ainda não estiver paga.",
      });
      return;
    }
    if (!service.provider.mercadoPagoPointDeviceId) {
      res.status(409).json({
        code: "POINT_TERMINAL_NOT_CONFIGURED",
        error: "Este motorista ainda não configurou um terminal Point em modo PDV.",
      });
      return;
    }
    const amountCents = Math.round(Number(service.finalAmount) * 100);
    if (
      !isValidRidePointAmount(amountCents)
    ) {
      res.status(409).json({
        code: "POINT_MARKETPLACE_FEE_EXCEEDS_AMOUNT",
        error: "O valor da corrida deve ser maior que a comissão de R$ 0,50 da plataforma.",
      });
      return;
    }
    let connection: Awaited<ReturnType<typeof accessTokenForPointProvider>>;
    try {
      connection = await accessTokenForPointProvider(service.provider.id);
    } catch (error) {
      if (error instanceof Error && error.message === "MERCADOPAGO_PROVIDER_NOT_CONNECTED") {
        res.status(409).json({
          code: "POINT_TERMINAL_NOT_CONFIGURED",
          error: "Este motorista ainda não conectou a conta Mercado Pago.",
        });
        return;
      }
      throw error;
    }
    const activeTransaction = await prisma.paymentTransaction.findFirst({
      where: {
        serviceRequestId: service.id,
        method: "MERCADOPAGO_POINT",
        status: { in: ["PENDING", "AUTHORIZED"] },
      },
      select: {
        id: true,
        idempotencyKey: true,
        status: true,
        externalId: true,
      },
      orderBy: { createdAt: "desc" },
    });
    const requestedKey = req.header("Idempotency-Key")?.trim();
    const idempotencyKey =
      requestedKey ||
      activeTransaction?.idempotencyKey ||
      `point:ride:${service.id}:${randomBytes(12).toString("hex")}`;
    if (idempotencyKey.length < 8 || idempotencyKey.length > 100) {
      res.status(400).json({ error: "Idempotency-Key inválida" });
      return;
    }
    let transaction = await prisma.paymentTransaction.findUnique({
      where: { idempotencyKey },
      select: {
        id: true,
        serviceRequestId: true,
        method: true,
        status: true,
        amount: true,
        externalId: true,
      },
    });
    if (
      transaction &&
      (transaction.serviceRequestId !== service.id ||
        transaction.method !== "MERCADOPAGO_POINT" ||
        Math.round(Number(transaction.amount) * 100) !== amountCents)
    ) {
      res.status(409).json({
        code: "POINT_IDEMPOTENCY_KEY_REUSED",
        error: "Esta chave de idempotência já foi usada para outra cobrança.",
      });
      return;
    }
    if (transaction?.externalId) {
      const synced =
        transaction.status === "PAID" ||
        transaction.status === "FAILED" ||
        transaction.status === "REFUNDED"
          ? {
              orderId: transaction.externalId,
              paymentStatus: transaction.status,
            }
          : await refreshPointOrder(service.id, transaction.externalId);
      res.set("Cache-Control", "no-store, private");
      res.json(synced);
      return;
    }
    if (activeTransaction && activeTransaction.idempotencyKey !== idempotencyKey) {
      if (activeTransaction.externalId) {
        const synced = await refreshPointOrder(
          service.id,
          activeTransaction.externalId,
        );
        res.set("Cache-Control", "no-store, private");
        res.json(synced);
      } else {
        res.status(409).json({
          code: "POINT_PAYMENT_PROCESSING",
          error: "Já existe uma cobrança Point desta corrida em processamento.",
        });
      }
      return;
    }

    const terminalId = connection.provider.mercadoPagoPointDeviceId;
    if (!terminalId) {
      res.status(409).json({
        code: "POINT_TERMINAL_NOT_CONFIGURED",
        error: "Configure um terminal Point na sua conta antes de iniciar a cobrança.",
      });
      return;
    }
    const devicesResponse = await fetch(
      `${mercadoPagoApi}/point/integration-api/devices`,
      {
        headers: { Authorization: `Bearer ${connection.accessToken}` },
        signal: AbortSignal.timeout(15_000),
      },
    );
    if (!devicesResponse.ok) {
      logger.warn("Mercado Pago Point terminal validation failed before charge", {
        status: devicesResponse.status,
        providerId: connection.provider.id,
      });
      res.status(502).json({
        code: "POINT_TERMINAL_VALIDATION_FAILED",
        error: "Não foi possível validar a conexão e a maquininha Point. Atualize a conexão e tente novamente.",
      });
      return;
    }
    const availableDevices = z
      .object({
        devices: z.array(
          z.object({
            id: z.string().min(1),
            operating_mode: z.string().optional(),
          }),
        ),
      })
      .safeParse(await devicesResponse.json());
    if (!availableDevices.success) {
      logger.error("Mercado Pago Point terminal validation response invalid", {
        providerId: connection.provider.id,
      });
      res.status(502).json({
        code: "POINT_TERMINAL_VALIDATION_FAILED",
        error: "O Mercado Pago retornou um estado inválido para a maquininha Point.",
      });
      return;
    }
    const selectedDevice = availableDevices.data.devices.find(
      (device) => device.id === terminalId,
    );
    if (!selectedDevice) {
      res.status(409).json({
        code: "POINT_TERMINAL_NOT_AVAILABLE",
        error: "A maquininha configurada não está mais vinculada a esta conta. Selecione novamente o terminal no perfil.",
      });
      return;
    }
    if (selectedDevice.operating_mode !== "PDV") {
      res.status(409).json({
        code: "POINT_TERMINAL_NOT_READY",
        error: "A maquininha não está em modo PDV. Ative o terminal novamente no perfil do motorista.",
      });
      return;
    }

    transaction ??= await prisma.paymentTransaction.create({
      data: {
        serviceRequestId: service.id,
        method: "MERCADOPAGO_POINT",
        status: "PENDING",
        amount: amountCents / 100,
        idempotencyKey,
        providerPayload: { provider: "mercadopago_point", orderStatus: "creating" },
      },
      select: {
        id: true,
        serviceRequestId: true,
        method: true,
        status: true,
        amount: true,
        externalId: true,
      },
    });

    const response = await fetch(`${mercadoPagoApi}/v1/orders`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${connection.accessToken}`,
        "Content-Type": "application/json",
        "X-Idempotency-Key": createHash("sha256")
          .update(`${service.provider.id}:${idempotencyKey}`)
          .digest("hex"),
      },
      body: JSON.stringify(
        buildPointOrderPayload({
          serviceId: service.id,
          category: service.category,
          amountCents,
          terminalId,
          pointTender:
            service.pointTender === "DEBIT" ||
            service.pointTender === "CREDIT"
              ? service.pointTender
              : "PIX",
        }),
      ),
      signal: AbortSignal.timeout(20_000),
    });
    if (!response.ok) {
      logger.warn("Mercado Pago Point order creation rejected", {
        status: response.status,
        serviceId: service.id,
        providerId: service.provider.id,
      });
      if (response.status >= 400 && response.status < 500) {
        await prisma.paymentTransaction.update({
          where: { id: transaction.id },
          data: {
            status: "FAILED",
            providerPayload: {
              provider: "mercadopago_point",
              error: `http_${response.status}`,
            },
          },
        });
        await prisma.serviceRequest.updateMany({
          where: {
            id: service.id,
            paymentMethod: "MERCADOPAGO_POINT",
            paymentStatus: "PENDING",
          },
          data: { paymentStatus: "FAILED" },
        });
        res.status(502).json({ error: "O Mercado Pago recusou a cobrança Point." });
        return;
      }
      res.status(502).json({
        code: "POINT_ORDER_RESULT_UNCERTAIN",
        error: "Não foi possível confirmar a cobrança. Tente novamente; a chave de idempotência será reutilizada.",
      });
      return;
    }
    const order = parsePointOrder(await response.json());
    if (!order) {
      logger.error("Mercado Pago Point order creation response invalid", {
        serviceId: service.id,
        providerId: service.provider.id,
      });
      res.status(502).json({ error: "O Mercado Pago retornou uma ordem Point inválida." });
      return;
    }
    await prisma.paymentTransaction.update({
      where: { id: transaction.id },
      data: {
        externalId: order.id,
        providerPayload: {
          provider: "mercadopago_point",
          orderId: order.id,
          orderStatus: order.status,
        },
      },
    });
    const synced = await refreshPointOrder(service.id, order.id);
    res.set("Cache-Control", "no-store, private");
    res.status(201).json({
      ...synced,
      amount: amountCents / 100,
    });
  }),
);

router.post(
  "/rides/:serviceId/cash-fallback",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const service = await prisma.serviceRequest.findUnique({
      where: { id: req.params.serviceId },
      include: { provider: { select: { id: true, userId: true } } },
    });
    if (!service || service.provider?.userId !== req.auth!.userId) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (
      service.status !== "IN_PROGRESS" ||
      service.paymentMethod !== "MERCADOPAGO_POINT" ||
      !["PENDING", "FAILED", "REFUNDED"].includes(service.paymentStatus)
    ) {
      res.status(409).json({
        code: "POINT_CASH_FALLBACK_UNAVAILABLE",
        error: "O pagamento em dinheiro só pode substituir uma cobrança Point ainda não aprovada.",
      });
      return;
    }
    if (service.pointCashFallbackStatus === "REQUESTED") {
      res.status(202).json({
        serviceId: service.id,
        pointCashFallbackStatus: "REQUESTED",
        alreadyRequested: true,
      });
      return;
    }
    if (service.pointCashFallbackStatus != null) {
      res.status(409).json({
        code: "POINT_CASH_FALLBACK_UNAVAILABLE",
        error: "Esta corrida já teve uma solicitação de troca para dinheiro.",
      });
      return;
    }

    const now = new Date();
    const requested = await prisma.serviceRequest.updateMany({
      where: {
        id: service.id,
        providerId: service.provider.id,
        status: "IN_PROGRESS",
        paymentMethod: "MERCADOPAGO_POINT",
        paymentStatus: { in: ["PENDING", "FAILED", "REFUNDED"] },
        pointCashFallbackStatus: null,
      },
      data: {
        pointCashFallbackStatus: "REQUESTED",
        pointCashFallbackRequestedAt: now,
        pointCashFallbackRespondedAt: null,
      },
    });
    if (requested.count !== 1) {
      res.status(409).json({
        code: "POINT_CASH_FALLBACK_UNAVAILABLE",
        error: "A corrida ou o pagamento mudou. Atualize os dados e tente novamente.",
      });
      return;
    }
    await prisma.auditLog.create({
      data: {
        id: randomUUID(),
        actorId: req.auth!.userId,
        action: "POINT_CASH_FALLBACK_REQUESTED",
        entityType: "ServiceRequest",
        entityId: service.id,
        metadata: { paymentMethod: "MERCADOPAGO_POINT" },
        ip: req.ip,
      },
    });
    liveHub.sendToService(service.id, "service:payment-cash-fallback", {
      serviceId: service.id,
      pointCashFallbackStatus: "REQUESTED",
    });
    liveHub.sendToUser(service.clientId, "service:payment-cash-fallback", {
      serviceId: service.id,
      pointCashFallbackStatus: "REQUESTED",
    });
    res.status(202).json({
      serviceId: service.id,
      pointCashFallbackStatus: "REQUESTED",
    });
  }),
);

router.post(
  "/rides/:serviceId/cash-fallback-response",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const body = z.object({ accept: z.boolean() }).safeParse(req.body);
    if (!body.success) {
      res.status(400).json({ error: "Informe se aceita receber em dinheiro." });
      return;
    }
    const service = await prisma.serviceRequest.findUnique({
      where: { id: req.params.serviceId },
      include: { provider: { select: providerCredentialSelect } },
    });
    if (!service || service.clientId !== req.auth!.userId) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (
      body.data.accept &&
      service.paymentMethod === "CASH" &&
      service.pointCashFallbackStatus === "ACCEPTED"
    ) {
      res.json({
        serviceId: service.id,
        paymentMethod: "CASH",
        paymentStatus: service.paymentStatus,
        pointCashFallbackStatus: "ACCEPTED",
      });
      return;
    }
    if (
      !["IN_PROGRESS", "COMPLETED"].includes(service.status) ||
      service.paymentMethod !== "MERCADOPAGO_POINT"
    ) {
      res.status(409).json({
        code: "POINT_CASH_FALLBACK_UNAVAILABLE",
        error: "Esta solicitação de troca de pagamento não está mais disponível.",
      });
      return;
    }
    if (service.paymentStatus === "PAID") {
      await prisma.serviceRequest.updateMany({
        where: {
          id: service.id,
          pointCashFallbackStatus: "REQUESTED",
          paymentStatus: "PAID",
        },
        data: {
          pointCashFallbackStatus: "BLOCKED",
          pointCashFallbackRespondedAt: new Date(),
        },
      });
      res.status(409).json({
        code: "POINT_PAYMENT_ALREADY_APPROVED",
        error: "A cobrança Point já foi aprovada. Não registre outro pagamento.",
      });
      return;
    }
    if (!body.data.accept) {
      if (service.pointCashFallbackStatus !== "REQUESTED") {
        res.status(409).json({
          code: "POINT_CASH_FALLBACK_UNAVAILABLE",
          error: "Esta solicitação de troca de pagamento não está mais disponível.",
        });
        return;
      }
      const declinedAt = new Date();
      const declined = await prisma.serviceRequest.updateMany({
        where: {
          id: service.id,
          clientId: req.auth!.userId,
          paymentMethod: "MERCADOPAGO_POINT",
          pointCashFallbackStatus: "REQUESTED",
          paymentStatus: { in: ["PENDING", "FAILED", "REFUNDED"] },
        },
        data: {
          pointCashFallbackStatus: "DECLINED",
          pointCashFallbackRespondedAt: declinedAt,
        },
      });
      if (declined.count !== 1) {
        res.status(409).json({
          code: "POINT_CASH_FALLBACK_UNAVAILABLE",
          error: "O estado do pagamento mudou. Atualize a corrida.",
        });
        return;
      }
      await prisma.auditLog.create({
        data: {
          id: randomUUID(),
          actorId: req.auth!.userId,
          action: "POINT_CASH_FALLBACK_DECLINED",
          entityType: "ServiceRequest",
          entityId: service.id,
          metadata: { paymentMethod: "MERCADOPAGO_POINT" },
          ip: req.ip,
        },
      });
      liveHub.sendToService(service.id, "service:payment-cash-fallback", {
        serviceId: service.id,
        pointCashFallbackStatus: "DECLINED",
      });
      if (service.provider) {
        liveHub.sendToUser(service.provider.userId, "service:payment-cash-fallback", {
          serviceId: service.id,
          pointCashFallbackStatus: "DECLINED",
        });
      }
      res.json({
        serviceId: service.id,
        paymentMethod: "MERCADOPAGO_POINT",
        paymentStatus: service.paymentStatus,
        pointCashFallbackStatus: "DECLINED",
      });
      return;
    }

    const now = new Date();
    const staleProcessing =
      service.pointCashFallbackStatus === "PROCESSING" &&
      service.pointCashFallbackRespondedAt instanceof Date &&
      now.getTime() - service.pointCashFallbackRespondedAt.getTime() > 2 * 60_000;
    if (
      service.pointCashFallbackStatus !== "REQUESTED" &&
      !staleProcessing
    ) {
      res.status(409).json({
        code: "POINT_CASH_FALLBACK_UNAVAILABLE",
        error: "A solicitação está sendo processada ou já foi respondida.",
      });
      return;
    }
    if (!["PENDING", "FAILED", "REFUNDED"].includes(service.paymentStatus)) {
      res.status(409).json({
        code: "POINT_CASH_FALLBACK_UNAVAILABLE",
        error: "O estado do pagamento não permite a troca para dinheiro.",
      });
      return;
    }
    if (!service.provider) {
      res.status(409).json({
        code: "POINT_ORDER_STATUS_UNAVAILABLE",
        error: "Não foi possível confirmar a cobrança Point desta corrida.",
      });
      return;
    }
    const amountCents = Math.round(Number(service.finalAmount) * 100);
    if (!isValidRidePointAmount(amountCents)) {
      res.status(409).json({
        code: "POINT_CASH_FALLBACK_AMOUNT_INVALID",
        error: "O valor final da corrida não está disponível para confirmar o pagamento.",
      });
      return;
    }
    const claim = await prisma.serviceRequest.updateMany({
      where: {
        id: service.id,
        clientId: req.auth!.userId,
        paymentMethod: "MERCADOPAGO_POINT",
        paymentStatus: { in: ["PENDING", "FAILED", "REFUNDED"] },
        pointCashFallbackStatus: service.pointCashFallbackStatus,
        ...(staleProcessing
          ? { pointCashFallbackRespondedAt: service.pointCashFallbackRespondedAt }
          : {}),
      },
      data: {
        pointCashFallbackStatus: "PROCESSING",
        pointCashFallbackRespondedAt: now,
      },
    });
    if (claim.count !== 1) {
      res.status(409).json({
        code: "POINT_CASH_FALLBACK_UNAVAILABLE",
        error: "A solicitação está sendo processada ou já foi respondida.",
      });
      return;
    }
    const resetRequest = async () => {
      const reset = await prisma.serviceRequest.updateMany({
        where: {
          id: service.id,
          pointCashFallbackStatus: "PROCESSING",
        },
        data: {
          pointCashFallbackStatus: "REQUESTED",
          pointCashFallbackRespondedAt: null,
        },
      });
      if (reset.count === 1) {
        liveHub.sendToService(service.id, "service:payment-cash-fallback", {
          serviceId: service.id,
          pointCashFallbackStatus: "REQUESTED",
        });
        liveHub.sendToUser(service.provider!.userId, "service:payment-cash-fallback", {
          serviceId: service.id,
          pointCashFallbackStatus: "REQUESTED",
        });
      }
    };

    const pointTransaction = await prisma.paymentTransaction.findFirst({
      where: {
        serviceRequestId: service.id,
        method: "MERCADOPAGO_POINT",
      },
      select: {
        id: true,
        status: true,
        externalId: true,
      },
      orderBy: { createdAt: "desc" },
    });
    const markBlocked = async () => {
      await prisma.serviceRequest.updateMany({
        where: {
          id: service.id,
          pointCashFallbackStatus: "PROCESSING",
        },
        data: {
          pointCashFallbackStatus: "BLOCKED",
          pointCashFallbackRespondedAt: new Date(),
        },
      });
    };

    let confirmedOrderStatus: string | null = null;
    if (pointTransaction?.externalId) {
      let connection: Awaited<ReturnType<typeof accessTokenForPointProvider>>;
      try {
        connection = await accessTokenForPointProvider(service.provider.id);
      } catch (error) {
        await resetRequest();
        if (error instanceof Error && error.message === "MERCADOPAGO_PROVIDER_NOT_CONNECTED") {
          res.status(409).json({
            code: "POINT_ORDER_STATUS_UNAVAILABLE",
            error: "Não foi possível confirmar o estado da cobrança Point. O pagamento em dinheiro não foi registrado.",
          });
          return;
        }
        throw error;
      }

      let current: Response;
      try {
        current = await requestPointOrder(
          connection.accessToken,
          pointTransaction.externalId,
        );
      } catch (error) {
        await resetRequest();
        logger.warn("Mercado Pago Point order status check failed before cash fallback", {
          serviceId: service.id,
          orderId: pointTransaction.externalId,
          error,
        });
        res.status(502).json({
          code: "POINT_ORDER_STATUS_UNAVAILABLE",
          error: "Não foi possível confirmar o estado da cobrança Point. Tente novamente.",
        });
        return;
      }
      if (!current.ok) {
        await resetRequest();
        logger.warn("Mercado Pago Point order status check failed before cash fallback", {
          status: current.status,
          serviceId: service.id,
          orderId: pointTransaction.externalId,
        });
        res.status(502).json({
          code: "POINT_ORDER_STATUS_UNAVAILABLE",
          error: "Não foi possível confirmar o estado da cobrança Point. O pagamento em dinheiro não foi registrado.",
        });
        return;
      }
      let currentOrder: PointOrder | null;
      try {
        currentOrder = parsePointOrder(await current.json());
      } catch {
        currentOrder = null;
      }
      if (
        !currentOrder ||
        currentOrder.external_reference !== service.id ||
        (currentOrder.currency_id && currentOrder.currency_id !== "BRL") ||
        (currentOrder.transactions?.payments?.[0]?.amount !== undefined &&
          amountInCents(currentOrder.transactions.payments[0].amount) !== amountCents)
      ) {
        await resetRequest();
        logger.error("Mercado Pago Point order integrity check failed before cash fallback", {
          serviceId: service.id,
          orderId: pointTransaction.externalId,
        });
        res.status(502).json({
          code: "POINT_ORDER_INTEGRITY_FAILED",
          error: "Não foi possível validar a cobrança Point. O pagamento em dinheiro não foi registrado.",
        });
        return;
      }
      confirmedOrderStatus = currentOrder.status.toLowerCase();
      if (pointOrderPaymentStatus(currentOrder) === "PAID") {
        await markBlocked();
        await applyVerifiedOrder(
          pointTransaction.id,
          service.id,
          currentOrder,
          amountCents,
        );
        res.status(409).json({
          code: "POINT_PAYMENT_ALREADY_APPROVED",
          error: "A cobrança Point já foi aprovada. Não registre outro pagamento.",
        });
        return;
      }

      if (!["canceled", "cancelled", "expired", "failed", "refunded"].includes(confirmedOrderStatus)) {
        let cancelResponse: Response | null = null;
        try {
          cancelResponse = await fetch(
            `${mercadoPagoApi}/v1/orders/${encodeURIComponent(pointTransaction.externalId)}/cancel`,
            {
              method: "POST",
              headers: {
                Authorization: `Bearer ${connection.accessToken}`,
                "X-Idempotency-Key": createHash("sha256")
                  .update(`point-cancel:${service.provider.id}:${pointTransaction.externalId}`)
                  .digest("hex"),
              },
              signal: AbortSignal.timeout(15_000),
            },
          );
        } catch (error) {
          logger.warn("Mercado Pago Point order cancellation was not confirmed", {
            serviceId: service.id,
            orderId: pointTransaction.externalId,
            error,
          });
        }
        if (cancelResponse && !cancelResponse.ok) {
          logger.warn("Mercado Pago Point order cancellation was not confirmed", {
            status: cancelResponse.status,
            serviceId: service.id,
            orderId: pointTransaction.externalId,
          });
        }

        let verificationResponse: Response;
        try {
          verificationResponse = await requestPointOrder(
            connection.accessToken,
            pointTransaction.externalId,
          );
        } catch (error) {
          await resetRequest();
          logger.warn("Mercado Pago Point order verification failed after cancellation", {
            serviceId: service.id,
            orderId: pointTransaction.externalId,
            error,
          });
          res.status(502).json({
            code: "POINT_ORDER_CANCELLATION_UNCONFIRMED",
            error: "O cancelamento da cobrança Point não pôde ser confirmado. Tente novamente.",
          });
          return;
        }
        if (!verificationResponse.ok) {
          await resetRequest();
          res.status(502).json({
            code: "POINT_ORDER_CANCELLATION_UNCONFIRMED",
            error: "O cancelamento da cobrança Point não pôde ser confirmado. O pagamento em dinheiro não foi registrado.",
          });
          return;
        }
        let verifiedOrder: PointOrder | null;
        try {
          verifiedOrder = parsePointOrder(await verificationResponse.json());
        } catch {
          verifiedOrder = null;
        }
        if (
          !verifiedOrder ||
          verifiedOrder.external_reference !== service.id ||
          (verifiedOrder.currency_id && verifiedOrder.currency_id !== "BRL") ||
          (verifiedOrder.transactions?.payments?.[0]?.amount !== undefined &&
            amountInCents(verifiedOrder.transactions.payments[0].amount) !== amountCents)
        ) {
          await resetRequest();
          logger.error("Mercado Pago Point order integrity check failed after cancellation", {
            serviceId: service.id,
            orderId: pointTransaction.externalId,
          });
          res.status(502).json({
            code: "POINT_ORDER_INTEGRITY_FAILED",
            error: "Não foi possível validar o cancelamento da cobrança Point. O pagamento em dinheiro não foi registrado.",
          });
          return;
        }
        confirmedOrderStatus = verifiedOrder.status.toLowerCase();
        if (pointOrderPaymentStatus(verifiedOrder) === "PAID") {
          await markBlocked();
          await applyVerifiedOrder(
            pointTransaction.id,
            service.id,
            verifiedOrder,
            amountCents,
          );
          res.status(409).json({
            code: "POINT_PAYMENT_ALREADY_APPROVED",
            error: "A cobrança Point foi aprovada antes do cancelamento. Não registre outro pagamento.",
          });
          return;
        }
        if (!["canceled", "cancelled", "expired", "failed", "refunded"].includes(confirmedOrderStatus)) {
          await resetRequest();
          res.status(409).json({
            code: "POINT_ORDER_CANCELLATION_UNCONFIRMED",
            error: "O Mercado Pago ainda não confirmou o cancelamento. O pagamento em dinheiro não foi registrado.",
          });
          return;
        }
      }
    } else if (pointTransaction?.status === "PAID") {
      await markBlocked();
      res.status(409).json({
        code: "POINT_PAYMENT_ALREADY_APPROVED",
        error: "A cobrança Point já foi aprovada. Não registre outro pagamento.",
      });
      return;
    } else if (
      pointTransaction &&
      !["FAILED", "REFUNDED"].includes(pointTransaction.status)
    ) {
      await resetRequest();
      res.status(409).json({
        code: "POINT_ORDER_RESULT_UNCERTAIN",
        error: "A criação da cobrança Point ainda pode estar em processamento. Atualize o status antes de receber em dinheiro.",
      });
      return;
    }

    const acceptedAt = new Date();
    let updatedCount: number;
    try {
      updatedCount = await prisma.$transaction(async (tx) => {
        const updated = await tx.serviceRequest.updateMany({
          where: {
            id: service.id,
            providerId: service.provider!.id,
            status: { in: ["IN_PROGRESS", "COMPLETED"] },
            paymentMethod: "MERCADOPAGO_POINT",
            paymentStatus: { in: ["PENDING", "FAILED", "REFUNDED"] },
            pointCashFallbackStatus: "PROCESSING",
          },
          data: {
            paymentMethod: "CASH",
            paymentGateway: null,
            paymentStatus: "PENDING",
            paidAt: null,
            paymentExternalId: null,
            pointCashFallbackStatus: "ACCEPTED",
            pointCashFallbackRespondedAt: acceptedAt,
          },
        });
        if (updated.count !== 1) return 0;

        if (
          pointTransaction &&
          ["PENDING", "AUTHORIZED", "FAILED"].includes(pointTransaction.status)
        ) {
          const canceled = await tx.paymentTransaction.updateMany({
            where: {
              id: pointTransaction.id,
              status: { in: ["PENDING", "AUTHORIZED", "FAILED"] },
            },
            data: {
              status: "FAILED",
              providerPayload: {
                provider: "mercadopago_point",
                ...(pointTransaction.externalId
                  ? { orderId: pointTransaction.externalId }
                  : {}),
                orderStatus: confirmedOrderStatus ?? "not_created",
                cancellationConfirmed: true,
              },
            },
          });
          if (canceled.count !== 1) {
            throw new Error("POINT_CASH_FALLBACK_STATE_CHANGED");
          }
        }

        await tx.auditLog.create({
          data: {
            id: randomUUID(),
            actorId: req.auth!.userId,
            action: "POINT_CASH_FALLBACK_ACCEPTED",
            entityType: "ServiceRequest",
            entityId: service.id,
            metadata: {
              amount: amountCents / 100,
              pointOrderId: pointTransaction?.externalId ?? null,
            },
            ip: req.ip,
          },
        });
        return 1;
      });
    } catch (error) {
      if (
        error instanceof Error &&
        error.message === "POINT_CASH_FALLBACK_STATE_CHANGED"
      ) {
        await resetRequest();
        res.status(409).json({
          code: "POINT_CASH_FALLBACK_STATE_CHANGED",
          error: "O estado do pagamento mudou. Atualize a corrida antes de tentar novamente.",
        });
        return;
      }
      throw error;
    }
    if (updatedCount !== 1) {
      await resetRequest();
      res.status(409).json({
        code: "POINT_CASH_FALLBACK_STATE_CHANGED",
        error: "O estado do pagamento mudou. Atualize a corrida antes de tentar novamente.",
      });
      return;
    }

    notifyPaymentUpdate({
      serviceId: service.id,
      clientId: service.clientId,
      paymentStatus: "PENDING",
      paymentMethod: "CASH",
    });
    liveHub.sendToService(service.id, "service:payment-cash-fallback", {
      serviceId: service.id,
      paymentMethod: "CASH",
      paymentStatus: "PENDING",
      pointCashFallbackStatus: "ACCEPTED",
    });
    liveHub.sendToUser(service.provider!.userId, "service:payment-cash-fallback", {
      serviceId: service.id,
      paymentMethod: "CASH",
      paymentStatus: "PENDING",
      pointCashFallbackStatus: "ACCEPTED",
    });
    res.json({
      serviceId: service.id,
      paymentMethod: "CASH",
      paymentStatus: "PENDING",
      pointCashFallbackStatus: "ACCEPTED",
      amount: amountCents / 100,
    });
  }),
);

router.get(
  "/rides/:serviceId/point-order",
  requireAuth,
  asyncHandler(async (req, res) => {
    const service = await prisma.serviceRequest.findUnique({
      where: { id: req.params.serviceId },
      include: {
        provider: { select: { userId: true } },
      },
    });
    if (
      !service ||
      (service.clientId !== req.auth!.userId &&
        service.provider?.userId !== req.auth!.userId)
    ) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    const transaction = await prisma.paymentTransaction.findFirst({
      where: {
        serviceRequestId: service.id,
        method: "MERCADOPAGO_POINT",
      },
      select: { id: true, externalId: true, status: true },
      orderBy: { createdAt: "desc" },
    });
    if (!transaction) {
      res.status(404).json({
        code: "POINT_PAYMENT_NOT_STARTED",
        error: "Ainda não foi iniciada uma cobrança Point para esta corrida.",
      });
      return;
    }
    if (!transaction.externalId) {
      res.json({
        paymentStatus: transaction.status,
        orderId: null,
      });
      return;
    }
    if (["PAID", "FAILED", "REFUNDED"].includes(transaction.status)) {
      res.set("Cache-Control", "no-store, private");
      res.json({
        orderId: transaction.externalId,
        paymentStatus: transaction.status,
      });
      return;
    }
    const synced = await refreshPointOrder(service.id, transaction.externalId);
    res.set("Cache-Control", "no-store, private");
    res.json(synced);
  }),
);

router.post(
  "/webhook",
  asyncHandler(async (req, res) => {
    const body = z
      .object({
        type: z.string().optional(),
        topic: z.string().optional(),
        user_id: z.union([z.string(), z.number()]).optional(),
        data: z
          .object({ id: z.union([z.string(), z.number()]).optional() })
          .optional(),
      })
      .passthrough()
      .safeParse(req.body);
    const queryData =
      typeof req.query.data === "object" && req.query.data !== null
        ? (req.query.data as Record<string, unknown>)
        : undefined;
    const dataId =
      body.success && body.data.data?.id !== undefined
        ? String(body.data.data.id)
        : typeof queryData?.id === "string" ||
            typeof queryData?.id === "number"
          ? String(queryData.id)
          : typeof req.query["data.id"] === "string"
            ? req.query["data.id"]
            : undefined;
    const notificationType =
      (body.success ? body.data.type ?? body.data.topic : undefined) ??
      (typeof req.query.type === "string" ? req.query.type : undefined) ??
      (typeof req.query.topic === "string" ? req.query.topic : undefined);
    const sellerAccountId =
      body.success && body.data.user_id !== undefined
        ? String(body.data.user_id)
        : typeof req.query.user_id === "string"
          ? req.query.user_id
          : undefined;
    if (!config.mercadoPagoPointWebhookSecret) {
      res.status(503).json({ error: "Webhook de pagamentos não configurado" });
      return;
    }
    if (
      !dataId ||
      !/^[\w-]{1,200}$/.test(dataId) ||
      !verifyMercadoPagoWebhookSignature({
        secret: config.mercadoPagoPointWebhookSecret,
        signature: req.header("x-signature"),
        requestId: req.header("x-request-id"),
        dataId,
      })
    ) {
      logger.warn("Mercado Pago Point webhook signature or payload rejected");
      res.status(401).json({ error: "Assinatura ou notificação inválida" });
      return;
    }
    if (notificationType !== "order") {
      res.status(200).json({ received: true, ignored: true });
      return;
    }
    const transaction = await prisma.paymentTransaction.findUnique({
      where: { externalId: dataId },
      select: { id: true, serviceRequestId: true, method: true },
    });
    if (!transaction) {
      const charge = await prisma.pointCharge.findUnique({
        where: { externalId: dataId },
        select: {
          id: true,
          providerId: true,
          amount: true,
          status: true,
          externalId: true,
          providerPayload: true,
        },
      });
      if (!charge) {
        res.status(200).json({ received: true, ignored: true });
        return;
      }
      const provider = await prisma.provider.findUnique({
        where: { id: charge.providerId },
        select: {
          id: true,
          mercadoPagoPointAccountId: true,
          mercadoPagoPointCredentialsEncrypted: true,
        },
      });
      if (
        !provider?.mercadoPagoPointAccountId ||
        !provider.mercadoPagoPointCredentialsEncrypted ||
        (sellerAccountId &&
          sellerAccountId !== provider.mercadoPagoPointAccountId)
      ) {
        logger.warn("Mercado Pago standalone Point webhook seller mismatch", {
          chargeId: charge.id,
        });
        res.status(200).json({ received: true, ignored: true });
        return;
      }
      const { accessToken } = await accessTokenForPointProvider(provider.id);
      const response = await requestPointOrder(accessToken, dataId);
      if (!response.ok) {
        logger.warn("Mercado Pago standalone Point webhook order lookup failed", {
          status: response.status,
          providerId: provider.id,
          chargeId: charge.id,
          orderId: dataId,
        });
        res.status(502).json({ error: "Não foi possível consultar a cobrança Point" });
        return;
      }
      const order = parsePointOrder(await response.json());
      if (!order) {
        logger.error("Mercado Pago standalone Point webhook response invalid", {
          providerId: provider.id,
          chargeId: charge.id,
          orderId: dataId,
        });
        res.status(502).json({ error: "Resposta de ordem Point inválida" });
        return;
      }
      await applyVerifiedStandalonePointOrder(charge, order);
      res.status(200).json({ received: true });
      return;
    }
    if (transaction.method !== "MERCADOPAGO_POINT") {
      res.status(200).json({ received: true, ignored: true });
      return;
    }
    const service = await prisma.serviceRequest.findUnique({
      where: { id: transaction.serviceRequestId },
      include: {
        provider: {
          select: {
            id: true,
            mercadoPagoPointAccountId: true,
            mercadoPagoPointCredentialsEncrypted: true,
          },
        },
      },
    });
    if (
      !service?.provider?.mercadoPagoPointAccountId ||
      !service.provider.mercadoPagoPointCredentialsEncrypted
    ) {
      res.status(200).json({ received: true, ignored: true });
      return;
    }
    if (
      sellerAccountId &&
      sellerAccountId !== service.provider.mercadoPagoPointAccountId
    ) {
      logger.warn("Mercado Pago Point webhook seller mismatch", {
        serviceId: service.id,
      });
      res.status(200).json({ received: true, ignored: true });
      return;
    }
    const { accessToken } = await accessTokenForPointProvider(service.provider.id);
    const response = await requestPointOrder(accessToken, dataId);
    if (!response.ok) {
      logger.warn("Mercado Pago Point webhook order lookup failed", {
        status: response.status,
        serviceId: service.id,
        orderId: dataId,
      });
      res.status(502).json({ error: "Não foi possível consultar a cobrança Point" });
      return;
    }
    const order = parsePointOrder(await response.json());
    if (!order) {
      logger.error("Mercado Pago Point webhook order response invalid", {
        serviceId: service.id,
        orderId: dataId,
      });
      res.status(502).json({ error: "Resposta de ordem Point inválida" });
      return;
    }
    const payment = await prisma.paymentTransaction.findUnique({
      where: { externalId: dataId },
      select: { id: true, amount: true },
    });
    if (!payment) {
      res.status(200).json({ received: true, ignored: true });
      return;
    }
    await applyVerifiedOrder(
      payment.id,
      service.id,
      order,
      Math.round(Number(payment.amount) * 100),
    );
    res.status(200).json({ received: true });
  }),
);

export default router;
