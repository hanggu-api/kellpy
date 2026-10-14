import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import { Router } from "express";
import { Prisma } from "@prisma/client";
import { z } from "zod";
import { requireAuth, requireRole } from "../lib/auth";
import { asyncHandler } from "../lib/asyncHandler";
import { config } from "../lib/config";
import {
  pagBankRequest,
  pagBankBaseUrl,
  pagBankIdempotencyKey,
  pagBankSplitReceivers,
} from "../lib/pagbank";
import {
  PAGBANK_SANDBOX_SMS_TEST_BANK,
  pagBankSmsAuthorizationSchema,
  pagBankSmsStateHash,
  pagBankSmsTokenSchema,
} from "../lib/pagbankConnectSms";
import {
  decryptPagBankSecret,
  encryptPagBankSecret,
} from "../lib/pagbankEncryption";
import { prisma } from "../lib/prisma";
import { userRateLimit } from "../lib/rateLimit";
import { liveHub } from "../lib/ws";
import {
  getOnlinePaymentGateway,
  onlinePaymentGatewayAvailability,
} from "../lib/paymentGateway";

const router = Router();
const adminRouter = Router();

type CreatedApplication = {
  client_id?: string;
  client_secret?: string;
  account_id?: string;
};

type ConnectTokenResponse = {
  access_token?: string;
  refresh_token?: string;
  account_id?: string;
  expires_in?: string | number;
};

type ConnectSmsAuthorizationResponse = {
  id?: string;
  phone_number?: string;
  retry_after_seconds?: number;
};

type PagBankOrderResponse = {
  id?: string;
  charges?: Array<{
    id?: string;
    status?: string;
    amount?: { value?: number };
    qr_code?: { text?: string };
    payment_method?: {
      pix?: { qr_code?: { text?: string }; expiration_date?: string };
    };
    links?: Array<{ rel?: string; href?: string }>;
  }>;
  qr_codes?: Array<{
    text?: string;
    expiration_date?: string;
    links?: Array<{ rel?: string; href?: string }>;
  }>;
};

const cardTokenSchema = z.object({
  encryptedCard: z.string().min(40).max(8192),
  holderName: z.string().trim().min(2).max(100),
  taxId: z.string().regex(/^\d{11}$/),
  consent: z.literal(true),
}).strict();

function digestState(state: string): string {
  return createHash("sha256").update(state).digest("hex");
}

function connectSettings() {
  return prisma.pagBankPlatformApplication.findUnique({
    where: { id: "platform" },
  });
}

function asObject(value: Prisma.JsonValue | null): Record<string, unknown> {
  return value && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown>
    : {};
}

function pagBankWebhookNotificationUrl(): string {
  if (!config.pagbankWebhookUrl || !config.pagbankWebhookSecret) {
    throw new Error("URL ou segredo do webhook PagBank não configurado");
  }
  const webhookUrl = new URL(config.pagbankWebhookUrl);
  if (webhookUrl.protocol !== "https:") {
    throw new Error("A URL do webhook PagBank deve usar HTTPS");
  }
  webhookUrl.searchParams.set("secret", config.pagbankWebhookSecret);
  return webhookUrl.toString();
}

function isValidPagBankQrImageUrl(value: string | undefined): value is string {
  if (!value) return false;
  try {
    const imageUrl = new URL(value);
    return (
      imageUrl.origin === pagBankBaseUrl() &&
      /^\/qrcode\/[A-Z0-9-]+\/png$/i.test(imageUrl.pathname)
    );
  } catch {
    return false;
  }
}

async function getPagBankRide(
  serviceRequestId: string,
  clientId: string,
) {
  const service = await prisma.serviceRequest.findUnique({
    where: { id: serviceRequestId },
    include: {
      client: { select: { id: true, name: true, email: true } },
      provider: {
        select: {
          id: true,
          pagbankConnection: { select: { accountId: true } },
        },
      },
    },
  });
  if (
    !service ||
    service.clientId !== clientId ||
    service.paymentGateway !== "PAGBANK"
  ) {
    return {
      kind: "error" as const,
      error: "Corrida não encontrada",
      status: 404,
    };
  }
  if (service.status !== "COMPLETED") {
    return {
      kind: "error" as const,
      error: "O pagamento PagBank fica disponível após a conclusão da corrida.",
      status: 409,
    };
  }
  if (service.paymentStatus === "PAID") {
    return {
      kind: "error" as const,
      error: "Esta corrida já foi paga.",
      status: 409,
    };
  }
  if (!service.provider?.pagbankConnection) {
    return {
      kind: "error" as const,
      error: "O motorista ainda não conectou uma conta PagBank.",
      status: 409,
    };
  }
  const amountCents = Math.round(Number(service.finalAmount) * 100);
  if (!Number.isSafeInteger(amountCents) || amountCents <= 0) {
    return {
      kind: "error" as const,
      error: "Valor final da corrida inválido.",
      status: 409,
    };
  }
  const [application, platformToken] = await Promise.all([
    connectSettings(),
    Promise.resolve(config.pagbankPlatformAccessToken),
  ]);
  if (
    !application ||
    !platformToken ||
    !config.pagbankPaymentsEnabled ||
    !config.pagbankWebhookUrl ||
    !config.pagbankWebhookSecret ||
    config.pagbankWebhookSecret.length < 32 ||
    !config.pagbankEncryptionKey
  ) {
    return {
      kind: "error" as const,
      error: "A configuração PagBank ainda não está completa.",
      status: 503,
    };
  }
  return {
    kind: "ride" as const,
    service,
    amountCents,
    platformAccountId: application.accountId,
    driverAccountId: service.provider.pagbankConnection.accountId,
    platformFeeCents: Math.min(
      config.pagbankApplicationFeeCents,
      amountCents - 1,
    ),
  };
}

