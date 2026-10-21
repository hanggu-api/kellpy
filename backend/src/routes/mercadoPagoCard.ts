import { createHash } from "node:crypto";
import { PaymentStatus } from "@prisma/client";
import { Router } from "express";
import { z } from "zod";
import { requireAuth, requireRole } from "../lib/auth";
import { asyncHandler } from "../lib/asyncHandler";
import { config } from "../lib/config";
import { prisma } from "../lib/prisma";
import logger from "../lib/logger";
import { verifyMercadoPagoWebhookSignature } from "../lib/mercadoPagoWebhookSignature";
import { accessTokenForOnlineProvider } from "./pointPayments";

const router = Router();
const mercadoPagoApi = "https://api.mercadopago.com";
const marketplaceFee = 0.50;
const cardPaymentMethod = "MERCADOPAGO_CARD";

const cardTokenSchema = z
  .object({
    token: z.string().min(10).max(500),
    paymentMethodId: z.string().min(1).max(50),
  })
  .strict();

const ridePaymentSchema = z
  .object({
    cardId: z.string().min(1).max(100),
    cardToken: z.string().min(10).max(500),
    paymentMethodId: z.string().min(1).max(50),
    identificationNumber: z.string().regex(/^\d{11}$/),
  })
  .strict();

const mercadoPagoPaymentSchema = z.object({
  id: z.union([z.string(), z.number()]),
  status: z.string().min(1).max(50),
  status_detail: z.string().max(100).optional(),
  collector_id: z.union([z.string(), z.number()]),
  transaction_amount: z.number().nonnegative(),
  currency_id: z.string().length(3),
  external_reference: z.string().min(1).max(200),
  payment_method_id: z.string().max(50).optional(),
});

type MercadoPagoPayment = z.infer<typeof mercadoPagoPaymentSchema>;

function cardsConfigured(): boolean {
  return config.mercadoPagoCardPaymentsAvailable;
}

function paymentStatus(status: string): PaymentStatus {
  switch (status.toLowerCase()) {
    case "approved":
      return "PAID";
    case "rejected":
    case "cancelled":
    case "canceled":
      return "FAILED";
    case "refunded":
    case "charged_back":
      return "REFUNDED";
    default:
      return "PENDING";
  }
}

function cents(amount: number): number {
  return Math.round(amount * 100);
}

function idempotencyHash(userId: string, key: string): string {
  return createHash("sha256").update(`${userId}:${key}`).digest("hex");
}

async function storePaymentResult(input: {
  transactionId: string;
  serviceId: string;
  payment: MercadoPagoPayment;
  sellerAccountId: string;
  expectedAmountCents: number;
}) {
  const { payment, expectedAmountCents, sellerAccountId } = input;
  if (
    String(payment.collector_id) !== sellerAccountId ||
    cents(payment.transaction_amount) !== expectedAmountCents ||
    payment.currency_id !== "BRL" ||
    payment.external_reference !== `ride:${input.serviceId}`
  ) {
    logger.error("Mercado Pago card payment integrity check failed", {
      serviceId: input.serviceId,
      paymentId: String(payment.id),
    });
    throw new Error("MERCADOPAGO_CARD_PAYMENT_INTEGRITY_FAILED");
  }

  const id = String(payment.id);
  const status = paymentStatus(payment.status);
  await prisma.$transaction(async (tx) => {
    await tx.paymentTransaction.update({
      where: { id: input.transactionId },
      data: {
        externalId: id,
        status,
        providerPayload: {
          provider: "mercadopago",
          sellerAccountId,
          paymentStatusDetail: payment.status_detail ?? null,
          paymentMethodId: payment.payment_method_id ?? null,
        },
      },
    });

    const serviceUpdate = {
      paymentStatus: status,
      paymentExternalId: id,
      paymentGateway: "mercadopago",
      ...(status === "PAID" ? { paidAt: new Date() } : {}),
      ...(status === "REFUNDED" ? { paidAt: null } : {}),
    };
    await tx.serviceRequest.updateMany({
      where: {
        id: input.serviceId,
        paymentMethod: cardPaymentMethod,
        ...(status === "PAID" ? { paymentStatus: { not: "REFUNDED" } } : {}),
      },
      data: serviceUpdate,
    });
  });
  return status;
}

