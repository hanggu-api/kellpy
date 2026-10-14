import {
  createHash,
  createHmac,
  randomBytes,
  timingSafeEqual,
} from "node:crypto";
import { Prisma } from "@prisma/client";
import { Router, type Request, type Response } from "express";
import { z } from "zod";
import { requireAuth, requireRole } from "../lib/auth";
import { asyncHandler } from "../lib/asyncHandler";
import { config } from "../lib/config";
import { ridePixPrepaymentSchema } from "../lib/validation";
import { rideRequestHash } from "../lib/rideRequestHash";
import { quoteRide } from "../lib/rideQuote";
import {
  decryptMercadoPagoSecret,
  encryptMercadoPagoSecret,
} from "../lib/mercadoPagoEncryption";
import { MercadoPagoApiError, mercadoPagoRequest } from "../lib/mercadoPago";
import { FARE_CONFIG } from "../lib/fare";
import { prisma } from "../lib/prisma";
import { userRateLimit } from "../lib/rateLimit";
import { liveHub } from "../lib/ws";
import { sendPushToUser } from "../lib/fcm";
import logger from "../lib/logger";
import { getOnlinePaymentGateway } from "../lib/paymentGateway";

const router = Router();
const oauthRouter = Router();
export const mercadoPagoWebhookRoutes = Router();
const tokenEnvironmentCache = new Map<
  string,
  { isTestAccount: boolean; expiresAt: number }
>();
const TOKEN_ENVIRONMENT_CACHE_TTL_MS = 60_000;
const terminalSchema = z
  .object({
    terminalId: z
      .string()
      .trim()
      .min(5)
      .max(100)
      .regex(/^[A-Za-z0-9_-]+$/),
  })
  .strict();
const savedCardTokenSchema = z
  .object({
    token: z.string().trim().min(10).max(2048),
    consent: z.literal(true),
  })
  .strict();
const rideCardPaymentSchema = z
  .object({
    token: z.string().trim().min(10).max(2048),
    paymentMethodId: z.string().trim().min(1).max(40),
    issuerId: z.union([z.string().trim().min(1).max(40), z.number()]).optional(),
    taxId: z.string().regex(/^\d{11}$/),
  })
  .strict();
const mercadoPagoCardConsentVersion = "2026-10-13";

type MercadoPagoCardStorageStatus = {
  enabled: boolean;
  publicKey: string | null;
  reason: "credentials_missing" | "production_gate_disabled" | null;
};

function mercadoPagoCardStorageStatus(): MercadoPagoCardStorageStatus {
  const accessToken = config.mercadoPagoPlatformAccessToken;
  const publicKey = config.mercadoPagoPlatformPublicKey;
  if (!accessToken || !publicKey) {
    return {
      enabled: false,
      publicKey: null,
      reason: "credentials_missing",
    };
  }

  if (!config.mercadoPagoSandboxMode && !config.mercadoPagoSavedCardsEnabled) {
    return {
      enabled: false,
      publicKey: null,
      reason: "production_gate_disabled",
    };
  }

  return { enabled: true, publicKey, reason: null };
}

function respondToMercadoPagoCredentialRejection(
  res: Response,
  error: unknown,
): boolean {
  if (!(error instanceof MercadoPagoApiError)) return false;

  const requestIdHeader = res.getHeader("x-request-id");
  const requestId =
    typeof requestIdHeader === "string" &&
    /^[A-Za-z0-9._:-]{1,80}$/.test(requestIdHeader) &&
    !/^\d{8,}$/.test(requestIdHeader)
      ? requestIdHeader
      : undefined;
  logger.error("Mercado Pago saved-card operation failed", {
    ...(requestId ? { requestId } : {}),
    operation: error.diagnostic.operation,
    upstreamRequest: error.diagnostic.request,
    upstreamStatus: error.diagnostic.status,
    upstreamRequestId: error.diagnostic.requestId,
    upstreamCode: error.diagnostic.code,
    upstreamMessage: error.diagnostic.message,
    upstreamResponseBody: error.diagnostic.responseBody,
  });
  res.status(502).json({
    code:
      [401, 403].includes(error.status)
        ? "MERCADOPAGO_CREDENTIALS_REJECTED"
        : "MERCADOPAGO_UPSTREAM_ERROR",
    error: [401, 403].includes(error.status)
      ? "O Mercado Pago recusou as credenciais ou a permissão desta operação."
      : "O Mercado Pago não conseguiu concluir a operação do cartão.",
    diagnostics: {
      operation: error.diagnostic.operation,
      upstreamStatus: error.diagnostic.status,
      ...(requestId ? { requestId } : {}),
      ...(error.diagnostic.requestId
        ? { upstreamRequestId: error.diagnostic.requestId }
        : {}),
      ...(error.diagnostic.code
        ? { upstreamCode: error.diagnostic.code }
        : {}),
      ...(error.diagnostic.message
        ? { upstreamMessage: error.diagnostic.message }
        : {}),
      ...(error.diagnostic.request
        ? { upstreamRequest: error.diagnostic.request }
        : {}),
      ...(error.diagnostic.responseBody
        ? { upstreamResponse: error.diagnostic.responseBody }
        : {}),
    },
  });
  return true;
}

async function findOrCreateMercadoPagoCustomer(
  email: string | undefined,
  name: string,
  userId: string,
  accessToken: string,
): Promise<string | null> {
  const existing = email
    ? await mercadoPagoRequest<{
        results?: Array<{
          id?: string;
          email?: string;
          metadata?: Record<string, unknown>;
        }>;
      }>(
        `/v1/customers/search?email=${encodeURIComponent(email)}&limit=10`,
        accessToken,
      )
    : { results: [] };
  const externalCustomer = existing.results?.find(
    (item) =>
      email !== undefined &&
      typeof item.id === "string" &&
      item.email?.trim().toLowerCase() === email.toLowerCase() &&
      item.metadata?.flowai_user_id === userId,
  );
  const emailAlreadyUsed = existing.results?.some(
    (item) =>
      email !== undefined &&
      item.email?.trim().toLowerCase() === email.toLowerCase() &&
      item.metadata?.flowai_user_id !== userId,
  );
  if (!externalCustomer && emailAlreadyUsed) return null;

  const names = name.trim().split(/\s+/);
  const created =
    externalCustomer ??
    (await mercadoPagoRequest<{ id?: string }>("/v1/customers", accessToken, {
      method: "POST",
      body: JSON.stringify({
        ...(email ? { email } : {}),
        ...(names[0] ? { first_name: names[0] } : {}),
        ...(names.length > 1 ? { last_name: names.slice(1).join(" ") } : {}),
        ...(email ? { metadata: { flowai_user_id: userId } } : {}),
      }),
    }));
  if (typeof created.id !== "string" || !created.id) {
    throw new MercadoPagoApiError(
      "Mercado Pago não retornou o identificador do passageiro",
      502,
    );
  }
  return created.id;
}

function isInaccessibleSandboxCustomer(
  error: unknown,
): error is MercadoPagoApiError {
  return (
    error instanceof MercadoPagoApiError &&
    (error.status === 401 ||
      (error.status === 404 && error.diagnostic.code === "not_found"))
  );
}

type OAuthTokenResponse = {
  access_token?: string;
  refresh_token?: string;
  user_id?: number | string;
  public_key?: string;
  expires_in?: number;
  error?: string;
};

type MercadoPagoUserIdentity = {
  id?: number | string;
  tags?: unknown;
};

type MercadoPagoTerminal = {
  id: string;
  pos_id?: string;
  store_id?: string;
  operating_mode?: string;
};

function oauthResultPage(input: {
  title: string;
  message: string;
  returnUrl?: string;
}): string {
  const succeeded = input.returnUrl != null;
  const returnAction = input.returnUrl
    ? `<a class="button" href="${input.returnUrl}">Abrir o app Flowai</a>
       <p class="hint">Se o app não abrir automaticamente, toque no botão acima.</p>
       <script>
         window.addEventListener("load", function () {
           window.setTimeout(function () {
             window.location.replace(${JSON.stringify(input.returnUrl)});
           }, 700);
         });
       </script>`
    : "";

  return `<!doctype html>
<html lang="pt-BR">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="color-scheme" content="light">
    <meta name="theme-color" content="#f5f7fb">
    <title>${input.title} | Flowai</title>
    <style>
      * { box-sizing: border-box; }
      body {
        min-height: 100vh; margin: 0; padding: 24px;
        display: grid; place-items: center;
        background: #f5f7fb; color: #172033;
        font-family: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
      }
      main {
        width: min(100%, 440px); padding: 32px 24px;
        border: 1px solid #e4e8f0; border-radius: 24px;
        background: #fff; text-align: center;
        box-shadow: 0 16px 48px rgba(23, 32, 51, .08);
      }
      .mark {
        width: 64px; height: 64px; margin: 0 auto 20px;
        display: grid; place-items: center; border-radius: 50%;
        background: #e8f7ef; color: #16834a; font-size: 32px; font-weight: 700;
      }
      .mark.error { background: #fff3d6; color: #8b5d00; }
      h1 { margin: 0; font-size: 24px; line-height: 1.25; }
      p { margin: 12px 0 0; color: #536078; line-height: 1.5; }
      .button {
        min-height: 52px; margin-top: 24px; padding: 14px 20px;
        display: flex; align-items: center; justify-content: center;
        border-radius: 14px; background: #111827; color: #fff;
        font-weight: 650; text-decoration: none;
      }
      .hint { margin-top: 12px; font-size: 14px; }
      @media (prefers-reduced-motion: no-preference) {
        .mark { animation: arrive .35s ease-out both; }
        @keyframes arrive { from { transform: scale(.8); opacity: .4; } }
      }
    </style>
  </head>
  <body>
    <main>
      <div class="mark${succeeded ? "" : " error"}" aria-hidden="true">${succeeded ? "✓" : "!"}</div>
      <h1>${input.title}</h1>
      <p>${input.message}</p>
      ${returnAction}
    </main>
  </body>
</html>`;
}

function stateDigest(state: string): string {
  return createHash("sha256").update(state).digest("hex");
}

function isIntegrationConfigured(): boolean {
  return Boolean(
    config.mercadoPagoClientId &&
    config.mercadoPagoClientSecret &&
    config.mercadoPagoRedirectUri &&
    config.mercadoPagoEncryptionKey,
  );
}