async function updateRidePaymentFromOrder(
  transactionId: string,
  status: "PAID" | "FAILED",
  chargeId: string | null,
): Promise<void> {
  const transaction = await prisma.paymentTransaction.findUnique({
    where: { id: transactionId },
    select: {
      id: true,
      serviceRequestId: true,
      serviceRequest: { select: { clientId: true } },
    },
  });
  if (!transaction) return;
  const now = new Date();
  const changed = await prisma.$transaction(async (tx) => {
    const paymentUpdate = await tx.paymentTransaction.updateMany({
      where: { id: transaction.id, status: { not: "PAID" } },
      data: { status },
    });
    if (!paymentUpdate.count) return false;
    const rideUpdate = await tx.serviceRequest.updateMany({
      where: {
        id: transaction.serviceRequestId,
        paymentGateway: "PAGBANK",
        paymentStatus: { not: "PAID" },
      },
      data: {
        paymentStatus: status,
        ...(status === "PAID"
          ? { paidAt: now, paymentExternalId: chargeId }
          : {}),
      },
    });
    return rideUpdate.count === 1;
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  if (changed) {
    liveHub.sendToService(transaction.serviceRequestId, "service:payment", {
      serviceId: transaction.serviceRequestId,
      paymentStatus: status,
    });
    liveHub.sendToUser(transaction.serviceRequest.clientId, "service:payment", {
      serviceId: transaction.serviceRequestId,
      paymentStatus: status,
    });
  }
}

adminRouter.use(requireAuth, requireRole("ADMIN"), userRateLimit);

adminRouter.get("/admin/configuration", asyncHandler(async (_req, res) => {
  const application = await connectSettings();
  res.json({
    sandbox: config.pagbankSandboxMode,
    applicationConfigured: Boolean(application),
    publicKeyConfigured: Boolean(application?.publicKey),
    canCreateApplication: Boolean(
      !application &&
      config.pagbankSandboxMode &&
      config.pagbankPlatformAccessToken &&
      config.pagbankConnectRedirectUri
    ),
    canCreatePublicKey: Boolean(
      application &&
      !application.publicKey &&
      config.pagbankPlatformAccessToken
    ),
    paymentsEnabled: config.pagbankPaymentsEnabled,
  });
}));

adminRouter.post("/admin/application", asyncHandler(async (req, res) => {
  const parsed = z.object({}).strict().safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: "Corpo da requisição inválido" });
    return;
  }
  if (!config.pagbankPlatformAccessToken || !config.pagbankConnectRedirectUri) {
    res.status(503).json({
      error: "Token da plataforma ou URL de callback PagBank não configurado",
    });
    return;
  }
  if (!config.pagbankSandboxMode) {
    res.status(409).json({
      error: "A criação automática da aplicação está habilitada somente no sandbox",
    });
    return;
  }
  encryptPagBankSecret("preflight");
  const redirect = new URL(config.pagbankConnectRedirectUri);
  if (
    redirect.protocol !== "https:" ||
    redirect.pathname !== "/api/v1/payments/pagbank/oauth/callback"
  ) {
    res.status(503).json({ error: "URL de callback PagBank inválida" });
    return;
  }
  const existing = await connectSettings();
  if (existing) {
    res.status(409).json({ error: "Aplicação PagBank já foi criada" });
    return;
  }
  const application = await pagBankRequest<CreatedApplication>(
    "/oauth2/application",
    {
      method: "POST",
      body: {
        name: "VeloDireto",
        description: "Plataforma de mobilidade VeloDireto",
        site: `${redirect.origin}`,
        redirect_uri: redirect.toString(),
      },
    },
  );
  if (
    !application.client_id ||
    !application.client_secret ||
    !application.account_id
  ) {
    throw new Error("Resposta PagBank incompleta ao criar aplicação Connect");
  }
  await prisma.pagBankPlatformApplication.create({
    data: {
      id: "platform",
      clientId: application.client_id,
      clientSecretEncrypted: encryptPagBankSecret(application.client_secret),
      accountId: application.account_id,
      redirectUri: redirect.toString(),
    },
  });
  res.status(201).json({
    created: true,
    clientIdConfigured: true,
    accountConfigured: true,
  });
}));

