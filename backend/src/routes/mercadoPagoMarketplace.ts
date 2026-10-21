import { createHash, randomBytes } from "node:crypto";
import { Router } from "express";
import { z } from "zod";
import { requireAuth, requireRole } from "../lib/auth";
import { asyncHandler } from "../lib/asyncHandler";
import { config } from "../lib/config";
import {
  decryptMercadoPagoSecret,
  encryptMercadoPagoSecret,
} from "../lib/mercadoPagoCredentials";
import { prisma } from "../lib/prisma";
import logger from "../lib/logger";
import { verifyMercadoPagoWebhookSignature } from "../lib/mercadoPagoWebhookSignature";

const router = Router();
const mercadoPagoApi = "https://api.mercadopago.com";
const authorizationEndpoint = "https://auth.mercadopago.com.br/authorization";
const oauthStateLifetimeMs = 10 * 60 * 1000;

type MercadoPagoCredentials = {
  accessToken: string;
  refreshToken: string;
  publicKey?: string;
  expiresAt: string;
};

const tokenResponseSchema = z.object({
  access_token: z.string().min(1),
  refresh_token: z.string().min(1),
  public_key: z.string().min(1),
  user_id: z.union([z.string(), z.number()]),
  expires_in: z.number().int().positive(),
});

function isConfigured(): boolean {
  return Boolean(
    config.mercadoPagoClientId &&
      config.mercadoPagoClientSecret &&
      config.mercadoPagoRedirectUri &&
      config.mercadoPagoEncryptionKey &&
      /^[a-f\d]{64}$/i.test(config.mercadoPagoEncryptionKey),
  );
}

function htmlResult(title: string, message: string, status: number) {
  return {
    status,
    html: `<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>${title}</title><body><main><h1>${title}</h1><p>${message}</p><p>Volte ao app e atualize o status da conexão.</p></main></body></html>`,
  };
}

router.get(
  "/status",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    res.set("Cache-Control", "no-store, private");
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: {
        mercadoPagoAccountId: true,
        mercadoPagoConnectedAt: true,
      },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    res.json({
      configured: isConfigured(),
      sandboxMode: config.mercadoPagoSandboxMode,
      webhookConfigured: Boolean(
        config.mercadoPagoMarketplaceWebhookSecret &&
        config.mercadoPagoMarketplaceWebhookUrl,
      ),
      connected: Boolean(provider.mercadoPagoAccountId),
      connectedAt: provider.mercadoPagoConnectedAt,
    });
  }),
);

router.post(
  "/connect",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    if (!config.mercadoPagoSandboxMode) {
      res.status(503).json({
        error: "A conexão Mercado Pago está liberada somente no sandbox nesta etapa",
      });
      return;
    }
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

    const state = randomBytes(32).toString("base64url");
    const verifier = randomBytes(48).toString("base64url");
    const challenge = createHash("sha256")
      .update(verifier)
      .digest("base64url");
    const expiresAt = new Date(Date.now() + oauthStateLifetimeMs);

    await prisma.mercadoPagoOAuthState.deleteMany({
      where: { providerId: provider.id, integration: "online" },
    });
    await prisma.mercadoPagoOAuthState.create({
      data: {
        providerId: provider.id,
        integration: "online",
        state,
        codeVerifierEncrypted: encryptMercadoPagoSecret({ verifier }),
        expiresAt,
      },
    });

    const authorizationUrl = new URL(authorizationEndpoint);
    authorizationUrl.searchParams.set("response_type", "code");
    authorizationUrl.searchParams.set("client_id", config.mercadoPagoClientId!);
    authorizationUrl.searchParams.set("platform_id", "mp");
    authorizationUrl.searchParams.set(
      "redirect_uri",
      config.mercadoPagoRedirectUri!,
    );
    authorizationUrl.searchParams.set("state", state);
    authorizationUrl.searchParams.set("code_challenge", challenge);
    authorizationUrl.searchParams.set("code_challenge_method", "S256");

    res.set("Cache-Control", "no-store, private");
    res.json({ authorizationUrl: authorizationUrl.toString() });
  }),
);

router.get(
  "/sandbox/availability",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (_req, res) => {
    res.set("Cache-Control", "no-store, private");
    res.json({
      available:
        config.mercadoPagoSandboxMode &&
        isConfigured() &&
        Boolean(
          config.mercadoPagoMarketplaceWebhookSecret &&
            config.mercadoPagoMarketplaceWebhookUrl,
        ),
    });
  }),
);