async function getPaymentStatus(input: {
  paymentId: string;
  accessToken: string;
  serviceId: string;
  transactionId: string;
  sellerAccountId: string;
  expectedAmountCents: number;
}) {
  const response = await fetch(
    `${mercadoPagoApi}/v1/payments/${encodeURIComponent(input.paymentId)}`,
    {
      headers: { Authorization: `Bearer ${input.accessToken}` },
      signal: AbortSignal.timeout(15_000),
    },
  );
  if (!response.ok) {
    logger.warn("Mercado Pago card payment status lookup failed", {
      serviceId: input.serviceId,
      status: response.status,
    });
    throw new Error("MERCADOPAGO_CARD_PAYMENT_LOOKUP_FAILED");
  }
  const parsed = mercadoPagoPaymentSchema.safeParse(await response.json());
  if (!parsed.success || String(parsed.data.id) !== input.paymentId) {
    logger.error("Mercado Pago card payment response invalid", {
      serviceId: input.serviceId,
    });
    throw new Error("MERCADOPAGO_CARD_PAYMENT_RESPONSE_INVALID");
  }
  return storePaymentResult({
    transactionId: input.transactionId,
    serviceId: input.serviceId,
    payment: parsed.data,
    sellerAccountId: input.sellerAccountId,
    expectedAmountCents: input.expectedAmountCents,
  });
}

router.get(
  "/availability",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const customer = cardsConfigured()
      ? await prisma.mercadoPagoCustomer.findUnique({
          where: { userId: req.auth!.userId },
          select: { card: { select: { id: true } } },
        })
      : null;
    res.set("Cache-Control", "no-store, private");
    res.json({
      available: cardsConfigured(),
      cardSaved: Boolean(customer?.card),
    });
  }),
);

router.get(
  "/cards",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    res.set("Cache-Control", "no-store, private");
    if (!cardsConfigured()) {
      res.status(503).json({ code: "MERCADOPAGO_CARD_NOT_CONFIGURED" });
      return;
    }
    const [customer, publicKey] = await Promise.all([
      prisma.mercadoPagoCustomer.findUnique({
        where: { userId: req.auth!.userId },
        include: { card: true },
      }),
      Promise.resolve(config.mercadoPagoPlatformPublicKey),
    ]);
    res.json({
      publicKey,
      card: customer?.card
        ? {
            id: customer.card.externalCardId,
            paymentMethodId: customer.card.paymentMethodId,
            last4: customer.card.lastFourDigits,
            expMonth: customer.card.expirationMonth,
            expYear: customer.card.expirationYear,
            securityCodeLength: 3,
          }
        : null,
    });
  }),
);