async function validateAccessTokenEnvironment(
  accessToken: string,
  expectedUserId: string,
): Promise<void> {
  const cacheKey = createHash("sha256")
    .update(`${expectedUserId}:${accessToken}`)
    .digest("hex");
  const cached = tokenEnvironmentCache.get(cacheKey);
  const now = Date.now();
  if (cached && cached.expiresAt > now) {
    if (config.mercadoPagoSandboxMode !== cached.isTestAccount) {
      throw environmentMismatchError();
    }
    return;
  }
  if (cached) tokenEnvironmentCache.delete(cacheKey);

  const identity = await mercadoPagoRequest<MercadoPagoUserIdentity>(
    "/users/me",
    accessToken,
  );
  if (
    (typeof identity.id !== "string" && typeof identity.id !== "number") ||
    String(identity.id) !== expectedUserId ||
    !Array.isArray(identity.tags) ||
    !identity.tags.every((tag) => typeof tag === "string")
  ) {
    throw new MercadoPagoApiError(
      "Não foi possível validar a identidade da conta Mercado Pago conectada",
      502,
    );
  }
  const isTestAccount = identity.tags.includes("test_user");
  if (tokenEnvironmentCache.size >= 256) {
    for (const [key, value] of tokenEnvironmentCache) {
      if (value.expiresAt <= now) tokenEnvironmentCache.delete(key);
    }
    if (tokenEnvironmentCache.size >= 256) {
      const oldestKey = tokenEnvironmentCache.keys().next().value;
      if (oldestKey) tokenEnvironmentCache.delete(oldestKey);
    }
  }
  tokenEnvironmentCache.set(cacheKey, {
    isTestAccount,
    expiresAt: now + TOKEN_ENVIRONMENT_CACHE_TTL_MS,
  });

  if (config.mercadoPagoSandboxMode !== isTestAccount) {
    throw environmentMismatchError();
  }
}

function environmentMismatchError(): MercadoPagoApiError {
  return new MercadoPagoApiError(
    config.mercadoPagoSandboxMode
      ? "Conecte uma conta de vendedor de teste do Mercado Pago"
      : "A conta conectada não é uma conta Mercado Pago de produção",
    409,
  );
}

function tokenEndpointConfigured(): boolean {
  return Boolean(config.mercadoPagoClientId && config.mercadoPagoClientSecret);
}

function checkoutReturnUrl(serviceId: string, status: string): string {
  const configuredRedirect = config.mercadoPagoRedirectUri;
  if (!configuredRedirect) {
    throw new MercadoPagoApiError(
      "A URL de retorno do Mercado Pago não está configurada",
      503,
    );
  }
  const callbackUrl = new URL(configuredRedirect);
  if (
    callbackUrl.protocol !== "https:" ||
    !/\/(?:oauth\/)?callback$/.test(callbackUrl.pathname)
  ) {
    throw new MercadoPagoApiError(
      "A URL de callback do Mercado Pago não permite configurar o retorno do checkout",
      503,
    );
  }
  callbackUrl.pathname = callbackUrl.pathname.replace(
    /\/(?:oauth\/)?callback$/,
    "/checkout-return",
  );
  callbackUrl.search = new URLSearchParams({
    serviceId,
    status,
  }).toString();
  return callbackUrl.toString();
}

async function exchangeOAuthToken(
  body: Record<string, string>,
): Promise<OAuthTokenResponse> {
  const response = await fetch("https://api.mercadopago.com/oauth/token", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      client_id: config.mercadoPagoClientId,
      client_secret: config.mercadoPagoClientSecret,
      ...body,
    }),
  });
  const result = (await response
    .json()
    .catch(() => null)) as OAuthTokenResponse | null;
  if (!response.ok || !result || typeof result !== "object") {
    const code =
      typeof result?.error === "string" &&
      /^[A-Za-z0-9_.-]{1,80}$/.test(result.error)
        ? result.error
        : undefined;
    throw new MercadoPagoApiError(
      `Mercado Pago OAuth respondeu com HTTP ${response.status}`,
      response.status,
      {
        operation: "oauth_token_exchange",
        status: response.status,
        ...(code ? { code } : {}),
      },
    );
  }
  return result;
}

export async function getAccessToken(providerId: string): Promise<string> {
  if (!isIntegrationConfigured()) {
    throw new MercadoPagoApiError(
      "A integração Mercado Pago não está configurada",
      503,
    );
  }
  const connection = await prisma.mercadoPagoConnection.findUnique({
    where: { providerId },
  });
  if (!connection) {
    throw new MercadoPagoApiError(
      "Conecte a conta Mercado Pago e configure o terminal",
      409,
    );
  }
  if (connection.expiresAt.getTime() > Date.now() + 60_000) {
    const accessToken = decryptMercadoPagoSecret(
      connection.accessTokenEncrypted,
    );
    await validateAccessTokenEnvironment(
      accessToken,
      connection.mercadoPagoUserId,
    );
    return accessToken;
  }
  if (!tokenEndpointConfigured()) {
    throw new MercadoPagoApiError(
      "A renovação da conexão Mercado Pago não está configurada",
      503,
    );
  }

  const refreshToken = decryptMercadoPagoSecret(
    connection.refreshTokenEncrypted,
  );
  const refreshed = await exchangeOAuthToken({
    grant_type: "refresh_token",
    refresh_token: refreshToken,
  });
  if (
    typeof refreshed.access_token !== "string" ||
    typeof refreshed.refresh_token !== "string" ||
    typeof refreshed.expires_in !== "number"
  ) {
    throw new MercadoPagoApiError(
      "Mercado Pago não retornou tokens renovados válidos",
      502,
    );
  }
  await validateAccessTokenEnvironment(
    refreshed.access_token,
    connection.mercadoPagoUserId,
  );
  await prisma.mercadoPagoConnection.update({
    where: { id: connection.id },
    data: {
      accessTokenEncrypted: encryptMercadoPagoSecret(refreshed.access_token),
      refreshTokenEncrypted: encryptMercadoPagoSecret(refreshed.refresh_token),
      expiresAt: new Date(Date.now() + refreshed.expires_in * 1000),
      ...(typeof refreshed.public_key === "string"
        ? { publicKey: refreshed.public_key }
        : {}),
    },
  });
  return refreshed.access_token;
}

export async function cancelRidePaymentAttempt(input: {
  providerId: string;
  method: string;
  externalId: string;
}): Promise<void> {
  const accessToken = await getAccessToken(input.providerId);
  let response: { status?: string };

  if (input.method === "MERCADOPAGO_PIX") {
    response = await mercadoPagoRequest(
      `/v1/payments/${encodeURIComponent(input.externalId)}`,
      accessToken,
      {
        method: "PUT",
        body: JSON.stringify({ status: "cancelled" }),
      },
    );
  } else if (input.method === "MERCADOPAGO_POINT") {
    response = await mercadoPagoRequest(
      `/v1/orders/${encodeURIComponent(input.externalId)}/cancel`,
      accessToken,
      { method: "PUT" },
    );
  } else if (input.method === "MERCADOPAGO_CHECKOUT_PRO") {
    const now = new Date();
    response = await mercadoPagoRequest(
      `/checkout/preferences/${encodeURIComponent(input.externalId)}`,
      accessToken,
      {
        method: "PUT",
        body: JSON.stringify({
          expires: true,
          expiration_date_from: new Date(now.getTime() - 1000).toISOString(),
          expiration_date_to: now.toISOString(),
        }),
      },
    );
  } else {
    throw new MercadoPagoApiError(
      "Não foi possível identificar o tipo da tentativa Mercado Pago",
      409,
    );
  }

  if (
    response.status &&
    !["cancelled", "canceled", "rejected", "expired"].includes(
      response.status.toLowerCase(),
    )
  ) {
    throw new MercadoPagoApiError(
      "O Mercado Pago não confirmou o cancelamento da tentativa",
      409,
    );
  }
}

async function listTerminals(
  accessToken: string,
): Promise<MercadoPagoTerminal[]> {
  const result = await mercadoPagoRequest<{
    data?: { terminals?: MercadoPagoTerminal[] };
  }>("/terminals/v1/list?limit=50&offset=0", accessToken);
  return result.data?.terminals ?? [];
}

async function paymentContext(serviceId: string) {
  return prisma.serviceRequest.findUnique({
    where: { id: serviceId },
    include: {
      provider: {
        include: {
          user: { select: { id: true, email: true } },
          mercadoPagoConnection: true,
        },
      },
      client: { select: { id: true, email: true } },
    },
  });
}

type RidePaymentContext = NonNullable<
  Awaited<ReturnType<typeof paymentContext>>
>;
const PIX_PREPAYMENT_TTL_MS = 10 * 60_000;

function prepaymentFare(baseFare: number): number {
  if (config.rideFarePocCents > 0) return config.rideFarePocCents / 100;
  return Math.round(baseFare * 100) / 100;
}

export async function checkPixPrepayment(prepayment: {
  id: string;
  status: string;
  amount: unknown;
  currency: string;
  externalPaymentId: string | null;
  expiresAt: Date;
  clientId: string;
  serviceRequestId: string | null;
}) {
  if (prepayment.status !== "PENDING" || !prepayment.externalPaymentId) {
    return prepayment.status;
  }
  if (!config.mercadoPagoPlatformAccessToken) {
    throw new MercadoPagoApiError(
      "O recebimento Pix da plataforma não está configurado",
      503,
    );
  }
  const payment = await mercadoPagoRequest<{
    id?: number | string;
    status?: string;
    payment_method_id?: string;
    external_reference?: string;
    transaction_amount?: number;
    currency_id?: string;
  }>(
    `/v1/payments/${encodeURIComponent(prepayment.externalPaymentId)}`,
    config.mercadoPagoPlatformAccessToken,
  );
  if (
    String(payment.id) !== prepayment.externalPaymentId ||
    payment.external_reference !== prepayment.id ||
    payment.payment_method_id !== "pix" ||
    payment.currency_id?.toLowerCase() !== "brl" ||
    !Number.isFinite(payment.transaction_amount) ||
    Math.round((payment.transaction_amount as number) * 100) !==
      Math.round(Number(prepayment.amount) * 100)
  ) {
    throw new MercadoPagoApiError(
      "Os dados do Pix não correspondem à solicitação",
      502,
    );
  }
  const providerStatus = payment.status?.toLowerCase() ?? "unknown";
  if (providerStatus === "approved") {
    const paidBeforeExpiry = prepayment.expiresAt > new Date();
    const nextStatus =
      paidBeforeExpiry && !prepayment.serviceRequestId
        ? "PAID"
        : prepayment.serviceRequestId
          ? "PAID"
          : "REFUND_PENDING";
    await prisma.mercadoPagoPixPrepayment.updateMany({
      where: { id: prepayment.id, status: "PENDING" },
      data: {
        status: nextStatus,
        paidAt: new Date(),
        providerPayload: { providerStatus } as Prisma.InputJsonValue,
      },
    });
    return nextStatus;
  }
  if (["rejected", "cancelled", "cancelled_by_user"].includes(providerStatus)) {
    await prisma.mercadoPagoPixPrepayment.updateMany({
      where: { id: prepayment.id, status: "PENDING" },
      data: {
        status: "FAILED",
        providerPayload: { providerStatus } as Prisma.InputJsonValue,
      },
    });
    return "FAILED";
  }
  return "PENDING";
}