router.get(
  "/sandbox/ride/:serviceId/cards",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    if (!config.mercadoPagoSandboxMode || !isConfigured()) {
      res.status(503).json({ error: "O pagamento de teste não está habilitado" });
      return;
    }
    const service = await prisma.serviceRequest.findUnique({
      where: { id: req.params.serviceId },
      include: {
        client: { select: { id: true } },
        provider: {
          select: {
            id: true,
            mercadoPagoAccountId: true,
            mercadoPagoCredentialsEncrypted: true,
          },
        },
      },
    });
    if (!service || service.clientId !== req.auth!.userId) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (
      service.status !== "COMPLETED" ||
      service.paymentMethod !== "MERCADOPAGO_SANDBOX" ||
      !service.provider?.mercadoPagoAccountId ||
      !service.provider.mercadoPagoCredentialsEncrypted
    ) {
      res.status(409).json({
        error: "O cartão de teste exige uma corrida concluída com motorista conectado ao Mercado Pago",
      });
      return;
    }
    const credentials = decryptMercadoPagoSecret<MercadoPagoCredentials>(
      service.provider.mercadoPagoCredentialsEncrypted,
    );
    if (
      !credentials.publicKey ||
      new Date(credentials.expiresAt).getTime() <= Date.now()
    ) {
      res.status(409).json({
        error: "A conexão Mercado Pago do motorista expirou ou não permite tokenizar cartões",
      });
      return;
    }
    const customer = await prisma.mercadoPagoSandboxCustomer.findUnique({
      where: {
        clientId_providerId: {
          clientId: service.clientId,
          providerId: service.provider.id,
        },
      },
      include: { cards: { orderBy: { createdAt: "desc" } } },
    });
    res.set("Cache-Control", "no-store, private");
    res.json({
      publicKey: credentials.publicKey,
      cards: customer?.cards.map((card) => ({
        id: card.sellerCardId,
        paymentMethodId: card.paymentMethodId,
        last4: card.lastFourDigits,
        expMonth: card.expirationMonth,
        expYear: card.expirationYear,
        securityCodeLength: 3,
      })) ?? [],
    });
  }),
);