router.post(
  "/cards",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    if (!cardsConfigured()) {
      res.status(503).json({ code: "MERCADOPAGO_CARD_NOT_CONFIGURED" });
      return;
    }
    const cardToken = cardTokenSchema.safeParse(req.body);
    if (!cardToken.success) {
      res.status(400).json({ error: "Dados tokenizados do cartão inválidos" });
      return;
    }
    const rawIdempotencyKey = req.header("Idempotency-Key")?.trim();
    if (!rawIdempotencyKey || rawIdempotencyKey.length < 8 || rawIdempotencyKey.length > 100) {
      res.status(400).json({ error: "Idempotency-Key inválida" });
      return;
    }
    const user = await prisma.user.findUnique({
      where: { id: req.auth!.userId },
      select: { email: true },
    });
    if (!user?.email) {
      res.status(409).json({ error: "Cadastre um e-mail antes de salvar o cartão" });
      return;
    }
    const customer = await prisma.mercadoPagoCustomer.findUnique({
      where: { userId: req.auth!.userId },
      include: { card: true },
    });
    if (customer?.card) {
      res.status(409).json({
        code: "MERCADOPAGO_CARD_ALREADY_SAVED",
        error: "Remova o cartão salvo antes de cadastrar outro.",
      });
      return;
    }

    let externalCustomerId = customer?.externalCustomerId;
    if (!externalCustomerId) {
      let customerResponse: Response;
      try {
        customerResponse = await fetch(`${mercadoPagoApi}/v1/customers`, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${config.mercadoPagoPlatformAccessToken}`,
            "Content-Type": "application/json",
            "X-Idempotency-Key": idempotencyHash(req.auth!.userId, "customer"),
          },
          body: JSON.stringify({ email: user.email }),
          signal: AbortSignal.timeout(15_000),
        });
      } catch (error) {
        logger.warn("Mercado Pago customer creation request failed", {
          userId: req.auth!.userId,
          error: error instanceof Error ? error.name : "unknown",
        });
        res.status(502).json({ error: "Não foi possível preparar a carteira Mercado Pago" });
        return;
      }
      const createdCustomer = z
        .object({ id: z.string().min(1) })
        .safeParse(customerResponse.ok ? await customerResponse.json() : null);
      if (!createdCustomer.success) {
        logger.warn("Mercado Pago customer creation rejected", {
          status: customerResponse.status,
          userId: req.auth!.userId,
        });
        res.status(502).json({ error: "O Mercado Pago não aceitou criar a carteira" });
        return;
      }
      externalCustomerId = createdCustomer.data.id;
      const savedCustomer = await prisma.mercadoPagoCustomer.upsert({
        where: { userId: req.auth!.userId },
        create: {
          userId: req.auth!.userId,
          externalCustomerId,
        },
        update: { externalCustomerId },
      });
      customer && (externalCustomerId = savedCustomer.externalCustomerId);
    }

    let cardResponse: Response;
    try {
      cardResponse = await fetch(
        `${mercadoPagoApi}/v1/customers/${encodeURIComponent(externalCustomerId)}/cards`,
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${config.mercadoPagoPlatformAccessToken}`,
            "Content-Type": "application/json",
            "X-Idempotency-Key": idempotencyHash(
              req.auth!.userId,
              rawIdempotencyKey,
            ),
          },
          body: JSON.stringify({ token: cardToken.data.token }),
          signal: AbortSignal.timeout(15_000),
        },
      );
    } catch (error) {
      logger.warn("Mercado Pago card save request failed", {
        userId: req.auth!.userId,
        error: error instanceof Error ? error.name : "unknown",
      });
      res.status(502).json({ error: "Não foi possível salvar o cartão" });
      return;
    }
    const parsedCard = z
      .object({
        id: z.string().min(1),
        last_four_digits: z.string().regex(/^\d{4}$/),
        expiration_month: z.number().int().min(1).max(12).optional(),
        expiration_year: z.number().int().min(2000).max(2200).optional(),
        payment_method: z.object({ id: z.string().min(1) }),
      })
      .safeParse(cardResponse.ok ? await cardResponse.json() : null);
    if (
      !parsedCard.success ||
      parsedCard.data.payment_method.id !== cardToken.data.paymentMethodId
    ) {
      logger.warn("Mercado Pago card save rejected", {
        status: cardResponse.status,
        userId: req.auth!.userId,
      });
      res.status(502).json({ error: "O Mercado Pago não aceitou salvar o cartão" });
      return;
    }

    const persistedCustomer = await prisma.mercadoPagoCustomer.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true },
    });
    if (!persistedCustomer) {
      throw new Error("MERCADOPAGO_CUSTOMER_PERSISTENCE_FAILED");
    }
    const savedCard = await prisma.mercadoPagoSavedCard.create({
      data: {
        customerId: persistedCustomer.id,
        externalCardId: parsedCard.data.id,
        paymentMethodId: parsedCard.data.payment_method.id,
        lastFourDigits: parsedCard.data.last_four_digits,
        expirationMonth: parsedCard.data.expiration_month,
        expirationYear: parsedCard.data.expiration_year,
      },
    });
    res.set("Cache-Control", "no-store, private");
    res.status(201).json({
      card: {
        id: savedCard.externalCardId,
        paymentMethodId: savedCard.paymentMethodId,
        last4: savedCard.lastFourDigits,
        expMonth: savedCard.expirationMonth,
        expYear: savedCard.expirationYear,
        securityCodeLength: 3,
      },
    });
  }),
);