export async function processPixRefunds(): Promise<void> {
  if (!config.mercadoPagoPlatformAccessToken) return;
  const now = new Date();
  const cancellations = await prisma.mercadoPagoPixPrepayment.findMany({
    where: {
      status: "PAID",
      serviceRequest: { status: "CANCELLED" },
    },
    select: { id: true },
    take: 50,
  });
  if (cancellations.length) {
    await prisma.mercadoPagoPixPrepayment.updateMany({
      where: {
        id: { in: cancellations.map(({ id }) => id) },
        status: "PAID",
      },
      data: { status: "REFUND_PENDING", nextAttemptAt: now },
    });
  }

  const abandonedPaid = await prisma.mercadoPagoPixPrepayment.findMany({
    where: {
      status: "PAID",
      serviceRequestId: null,
      paidAt: { lte: new Date(now.getTime() - PIX_PREPAYMENT_TTL_MS) },
    },
    select: { id: true },
    take: 50,
  });
  if (abandonedPaid.length) {
    await prisma.mercadoPagoPixPrepayment.updateMany({
      where: {
        id: { in: abandonedPaid.map(({ id }) => id) },
        status: "PAID",
      },
      data: { status: "REFUND_PENDING", nextAttemptAt: now },
    });
  }

  const expiredPending = await prisma.mercadoPagoPixPrepayment.findMany({
    where: {
      status: "PENDING",
      expiresAt: { lte: now },
      externalPaymentId: { not: null },
    },
    take: 20,
  });
  for (const prepayment of expiredPending) {
    try {
      await checkPixPrepayment(prepayment);
    } catch (error) {
      logger.warn("Falha ao verificar Pix pré-pago expirado:", {
        prepaymentId: prepayment.id,
        error,
      });
    }
  }
  await prisma.mercadoPagoPixPrepayment.updateMany({
    where: {
      status: "PENDING",
      expiresAt: { lte: now },
      externalPaymentId: null,
    },
    data: { status: "EXPIRED" },
  });

  const refunds = await prisma.mercadoPagoPixPrepayment.findMany({
    where: {
      status: "REFUND_PENDING",
      externalPaymentId: { not: null },
      OR: [{ nextAttemptAt: null }, { nextAttemptAt: { lte: now } }],
    },
    orderBy: { createdAt: "asc" },
    take: 20,
  });
  for (const prepayment of refunds) {
    const locked = await prisma.mercadoPagoPixPrepayment.updateMany({
      where: {
        id: prepayment.id,
        status: "REFUND_PENDING",
        OR: [{ nextAttemptAt: null }, { nextAttemptAt: { lte: now } }],
      },
      data: { nextAttemptAt: new Date(now.getTime() + 60_000) },
    });
    if (!locked.count) continue;
    try {
      const result = await mercadoPagoRequest<{
        id?: number | string;
        status?: string;
      }>(
        `/v1/payments/${encodeURIComponent(prepayment.externalPaymentId!)}/refunds`,
        config.mercadoPagoPlatformAccessToken,
        {
          method: "POST",
          headers: { "X-Idempotency-Key": `ride-pix-refund:${prepayment.id}` },
          body: JSON.stringify({ amount: Number(prepayment.amount) }),
        },
      );
      if (result.id == null || result.status?.toLowerCase() !== "approved") {
        throw new MercadoPagoApiError(
          "O Mercado Pago não confirmou o reembolso do Pix",
          502,
        );
      }
      await prisma.mercadoPagoPixPrepayment.updateMany({
        where: { id: prepayment.id, status: "REFUND_PENDING" },
        data: {
          status: "REFUNDED",
          refundExternalId: String(result.id),
          refundedAt: new Date(),
          nextAttemptAt: null,
          lastError: null,
        },
      });
    } catch (error) {
      const attempts = prepayment.attempts + 1;
      const delayMs = Math.min(
        60 * 60_000,
        30_000 * 2 ** Math.min(attempts, 7),
      );
      await prisma.mercadoPagoPixPrepayment.update({
        where: { id: prepayment.id },
        data: {
          attempts,
          lastError:
            error instanceof Error ? error.message : "Falha no reembolso",
          nextAttemptAt: new Date(Date.now() + delayMs),
        },
      });
      logger.error("Reembolso de Pix pré-pago pendente:", {
        prepaymentId: prepayment.id,
        attempts,
        error,
      });
    }
  }
}

export function startPixRefundWorker(intervalMs = 60_000): () => void {
  let running = false;
  const run = async () => {
    if (running) return;
    running = true;
    try {
      await processPixRefunds();
    } catch (error) {
      logger.error("Falha ao processar a fila de reembolsos Pix:", { error });
    } finally {
      running = false;
    }
  };
  const timer = setInterval(() => void run(), intervalMs);
  timer.unref();
  void run();
  return () => clearInterval(timer);
}

function paymentAmount(service: {
  finalAmount: unknown;
  baseFare: unknown;
  suggestedPrice: unknown;
}): number {
  if (
    config.rideFarePocCents > 0 &&
    Math.round(Number(service.baseFare) * 100) === config.rideFarePocCents
  ) {
    return config.rideFarePocCents / 100;
  }
  const value =
    service.finalAmount ?? service.baseFare ?? service.suggestedPrice;
  const amount = Number(value);
  if (!Number.isFinite(amount) || amount <= 0) {
    throw new MercadoPagoApiError(
      "O valor final da corrida não está disponível",
      409,
    );
  }
  return Math.round(amount * 100) / 100;
}

function marketplaceFee(amount: number): number | undefined {
  const feeCents = Math.round(amount * FARE_CONFIG.platformFeeRate * 100);
  if (feeCents === 0) return undefined;
  if (feeCents >= Math.round(amount * 100)) {
    throw new MercadoPagoApiError(
      "A comissão do Mercado Pago deve ser menor que o valor da corrida",
      409,
    );
  }
  return feeCents / 100;
}

function idempotencyKey(req: Request, serviceId: string): string {
  const clientKey = req.header("Idempotency-Key")?.trim();
  if (!clientKey || clientKey.length < 8 || clientKey.length > 100) {
    throw new MercadoPagoApiError(
      "Envie uma chave Idempotency-Key válida",
      400,
    );
  }
  return createHash("sha256").update(`${serviceId}:${clientKey}`).digest("hex");
}

function canAccessPayment(
  service: RidePaymentContext,
  userId: string,
  role: string,
): boolean {
  return role === "CLIENT"
    ? service.clientId === userId
    : role === "PROVIDER" && service.provider?.userId === userId;
}

function requireArrivedRide(
  service: RidePaymentContext,
  method: "CARD" | "PIX" | "MP_CHECKOUT",
): void {
  if (service.status !== "COMPLETED") {
    throw new MercadoPagoApiError(
      method === "CARD"
        ? "O pagamento Point só pode ser iniciado após a conclusão da corrida"
        : "O pagamento online só pode ser iniciado após a conclusão da corrida",
      409,
    );
  }
  if (service.paymentMethod !== method) {
    throw new MercadoPagoApiError(
      "A forma de pagamento não corresponde à corrida",
      409,
    );
  }
  if (service.paymentStatus === "PAID") {
    throw new MercadoPagoApiError("Esta corrida já foi paga", 409);
  }
  if (!service.providerId || !service.provider?.mercadoPagoConnection) {
    throw new MercadoPagoApiError(
      "O motorista ainda não conectou a conta Mercado Pago",
      409,
    );
  }
}

async function createOrGetTransaction(input: {
  serviceId: string;
  method: string;
  amount: number;
  key: string;
}) {
  return prisma.paymentTransaction.upsert({
    where: { idempotencyKey: input.key },
    create: {
      serviceRequestId: input.serviceId,
      method: input.method,
      status: "PENDING",
      amount: input.amount,
      idempotencyKey: input.key,
    },
    update: {},
  });
}

async function applyProviderPaymentStatus(
  transactionId: string,
  serviceId: string,
  expectedPaymentMethod: "CARD" | "PIX" | "MP_CHECKOUT",
  status: "PAID" | "FAILED",
  externalId: string,
  processedPaymentIds: string[] = [],
  providerPayloadType = "checkout_preference",
): Promise<void> {
  await prisma.$transaction(async (tx) => {
    const updated = await tx.serviceRequest.updateMany({
      where: {
        id: serviceId,
        status: "COMPLETED",
        paymentMethod: expectedPaymentMethod,
        paymentStatus: { in: ["PENDING", "FAILED"] },
      },
      data: {
        paymentStatus: status,
        paymentExternalId: externalId,
        ...(status === "PAID" ? { paidAt: new Date() } : {}),
      },
    });
    if (updated.count === 1) {
      await tx.paymentTransaction.updateMany({
        where: {
          id: transactionId,
          status: { in: ["PENDING", "FAILED"] },
        },
        data: {
          status,
          ...(expectedPaymentMethod === "MP_CHECKOUT" &&
          providerPayloadType === "checkout_preference"
            ? {
                providerPayload: {
                    type: providerPayloadType,
                    processedPaymentIds: [...processedPaymentIds, externalId],
                  } as Prisma.InputJsonValue,
                }
            : expectedPaymentMethod === "MP_CHECKOUT"
                ? {
                    providerPayload: {
                      type: providerPayloadType,
                    } as Prisma.InputJsonValue,
                  }
                : { externalId }),
        },
      });
    }
  });
  const service = await prisma.serviceRequest.findUnique({
    where: { id: serviceId },
    select: { clientId: true, paymentStatus: true },
  });
  if (service?.paymentStatus === "PAID") {
    const payload = { serviceId, paymentStatus: "PAID" };
    liveHub.sendToService(serviceId, "service:payment", payload);
    liveHub.sendToUser(service.clientId, "service:payment", payload);
    sendPushToUser(service.clientId, {
      title: "Pagamento confirmado",
      body: "O pagamento da sua corrida foi confirmado.",
      data: { serviceId, type: "PAYMENT" },
    }).catch((error) => logger.warn("Falha push Mercado Pago:", error));
  }
}

function sendMercadoPagoError(res: Response, error: unknown): boolean {
  if (!(error instanceof MercadoPagoApiError)) return false;
  res.status(error.status).json({ error: error.message });
  return true;
}