adminRouter.post("/admin/public-key", asyncHandler(async (_req, res) => {
  const key = await pagBankRequest<{ public_key?: string }>("/public-keys", {
    method: "POST",
    body: { type: "card" },
  });
  if (!key.public_key) {
    throw new Error("Resposta PagBank sem chave pública de cartão");
  }
  await prisma.pagBankPlatformApplication.updateMany({
    where: { id: "platform" },
    data: { publicKey: key.public_key },
  });
  res.json({ publicKey: key.public_key, sandbox: config.pagbankSandboxMode });
}));

router.get(
  "/checkout-config",
  requireAuth,
  userRateLimit,
  asyncHandler(async (_req, res) => {
    const [gateway, available] = await Promise.all([
      getOnlinePaymentGateway(),
      onlinePaymentGatewayAvailability(),
    ]);
    res.json({
      gateway,
      pagBankEnabled: gateway === "PAGBANK" && available.PAGBANK,
      sandbox: config.pagbankSandboxMode,
    });
  }),
);

router.post("/webhooks", asyncHandler(async (req, res) => {
  const expectedSecret = config.pagbankWebhookSecret;
  const providedSecret = req.query.secret;
  if (
    !expectedSecret ||
    expectedSecret.length < 32 ||
    typeof providedSecret !== "string"
  ) {
    res.status(401).json({ error: "Notificação PagBank não autorizada" });
    return;
  }
  const expectedBytes = Buffer.from(expectedSecret);
  const providedBytes = Buffer.from(providedSecret);
  if (
    expectedBytes.length !== providedBytes.length ||
    !timingSafeEqual(expectedBytes, providedBytes)
  ) {
    res.status(401).json({ error: "Notificação PagBank não autorizada" });
    return;
  }
  const orderId =
    typeof req.body?.id === "string" ? req.body.id.trim() : "";
  if (!/^ORDE_[A-Z0-9-]{8,100}$/i.test(orderId)) {
    res.status(400).json({ error: "Notificação PagBank inválida" });
    return;
  }
  const transaction = await prisma.paymentTransaction.findFirst({
    where: {
      externalId: orderId,
      method: { in: ["PAGBANK_PIX", "PAGBANK_CARD"] },
    },
    select: { id: true, amount: true },
  });
  if (!transaction) {
    res.sendStatus(204);
    return;
  }
  const current = await pagBankRequest<PagBankOrderResponse>(
    `/orders/${encodeURIComponent(orderId)}`,
  );
  if (current.id !== orderId) {
    res.status(502).json({ error: "Pedido PagBank consultado não corresponde" });
    return;
  }
  const charge = current.charges?.[0];
  const chargeStatus = charge?.status?.toUpperCase();
  if (chargeStatus === "PAID") {
    if (
      typeof charge?.amount?.value !== "number" ||
      charge.amount.value !== Math.round(Number(transaction.amount) * 100)
    ) {
      res.status(409).json({ error: "Valor da cobrança PagBank não confere" });
      return;
    }
    await updateRidePaymentFromOrder(transaction.id, "PAID", charge.id ?? null);
  } else if (["DECLINED", "CANCELED", "CANCELLED", "EXPIRED"].includes(
    chargeStatus ?? "",
  )) {
    await updateRidePaymentFromOrder(transaction.id, "FAILED", null);
  }
  res.sendStatus(200);
}));

router.get(
  "/cards/public-key",
  requireAuth,
  userRateLimit,
  requireRole("CLIENT"),
  asyncHandler(async (_req, res) => {
    const app = await connectSettings();
    if (app?.publicKey) {
      res.json({ publicKey: app.publicKey, sandbox: config.pagbankSandboxMode });
      return;
    }
    const key = await pagBankRequest<{ public_key?: string }>("/public-keys", {
      method: "POST",
      body: { type: "card" },
    });
    if (!key.public_key) {
      throw new Error("Resposta PagBank sem chave pública de cartão");
    }
    await prisma.pagBankPlatformApplication.updateMany({
      where: { id: "platform" },
      data: { publicKey: key.public_key },
    });
    res.json({ publicKey: key.public_key, sandbox: config.pagbankSandboxMode });
  }),
);

router.get(
  "/cards",
  requireAuth,
  userRateLimit,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const cards = await prisma.pagBankSavedCard.findMany({
      where: { userId: req.auth!.userId },
      orderBy: [{ isDefault: "desc" }, { createdAt: "desc" }],
      select: {
        id: true,
        brand: true,
        last4: true,
        expMonth: true,
        expYear: true,
        isDefault: true,
        createdAt: true,
      },
    });
    res.json({ cards });
  }),
);