router.delete(
  "/cards",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    if (!cardsConfigured()) {
      res.status(503).json({ code: "MERCADOPAGO_CARD_NOT_CONFIGURED" });
      return;
    }
    const customer = await prisma.mercadoPagoCustomer.findUnique({
      where: { userId: req.auth!.userId },
      include: { card: true },
    });
    if (!customer?.card) {
      res.status(404).json({ error: "Nenhum cartão salvo" });
      return;
    }
    let response: Response;
    try {
      response = await fetch(
        `${mercadoPagoApi}/v1/customers/${encodeURIComponent(customer.externalCustomerId)}/cards/${encodeURIComponent(customer.card.externalCardId)}`,
        {
          method: "DELETE",
          headers: {
            Authorization: `Bearer ${config.mercadoPagoPlatformAccessToken}`,
          },
          signal: AbortSignal.timeout(15_000),
        },
      );
    } catch (error) {
      logger.warn("Mercado Pago card deletion request failed", {
        userId: req.auth!.userId,
        error: error instanceof Error ? error.name : "unknown",
      });
      res.status(502).json({ error: "Não foi possível remover o cartão" });
      return;
    }
    if (!response.ok && response.status !== 404) {
      logger.warn("Mercado Pago card deletion rejected", {
        status: response.status,
        userId: req.auth!.userId,
      });
      res.status(502).json({ error: "O Mercado Pago não confirmou a remoção do cartão" });
      return;
    }
    await prisma.mercadoPagoSavedCard.delete({ where: { id: customer.card.id } });
    res.status(204).end();
  }),
);

router.get(
  "/rides/:serviceId/payment",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const service = await prisma.serviceRequest.findUnique({
      where: { id: req.params.serviceId },
      include: {
        provider: {
          select: {
            id: true,
            userId: true,
            mercadoPagoAccountId: true,
          },
        },
      },
    });
    if (!service || service.clientId !== req.auth!.userId) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    const transaction = await prisma.paymentTransaction.findFirst({
      where: { serviceRequestId: service.id, method: cardPaymentMethod },
      orderBy: { createdAt: "desc" },
      select: {
        id: true,
        status: true,
        amount: true,
        externalId: true,
      },
    });
    if (!transaction?.externalId || !service.provider?.mercadoPagoAccountId) {
      res.set("Cache-Control", "no-store, private");
      res.json({
        paymentStatus: service.paymentStatus,
        paymentId: transaction?.externalId ?? null,
      });
      return;
    }
    const connection = await accessTokenForOnlineProvider(service.provider.id);
    const status = await getPaymentStatus({
      paymentId: transaction.externalId,
      accessToken: connection.accessToken,
      serviceId: service.id,
      transactionId: transaction.id,
      sellerAccountId: service.provider.mercadoPagoAccountId,
      expectedAmountCents: cents(Number(transaction.amount)),
    });
    res.set("Cache-Control", "no-store, private");
    res.json({ paymentStatus: status, paymentId: transaction.externalId });
  }),
);