function validMercadoPagoWebhookSignature(input: {
  secret: string;
  signature: string | undefined;
  requestId: string | undefined;
  dataId: string;
}): boolean {
  if (!input.signature || !input.requestId) return false;
  const parts = Object.fromEntries(
    input.signature.split(",").flatMap((part) => {
      const [key, value, ...extra] = part.trim().split("=");
      return key && value && extra.length === 0 ? [[key.trim(), value.trim()]] : [];
    }),
  );
  const timestamp = parts.ts;
  const received = parts.v1;
  if (
    !timestamp ||
    !received ||
    !/^\d{1,16}$/.test(timestamp) ||
    !/^[a-f\d]{64}$/i.test(received) ||
    input.requestId.length > 100
  ) {
    return false;
  }
  const manifest = `id:${input.dataId};request-id:${input.requestId};ts:${timestamp};`;
  const expected = createHmac("sha256", input.secret)
    .update(manifest)
    .digest("hex");
  return timingSafeEqual(Buffer.from(expected, "hex"), Buffer.from(received, "hex"));
}

async function processMercadoPagoPaymentWebhook(paymentId: string): Promise<void> {
  const prepayment = await prisma.mercadoPagoPixPrepayment.findUnique({
    where: { externalPaymentId: paymentId },
  });
  if (prepayment) {
    await checkPixPrepayment(prepayment);
    return;
  }

  const transaction = await prisma.paymentTransaction.findUnique({
    where: { externalId: paymentId },
    include: {
      serviceRequest: {
        select: { id: true, providerId: true },
      },
    },
  });
  if (
    !transaction ||
    transaction.status !== "PENDING" ||
    !transaction.serviceRequest.providerId ||
    !["MERCADOPAGO_PIX", "MERCADOPAGO_CARD_CHECKOUT"].includes(
      transaction.method,
    )
  ) {
    return;
  }

  const payment = await mercadoPagoRequest<{
    id?: number | string;
    status?: string;
    transaction_amount?: number;
    currency_id?: string;
    external_reference?: string;
    payment_method_id?: string;
    payment_type_id?: string;
  }>(
    `/v1/payments/${encodeURIComponent(paymentId)}`,
    await getAccessToken(transaction.serviceRequest.providerId),
  );
  const amountMatches =
    Number.isFinite(payment.transaction_amount) &&
    Math.round((payment.transaction_amount as number) * 100) ===
      Math.round(Number(transaction.amount) * 100);
  const isCard = transaction.method === "MERCADOPAGO_CARD_CHECKOUT";
  if (
    String(payment.id) !== paymentId ||
    payment.external_reference !== transaction.serviceRequestId ||
    !amountMatches ||
    payment.currency_id?.toLowerCase() !== "brl" ||
    (isCard
      ? payment.payment_type_id !== "credit_card"
      : payment.payment_method_id !== "pix") ||
    typeof payment.status !== "string"
  ) {
    throw new MercadoPagoApiError(
      "Os dados do webhook Mercado Pago não correspondem à cobrança local",
      502,
    );
  }
  const status = payment.status.toLowerCase();
  const terminal = ["rejected", "cancelled", "refunded", "charged_back"];
  if (status !== "approved" && !terminal.includes(status)) return;
  await applyProviderPaymentStatus(
    transaction.id,
    transaction.serviceRequestId,
    isCard ? "MP_CHECKOUT" : "PIX",
    status === "approved" ? "PAID" : "FAILED",
    paymentId,
    [],
    isCard ? "checkout_transparent" : undefined,
  );
}

mercadoPagoWebhookRoutes.post(
  "/webhooks/mercadopago",
  asyncHandler(async (req, res) => {
    const parsed = z
      .object({
        type: z.string().optional(),
        data: z.object({ id: z.union([z.string(), z.number()]) }).optional(),
      })
      .passthrough()
      .safeParse(req.body);
    const payload = parsed.success ? parsed.data : undefined;
    const dataId = payload?.data ? String(payload.data.id) : "";
    if (!config.mercadoPagoWebhookSecret) {
      res.status(503).json({ error: "Webhook Mercado Pago não configurado" });
      return;
    }
    if (!dataId || !/^\d{1,30}$/.test(dataId)) {
      res.status(400).json({ error: "Notificação Mercado Pago inválida" });
      return;
    }
    if (
      !validMercadoPagoWebhookSignature({
        secret: config.mercadoPagoWebhookSecret,
        signature: req.header("x-signature") ?? undefined,
        requestId: req.header("x-request-id") ?? undefined,
        dataId,
      })
    ) {
      res.status(401).json({ error: "Assinatura Mercado Pago inválida" });
      return;
    }

    res.sendStatus(200);
    if (payload?.type !== "payment") return;
    setImmediate(() => {
      void processMercadoPagoPaymentWebhook(dataId).catch((error) => {
        logger.error("Falha ao processar webhook Mercado Pago", {
          paymentId: dataId,
          error: error instanceof Error ? error.message : "Erro desconhecido",
        });
      });
    });
  }),
);

oauthRouter.get(
  ["/callback", "/oauth/callback"],
  asyncHandler(async (req, res) => {
    const state = typeof req.query.state === "string" ? req.query.state : "";
    const code = typeof req.query.code === "string" ? req.query.code : "";
    if (!state || state.length > 200 || !code || code.length > 1000) {
      res.status(400).type("html").send("<h1>Autorização inválida</h1>");
      return;
    }
    if (req.query.error) {
      res
        .status(400)
        .type("html")
        .send("<h1>Autorização Mercado Pago cancelada</h1>");
      return;
    }

    const oauthState = await prisma.mercadoPagoOAuthState.findUnique({
      where: { stateHash: stateDigest(state) },
    });
    if (
      !oauthState ||
      oauthState.consumedAt ||
      oauthState.expiresAt <= new Date()
    ) {
      res
        .status(400)
        .type("html")
        .send("<h1>Solicitação de autorização expirada</h1>");
      return;
    }
    const consumed = await prisma.mercadoPagoOAuthState.updateMany({
      where: {
        id: oauthState.id,
        consumedAt: null,
        expiresAt: { gt: new Date() },
      },
      data: { consumedAt: new Date() },
    });
    if (consumed.count !== 1) {
      res
        .status(400)
        .type("html")
        .send("<h1>Solicitação de autorização já utilizada</h1>");
      return;
    }

    if (!isIntegrationConfigured() || !config.mercadoPagoRedirectUri) {
      res
        .status(503)
        .type("html")
        .send("<h1>Integração Mercado Pago não configurada</h1>");
      return;
    }
    const codeVerifier = decryptMercadoPagoSecret(
      oauthState.codeVerifierEncrypted,
    );
    let token: OAuthTokenResponse;
    try {
      token = await exchangeOAuthToken({
        grant_type: "authorization_code",
        code,
        redirect_uri: config.mercadoPagoRedirectUri,
        code_verifier: codeVerifier,
      });
    } catch (error) {
      logger.warn("Mercado Pago OAuth authorization-code exchange failed", {
        operation:
          error instanceof MercadoPagoApiError
            ? error.diagnostic.operation
            : undefined,
        status: error instanceof MercadoPagoApiError ? error.status : undefined,
        upstreamCode:
          error instanceof MercadoPagoApiError
            ? error.diagnostic.code
            : undefined,
      });
      throw error;
    }
    if (
      typeof token.access_token !== "string" ||
      typeof token.refresh_token !== "string" ||
      (typeof token.user_id !== "string" &&
        typeof token.user_id !== "number") ||
      typeof token.expires_in !== "number"
    ) {
      throw new MercadoPagoApiError(
        "Mercado Pago não retornou os dados de autorização esperados",
        502,
      );
    }
    try {
      await validateAccessTokenEnvironment(
        token.access_token,
        String(token.user_id),
      );
    } catch (error) {
      if (!(error instanceof MercadoPagoApiError) || error.status !== 409) {
        throw error;
      }
      logger.warn(
        "Mercado Pago OAuth returned a token for the wrong environment",
      );
      res
        .status(409)
        .type("html")
        .send(
          oauthResultPage({
            title: "Conta não conectada",
            message: config.mercadoPagoSandboxMode
              ? "Esta integração está em modo de testes. Autorize uma conta de vendedor de teste do Mercado Pago."
              : "Esta integração espera uma conta Mercado Pago de produção. Confira a conta e tente novamente.",
          }),
        );
      return;
    }

    await prisma.mercadoPagoConnection.upsert({
      where: { providerId: oauthState.providerId },
      create: {
        providerId: oauthState.providerId,
        mercadoPagoUserId: String(token.user_id),
        accessTokenEncrypted: encryptMercadoPagoSecret(token.access_token),
        refreshTokenEncrypted: encryptMercadoPagoSecret(token.refresh_token),
        publicKey: token.public_key ?? null,
        expiresAt: new Date(Date.now() + token.expires_in * 1000),
      },
      update: {
        mercadoPagoUserId: String(token.user_id),
        accessTokenEncrypted: encryptMercadoPagoSecret(token.access_token),
        refreshTokenEncrypted: encryptMercadoPagoSecret(token.refresh_token),
        publicKey: token.public_key ?? null,
        expiresAt: new Date(Date.now() + token.expires_in * 1000),
        terminalId: null,
      },
    });
    const appReturnUrl =
      "flowai:///provider/connect-onboarding?mercadopago=connected";
    res
      .set("Cache-Control", "no-store")
      .status(200)
      .type("html")
      .send(
        oauthResultPage({
          title: "Conta Mercado Pago conectada",
          message:
            "A autorização foi concluída. Estamos voltando ao Flowai para você continuar a configuração da Point Smart 2.",
          returnUrl: appReturnUrl,
        }),
      );
  }),
);

oauthRouter.get("/checkout-return", (req, res) => {
  const serviceId =
    typeof req.query.serviceId === "string" ? req.query.serviceId : "";
  if (!z.string().uuid().safeParse(serviceId).success) {
    res.status(400).type("text").send("Retorno de pagamento inválido.");
    return;
  }
  res
    .set("Cache-Control", "no-store")
    .redirect(
      303,
      `flowai:///client/ride-details/${serviceId}?checkout=returned`,
    );
});

router.use(requireAuth, userRateLimit);

router.get(
  "/public-config",
  asyncHandler(async (_req, res) => {
    const gateway = await getOnlinePaymentGateway();
    const enabled = gateway === "MERCADOPAGO" && isIntegrationConfigured();
    res.set("Cache-Control", "no-store").json({
      enabled,
      checkoutTransparentEnabled: enabled,
      pixPrepaymentEnabled: false,
      sandboxMode: config.mercadoPagoSandboxMode,
      rideFarePocCents: config.rideFarePocCents,
      gateway,
      provider: "mercadopago",
    });
  }),
);