router.post(
  "/cards",
  requireAuth,
  userRateLimit,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const parsed = cardTokenSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: "Dados do cartão inválidos" });
      return;
    }
    const card = await pagBankRequest<{
      id?: string;
      brand?: string;
      last_digits?: string;
      exp_month?: string;
      exp_year?: string;
      holder?: { name?: string };
    }>("/tokens/cards", {
      method: "POST",
      body: {
        encrypted: parsed.data.encryptedCard,
      },
    });
    if (
      !card.id ||
      !card.brand ||
      !card.last_digits ||
      !/^\d{4}$/.test(card.last_digits)
    ) {
      throw new Error("Resposta PagBank incompleta ao armazenar cartão");
    }
    const saved = await prisma.pagBankSavedCard.create({
      data: {
        userId: req.auth!.userId,
        tokenEncrypted: encryptPagBankSecret(card.id),
        holderName: card.holder?.name ?? parsed.data.holderName,
        holderTaxIdEncrypted: encryptPagBankSecret(parsed.data.taxId),
        brand: card.brand,
        last4: card.last_digits,
        expMonth: card.exp_month ? Number(card.exp_month) : null,
        expYear: card.exp_year ? Number(card.exp_year) : null,
      },
      select: {
        id: true,
        brand: true,
        last4: true,
        expMonth: true,
        expYear: true,
        isDefault: true,
      },
    });
    res.status(201).json({ card: saved });
  }),
);

router.delete(
  "/cards/:cardId",
  requireAuth,
  userRateLimit,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const result = await prisma.pagBankSavedCard.deleteMany({
      where: { id: req.params.cardId, userId: req.auth!.userId },
    });
    if (!result.count) {
      res.status(404).json({ error: "Cartão não encontrado" });
      return;
    }
    res.sendStatus(204);
  }),
);

router.get(
  "/rides/:serviceRequestId/payments/latest",
  requireAuth,
  userRateLimit,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const ride = await prisma.serviceRequest.findFirst({
      where: {
        id: req.params.serviceRequestId,
        clientId: req.auth!.userId,
        paymentGateway: "PAGBANK",
      },
      select: { id: true, paymentStatus: true },
    });
    if (!ride) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    const transaction = await prisma.paymentTransaction.findFirst({
      where: {
        serviceRequestId: ride.id,
        method: { in: ["PAGBANK_PIX", "PAGBANK_CARD"] },
      },
      orderBy: { createdAt: "desc" },
    });
    if (!transaction) {
      res.json({ paymentStatus: ride.paymentStatus, payment: null });
      return;
    }
    if (transaction.status === "PENDING" && transaction.externalId) {
      const order = await pagBankRequest<PagBankOrderResponse>(
        `/orders/${encodeURIComponent(transaction.externalId)}`,
      );
      if (order.id !== transaction.externalId) {
        throw new Error("Pedido PagBank consultado não corresponde");
      }
      const charge = order.charges?.[0];
      const status = charge?.status?.toUpperCase();
      if (
        status === "PAID" &&
        charge?.amount?.value === Math.round(Number(transaction.amount) * 100)
      ) {
        await updateRidePaymentFromOrder(
          transaction.id,
          "PAID",
          charge.id ?? null,
        );
      } else if (["DECLINED", "CANCELED", "CANCELLED", "EXPIRED"].includes(
        status ?? "",
      )) {
        await updateRidePaymentFromOrder(transaction.id, "FAILED", null);
      }
    }
    const fresh = await prisma.paymentTransaction.findUnique({
      where: { id: transaction.id },
      select: { status: true, externalId: true, providerPayload: true },
    });
    const stored = asObject(fresh?.providerPayload ?? null);
    res.json({
      paymentStatus: fresh?.status ?? ride.paymentStatus,
      payment: fresh?.externalId
        ? {
            orderId: fresh.externalId,
            ...(typeof stored.chargeId === "string"
              ? { chargeId: stored.chargeId }
              : {}),
            ...(typeof stored.qrCode === "string"
              ? { qrCode: stored.qrCode }
              : {}),
            ...(typeof stored.qrCodeImageUrl === "string"
              ? { qrCodeImageUrl: stored.qrCodeImageUrl }
              : {}),
            ...(typeof stored.expiresAt === "string"
              ? { expiresAt: stored.expiresAt }
              : {}),
          }
        : null,
    });
  }),
);