router.post(
  "/sandbox/ride/:serviceId/cards",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    if (!config.mercadoPagoSandboxMode || !isConfigured()) {
      res.status(503).json({ error: "O pagamento de teste não está habilitado" });
      return;
    }
    const token = z.string().min(10).max(500).safeParse(req.body?.token);
    const paymentMethodId = z
      .string()
      .min(1)
      .max(50)
      .safeParse(req.body?.paymentMethodId);
    if (!token.success || !paymentMethodId.success) {
      res.status(400).json({ error: "Token de cartão inválido" });
      return;
    }
    const service = await prisma.serviceRequest.findUnique({
      where: { id: req.params.serviceId },
      include: {
        client: { select: { id: true, email: true } },
        provider: {
          select: {
            id: true,
            mercadoPagoAccountId: true,
            mercadoPagoCredentialsEncrypted: true,
          },
        },
      },
    });
    if (!service || service.clientId !== req.auth!.userId) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (
      service.status !== "COMPLETED" ||
      service.paymentMethod !== "MERCADOPAGO_SANDBOX" ||
      !service.provider?.mercadoPagoAccountId ||
      !service.provider.mercadoPagoCredentialsEncrypted
    ) {
      res.status(409).json({
        error: "Só é possível cadastrar cartão em uma corrida de teste concluída",
      });
      return;
    }
    if (!service.client.email) {
      res.status(409).json({ error: "Cadastre um e-mail antes de salvar o cartão" });
      return;
    }
    const credentials = decryptMercadoPagoSecret<MercadoPagoCredentials>(
      service.provider.mercadoPagoCredentialsEncrypted,
    );
    if (
      !credentials.publicKey ||
      new Date(credentials.expiresAt).getTime() <= Date.now()
    ) {
      res.status(409).json({
        error: "A conexão Mercado Pago do motorista expirou ou não permite tokenizar cartões",
      });
      return;
    }
    const rawIdempotencyKey = req.header("Idempotency-Key")?.trim();
    if (
      !rawIdempotencyKey ||
      rawIdempotencyKey.length < 8 ||
      rawIdempotencyKey.length > 100
    ) {
      res.status(400).json({ error: "Idempotency-Key inválida" });
      return;
    }
    const authorization = ["Bearer", credentials.accessToken].join(" ");
    let customer = await prisma.mercadoPagoSandboxCustomer.findUnique({
      where: {
        clientId_providerId: {
          clientId: service.clientId,
          providerId: service.provider.id,
        },
      },
    });
    if (!customer) {
      let customerResponse: Response;
      try {
        customerResponse = await fetch(`${mercadoPagoApi}/v1/customers`, {
          method: "POST",
          headers: {
            Authorization: authorization,
            "Content-Type": "application/json",
            "X-Idempotency-Key": `flowai-customer-${createHash("sha256")
              .update(`${service.clientId}:${service.provider.id}`)
              .digest("hex")
              .slice(0, 32)}`,
          },
          body: JSON.stringify({ email: service.client.email }),
          signal: AbortSignal.timeout(15_000),
        });
      } catch (error) {
        logger.warn("Mercado Pago sandbox customer request failed", {
          serviceId: service.id,
          error: error instanceof Error ? error.name : "unknown",
        });
        res.status(502).json({ error: "Não foi possível preparar a carteira Mercado Pago" });
        return;
      }
      const createdCustomer = z
        .object({ id: z.string().min(1) })
        .safeParse(customerResponse.ok ? await customerResponse.json() : null);
      if (!createdCustomer.success) {
        logger.warn("Mercado Pago sandbox customer rejected", {
          status: customerResponse.status,
          serviceId: service.id,
        });
        res.status(502).json({ error: "O Mercado Pago não aceitou a carteira de teste" });
        return;
      }
      customer = await prisma.mercadoPagoSandboxCustomer.upsert({
        where: {
          clientId_providerId: {
            clientId: service.clientId,
            providerId: service.provider.id,
          },
        },
        create: {
          clientId: service.clientId,
          providerId: service.provider.id,
          sellerCustomerId: createdCustomer.data.id,
        },
        update: { sellerCustomerId: createdCustomer.data.id },
      });
    }

    let cardResponse: Response;
    try {
      cardResponse = await fetch(
        `${mercadoPagoApi}/v1/customers/${encodeURIComponent(customer.sellerCustomerId)}/cards`,
        {
          method: "POST",
          headers: {
            Authorization: authorization,
            "Content-Type": "application/json",
            "X-Idempotency-Key": createHash("sha256")
              .update(`${service.clientId}:${rawIdempotencyKey}`)
              .digest("hex"),
          },
          body: JSON.stringify({ token: token.data }),
          signal: AbortSignal.timeout(15_000),
        },
      );
    } catch (error) {
      logger.warn("Mercado Pago sandbox card save request failed", {
        serviceId: service.id,
        error: error instanceof Error ? error.name : "unknown",
      });
      res.status(502).json({ error: "Não foi possível salvar o cartão de teste" });
      return;
    }
    const card = z
      .object({
        id: z.string().min(1),
        last_four_digits: z.string().regex(/^\d{4}$/),
        expiration_month: z.number().int().min(1).max(12).optional(),
        expiration_year: z.number().int().min(2000).max(2200).optional(),
        payment_method: z.object({ id: z.string().min(1) }),
      })
      .safeParse(cardResponse.ok ? await cardResponse.json() : null);
    if (
      !card.success ||
      card.data.payment_method.id !== paymentMethodId.data
    ) {
      logger.warn("Mercado Pago sandbox card save rejected", {
        status: cardResponse.status,
        serviceId: service.id,
      });
      res.status(502).json({ error: "O Mercado Pago não aceitou o cartão de teste" });
      return;
    }
    const savedCard = await prisma.mercadoPagoSandboxSavedCard.upsert({
      where: {
        customerId_sellerCardId: {
          customerId: customer.id,
          sellerCardId: card.data.id,
        },
      },
      create: {
        customerId: customer.id,
        sellerCardId: card.data.id,
        paymentMethodId: card.data.payment_method.id,
        lastFourDigits: card.data.last_four_digits,
        expirationMonth: card.data.expiration_month,
        expirationYear: card.data.expiration_year,
      },
      update: {
        paymentMethodId: card.data.payment_method.id,
        lastFourDigits: card.data.last_four_digits,
        expirationMonth: card.data.expiration_month,
        expirationYear: card.data.expiration_year,
      },
    });
    res.set("Cache-Control", "no-store, private");
    res.status(201).json({
      card: {
        id: savedCard.sellerCardId,
        paymentMethodId: savedCard.paymentMethodId,
        last4: savedCard.lastFourDigits,
        expMonth: savedCard.expirationMonth,
        expYear: savedCard.expirationYear,
        securityCodeLength: 3,
      },
    });
  }),
);