router.get(
  "/cards/config",
  requireRole("CLIENT"),
  asyncHandler(async (_req, res) => {
    const status = mercadoPagoCardStorageStatus();
    res.set("Cache-Control", "no-store, private").json({
      enabled: status.enabled,
      publicKey: status.publicKey,
      sandboxMode: config.mercadoPagoSandboxMode,
      reason: status.reason,
    });
  }),
);

router.get(
  "/cards",
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const accessToken = config.mercadoPagoPlatformAccessToken;
    if (!accessToken) {
      res.status(503).json({
        error: "A carteira Mercado Pago não está configurada",
      });
      return;
    }
    const customer = await prisma.mercadoPagoCustomer.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true, externalCustomerId: true },
    });
    if (!customer) {
      res.set("Cache-Control", "no-store, private").json({ cards: [] });
      return;
    }
    type MercadoPagoCard = {
      id?: string;
      last_four_digits?: string;
      expiration_month?: number;
      expiration_year?: number;
      payment_method?: { name?: string };
    };
    const listCards = (customerId: string) =>
      mercadoPagoRequest<MercadoPagoCard[]>(
        `/v1/customers/${encodeURIComponent(customerId)}/cards`,
        accessToken,
      );
    let externalCustomerId = customer.externalCustomerId;
    let cards: MercadoPagoCard[];
    try {
      cards = await listCards(externalCustomerId);
    } catch (error) {
      if (
        config.mercadoPagoSandboxMode &&
        error instanceof MercadoPagoApiError &&
        error.status === 404 &&
        error.diagnostic.code === "not_found"
      ) {
        logger.warn(
          "Stored Mercado Pago sandbox customer was not found; recreating it for card listing",
          { upstreamStatus: error.status },
        );
        const account = await prisma.user.findUnique({
          where: { id: req.auth!.userId },
          select: { name: true },
        });
        let replacementCustomerId: string | null;
        try {
          replacementCustomerId = await findOrCreateMercadoPagoCustomer(
            undefined,
            account?.name ?? "",
            req.auth!.userId,
            accessToken,
          );
        } catch (retryError) {
          if (respondToMercadoPagoCredentialRejection(res, retryError)) return;
          throw retryError;
        }
        if (!replacementCustomerId) {
          res.status(409).json({
            error:
              "Já existe um cadastro Mercado Pago de teste não vinculado a esta conta. Entre em contato com o suporte.",
          });
          return;
        }
        await prisma.mercadoPagoCustomer.update({
          where: { id: customer.id },
          data: { externalCustomerId: replacementCustomerId },
        });
        externalCustomerId = replacementCustomerId;
        try {
          cards = await listCards(externalCustomerId);
        } catch (retryError) {
          if (respondToMercadoPagoCredentialRejection(res, retryError)) return;
          throw retryError;
        }
      } else {
        if (respondToMercadoPagoCredentialRejection(res, error)) return;
        throw error;
      }
    }
    if (!Array.isArray(cards)) {
      throw new MercadoPagoApiError(
        "Mercado Pago retornou uma lista de cartões inválida",
        502,
      );
    }
    res.set("Cache-Control", "no-store, private").json({
      cards: cards.flatMap((card) =>
        typeof card.id === "string" && card.id
          ? [
              {
                id: card.id,
                brand: card.payment_method?.name ?? "Cartão",
                last4:
                  typeof card.last_four_digits === "string" &&
                  /^\d{4}$/.test(card.last_four_digits)
                    ? card.last_four_digits
                    : null,
                expMonth: card.expiration_month ?? null,
                expYear: card.expiration_year ?? null,
              },
            ]
          : [],
      ),
    });
  }),
);

router.post(
  "/cards",
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const parsed = savedCardTokenSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: "Tokenização do cartão inválida" });
      return;
    }
    const accessToken = config.mercadoPagoPlatformAccessToken;
    if (!accessToken || !mercadoPagoCardStorageStatus().enabled) {
      res.status(503).json({
        error: "O cadastro de cartão Mercado Pago ainda não está habilitado",
      });
      return;
    }
    const client = await prisma.user.findUnique({
      where: { id: req.auth!.userId },
      select: { email: true, name: true },
    });
    const accountEmail = client?.email?.trim().toLowerCase();
    if (!accountEmail && !config.mercadoPagoSandboxMode) {
      res.status(409).json({
        error:
          "Cadastre um e-mail válido na conta do passageiro para salvar o cartão",
      });
      return;
    }
    const customerEmail = config.mercadoPagoSandboxMode
      ? undefined
      : accountEmail!;
    let customer = await prisma.mercadoPagoCustomer.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true, externalCustomerId: true },
    });
    const hasStoredCustomer = customer !== null;
    if (!customer) {
      let externalCustomerId: string | null;
      try {
        externalCustomerId = await findOrCreateMercadoPagoCustomer(
          customerEmail,
          client?.name ?? "",
          req.auth!.userId,
          accessToken,
        );
      } catch (error) {
        if (respondToMercadoPagoCredentialRejection(res, error)) return;
        throw error;
      }
      if (!externalCustomerId) {
        res.status(409).json({
          error:
            "Já existe um cadastro Mercado Pago não vinculado a esta conta. Entre em contato com o suporte para validar a titularidade.",
        });
        return;
      }
      try {
        customer = await prisma.mercadoPagoCustomer.create({
          data: {
            userId: req.auth!.userId,
            externalCustomerId,
          },
          select: { id: true, externalCustomerId: true },
        });
      } catch (error) {
        if (
          !(error instanceof Prisma.PrismaClientKnownRequestError) ||
          error.code !== "P2002"
        ) {
          throw error;
        }
        customer = await prisma.mercadoPagoCustomer.findUnique({
          where: { userId: req.auth!.userId },
          select: { id: true, externalCustomerId: true },
        });
        if (!customer) throw error;
      }
    }
    let externalCustomerId = customer.externalCustomerId;
    const saveCard = (customerId: string) =>
      mercadoPagoRequest<{
        id?: string;
        last_four_digits?: string;
        expiration_month?: number;
        expiration_year?: number;
        payment_method?: { name?: string };
      }>(
        `/v1/customers/${encodeURIComponent(customerId)}/cards`,
        accessToken,
        {
          method: "POST",
          body: JSON.stringify({ token: parsed.data.token }),
        },
      );
    let card: Awaited<ReturnType<typeof saveCard>>;
    try {
      card = await saveCard(externalCustomerId);
    } catch (error) {
      if (
        !hasStoredCustomer ||
        !config.mercadoPagoSandboxMode ||
        !isInaccessibleSandboxCustomer(error)
      ) {
        if (respondToMercadoPagoCredentialRejection(res, error)) return;
        throw error;
      }

      logger.warn(
        "Stored Mercado Pago sandbox customer was rejected; retrying with a test customer",
        { upstreamStatus: error.status },
      );
      let replacementCustomerId: string | null;
      try {
        replacementCustomerId = await findOrCreateMercadoPagoCustomer(
          customerEmail,
          client?.name ?? "",
          req.auth!.userId,
          accessToken,
        );
      } catch (retryError) {
        if (respondToMercadoPagoCredentialRejection(res, retryError)) return;
        throw retryError;
      }
      if (!replacementCustomerId) {
        res.status(409).json({
          error:
            "Já existe um cadastro Mercado Pago de teste não vinculado a esta conta. Entre em contato com o suporte.",
        });
        return;
      }
      try {
        card = await saveCard(replacementCustomerId);
      } catch (retryError) {
        if (respondToMercadoPagoCredentialRejection(res, retryError)) return;
        throw retryError;
      }
      externalCustomerId = replacementCustomerId;
    }
    if (typeof card.id !== "string" || !card.id) {
      throw new MercadoPagoApiError(
        "Mercado Pago não retornou o cartão salvo",
        502,
      );
    }
    await prisma.mercadoPagoCustomer.update({
      where: { id: customer.id },
      data: {
        ...(externalCustomerId !== customer.externalCustomerId
          ? { externalCustomerId }
          : {}),
        cardStorageConsentAt: new Date(),
        cardStorageConsentVersion: mercadoPagoCardConsentVersion,
      },
    });
    res.status(201).json({
      card: {
        id: card.id,
        brand: card.payment_method?.name ?? "Cartão",
        last4:
          typeof card.last_four_digits === "string" &&
          /^\d{4}$/.test(card.last_four_digits)
            ? card.last_four_digits
            : null,
        expMonth: card.expiration_month ?? null,
        expYear: card.expiration_year ?? null,
      },
    });
  }),
);

router.delete(
  "/cards/:cardId",
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const accessToken = config.mercadoPagoPlatformAccessToken;
    if (!accessToken) {
      res.status(503).json({
        error: "A carteira Mercado Pago não está configurada",
      });
      return;
    }
    const customer = await prisma.mercadoPagoCustomer.findUnique({
      where: { userId: req.auth!.userId },
      select: { externalCustomerId: true },
    });
    if (!customer) {
      res.status(404).json({ error: "Cartão não encontrado" });
      return;
    }
    try {
      await mercadoPagoRequest(
        `/v1/customers/${encodeURIComponent(customer.externalCustomerId)}/cards/${encodeURIComponent(req.params.cardId)}`,
        accessToken,
        { method: "DELETE" },
      );
    } catch (error) {
      if (respondToMercadoPagoCredentialRejection(res, error)) return;
      throw error;
    }
    res.sendStatus(204);
  }),
);