router.post(
  "/rides/:serviceRequestId/payments",
  requireAuth,
  userRateLimit,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const parsed = z.object({
      method: z.enum(["PIX", "CARD"]),
      savedCardId: z.string().uuid().optional(),
      securityCode: z.string().regex(/^\d{3,4}$/).optional(),
    }).strict().safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: "Dados do pagamento inválidos" });
      return;
    }
    const ride = await getPagBankRide(
      req.params.serviceRequestId,
      req.auth!.userId,
    );
    if (ride.kind === "error") {
      res.status(ride.status).json({ error: ride.error });
      return;
    }
    const expectedMethod =
      parsed.data.method === "PIX" ? "PAGBANK_PIX" : "PAGBANK_CARD";
    if (ride.service.paymentMethod !== expectedMethod) {
      res.status(409).json({
        code: "PAYMENT_METHOD_MISMATCH",
        error: "A forma de pagamento desta corrida é diferente.",
      });
      return;
    }
    if (!ride.service.client.email) {
      res.status(409).json({
        code: "CUSTOMER_EMAIL_REQUIRED",
        error: "Cadastre um e-mail antes de pagar pelo PagBank.",
      });
      return;
    }
    if (
      parsed.data.method === "CARD" &&
      !parsed.data.savedCardId
    ) {
      res.status(400).json({
        error: "Selecione um cartão salvo.",
      });
      return;
    }
    const split = pagBankSplitReceivers({
      platformAccountId: ride.platformAccountId,
      driverAccountId: ride.driverAccountId,
      totalCents: ride.amountCents,
      platformFeeCents: ride.platformFeeCents,
    });
    const savedCard = parsed.data.method === "CARD"
      ? await prisma.pagBankSavedCard.findFirst({
          where: {
            id: parsed.data.savedCardId!,
            userId: req.auth!.userId,
          },
        })
      : null;
    if (parsed.data.method === "CARD" && !savedCard) {
      res.status(404).json({ error: "Cartão salvo não encontrado" });
      return;
    }
    const cardholderTaxId = savedCard?.holderTaxIdEncrypted
      ? decryptPagBankSecret(savedCard.holderTaxIdEncrypted)
      : null;
    if (parsed.data.method === "CARD" && !cardholderTaxId) {
      res.status(409).json({
        code: "CARD_HOLDER_DATA_REQUIRED",
        error: "Atualize os dados deste cartão para usá-lo no PagBank.",
      });
      return;
    }
    const idempotencyHeader = req.header("idempotency-key")?.trim() ?? "";
    if (!/^[A-Za-z0-9_-]{8,128}$/.test(idempotencyHeader)) {
      res.status(400).json({
        code: "IDEMPOTENCY_KEY_REQUIRED",
        error: "Envie uma chave Idempotency-Key válida para iniciar o pagamento.",
      });
      return;
    }
    const requestKey = pagBankIdempotencyKey(
      `${req.auth!.userId}:${ride.service.id}:${parsed.data.method}:${idempotencyHeader}`,
    );
    const activeTransaction = await prisma.paymentTransaction.findFirst({
      where: {
        serviceRequestId: ride.service.id,
        method: expectedMethod,
        status: "PENDING",
      },
      orderBy: { createdAt: "desc" },
    });
    if (activeTransaction?.externalId) {
      const stored = asObject(activeTransaction.providerPayload);
      res.json({
        paymentStatus: activeTransaction.status,
        orderId: activeTransaction.externalId,
        ...(typeof stored.qrCode === "string" ? { qrCode: stored.qrCode } : {}),
        ...(typeof stored.qrCodeImageUrl === "string"
          ? { qrCodeImageUrl: stored.qrCodeImageUrl }
          : {}),
        ...(typeof stored.expiresAt === "string"
          ? { expiresAt: stored.expiresAt }
          : {}),
      });
      return;
    }
    if (activeTransaction) {
      res.status(409).json({
        code: "PAYMENT_REQUEST_IN_PROGRESS",
        error: "A criação deste pagamento já foi iniciada. Aguarde e consulte novamente.",
      });
      return;
    }
    let transaction = await prisma.paymentTransaction.findUnique({
      where: { idempotencyKey: requestKey },
    });
    if (transaction?.externalId) {
      const stored = asObject(transaction.providerPayload);
      res.json({
        paymentStatus: transaction.status,
        orderId: transaction.externalId,
        ...(typeof stored.qrCode === "string" ? { qrCode: stored.qrCode } : {}),
        ...(typeof stored.qrCodeImageUrl === "string"
          ? { qrCodeImageUrl: stored.qrCodeImageUrl }
          : {}),
        ...(typeof stored.expiresAt === "string"
          ? { expiresAt: stored.expiresAt }
          : {}),
      });
      return;
    }
    if (transaction?.status === "PENDING") {
      res.status(409).json({
        code: "PAYMENT_REQUEST_IN_PROGRESS",
        error: "A criação deste pagamento já foi iniciada. Aguarde e consulte novamente.",
      });
      return;
    }
    if (transaction) {
      transaction = await prisma.paymentTransaction.update({
        where: { id: transaction.id },
        data: { status: "PENDING", providerPayload: Prisma.JsonNull },
      });
    } else {
      try {
        transaction = await prisma.paymentTransaction.create({
          data: {
            serviceRequestId: ride.service.id,
            method: expectedMethod,
            amount: ride.amountCents / 100,
            idempotencyKey: requestKey,
            status: "PENDING",
          },
        });
      } catch (error) {
        if (
          !(error instanceof Prisma.PrismaClientKnownRequestError) ||
          error.code !== "P2002"
        ) {
          throw error;
        }
        const collision = await prisma.paymentTransaction.findUnique({
          where: { idempotencyKey: requestKey },
        });
        if (!collision) throw error;
        res.status(409).json({
          code: "PAYMENT_REQUEST_IN_PROGRESS",
          error: "A criação deste pagamento já foi iniciada. Aguarde e consulte novamente.",
        });
        return;
      }
    }

    const customer = {
      name: ride.service.client.name,
      email: ride.service.client.email,
      ...(cardholderTaxId ? { tax_id: cardholderTaxId } : {}),
    };
    const paymentMethod = parsed.data.method === "PIX"
      ? {
          type: "PIX",
          pix: {
            expiration_date: new Date(Date.now() + 30 * 60 * 1000).toISOString(),
          },
        }
        : {
            type: "CREDIT_CARD",
            installments: 1,
            capture: true,
            card: {
              id: decryptPagBankSecret(savedCard!.tokenEncrypted),
              ...(parsed.data.securityCode
                ? { security_code: parsed.data.securityCode }
                : {}),
              store: false,
              holder: {
                name: savedCard!.holderName ?? ride.service.client.name,
                tax_id: cardholderTaxId!,
              },
            },
          };
    const requestBody = {
      reference_id: `ride-${ride.service.id}`,
      customer,
      items: [{
        reference_id: ride.service.id,
        name: `Corrida ${ride.service.id.slice(0, 8)}`,
        quantity: 1,
        unit_amount: ride.amountCents,
      }],
      notification_urls: [pagBankWebhookNotificationUrl()],
      charges: [{
        reference_id: `payment-${transaction.id}`,
        description: `Pagamento da corrida ${ride.service.id.slice(0, 8)}`,
        amount: { value: ride.amountCents, currency: "BRL" },
        payment_method: paymentMethod,
        splits: {
          ...split,
          receivers: split.receivers.map((receiver) => ({
            ...receiver,
            configurations: { custody: { apply: false } },
          })),
        },
      }],
    };
    let order: PagBankOrderResponse;
    try {
      order = await pagBankRequest<PagBankOrderResponse>("/orders", {
        method: "POST",
        body: requestBody,
        headers: { "x-idempotency-key": requestKey },
      });
    } catch (error) {
      await prisma.paymentTransaction.updateMany({
        where: { id: transaction.id, status: "PENDING", externalId: null },
        data: {
          status: "FAILED",
          providerPayload: { provider: "pagbank", result: "request_failed" },
        },
      });
      throw error;
    }
    const charge = order.charges?.[0];
    if (!order.id || !charge?.id) {
      await prisma.paymentTransaction.update({
        where: { id: transaction.id },
        data: {
          status: "FAILED",
          providerPayload: { provider: "pagbank", result: "invalid_response" },
        },
      });
      throw new Error("Resposta PagBank incompleta ao criar cobrança");
    }
    const qrCode =
      order.qr_codes?.[0]?.text ??
      charge.qr_code?.text ??
      charge.payment_method?.pix?.qr_code?.text;
    const expiresAt =
      order.qr_codes?.[0]?.expiration_date ??
      charge.payment_method?.pix?.expiration_date;
    const responseQrCodeImageUrl =
      order.qr_codes?.[0]?.links?.find((link) =>
        link.rel?.toUpperCase() === "QRCODE.PNG"
      )?.href ??
      charge.links?.find((link) =>
        link.rel?.toUpperCase() === "QRCODE.PNG"
      )?.href;
    const qrCodeImageUrl = isValidPagBankQrImageUrl(responseQrCodeImageUrl)
      ? responseQrCodeImageUrl
      : undefined;
    const chargeStatus = charge.status?.toUpperCase();
    const transactionStatus =
      chargeStatus === "PAID"
        ? "PAID"
        : ["DECLINED", "CANCELED", "CANCELLED", "EXPIRED"].includes(
            chargeStatus ?? "",
          )
          ? "FAILED"
          : "PENDING";
    await prisma.paymentTransaction.update({
      where: { id: transaction.id },
      data: {
        externalId: order.id,
        checkoutUrl: null,
        status: transactionStatus,
        providerPayload: {
          provider: "pagbank",
          orderId: order.id,
          chargeId: charge.id,
          chargeStatus: chargeStatus ?? "UNKNOWN",
          ...(qrCode ? { qrCode } : {}),
          ...(qrCodeImageUrl ? { qrCodeImageUrl } : {}),
          ...(expiresAt ? { expiresAt } : {}),
        },
      },
    });
    if (transactionStatus === "PAID") {
      await updateRidePaymentFromOrder(transaction.id, "PAID", charge.id);
    } else if (transactionStatus === "FAILED") {
      await updateRidePaymentFromOrder(transaction.id, "FAILED", null);
    }
    res.status(201).json({
      paymentStatus: transactionStatus,
      orderId: order.id,
      ...(qrCode ? { qrCode } : {}),
      ...(qrCodeImageUrl ? { qrCodeImageUrl } : {}),
      ...(expiresAt ? { expiresAt } : {}),
    });
  }),
);