router.post(
  "/rides/:serviceId/payment",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    if (!cardsConfigured()) {
      res.status(503).json({ code: "MERCADOPAGO_CARD_NOT_CONFIGURED" });
      return;
    }
    const body = ridePaymentSchema.safeParse(req.body);
    if (!body.success) {
      res.status(400).json({ error: "Dados de pagamento inválidos" });
      return;
    }
    const rawIdempotencyKey = req.header("Idempotency-Key")?.trim();
    if (!rawIdempotencyKey || rawIdempotencyKey.length < 8 || rawIdempotencyKey.length > 100) {
      res.status(400).json({ error: "Idempotency-Key inválida" });
      return;
    }
    const service = await prisma.serviceRequest.findUnique({
      where: { id: req.params.serviceId },
      include: {
        client: { select: { email: true } },
        provider: {
          select: {
            id: true,
            userId: true,
            mercadoPagoAccountId: true,
            mercadoPagoCredentialsEncrypted: true,
            mercadoPagoConnectedAt: true,
            mercadoPagoPointDeviceId: true,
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
      service.paymentMethod !== cardPaymentMethod ||
      service.paymentStatus === "PAID" ||
      !service.provider?.mercadoPagoAccountId ||
      !service.client.email
    ) {
      res.status(409).json({
        error: "O pagamento com cartão está disponível somente após a conclusão da corrida e com conta Mercado Pago conectada.",
      });
      return;
    }
    const amount = Number(service.finalAmount);
    const amountCents = cents(amount);
    if (!Number.isFinite(amount) || amountCents <= 50) {
      res.status(409).json({
        code: "MERCADOPAGO_CARD_AMOUNT_INVALID",
        error: "O valor da corrida deve ser maior que a comissão de R$ 0,50.",
      });
      return;
    }
    const customer = await prisma.mercadoPagoCustomer.findUnique({
      where: { userId: service.clientId },
      include: { card: true },
    });
    if (
      !customer?.card ||
      customer.card.externalCardId !== body.data.cardId ||
      customer.card.paymentMethodId !== body.data.paymentMethodId
    ) {
      res.status(409).json({
        code: "MERCADOPAGO_SAVED_CARD_NOT_FOUND",
        error: "Cadastre um cartão Mercado Pago válido antes de pagar a corrida.",
      });
      return;
    }

    const key = idempotencyHash(service.clientId, rawIdempotencyKey);
    let transaction = await prisma.paymentTransaction.findUnique({
      where: { idempotencyKey: key },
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
        transaction.method !== cardPaymentMethod ||
        cents(Number(transaction.amount)) !== amountCents)
    ) {
      res.status(409).json({
        code: "MERCADOPAGO_IDEMPOTENCY_KEY_REUSED",
        error: "Esta chave já foi usada para outra cobrança.",
      });
      return;
    }
    const activeTransaction = await prisma.paymentTransaction.findFirst({
      where: {
        serviceRequestId: service.id,
        method: cardPaymentMethod,
        status: { in: ["PENDING", "AUTHORIZED"] },
      },
      orderBy: { createdAt: "desc" },
      select: {
        id: true,
        idempotencyKey: true,
        status: true,
        externalId: true,
      },
    });
    if (activeTransaction && activeTransaction.idempotencyKey !== key) {
      res.status(409).json({
        code: "MERCADOPAGO_CARD_PAYMENT_PROCESSING",
        error: "Já existe um pagamento desta corrida aguardando confirmação.",
      });
      return;
    }
    if (service.paymentStatus === "PENDING" && activeTransaction && !transaction) {
      res.status(409).json({
        code: "MERCADOPAGO_CARD_PAYMENT_PROCESSING",
        error: "Aguarde a confirmação da tentativa de pagamento anterior.",
      });
      return;
    }
    const connection = await accessTokenForOnlineProvider(service.provider.id);
    if (String(connection.provider.mercadoPagoAccountId) !== String(service.provider.mercadoPagoAccountId)) {
      throw new Error("MERCADOPAGO_SELLER_ACCOUNT_MISMATCH");
    }
    if (!transaction) {
      transaction = await prisma.paymentTransaction.create({
        data: {
          serviceRequestId: service.id,
          method: cardPaymentMethod,
          status: "PENDING",
          amount,
          idempotencyKey: key,
          providerPayload: {
            provider: "mercadopago",
            sellerAccountId: service.provider.mercadoPagoAccountId,
            externalReference: `ride:${service.id}`,
          },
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
    }

    if (transaction.externalId) {
      const status = await getPaymentStatus({
        paymentId: transaction.externalId,
        accessToken: connection.accessToken,
        serviceId: service.id,
        transactionId: transaction.id,
        sellerAccountId: service.provider.mercadoPagoAccountId,
        expectedAmountCents: amountCents,
      });
      res.set("Cache-Control", "no-store, private");
      res.json({
        paymentId: transaction.externalId,
        paymentStatus: status,
        amount,
      });
      return;
    }

    let paymentResponse: Response;
    try {
      paymentResponse = await fetch(`${mercadoPagoApi}/v1/payments`, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${connection.accessToken}`,
          "Content-Type": "application/json",
          "X-Idempotency-Key": key,
        },
        body: JSON.stringify({
          transaction_amount: amount,
          description: `Corrida VeloDireto ${service.id}`,
          payment_method_id: customer.card.paymentMethodId,
          token: body.data.cardToken,
          installments: 1,
          application_fee: marketplaceFee,
          external_reference: `ride:${service.id}`,
          notification_url: config.mercadoPagoWebhookUrl,
          payer: {
            id: customer.externalCustomerId,
            email: service.client.email,
            identification: {
              type: "CPF",
              number: body.data.identificationNumber,
            },
          },
        }),
        signal: AbortSignal.timeout(20_000),
      });
    } catch (error) {
      logger.warn("Mercado Pago card payment request outcome is uncertain", {
        serviceId: service.id,
        transactionId: transaction.id,
        error: error instanceof Error ? error.name : "unknown",
      });
      res.status(202).json({
        code: "MERCADOPAGO_PAYMENT_OUTCOME_UNCERTAIN",
        paymentStatus: "PENDING",
        error: "Estamos confirmando o resultado. Consulte o status antes de tentar novamente.",
      });
      return;
    }
    const parsedPayment = mercadoPagoPaymentSchema.safeParse(
      paymentResponse.ok ? await paymentResponse.json() : null,
    );
    if (!paymentResponse.ok || !parsedPayment.success) {
      const failure = paymentResponse.ok ? null : await paymentResponse.json().catch(() => null);
      await prisma.paymentTransaction.update({
        where: { id: transaction.id },
        data: {
          status: "FAILED",
          providerPayload: {
            provider: "mercadopago",
            sellerAccountId: service.provider.mercadoPagoAccountId,
            externalReference: `ride:${service.id}`,
            httpStatus: paymentResponse.status,
          },
        },
      });
      logger.warn("Mercado Pago card payment rejected", {
        serviceId: service.id,
        transactionId: transaction.id,
        status: paymentResponse.status,
        responseCode:
          typeof failure === "object" && failure !== null && "message" in failure
            ? String(failure.message).slice(0, 80)
            : undefined,
      });
      res.status(502).json({
        code: "MERCADOPAGO_CARD_PAYMENT_REJECTED",
        error: "O Mercado Pago não aceitou a cobrança. Confira os dados ou use a Point.",
      });
      return;
    }
    const status = await storePaymentResult({
      transactionId: transaction.id,
      serviceId: service.id,
      payment: parsedPayment.data,
      sellerAccountId: service.provider.mercadoPagoAccountId,
      expectedAmountCents: amountCents,
    });
    res.set("Cache-Control", "no-store, private");
    res.status(201).json({
      paymentId: String(parsedPayment.data.id),
      paymentStatus: status,
      amount,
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
        data: z.object({ id: z.union([z.string(), z.number()]).optional() }).optional(),
      })
      .passthrough()
      .safeParse(req.body);
    const queryData =
      typeof req.query.data === "object" && req.query.data !== null
        ? (req.query.data as Record<string, unknown>)
        : undefined;
    const paymentId =
      body.success && body.data.data?.id !== undefined
        ? String(body.data.data.id)
        : typeof queryData?.id === "string" || typeof queryData?.id === "number"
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
    if (notificationType !== "payment") {
      res.status(200).json({ received: true, ignored: true });
      return;
    }
    if (!config.mercadoPagoWebhookSecret || !paymentId || !/^\d+$/.test(paymentId) || !sellerAccountId) {
      res.status(400).json({ error: "Notificação de pagamento inválida" });
      return;
    }
    if (
      !verifyMercadoPagoWebhookSignature({
        secret: config.mercadoPagoWebhookSecret,
        signature: req.header("x-signature"),
        requestId: req.header("x-request-id"),
        dataId: paymentId,
      })
    ) {
      res.status(401).json({ error: "Assinatura de webhook inválida" });
      return;
    }
    const transaction = await prisma.paymentTransaction.findUnique({
      where: { externalId: paymentId },
      include: {
        serviceRequest: {
          select: { id: true, finalAmount: true, providerId: true },
        },
      },
    });
    if (!transaction || transaction.method !== cardPaymentMethod) {
      res.status(200).json({ received: true, ignored: true });
      return;
    }
    const service = transaction.serviceRequest;
    if (!service.providerId) {
      res.status(200).json({ received: true, ignored: true });
      return;
    }
    const connection = await accessTokenForOnlineProvider(service.providerId);
    if (String(connection.provider.mercadoPagoAccountId) !== sellerAccountId) {
      res.status(401).json({ error: "Conta Mercado Pago não corresponde ao pagamento" });
      return;
    }
    const response = await fetch(
      `${mercadoPagoApi}/v1/payments/${encodeURIComponent(paymentId)}`,
      {
        headers: { Authorization: `Bearer ${connection.accessToken}` },
        signal: AbortSignal.timeout(15_000),
      },
    );
    if (!response.ok) {
      logger.warn("Mercado Pago webhook payment lookup failed", {
        status: response.status,
        serviceId: service.id,
      });
      res.status(502).json({ error: "Não foi possível consultar o pagamento" });
      return;
    }
    const payment = mercadoPagoPaymentSchema.safeParse(await response.json());
    if (!payment.success) {
      res.status(502).json({ error: "Resposta do pagamento inválida" });
      return;
    }
    await storePaymentResult({
      transactionId: transaction.id,
      serviceId: service.id,
      payment: payment.data,
      sellerAccountId,
      expectedAmountCents: cents(Number(service.finalAmount)),
    });
    res.status(200).json({ received: true });
  }),
);

export default router;