router.post(
  "/rides/pix-prepayments",
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    if (!config.mercadoPagoPlatformAccessToken) {
      res.status(503).json({
        error: "O recebimento Pix da plataforma não está configurado",
      });
      return;
    }
    const parsed = ridePixPrepaymentSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: "Dados da corrida inválidos" });
      return;
    }
    const clientKey = req.header("Idempotency-Key")?.trim();
    if (!clientKey || clientKey.length < 8 || clientKey.length > 100) {
      res.status(400).json({ error: "Envie uma chave Idempotency-Key válida" });
      return;
    }
    const idempotencyKey = createHash("sha256")
      .update(`${req.auth!.userId}:ride-pix:${clientKey}`)
      .digest("hex");
    const input = parsed.data;
    const requestHash = rideRequestHash(input);
    const existing = await prisma.mercadoPagoPixPrepayment.findUnique({
      where: { idempotencyKey },
    });
    if (existing && existing.requestHash !== requestHash) {
      res.status(409).json({
        error: "Idempotency-Key já usada para outra solicitação",
      });
      return;
    }
    if (
      existing &&
      (existing.clientId !== req.auth!.userId ||
        !["PENDING", "PAID"].includes(existing.status) ||
        existing.serviceRequestId != null ||
        (existing.status === "PENDING" && existing.expiresAt <= new Date()))
    ) {
      res.status(409).json({
        error:
          "Esta cobrança Pix expirou ou já foi utilizada. Tente novamente.",
        status: existing.status,
      });
      return;
    }
    const client = await prisma.user.findUnique({
      where: { id: req.auth!.userId },
      select: {
        email: true,
        pendingCancellationFee: true,
        pendingCardFareBalance: true,
      },
    });
    const payerEmail = client?.email?.trim();
    if (!payerEmail) {
      res.status(409).json({
        error:
          "Cadastre um e-mail válido na conta do passageiro para pagar por Pix",
      });
      return;
    }
    const quote = await quoteRide({
      originLat: input.originLat,
      originLng: input.originLng,
      destLat: input.destLat,
      destLng: input.destLng,
      category: input.category,
    });
    const baseFare = prepaymentFare(quote.baseFare);
    const amount =
      config.rideFarePocCents > 0
        ? baseFare
        : Math.round(
            (baseFare +
              Number(client?.pendingCancellationFee ?? 0) +
              Number(client?.pendingCardFareBalance ?? 0)) *
              100,
          ) / 100;
    const prepayment =
      existing ??
      (await prisma.mercadoPagoPixPrepayment.create({
        data: {
          clientId: req.auth!.userId,
          amount,
          requestHash,
          idempotencyKey,
          expiresAt: new Date(Date.now() + PIX_PREPAYMENT_TTL_MS),
        },
      }));
    if (prepayment.externalPaymentId && prepayment.qrCode) {
      res.set("Cache-Control", "no-store, private").json({
        prepaymentId: prepayment.id,
        status: prepayment.status,
        amount: Number(prepayment.amount),
        qrCode: prepayment.qrCode,
        qrCodeBase64: prepayment.qrCodeBase64,
        ticketUrl: prepayment.ticketUrl,
        expiresAt: prepayment.expiresAt,
      });
      return;
    }
    const payment = await mercadoPagoRequest<{
      id?: number | string;
      status?: string;
      payment_method_id?: string;
      point_of_interaction?: {
        transaction_data?: {
          qr_code?: string;
          qr_code_base64?: string;
          ticket_url?: string;
        };
      };
    }>("/v1/payments", config.mercadoPagoPlatformAccessToken, {
      method: "POST",
      headers: { "X-Idempotency-Key": idempotencyKey },
      body: JSON.stringify({
        transaction_amount: amount,
        description: "Pré-pagamento Pix de corrida VeloDireto",
        payment_method_id: "pix",
        external_reference: prepayment.id,
        date_of_expiration: prepayment.expiresAt.toISOString(),
        payer: { email: payerEmail },
      }),
    });
    if (
      payment.id == null ||
      payment.payment_method_id !== "pix" ||
      typeof payment.status !== "string"
    ) {
      throw new MercadoPagoApiError(
        "Mercado Pago não retornou os dados esperados do Pix",
        502,
      );
    }
    const qr = payment.point_of_interaction?.transaction_data;
    await prisma.mercadoPagoPixPrepayment.update({
      where: { id: prepayment.id },
      data: {
        externalPaymentId: String(payment.id),
        qrCode: qr?.qr_code ?? null,
        qrCodeBase64: qr?.qr_code_base64 ?? null,
        ticketUrl: qr?.ticket_url ?? null,
        providerPayload: {
          providerStatus: payment.status,
        } as Prisma.InputJsonValue,
      },
    });
    if (!qr?.qr_code && payment.status.toLowerCase() !== "approved") {
      throw new MercadoPagoApiError(
        "Mercado Pago não retornou o código Pix",
        502,
      );
    }
    if (payment.status.toLowerCase() === "approved") {
      await checkPixPrepayment({
        ...prepayment,
        externalPaymentId: String(payment.id),
      });
    }
    res
      .set("Cache-Control", "no-store, private")
      .status(existing ? 200 : 201)
      .json({
        prepaymentId: prepayment.id,
        status:
          payment.status.toLowerCase() === "approved" ? "PAID" : "PENDING",
        amount,
        qrCode: qr?.qr_code ?? null,
        qrCodeBase64: qr?.qr_code_base64 ?? null,
        ticketUrl: qr?.ticket_url ?? null,
        expiresAt: prepayment.expiresAt,
      });
  }),
);

router.get(
  "/rides/pix-prepayments/:prepaymentId/status",
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const prepayment = await prisma.mercadoPagoPixPrepayment.findUnique({
      where: { id: req.params.prepaymentId },
    });
    if (!prepayment || prepayment.clientId !== req.auth!.userId) {
      res.status(404).json({ error: "Cobrança Pix não encontrada" });
      return;
    }
    await checkPixPrepayment(prepayment);
    const updated = await prisma.mercadoPagoPixPrepayment.findUniqueOrThrow({
      where: { id: prepayment.id },
      select: { status: true, serviceRequestId: true },
    });
    res.set("Cache-Control", "no-store, private").json(updated);
  }),
);

router.get(
  "/oauth/authorize",
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    if (!isIntegrationConfigured()) {
      res.status(503).json({
        error: "A integração Mercado Pago não está configurada",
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

    const state = randomBytes(32).toString("base64url");
    const verifier = randomBytes(48).toString("base64url");
    const challenge = createHash("sha256").update(verifier).digest("base64url");
    await prisma.mercadoPagoOAuthState.create({
      data: {
        providerId: provider.id,
        stateHash: stateDigest(state),
        codeVerifierEncrypted: encryptMercadoPagoSecret(verifier),
        expiresAt: new Date(Date.now() + 10 * 60_000),
      },
    });
    const authorizationUrl = new URL(
      "https://auth.mercadopago.com/authorization",
    );
    authorizationUrl.search = new URLSearchParams({
      client_id: config.mercadoPagoClientId!,
      response_type: "code",
      platform_id: "mp",
      state,
      redirect_uri: config.mercadoPagoRedirectUri!,
      code_challenge: challenge,
      code_challenge_method: "S256",
    }).toString();
    res.set("Cache-Control", "no-store, private").json({
      authorizationUrl: authorizationUrl.toString(),
    });
  }),
);

router.get(
  "/status",
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: {
        mercadoPagoConnection: {
          select: {
            mercadoPagoUserId: true,
            terminalId: true,
            expiresAt: true,
          },
        },
      },
    });
    const connection = provider?.mercadoPagoConnection;
    res.set("Cache-Control", "no-store, private").json({
      connected: connection != null,
      mercadoPagoUserId: connection?.mercadoPagoUserId ?? null,
      terminalConfigured: connection?.terminalId != null,
      terminalId: connection?.terminalId ?? null,
      tokenExpiresAt: connection?.expiresAt.toISOString() ?? null,
    });
  }),
);

router.get(
  "/terminals",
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
    const accessToken = await getAccessToken(provider.id);
    const terminals = await listTerminals(accessToken);
    res.set("Cache-Control", "no-store, private").json({
      terminals: terminals.map((terminal) => ({
        id: terminal.id,
        posId: terminal.pos_id ?? null,
        storeId: terminal.store_id ?? null,
        operatingMode: terminal.operating_mode ?? "UNDEFINED",
      })),
    });
  }),
);

router.put(
  "/terminal",
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const parsed = terminalSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: "Identificador de terminal inválido" });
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
    const accessToken = await getAccessToken(provider.id);
    const terminals = await listTerminals(accessToken);
    const terminal = terminals.find(({ id }) => id === parsed.data.terminalId);
    if (!terminal) {
      res.status(404).json({
        error: "O terminal não pertence à conta Mercado Pago conectada",
      });
      return;
    }
    if (terminal.operating_mode !== "PDV") {
      const setup = await mercadoPagoRequest<{
        terminals?: Array<{ id: string; operating_mode: string }>;
      }>("/terminals/v1/setup", accessToken, {
        method: "PATCH",
        body: JSON.stringify({
          terminals: [{ id: terminal.id, operating_mode: "PDV" }],
        }),
      });
      if (
        !setup.terminals?.some(
          (item) => item.id === terminal.id && item.operating_mode === "PDV",
        )
      ) {
        res.status(502).json({
          error: "O Mercado Pago não confirmou o modo PDV do terminal",
        });
        return;
      }
    }
    await prisma.mercadoPagoConnection.update({
      where: { providerId: provider.id },
      data: { terminalId: terminal.id },
    });
    res.json({
      terminalId: terminal.id,
      operatingMode: "PDV",
      restartRequired: terminal.operating_mode !== "PDV",
    });
  }),
);

router.post(
  "/rides/:serviceId/point-order",
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const service = await paymentContext(req.params.serviceId);
    if (!service) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (!canAccessPayment(service, req.auth!.userId, req.auth!.role)) {
      res.status(403).json({ error: "Acesso negado" });
      return;
    }
    try {
      requireArrivedRide(service, "CARD");
      const connection = service.provider!.mercadoPagoConnection!;
      if (!connection.terminalId) {
        res.status(409).json({
          error: "Configure a Point Smart 2 na conta Mercado Pago conectada",
        });
        return;
      }
      const key = idempotencyKey(req, service.id);
      const amount = paymentAmount(service);
      const transaction = await createOrGetTransaction({
        serviceId: service.id,
        method: "MERCADOPAGO_POINT",
        amount,
        key: `mp-point:${key}`,
      });
      if (transaction.externalId) {
        res.json({
          orderId: transaction.externalId,
          amount,
          status: "PENDING",
        });
        return;
      }

      const accessToken = await getAccessToken(service.providerId!);
      const order = await mercadoPagoRequest<{
        id?: string;
        status?: string;
      }>("/v1/orders", accessToken, {
        method: "POST",
        headers: { "X-Idempotency-Key": key },
        body: JSON.stringify({
          type: "point",
          external_reference: service.id,
          expiration_time: "PT15M",
          description: "Pagamento de corrida",
          transactions: {
            payments: [{ amount: amount.toFixed(2) }],
          },
          config: {
            point: {
              terminal_id: connection.terminalId,
              print_on_terminal: "no_ticket",
            },
          },
        }),
      });
      if (typeof order.id !== "string" || !order.id) {
        throw new MercadoPagoApiError(
          "Mercado Pago não retornou o identificador do pedido Point",
          502,
        );
      }
      await prisma.paymentTransaction.update({
        where: { id: transaction.id },
        data: {
          externalId: order.id,
          providerPayload: {
            status: order.status ?? "created",
          } as Prisma.InputJsonValue,
        },
      });
      res.status(201).json({
        orderId: order.id,
        amount,
        status: order.status ?? "created",
      });
    } catch (error) {
      if (sendMercadoPagoError(res, error)) return;
      throw error;
    }
  }),
);