router.post(
  "/connect",
  requireAuth,
  userRateLimit,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
  const app = await connectSettings();
  if (!app) {
    res.status(503).json({ error: "Aplicação PagBank ainda não configurada" });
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
  await prisma.pagBankOAuthState.create({
    data: {
      providerId: provider.id,
      stateHash: digestState(state),
      expiresAt: new Date(Date.now() + 10 * 60 * 1000),
    },
  });
  const authorize = new URL(
    config.pagbankSandboxMode
      ? "https://connect.sandbox.pagbank.com.br/oauth2/authorize"
      : "https://connect.pagbank.com.br/oauth2/authorize",
  );
  authorize.search = new URLSearchParams({
    response_type: "code",
    client_id: app.clientId,
    redirect_uri: app.redirectUri,
    scope: "payments.read payments.create payments.refund accounts.read",
    state,
  }).toString();
  res.json({ authorizationUrl: authorize.toString() });
  }),
);

router.post(
  "/connect/sms/authorize",
  requireAuth,
  userRateLimit,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    if (!config.pagbankSandboxMode) {
      res.status(409).json({
        error: "A simulação de Connect via SMS está disponível somente no Sandbox",
      });
      return;
    }
    if (!config.pagbankPlatformAccessToken) {
      res.status(503).json({ error: "Token PagBank Sandbox não configurado" });
      return;
    }
    const parsed = pagBankSmsAuthorizationSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: "E-mail do vendedor Sandbox inválido" });
      return;
    }
    const [app, provider] = await Promise.all([
      connectSettings(),
      prisma.provider.findUnique({
        where: { userId: req.auth!.userId },
        select: { id: true },
      }),
    ]);
    if (!app) {
      res.status(503).json({ error: "Aplicação PagBank ainda não configurada" });
      return;
    }
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    const authorization = await pagBankRequest<ConnectSmsAuthorizationResponse>(
      "/oauth2/authorize/sms",
      {
        method: "POST",
        headers: {
          X_CLIENT_ID: app.clientId,
          X_CLIENT_SECRET: decryptPagBankSecret(app.clientSecretEncrypted),
        },
        body: PAGBANK_SANDBOX_SMS_TEST_BANK,
      },
    );
    if (!authorization.id) {
      throw new Error("Resposta PagBank incompleta ao solicitar autorização SMS");
    }
    const email = parsed.data.email.toLowerCase();
    await prisma.pagBankOAuthState.create({
      data: {
        providerId: provider.id,
        stateHash: pagBankSmsStateHash(provider.id, email, authorization.id),
        expiresAt: new Date(Date.now() + 10 * 60 * 1000),
      },
    });
    res.status(201).json({
      authorizationId: authorization.id,
      phoneNumber: authorization.phone_number ?? null,
      retryAfterSeconds: authorization.retry_after_seconds ?? null,
      sandbox: true,
    });
  }),
);