router.post(
  "/sandbox/ride/:serviceId/payment",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    if (
      !config.mercadoPagoSandboxMode ||
      !config.mercadoPagoMarketplaceWebhookSecret ||
      !config.mercadoPagoMarketplaceWebhookUrl ||
      !isConfigured()
    ) {
      res.status(503).json({ error: "O pagamento de teste não está habilitado" });
      return;
    }
    const requestBody = z
      .object({
        method: z.enum(["card", "pix"]),
        cardToken: z.string().min(10).max(500).optional(),
        cardId: z.string().min(1).max(100).optional(),
        paymentMethodId: z.string().min(1).max(50).optional(),
        identificationNumber: z.string().regex(/^\d{11}$/).optional(),
      })
      .safeParse(req.body);
    if (!requestBody.success) {
      res.status(400).json({ error: "Dados de pagamento inválidos" });
      return;
    }
    const service = await prisma.serviceRequest.findUnique({
      where: { id: req.params.serviceId },
      include: {
        client: { select: { id: true, email: true } },
        provider: {
          select: {
            id: true,
            mercadoPagoAccountId: true,
            mercadoPagoCredentialsEncrypted: true,
          },
        },
      },
    });
    if (!service || service.clientId !== req.auth!.userId) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (
      service.status !== "COMPLETED" ||
      service.paymentMethod !== "MERCADOPAGO_SANDBOX" ||
      !service.provider?.mercadoPagoAccountId ||
      !service.provider.mercadoPagoCredentialsEncrypted
    ) {
      res.status(409).json({
        error: "O pagamento Mercado Pago só pode ser iniciado após concluir a corrida de teste",
      });
      return;
    }
    if (service.paymentStatus === "PAID") {
      res.status(409).json({ error: "A corrida já foi paga" });
      return;
    }
    if (!service.client.email) {
      res.status(409).json({ error: "Cadastre um e-mail antes de pagar a corrida" });
      return;
    }
    const amount = Number(service.finalAmount);
    const amountCents = Math.round(amount * 100);
    if (!Number.isFinite(amount) || amountCents < 50) {
      res.status(409).json({ error: "O valor final da corrida não pode ser cobrado" });
      return;
    }
    if (config.mercadoPagoMarketplaceFeeCents >= amountCents) {
      res.status(409).json({
        error: "A comissão Mercado Pago configurada deve ser menor que o valor final da corrida",
      });
      return;
    }
    const credentials = decryptMercadoPagoSecret<MercadoPagoCredentials>(
      service.provider.mercadoPagoCredentialsEncrypted,
    );
    if (new Date(credentials.expiresAt).getTime() <= Date.now()) {
      res.status(409).json({
        error: "A autorização Mercado Pago do motorista expirou; ele precisa reconectar a conta de teste",
      });
      return;
    }

    let customer: Awaited<ReturnType<typeof prisma.mercadoPagoSandboxCustomer.findUnique>> = null;
    let savedCard:
      | Awaited<ReturnType<typeof prisma.mercadoPagoSandboxSavedCard.findUnique>>
      | null = null;
    if (requestBody.data.method === "card") {
      if (
        !requestBody.data.cardToken ||
        !requestBody.data.cardId ||
        !requestBody.data.paymentMethodId ||
        !requestBody.data.identificationNumber
      ) {
        res.status(400).json({ error: "Selecione um cartão salvo e informe o CVV" });
        return;
      }
      customer = await prisma.mercadoPagoSandboxCustomer.findUnique({
        where: {
          clientId_providerId: {
            clientId: service.clientId,
            providerId: service.provider.id,
          },
        },
      });
      if (!customer) {
        res.status(409).json({ error: "Cadastre um cartão para este motorista antes de pagar" });
        return;
      }
      savedCard = await prisma.mercadoPagoSandboxSavedCard.findUnique({
        where: {
          customerId_sellerCardId: {
            customerId: customer.id,
            sellerCardId: requestBody.data.cardId,
          },
        },
      });
      if (!savedCard || savedCard.paymentMethodId !== requestBody.data.paymentMethodId) {
        res.status(404).json({ error: "O cartão selecionado não pertence a esta carteira" });
        return;
      }
    }

    const idempotencyKey =
      req.header("Idempotency-Key")?.trim() ??
      `ride:${service.id}:mercadopago:${requestBody.data.method}`;
    if (idempotencyKey.length < 8 || idempotencyKey.length > 100) {
      res.status(400).json({ error: "Idempotency-Key inválida" });
      return;
    }
    const externalReference = `sandbox-ride:${service.id}:${idempotencyKey}`;
    let attempt = await prisma.mercadoPagoSandboxAttempt.findUnique({
      where: { externalReference },
      select: { id: true, paymentId: true, status: true },
    });
    if (attempt?.paymentId) {
      res.status(409).json({
        error: "Esta tentativa de pagamento já foi enviada. Atualize o status da corrida antes de tentar novamente.",
        paymentId: attempt.paymentId,
        paymentStatus: attempt.status,
      });
      return;
    }
    if (attempt) {
      res.status(409).json({
        error: "Esta tentativa de pagamento ainda está sendo processada. Aguarde a confirmação.",
      });
      return;
    }
    const pendingAttempt = await prisma.mercadoPagoSandboxAttempt.findFirst({
      where: {
        serviceRequestId: service.id,
        status: {
          in: ["CREATING_PAYMENT", "PENDING", "IN_PROCESS", "AUTHORIZED"],
        },
      },
      orderBy: { createdAt: "desc" },
      select: { id: true, paymentId: true, status: true },
    });
    if (pendingAttempt) {
      res.status(409).json({
        error: "Já existe um pagamento desta corrida aguardando confirmação. Atualize o status antes de tentar novamente.",
        paymentStatus: pendingAttempt.status,
      });
      return;
    }
    attempt = await prisma.mercadoPagoSandboxAttempt.create({
      data: {
        providerId: service.provider.id,
        serviceRequestId: service.id,
        sellerAccountId: service.provider.mercadoPagoAccountId,
        externalReference,
        status: "CREATING_PAYMENT",
        amountCents,
        marketplaceFeeCents: config.mercadoPagoMarketplaceFeeCents,
        currencyId: "BRL",
      },
      select: { id: true, paymentId: true, status: true },
    });

    const method = requestBody.data.method === "pix" ? "pix" : savedCard!.paymentMethodId;
    const paymentPayload = {
      description: `Corrida Flowai ${service.category}`,
      transaction_amount: amount,
      payment_method_id: method,
      ...(requestBody.data.method === "card"
        ? {
            token: requestBody.data.cardToken,
            installments: 1,
            payer: {
              email: service.client.email,
              id: customer!.sellerCustomerId,
              identification: {
                type: "CPF",
                number: requestBody.data.identificationNumber,
              },
            },
          }
        : { payer: { email: service.client.email } }),
      application_fee: config.mercadoPagoMarketplaceFeeCents / 100,
      external_reference: externalReference,
      notification_url: config.mercadoPagoMarketplaceWebhookUrl,
    };
    let paymentResponse: Response;
    try {
      paymentResponse = await fetch(`${mercadoPagoApi}/v1/payments`, {
        method: "POST",
        headers: {
          Authorization: ["Bearer", credentials.accessToken].join(" "),
          "Content-Type": "application/json",
          "X-Idempotency-Key": createHash("sha256")
            .update(`${service.clientId}:${idempotencyKey}`)
            .digest("hex"),
        },
        body: JSON.stringify(paymentPayload),
        signal: AbortSignal.timeout(20_000),
      });
    } catch (error) {
      await prisma.mercadoPagoSandboxAttempt.update({
        where: { id: attempt.id },
        data: { status: "PAYMENT_ERROR", failureCode: "request_failed" },
      });
      logger.warn("Mercado Pago sandbox payment request failed", {
        serviceId: service.id,
        attemptId: attempt.id,
        error: error instanceof Error ? error.name : "unknown",
      });
      res.status(502).json({ error: "Não foi possível processar o pagamento de teste" });
      return;
    }
    const responseBody = await paymentResponse.json().catch(() => null);
    const payment = z
      .object({
        id: z.union([z.string(), z.number()]),
        status: z.string().min(1).max(50),
        status_detail: z.string().max(100).optional(),
        collector_id: z.union([z.string(), z.number()]),
        transaction_amount: z.number().nonnegative(),
        currency_id: z.string().length(3),
        payment_method_id: z.string().max(50).optional(),
        point_of_interaction: z
          .object({
            transaction_data: z
              .object({
                qr_code: z.string().optional(),
                qr_code_base64: z.string().optional(),
                ticket_url: z.string().url().optional(),
              })
              .optional(),
          })
          .optional(),
      })
      .safeParse(responseBody);
    if (!paymentResponse.ok || !payment.success) {
      await prisma.mercadoPagoSandboxAttempt.update({
        where: { id: attempt.id },
        data: {
          status: "PAYMENT_ERROR",
          failureCode: `http_${paymentResponse.status}`,
          failureHttpStatus: paymentResponse.status,
        },
      });
      logger.warn("Mercado Pago sandbox payment rejected", {
        status: paymentResponse.status,
        serviceId: service.id,
        attemptId: attempt.id,
      });
      res.status(502).json({
        error: "O Mercado Pago recusou o pagamento de teste",
      });
      return;
    }
    const paymentId = String(payment.data.id);
    const responseAmountCents = Math.round(payment.data.transaction_amount * 100);
    if (
      String(payment.data.collector_id) !== service.provider.mercadoPagoAccountId ||
      responseAmountCents !== amountCents ||
      payment.data.currency_id !== "BRL"
    ) {
      await prisma.mercadoPagoSandboxAttempt.update({
        where: { id: attempt.id },
        data: {
          paymentId,
          status: "INTEGRITY_MISMATCH",
          paymentMethodId: payment.data.payment_method_id ?? null,
        },
      });
      logger.error("Mercado Pago sandbox payment integrity check failed", {
        serviceId: service.id,
        attemptId: attempt.id,
        paymentId,
      });
      res.status(502).json({ error: "O pagamento retornado não corresponde à corrida" });
      return;
    }
    const status = payment.data.status.toUpperCase();
    const ridePaymentStatus =
      status === "APPROVED"
        ? "PAID"
        : ["REJECTED", "CANCELLED"].includes(status)
          ? "FAILED"
          : "PENDING";
    await prisma.$transaction(async (tx) => {
      await tx.mercadoPagoSandboxAttempt.update({
        where: { id: attempt.id },
        data: {
          paymentId,
          status,
          statusDetail: payment.data.status_detail ?? null,
          paymentMethodId: payment.data.payment_method_id ?? null,
        },
      });
      await tx.serviceRequest.updateMany({
        where: {
          id: service.id,
          paymentMethod: "MERCADOPAGO_SANDBOX",
          paymentStatus: { not: "PAID" },
        },
        data: {
          paymentStatus: ridePaymentStatus,
          paymentExternalId: paymentId,
          ...(ridePaymentStatus === "PAID" ? { paidAt: new Date() } : {}),
        },
      });
    });
    res.set("Cache-Control", "no-store, private");
    res.status(201).json({
      attemptId: attempt.id,
      paymentId,
      paymentStatus: ridePaymentStatus,
      amount,
      pix:
        requestBody.data.method === "pix"
          ? payment.data.point_of_interaction?.transaction_data ?? null
          : null,
    });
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
    const requestId = req.header("x-request-id");
    const signature = req.header("x-signature");

    if (notificationType !== "payment") {
      res.status(200).json({ received: true, ignored: true });
      return;
    }
    if (!config.mercadoPagoMarketplaceWebhookSecret) {
      res.status(503).json({ error: "Webhook de pagamentos não configurado" });
      return;
    }
    if (!dataId || !/^\d+$/.test(dataId) || !sellerAccountId) {
      logger.warn("Mercado Pago webhook payload invalid", {
        hasDataId: Boolean(dataId),
        hasSellerAccountId: Boolean(sellerAccountId),
      });
      res.status(400).json({ error: "Notificação de pagamento inválida" });
      return;
    }
    if (
      !verifyMercadoPagoWebhookSignature({
        secret: config.mercadoPagoMarketplaceWebhookSecret,
        signature,
        requestId,
        dataId,
      })
    ) {
      logger.warn("Mercado Pago webhook signature rejected", {
        requestId: requestId?.slice(0, 100),
      });
      res.status(401).json({ error: "Assinatura de webhook inválida" });
      return;
    }

    const provider = await prisma.provider.findUnique({
      where: { mercadoPagoAccountId: sellerAccountId },
      select: {
        id: true,
        mercadoPagoAccountId: true,
        mercadoPagoCredentialsEncrypted: true,
      },
    });
    if (!provider?.mercadoPagoCredentialsEncrypted) {
      logger.warn("Mercado Pago webhook seller is not connected", {
        sellerAccountId,
      });
      res.status(200).json({ received: true, ignored: true });
      return;
    }

    const credentials = decryptMercadoPagoSecret<MercadoPagoCredentials>(
      provider.mercadoPagoCredentialsEncrypted,
    );
    const paymentResponse = await fetch(
      `${mercadoPagoApi}/v1/payments/${encodeURIComponent(dataId)}`,
      {
        headers: { Authorization: `Bearer ${credentials.accessToken}` },
        signal: AbortSignal.timeout(15_000),
      },
    );
    if (!paymentResponse.ok) {
      logger.warn("Mercado Pago webhook payment lookup failed", {
        status: paymentResponse.status,
        providerId: provider.id,
      });
      res.status(502).json({ error: "Não foi possível consultar o pagamento" });
      return;
    }

    const payment = z
      .object({
        id: z.union([z.string(), z.number()]),
        status: z.string().min(1).max(50),
        status_detail: z.string().max(100).optional(),
        external_reference: z.string().min(1).max(200),
        collector_id: z.union([z.string(), z.number()]),
        transaction_amount: z.number().nonnegative(),
        currency_id: z.string().length(3),
        payment_method_id: z.string().max(50).optional(),
      })
      .safeParse(await paymentResponse.json());
    if (!payment.success) {
      logger.error("Mercado Pago webhook payment response invalid", {
        providerId: provider.id,
      });
      res.status(502).json({ error: "Resposta de pagamento inválida" });
      return;
    }

    const attempt = await prisma.mercadoPagoSandboxAttempt.findFirst({
      where: {
        providerId: provider.id,
        externalReference: payment.data.external_reference,
      },
      select: {
        id: true,
        serviceRequestId: true,
        amountCents: true,
        currencyId: true,
      },
    });
    if (!attempt) {
      res.status(200).json({ received: true, ignored: true });
      return;
    }

    const paymentAmountCents = Math.round(
      payment.data.transaction_amount * 100,
    );
    if (
      String(payment.data.collector_id) !== provider.mercadoPagoAccountId ||
      paymentAmountCents !== attempt.amountCents ||
      payment.data.currency_id !== attempt.currencyId
    ) {
      logger.error("Mercado Pago sandbox payment integrity check failed", {
        providerId: provider.id,
        attemptId: attempt.id,
        paymentId: String(payment.data.id),
      });
      await prisma.mercadoPagoSandboxAttempt.update({
        where: { id: attempt.id },
        data: {
          paymentId: String(payment.data.id),
          status: "INTEGRITY_MISMATCH",
        },
      });
      res.status(200).json({ received: true });
      return;
    }

    const paymentStatus = payment.data.status.toLowerCase();
    const ridePaymentStatus =
      paymentStatus === "approved"
        ? "PAID"
        : paymentStatus === "refunded" || paymentStatus === "charged_back"
          ? "REFUNDED"
          : paymentStatus === "rejected" || paymentStatus === "cancelled"
            ? "FAILED"
            : "PENDING";
    await prisma.$transaction(async (tx) => {
      await tx.mercadoPagoSandboxAttempt.update({
        where: { id: attempt.id },
        data: {
          paymentId: String(payment.data.id),
          status: payment.data.status.toUpperCase(),
          statusDetail: payment.data.status_detail ?? null,
          paymentMethodId: payment.data.payment_method_id ?? null,
        },
      });
      if (!attempt.serviceRequestId) return;

      const currentRide = await tx.serviceRequest.findUnique({
        where: { id: attempt.serviceRequestId },
        select: { paymentStatus: true },
      });
      if (!currentRide) return;

      if (ridePaymentStatus === "PAID" && currentRide.paymentStatus !== "REFUNDED") {
        await tx.serviceRequest.updateMany({
          where: {
            id: attempt.serviceRequestId,
            paymentMethod: "MERCADOPAGO_SANDBOX",
            paymentStatus: { not: "PAID" },
          },
          data: {
            paymentStatus: "PAID",
            paymentExternalId: String(payment.data.id),
            paidAt: new Date(),
          },
        });
      } else if (
        ridePaymentStatus === "REFUNDED" &&
        currentRide.paymentStatus === "PAID"
      ) {
        await tx.serviceRequest.updateMany({
          where: {
            id: attempt.serviceRequestId,
            paymentMethod: "MERCADOPAGO_SANDBOX",
            paymentStatus: "PAID",
            paymentExternalId: String(payment.data.id),
          },
          data: { paymentStatus: "REFUNDED" },
        });
      } else if (
        ["PENDING", "FAILED"].includes(ridePaymentStatus) &&
        currentRide.paymentStatus !== "PAID" &&
        currentRide.paymentStatus !== "REFUNDED"
      ) {
        await tx.serviceRequest.updateMany({
          where: {
            id: attempt.serviceRequestId,
            paymentMethod: "MERCADOPAGO_SANDBOX",
            paymentStatus: { not: "PAID" },
          },
          data: {
            paymentStatus: ridePaymentStatus,
            paymentExternalId: String(payment.data.id),
          },
        });
      }
    });

    res.status(200).json({ received: true });
  }),
);