router.post(
  "/rides/:serviceId/pix",
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const service = await paymentContext(req.params.serviceId);
    if (!service) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (!canAccessPayment(service, req.auth!.userId, req.auth!.role)) {
      res.status(403).json({ error: "Acesso negado" });
      return;
    }
    try {
      requireArrivedRide(service, "PIX");
      const payerEmail = service.client.email?.trim();
      if (!payerEmail) {
        res.status(409).json({
          error:
            "Cadastre um e-mail válido na conta do passageiro para pagar por Pix",
        });
        return;
      }
      const key = idempotencyKey(req, service.id);
      const amount = paymentAmount(service);
      const platformFee = marketplaceFee(amount);
      const transaction = await createOrGetTransaction({
        serviceId: service.id,
        method: "MERCADOPAGO_PIX",
        amount,
        key: `mp-pix:${key}`,
      });
      const accessToken = await getAccessToken(service.providerId!);
      let payment: {
        id?: number | string;
        status?: string;
        point_of_interaction?: {
          transaction_data?: {
            qr_code?: string;
            qr_code_base64?: string;
            ticket_url?: string;
          };
        };
      };
      if (transaction.externalId) {
        payment = await mercadoPagoRequest(
          `/v1/payments/${encodeURIComponent(transaction.externalId)}`,
          accessToken,
        );
      } else {
        payment = await mercadoPagoRequest("/v1/payments", accessToken, {
          method: "POST",
          headers: { "X-Idempotency-Key": key },
          body: JSON.stringify({
            transaction_amount: amount,
            description: "Pagamento de corrida",
            payment_method_id: "pix",
            external_reference: service.id,
            payer: { email: payerEmail },
            ...(platformFee != null ? { application_fee: platformFee } : {}),
          }),
        });
      }
      if (payment.id == null || typeof payment.status !== "string") {
        throw new MercadoPagoApiError(
          "Mercado Pago não retornou os dados esperados do pagamento Pix",
          502,
        );
      }
      const paymentId = String(payment.id);
      const status = payment.status.toLowerCase();
      await prisma.paymentTransaction.update({
        where: { id: transaction.id },
        data: {
          externalId: paymentId,
          checkoutUrl:
            payment.point_of_interaction?.transaction_data?.ticket_url ?? null,
          providerPayload: { status } as Prisma.InputJsonValue,
        },
      });
      if (status === "approved") {
        await applyProviderPaymentStatus(
          transaction.id,
          service.id,
          "PIX",
          "PAID",
          paymentId,
        );
      } else if (
        ["rejected", "cancelled", "refunded", "charged_back"].includes(status)
      ) {
        await applyProviderPaymentStatus(
          transaction.id,
          service.id,
          "PIX",
          "FAILED",
          paymentId,
        );
      }
      res.status(transaction.externalId ? 200 : 201).json({
        paymentId,
        status,
        amount,
        qrCode: payment.point_of_interaction?.transaction_data?.qr_code ?? null,
        qrCodeBase64:
          payment.point_of_interaction?.transaction_data?.qr_code_base64 ??
          null,
        ticketUrl:
          payment.point_of_interaction?.transaction_data?.ticket_url ?? null,
      });
    } catch (error) {
      if (sendMercadoPagoError(res, error)) return;
      throw error;
    }
  }),
);

router.get(
  "/rides/:serviceId/card-config",
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const service = await paymentContext(req.params.serviceId);
    if (!service) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (!canAccessPayment(service, req.auth!.userId, req.auth!.role)) {
      res.status(403).json({ error: "Acesso negado" });
      return;
    }
    try {
      requireArrivedRide(service, "MP_CHECKOUT");
      const publicKey = service.provider?.mercadoPagoConnection?.publicKey;
      if (!publicKey) {
        res.status(409).json({
          error: "A conta Mercado Pago do motorista não retornou a chave pública",
        });
        return;
      }
      res.set("Cache-Control", "no-store, private").json({
        publicKey,
        amount: paymentAmount(service),
      });
    } catch (error) {
      if (sendMercadoPagoError(res, error)) return;
      throw error;
    }
  }),
);

router.post(
  "/rides/:serviceId/card",
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const parsed = rideCardPaymentSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: "Dados do cartão inválidos" });
      return;
    }
    const service = await paymentContext(req.params.serviceId);
    if (!service) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (!canAccessPayment(service, req.auth!.userId, req.auth!.role)) {
      res.status(403).json({ error: "Acesso negado" });
      return;
    }
    try {
      requireArrivedRide(service, "MP_CHECKOUT");
      const payerEmail = service.client.email?.trim();
      if (!payerEmail) {
        res.status(409).json({
          error: "Cadastre um e-mail válido na conta do passageiro para pagar com cartão",
        });
        return;
      }
      const key = idempotencyKey(req, service.id);
      const amount = paymentAmount(service);
      const platformFee = marketplaceFee(amount);
      const transaction = await createOrGetTransaction({
        serviceId: service.id,
        method: "MERCADOPAGO_CARD_CHECKOUT",
        amount,
        key: `mp-transparent:${key}`,
      });
      if (transaction.externalId) {
        res.status(409).json({
          error: "Esta tentativa de pagamento já foi enviada. Atualize o status da corrida.",
        });
        return;
      }
      const accessToken = await getAccessToken(service.providerId!);
      const payment = await mercadoPagoRequest<{
        id?: number | string;
        status?: string;
        transaction_amount?: number;
        currency_id?: string;
        external_reference?: string;
        payment_method_id?: string;
        payment_type_id?: string;
        status_detail?: string;
      }>("/v1/payments", accessToken, {
        method: "POST",
        headers: { "X-Idempotency-Key": key },
        body: JSON.stringify({
          transaction_amount: amount,
          token: parsed.data.token,
          description: "Pagamento de corrida",
          installments: 1,
          payment_method_id: parsed.data.paymentMethodId,
          ...(parsed.data.issuerId != null
            ? { issuer_id: parsed.data.issuerId }
            : {}),
          external_reference: service.id,
          ...(platformFee != null ? { application_fee: platformFee } : {}),
          payer: {
            email: payerEmail,
            identification: {
              type: "CPF",
              number: parsed.data.taxId,
            },
          },
        }),
      });
      if (
        payment.id == null ||
        typeof payment.status !== "string" ||
        !Number.isFinite(payment.transaction_amount) ||
        Math.round((payment.transaction_amount as number) * 100) !==
          Math.round(amount * 100) ||
        payment.currency_id?.toLowerCase() !== "brl" ||
        payment.external_reference !== service.id ||
        payment.payment_method_id !== parsed.data.paymentMethodId ||
        payment.payment_type_id !== "credit_card"
      ) {
        throw new MercadoPagoApiError(
          "Os dados do pagamento não correspondem ao valor e ao cartão da corrida",
          502,
        );
      }
      const externalId = String(payment.id);
      await prisma.paymentTransaction.update({
        where: { id: transaction.id },
        data: {
          externalId,
          providerPayload: {
            type: "checkout_transparent",
            statusDetail: payment.status_detail ?? null,
          } as Prisma.InputJsonValue,
        },
      });
      const status = payment.status.toLowerCase();
      if (status === "approved") {
        await applyProviderPaymentStatus(
          transaction.id,
          service.id,
          "MP_CHECKOUT",
          "PAID",
          externalId,
          [],
          "checkout_transparent",
        );
      } else if (
        ["rejected", "cancelled", "refunded", "charged_back"].includes(status)
      ) {
        await applyProviderPaymentStatus(
          transaction.id,
          service.id,
          "MP_CHECKOUT",
          "FAILED",
          externalId,
          [],
          "checkout_transparent",
        );
      }
      res.set("Cache-Control", "no-store, private").json({
        paymentId: externalId,
        paymentStatus:
          status === "approved"
            ? "PAID"
            : ["rejected", "cancelled", "refunded", "charged_back"].includes(
                  status,
                )
              ? "FAILED"
              : "PENDING",
        providerStatus: status,
        amount,
      });
    } catch (error) {
      if (sendMercadoPagoError(res, error)) return;
      throw error;
    }
  }),
);

router.post(
  "/rides/:serviceId/checkout-pro",
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const service = await paymentContext(req.params.serviceId);
    if (!service) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (!canAccessPayment(service, req.auth!.userId, req.auth!.role)) {
      res.status(403).json({ error: "Acesso negado" });
      return;
    }
    try {
      requireArrivedRide(service, "MP_CHECKOUT");
      const key = idempotencyKey(req, service.id);
      const amount = paymentAmount(service);
      const platformFee = marketplaceFee(amount);
      let transaction = await createOrGetTransaction({
        serviceId: service.id,
        method: "MERCADOPAGO_CHECKOUT_PRO",
        amount,
        key: `mp-checkout:${key}`,
      });

      if (transaction.status === "FAILED") {
        await prisma.$transaction(async (tx) => {
          const rideReset = await tx.serviceRequest.updateMany({
            where: {
              id: service.id,
              status: "COMPLETED",
              paymentMethod: "MP_CHECKOUT",
              paymentStatus: "FAILED",
            },
            data: { paymentStatus: "PENDING", paymentExternalId: null },
          });
          const transactionReset = await tx.paymentTransaction.updateMany({
            where: { id: transaction.id, status: "FAILED" },
            data: { status: "PENDING" },
          });
          if (rideReset.count !== 1 || transactionReset.count !== 1) {
            throw new MercadoPagoApiError(
              "A tentativa de pagamento já foi alterada. Atualize a corrida e tente novamente.",
              409,
            );
          }
        });
        transaction = { ...transaction, status: "PENDING" };
      }
      if (transaction.status !== "PENDING") {
        throw new MercadoPagoApiError(
          "Esta tentativa de pagamento não pode ser reutilizada",
          409,
        );
      }

      const accessToken = await getAccessToken(service.providerId!);
      let preference: {
        id?: string;
        init_point?: string;
      };
      if (transaction.externalId) {
        preference = await mercadoPagoRequest(
          `/checkout/preferences/${encodeURIComponent(transaction.externalId)}`,
          accessToken,
        );
      } else {
        preference = await mercadoPagoRequest(
          "/checkout/preferences",
          accessToken,
          {
            method: "POST",
            headers: { "X-Idempotency-Key": transaction.idempotencyKey },
            body: JSON.stringify({
              items: [
                {
                  title: "Corrida VeloDireto",
                  quantity: 1,
                  currency_id: "BRL",
                  unit_price: amount,
                },
              ],
              ...(platformFee != null ? { marketplace_fee: platformFee } : {}),
              payment_methods: {
                excluded_payment_types: [
                  { id: "debit_card" },
                  { id: "ticket" },
                  { id: "bank_transfer" },
                  { id: "atm" },
                  { id: "prepaid_card" },
                ],
              },
              external_reference: service.id,
              back_urls: {
                success: checkoutReturnUrl(service.id, "success"),
                failure: checkoutReturnUrl(service.id, "failure"),
                pending: checkoutReturnUrl(service.id, "pending"),
              },
              auto_return: "approved",
              ...(!config.mercadoPagoSandboxMode && service.client.email?.trim()
                ? { payer: { email: service.client.email.trim() } }
                : {}),
            }),
          },
        );
      }
      if (
        typeof preference.id !== "string" ||
        !preference.id ||
        typeof preference.init_point !== "string"
      ) {
        throw new MercadoPagoApiError(
          "Mercado Pago não retornou o link de pagamento do Checkout Pro",
          502,
        );
      }
      const checkoutUrl = new URL(preference.init_point);
      if (
        checkoutUrl.protocol !== "https:" ||
        ![
          "www.mercadopago.com.br",
          "checkout.mercadopago.com.br",
        ].includes(checkoutUrl.hostname)
      ) {
        throw new MercadoPagoApiError(
          "Mercado Pago retornou um link de checkout inválido",
          502,
        );
      }
      if (!transaction.externalId) {
        await prisma.paymentTransaction.update({
          where: { id: transaction.id },
          data: {
            externalId: preference.id,
            checkoutUrl: checkoutUrl.toString(),
            providerPayload: {
              type: "checkout_preference",
            } as Prisma.InputJsonValue,
          },
        });
      }
      res.set("Cache-Control", "no-store, private");
      res.status(transaction.externalId ? 200 : 201).json({
        preferenceId: preference.id,
        checkoutUrl: checkoutUrl.toString(),
        sandboxMode: config.mercadoPagoSandboxMode,
        amount,
        status: "PENDING",
      });
    } catch (error) {
      if (sendMercadoPagoError(res, error)) return;
      throw error;
    }
  }),
);