router.post(
  "/connect/sms/token",
  requireAuth,
  userRateLimit,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    if (!config.pagbankSandboxMode) {
      res.status(409).json({
        error: "A simulação de Connect via SMS está disponível somente no Sandbox",
      });
      return;
    }
    if (!config.pagbankPlatformAccessToken) {
      res.status(503).json({ error: "Token PagBank Sandbox não configurado" });
      return;
    }
    const parsed = pagBankSmsTokenSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: "Dados de confirmação SMS inválidos" });
      return;
    }
    const [app, provider] = await Promise.all([
      connectSettings(),
      prisma.provider.findUnique({
        where: { userId: req.auth!.userId },
        select: { id: true },
      }),
    ]);
    if (!app) {
      res.status(503).json({ error: "Aplicação PagBank ainda não configurada" });
      return;
    }
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    const stateHash = pagBankSmsStateHash(
      provider.id,
      parsed.data.email,
      parsed.data.authorizationId,
    );
    const pendingAuthorization = await prisma.pagBankOAuthState.findUnique({
      where: { stateHash },
      select: { id: true, consumedAt: true, expiresAt: true },
    });
    if (
      !pendingAuthorization ||
      pendingAuthorization.consumedAt ||
      pendingAuthorization.expiresAt.getTime() <= Date.now()
    ) {
      res.status(400).json({
        error: "Autorização SMS expirada ou já utilizada; solicite outra",
      });
      return;
    }
    const consumed = await prisma.pagBankOAuthState.updateMany({
      where: {
        id: pendingAuthorization.id,
        consumedAt: null,
        expiresAt: { gt: new Date() },
      },
      data: { consumedAt: new Date() },
    });
    if (!consumed.count) {
      res.status(400).json({
        error: "Autorização SMS expirada ou já utilizada; solicite outra",
      });
      return;
    }
    const tokens = await pagBankRequest<ConnectTokenResponse>(
      "/oauth2/token",
      {
        method: "POST",
        headers: {
          X_CLIENT_ID: app.clientId,
          X_CLIENT_SECRET: decryptPagBankSecret(app.clientSecretEncrypted),
        },
        body: {
          grant_type: "sms",
          email: parsed.data.email,
          authorization_id: parsed.data.authorizationId,
          sms_code: parsed.data.smsCode,
        },
      },
    );
    if (!tokens.access_token || !tokens.refresh_token || !tokens.account_id) {
      throw new Error("Resposta PagBank incompleta ao confirmar autorização SMS");
    }
    const expiresIn = Number(tokens.expires_in);
    if (!Number.isSafeInteger(expiresIn) || expiresIn <= 0) {
      throw new Error("Expiração do token PagBank inválida");
    }
    await prisma.pagBankConnection.upsert({
      where: { providerId: provider.id },
      create: {
        providerId: provider.id,
        accountId: tokens.account_id,
        accessTokenEncrypted: encryptPagBankSecret(tokens.access_token),
        refreshTokenEncrypted: encryptPagBankSecret(tokens.refresh_token),
        expiresAt: new Date(Date.now() + expiresIn * 1000),
      },
      update: {
        accountId: tokens.account_id,
        accessTokenEncrypted: encryptPagBankSecret(tokens.access_token),
        refreshTokenEncrypted: encryptPagBankSecret(tokens.refresh_token),
        expiresAt: new Date(Date.now() + expiresIn * 1000),
      },
    });
    res.json({ connected: true, sandbox: true });
  }),
);