router.post(
  "/disconnect",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    if (!config.mercadoPagoSandboxMode) {
      res.status(503).json({
        error: "A desconexão Mercado Pago está liberada somente no sandbox nesta etapa",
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

    await prisma.$transaction([
      prisma.provider.update({
        where: { id: provider.id },
        data: {
          mercadoPagoAccountId: null,
          mercadoPagoCredentialsEncrypted: null,
          mercadoPagoConnectedAt: null,
        },
      }),
      prisma.mercadoPagoOAuthState.deleteMany({
        where: { providerId: provider.id, integration: "online" },
      }),
    ]);

    res.set("Cache-Control", "no-store, private");
    res.json({ connected: false });
  }),
);

router.get(
  "/callback",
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
    if (!pending || pending.integration !== "online") {
      const result = htmlResult(
        "Conexão inválida",
        "Esta tentativa de autorização pertence a outra integração Mercado Pago.",
        400,
      );
      res.status(result.status).type("html").send(result.html);
      return;
    }
    if (pending.expiresAt.getTime() <= Date.now()) {
      if (pending) {
        await prisma.mercadoPagoOAuthState.deleteMany({
          where: { id: pending.id, integration: "online" },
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

    const consumed = await prisma.mercadoPagoOAuthState.deleteMany({
      where: {
        id: pending.id,
        integration: "online",
        expiresAt: { gt: new Date() },
      },
    });
    if (consumed.count !== 1) {
      const result = htmlResult(
        "Conexão inválida",
        "Esta tentativa de autorização já foi usada. Inicie uma nova conexão pelo app.",
        400,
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
    if (!config.mercadoPagoSandboxMode || !isConfigured()) {
      const result = htmlResult(
        "Conexão indisponível",
        "O ambiente sandbox do Mercado Pago não está configurado no servidor.",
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
        client_id: config.mercadoPagoClientId,
        client_secret: config.mercadoPagoClientSecret,
        code: query.data.code,
        redirect_uri: config.mercadoPagoRedirectUri,
        code_verifier: verifier,
        test_token: true,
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
    if (!parsedTokens.success) {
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

    const tokens = parsedTokens.data;
    const connectedAt = new Date();
    const credentials: MercadoPagoCredentials = {
      accessToken: tokens.access_token,
      refreshToken: tokens.refresh_token,
      publicKey: tokens.public_key,
      expiresAt: new Date(
        connectedAt.getTime() + tokens.expires_in * 1000,
      ).toISOString(),
    };
    await prisma.provider.update({
      where: { id: pending.providerId },
      data: {
        mercadoPagoAccountId: String(tokens.user_id),
        mercadoPagoCredentialsEncrypted:
          encryptMercadoPagoSecret(credentials),
        mercadoPagoConnectedAt: connectedAt,
      },
    });

    res.redirect(
      303,
      "flowai:///provider/profile?mercadopago=connected",
    );
  }),
);

export default router;