router.get(
  "/rides/:serviceId/status",
  asyncHandler(async (req, res) => {
    res.set("Cache-Control", "no-store, private");
    const service = await paymentContext(req.params.serviceId);
    if (!service) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (!canAccessPayment(service, req.auth!.userId, req.auth!.role)) {
      res.status(403).json({ error: "Acesso negado" });
      return;
    }
    const transactionMethods =
      service.paymentMethod === "CARD"
        ? ["MERCADOPAGO_POINT"]
        : service.paymentMethod === "PIX"
          ? ["MERCADOPAGO_PIX"]
          : service.paymentMethod === "MP_CHECKOUT"
            ? ["MERCADOPAGO_CARD_CHECKOUT", "MERCADOPAGO_CHECKOUT_PRO"]
            : [];
    const transaction = transactionMethods.length > 0
      ? await prisma.paymentTransaction.findFirst({
          where: {
            serviceRequestId: service.id,
            method: { in: transactionMethods },
          },
          orderBy: { createdAt: "desc" },
        })
      : null;
    if (
      !transaction ||
      transaction.status !== "PENDING" ||
      !transaction.externalId ||
      !service.providerId
    ) {
      res.json({
        paymentStatus: service.paymentStatus,
        paymentMethod: service.paymentMethod,
      });
      return;
    }

    try {
      const accessToken = await getAccessToken(service.providerId);
      if (transaction.method === "MERCADOPAGO_CARD_CHECKOUT") {
        const payment = await mercadoPagoRequest<{
          id?: number | string;
          status?: string;
          transaction_amount?: number;
          currency_id?: string;
          external_reference?: string;
          payment_type_id?: string;
        }>(
          `/v1/payments/${encodeURIComponent(transaction.externalId)}`,
          accessToken,
        );
        const amountMatches =
          Number.isFinite(payment.transaction_amount) &&
          Math.round((payment.transaction_amount as number) * 100) ===
            Math.round(Number(transaction.amount) * 100);
        if (
          String(payment.id) !== transaction.externalId ||
          payment.external_reference !== service.id ||
          !amountMatches ||
          payment.currency_id?.toLowerCase() !== "brl" ||
          payment.payment_type_id !== "credit_card" ||
          typeof payment.status !== "string"
        ) {
          throw new MercadoPagoApiError(
            "Os dados do pagamento não correspondem ao valor e à corrida",
            502,
          );
        }
        const status = payment.status.toLowerCase();
        if (status === "approved") {
          await applyProviderPaymentStatus(
            transaction.id,
            service.id,
            "MP_CHECKOUT",
            "PAID",
            transaction.externalId,
            [],
            "checkout_transparent",
          );
        } else if (
          ["rejected", "cancelled", "refunded", "charged_back"].includes(status)
        ) {
          await applyProviderPaymentStatus(
            transaction.id,
            service.id,
            "MP_CHECKOUT",
            "FAILED",
            transaction.externalId,
            [],
            "checkout_transparent",
          );
        }
        res.json({
          paymentStatus:
            status === "approved"
              ? "PAID"
              : ["rejected", "cancelled", "refunded", "charged_back"].includes(
                    status,
                  )
                ? "FAILED"
                : "PENDING",
          paymentMethod: service.paymentMethod,
          providerStatus: status,
        });
        return;
      }
      if (transaction.method === "MERCADOPAGO_CHECKOUT_PRO") {
        const search = await mercadoPagoRequest<{
          results?: Array<{
            id?: number | string;
            status?: string;
            preference_id?: string;
            external_reference?: string;
            transaction_amount?: number;
            payment_type_id?: string;
            currency_id?: string;
          }>;
        }>(
          `/v1/payments/search?external_reference=${encodeURIComponent(service.id)}&sort=date_created&criteria=desc&limit=50`,
          accessToken,
        );
        const payload =
          transaction.providerPayload &&
          typeof transaction.providerPayload === "object" &&
          !Array.isArray(transaction.providerPayload)
            ? (transaction.providerPayload as Record<string, unknown>)
            : {};
        const processedPaymentIds = new Set(
          Array.isArray(payload.processedPaymentIds)
            ? payload.processedPaymentIds.filter(
                (id): id is string => typeof id === "string",
              )
            : [],
        );
        const payment = search.results?.find(
          (result) =>
            result.preference_id === transaction.externalId &&
            result.external_reference === service.id &&
            result.id != null &&
            !processedPaymentIds.has(String(result.id)),
        );
        if (
          !payment ||
          payment.id == null ||
          typeof payment.status !== "string"
        ) {
          res.json({
            paymentStatus: "PENDING",
            paymentMethod: service.paymentMethod,
          });
          return;
        }
        const amountMatches =
          Number.isFinite(payment.transaction_amount) &&
          Math.round((payment.transaction_amount as number) * 100) ===
            Math.round(Number(transaction.amount) * 100);
        if (
          !amountMatches ||
          payment.currency_id?.toLowerCase() !== "brl" ||
          payment.payment_type_id !== "credit_card"
        ) {
          throw new MercadoPagoApiError(
            "Os dados do pagamento não correspondem ao valor da corrida",
            502,
          );
        }
        const status = payment.status.toLowerCase();
        if (status === "approved") {
          await applyProviderPaymentStatus(
            transaction.id,
            service.id,
            "MP_CHECKOUT",
            "PAID",
            String(payment.id),
            [...processedPaymentIds],
          );
        } else if (
          ["rejected", "cancelled", "refunded", "charged_back"].includes(status)
        ) {
          await applyProviderPaymentStatus(
            transaction.id,
            service.id,
            "MP_CHECKOUT",
            "FAILED",
            String(payment.id),
            [...processedPaymentIds],
          );
        }
        res.json({
          paymentStatus:
            status === "approved"
              ? "PAID"
              : ["rejected", "cancelled", "refunded", "charged_back"].includes(
                    status,
                  )
                ? "FAILED"
                : "PENDING",
          paymentMethod: service.paymentMethod,
          providerStatus: status,
        });
        return;
      }

      if (transaction.method === "MERCADOPAGO_POINT") {
        const order = await mercadoPagoRequest<{
          id?: string;
          status?: string;
        }>(
          `/v1/orders/${encodeURIComponent(transaction.externalId)}`,
          accessToken,
        );
        const status = order.status?.toLowerCase() ?? "unknown";
        if (status === "processed") {
          await applyProviderPaymentStatus(
            transaction.id,
            service.id,
            "CARD",
            "PAID",
            transaction.externalId,
          );
        } else if (
          ["failed", "expired", "cancelled", "canceled"].includes(status)
        ) {
          await applyProviderPaymentStatus(
            transaction.id,
            service.id,
            "CARD",
            "FAILED",
            transaction.externalId,
          );
        }
        res.json({
          paymentStatus:
            status === "processed"
              ? "PAID"
              : ["failed", "expired", "cancelled", "canceled"].includes(status)
                ? "FAILED"
                : "PENDING",
          providerStatus: status,
        });
        return;
      }

      const payment = await mercadoPagoRequest<{
        status?: string;
        point_of_interaction?: {
          transaction_data?: {
            qr_code?: string;
            qr_code_base64?: string;
            ticket_url?: string;
          };
        };
      }>(
        `/v1/payments/${encodeURIComponent(transaction.externalId)}`,
        accessToken,
      );
      const status = payment.status?.toLowerCase() ?? "unknown";
      if (status === "approved") {
        await applyProviderPaymentStatus(
          transaction.id,
          service.id,
          "PIX",
          "PAID",
          transaction.externalId,
        );
      } else if (
        ["rejected", "cancelled", "refunded", "charged_back"].includes(status)
      ) {
        await applyProviderPaymentStatus(
          transaction.id,
          service.id,
          "PIX",
          "FAILED",
          transaction.externalId,
        );
      }
      res.json({
        paymentStatus:
          status === "approved"
            ? "PAID"
            : ["rejected", "cancelled", "refunded", "charged_back"].includes(
                  status,
                )
              ? "FAILED"
              : "PENDING",
        providerStatus: status,
        qrCode: payment.point_of_interaction?.transaction_data?.qr_code ?? null,
        qrCodeBase64:
          payment.point_of_interaction?.transaction_data?.qr_code_base64 ??
          null,
        ticketUrl:
          payment.point_of_interaction?.transaction_data?.ticket_url ?? null,
      });
    } catch (error) {
      if (sendMercadoPagoError(res, error)) return;
      throw error;
    }
  }),
);

export default oauthRouter.use(router);