router.get(
  "/connection",
  requireAuth,
  userRateLimit,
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
    const connection = await prisma.pagBankConnection.findUnique({
      where: { providerId: provider.id },
      select: { accountId: true, expiresAt: true, updatedAt: true },
    });
    res.json({
      connected: Boolean(connection),
      sandbox: config.pagbankSandboxMode,
      smsTestEnabled: config.pagbankSandboxMode,
      accountId: connection?.accountId ?? null,
      expiresAt: connection?.expiresAt ?? null,
      updatedAt: connection?.updatedAt ?? null,
    });
  }),
);

router.delete(
  "/connection",
  requireAuth,
  userRateLimit,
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
    await prisma.pagBankConnection.deleteMany({
      where: { providerId: provider.id },
    });
    res.status(204).end();
  }),
);

router.get("/oauth/callback", asyncHandler(async (req, res) => {
  const parsed = z.object({
    code: z.string().min(1).max(4096),
    state: z.string().min(32).max(256),
  }).safeParse(req.query);
  if (!parsed.success) {
    res.status(400).json({ error: "Callback PagBank inválido" });
    return;
  }
  const stateHash = digestState(parsed.data.state);
  const oauthState = await prisma.pagBankOAuthState.findUnique({
    where: { stateHash },
    include: { provider: { select: { id: true } } },
  });
  if (
    !oauthState ||
    oauthState.consumedAt ||
    oauthState.expiresAt.getTime() <= Date.now()
  ) {
    res.status(400).json({ error: "Estado OAuth expirado ou já utilizado" });
    return;
  }
  const app = await connectSettings();
  if (!app) {
    res.status(503).json({ error: "Aplicação PagBank não configurada" });
    return;
  }
  const consumed = await prisma.pagBankOAuthState.updateMany({
    where: { id: oauthState.id, consumedAt: null, expiresAt: { gt: new Date() } },
    data: { consumedAt: new Date() },
  });
  if (!consumed.count) {
    res.status(400).json({ error: "Estado OAuth já utilizado" });
    return;
  }
  const clientSecret = decryptPagBankSecret(app.clientSecretEncrypted);
  const tokens = await pagBankRequest<ConnectTokenResponse>("/oauth2/token", {
    method: "POST",
    headers: {
      X_CLIENT_ID: app.clientId,
      X_CLIENT_SECRET: clientSecret,
    },
    body: {
      grant_type: "authorization_code",
      code: parsed.data.code,
      redirect_uri: app.redirectUri,
    },
  });
  if (!tokens.access_token || !tokens.refresh_token || !tokens.account_id) {
    throw new Error("Resposta PagBank incompleta ao trocar o código OAuth");
  }
  const expiresIn = Number(tokens.expires_in);
  if (!Number.isSafeInteger(expiresIn) || expiresIn <= 0) {
    throw new Error("Expiração do token PagBank inválida");
  }
  await prisma.pagBankConnection.upsert({
    where: { providerId: oauthState.providerId },
    create: {
      providerId: oauthState.providerId,
      accountId: tokens.account_id,
      accessTokenEncrypted: encryptPagBankSecret(tokens.access_token),
      refreshTokenEncrypted: encryptPagBankSecret(tokens.refresh_token),
      expiresAt: new Date(Date.now() + expiresIn * 1000),
    },
    update: {
      accountId: tokens.account_id,
      accessTokenEncrypted: encryptPagBankSecret(tokens.access_token),
      refreshTokenEncrypted: encryptPagBankSecret(tokens.refresh_token),
      expiresAt: new Date(Date.now() + expiresIn * 1000),
    },
  });
  res.json({ connected: true });
}));

export const pagBankAdminRoutes = adminRouter;
export default router;
