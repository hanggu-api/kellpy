import { createHash, randomUUID } from "node:crypto";
import { PaymentStatus, Prisma } from "@prisma/client";
import { Router } from "express";
import { z } from "zod";
import { requireAuth, requireRole } from "../lib/auth";
import { asyncHandler } from "../lib/asyncHandler";
import { config } from "../lib/config";
import { isValidCpf } from "../lib/connectProfile";
import { prisma } from "../lib/prisma";
import logger from "../lib/logger";
import { verifyMercadoPagoWebhookSignature } from "../lib/mercadoPagoWebhookSignature";
import { liveHub } from "../lib/ws";
import { accessTokenForOnlineProvider } from "./pointPayments";

const router = Router();
const mercadoPagoApi = "https://api.mercadopago.com";
const marketplaceFee = 0.5;
const cardPaymentMethod = "MERCADOPAGO_CARD";

const cardTokenSchema = z
  .object({
    token: z.string().min(10).max(500),
    paymentMethodId: z.string().min(1).max(50),
    cardholderName: z
      .string()
      .trim()
      .min(3)
      .max(120)
      .refine((value) => value.split(/\s+/).length >= 2),
    identificationNumber: z
      .string()
      .max(20)
      .transform((value) => value.replace(/\D/g, ""))
      .refine(isValidCpf),
  })
  .strict();

const ridePaymentSchema = z
  .object({
    cardId: z.string().min(1).max(100),
    cardToken: z.string().min(10).max(500),
    paymentMethodId: z.string().min(1).max(50),
    identificationNumber: z.string().max(20).optional(),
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

function sanitizeProviderMessage(
  message: string,
  sensitiveValues: string[] = [],
): string {
  let sanitized = message;
  for (const value of sensitiveValues.filter(Boolean)) {
    const escaped = value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    sanitized = sanitized.replace(new RegExp(escaped, "gi"), "[redacted]");
  }
  return sanitized
    .replace(/\b[\w.+-]+@[\w.-]+\.[A-Za-z]{2,}\b/g, "[email]")
    .replace(/\d(?:[ -]?\d){7,18}/g, "[number]")
    .replace(/\b[A-Za-z0-9_-]{20,}\b/g, "[redacted]")
    .slice(0, 180);
}

function mercadoPagoCardErrorDetails(
  body: unknown,
  sensitiveValues: string[] = [],
): Record<string, string | string[]> {
  if (typeof body !== "object" || body === null || Array.isArray(body)) {
    return {};
  }
  const record = body as Record<string, unknown>;
  const details: Record<string, string | string[]> = {
    providerKeys: Object.keys(record).slice(0, 20),
  };
  for (const key of ["error", "message", "description"]) {
    const value = record[key];
    if (typeof value === "string" && value.length > 0) {
      details[`provider${key[0]!.toUpperCase()}${key.slice(1)}`] =
        sanitizeProviderMessage(value, sensitiveValues);
    }
  }

  const cause = record.cause ?? record.causes ?? record.errors;
  const causes = Array.isArray(cause) ? cause : [cause];
  const causeCodes: string[] = [];
  const causeMessages: string[] = [];
  for (const item of causes.slice(0, 10)) {
    if (typeof item !== "object" || item === null || Array.isArray(item)) {
      continue;
    }
    const causeRecord = item as Record<string, unknown>;
    const code = causeRecord.code;
    if (
      (typeof code === "string" && /^[A-Za-z0-9_.-]{1,80}$/.test(code)) ||
      (typeof code === "number" && Number.isSafeInteger(code))
    ) {
      causeCodes.push(String(code));
    }
    for (const key of ["description", "message", "detail"]) {
      const message = causeRecord[key];
      if (typeof message === "string" && message.length > 0) {
        causeMessages.push(sanitizeProviderMessage(message, sensitiveValues));
        break;
      }
    }
  }
  if (causeCodes.length > 0) details.providerCauseCodes = causeCodes;
  if (causeMessages.length > 0) details.providerCauseMessages = causeMessages;
  return details;
}

function cardsConfigured(): boolean {
  return config.mercadoPagoCardPaymentsAvailable;
}

function cardholderIdentity(cardholderName: string) {
  const [firstName, ...surnameParts] = cardholderName.trim().split(/\s+/);
  return {
    first_name: firstName,
    last_name: surnameParts.join(" "),
  };
}

function cardOwnerMismatch(details: Record<string, string | string[]>) {
  const codes = details.providerCauseCodes;
  const messages = details.providerCauseMessages;
  return (
    (Array.isArray(codes) && codes.includes("140")) ||
    (Array.isArray(messages) &&
      messages.some((message) => message.toLowerCase() === "invalid card owner"))
  );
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
  externalReference: string;
}) {
  const { payment, expectedAmountCents, sellerAccountId } = input;
  if (
    String(payment.collector_id) !== sellerAccountId ||
    cents(payment.transaction_amount) !== expectedAmountCents ||
    payment.currency_id !== "BRL" ||
    payment.external_reference !== input.externalReference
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
          externalReference: input.externalReference,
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
  externalReference: string;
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
    externalReference: input.externalReference,
  });
}

async function findPaymentByExternalReference(input: {
  externalReference: string;
  accessToken: string;
  serviceId: string;
}) {
  const url = new URL(`${mercadoPagoApi}/v1/payments/search`);
  url.searchParams.set("external_reference", input.externalReference);
  url.searchParams.set("sort", "date_created");
  url.searchParams.set("criteria", "desc");
  const response = await fetch(url, {
    headers: { Authorization: ["Bearer", input.accessToken].join(" ") },
    signal: AbortSignal.timeout(15_000),
  });
  if (!response.ok) {
    logger.warn("Mercado Pago card payment search failed", {
      serviceId: input.serviceId,
      status: response.status,
    });
    throw new Error("MERCADOPAGO_CARD_PAYMENT_SEARCH_FAILED");
  }
  const result = z
    .object({ results: z.array(z.unknown()) })
    .safeParse(await response.json());
  if (!result.success) {
    throw new Error("MERCADOPAGO_CARD_PAYMENT_SEARCH_RESPONSE_INVALID");
  }
  const matches = result.data.results
    .map((payment) => mercadoPagoPaymentSchema.safeParse(payment))
    .filter(
      (payment) =>
        payment.success &&
        payment.data.external_reference === input.externalReference,
    );
  if (matches.length > 1) {
    logger.error(
      "Multiple Mercado Pago card payments share an external reference",
      {
        serviceId: input.serviceId,
      },
    );
    throw new Error("MERCADOPAGO_CARD_PAYMENT_SEARCH_NOT_UNIQUE");
  }
  return matches[0]?.data ?? null;
}

function transactionExternalReference(
  transaction: { providerPayload?: unknown },
  serviceId: string,
) {
  const payload = transaction.providerPayload;
  if (
    typeof payload === "object" &&
    payload !== null &&
    "externalReference" in payload &&
    typeof payload.externalReference === "string" &&
    (payload.externalReference === `ride:${serviceId}` ||
      payload.externalReference.startsWith(`ride:${serviceId}:`))
  ) {
    return payload.externalReference;
  }
  return `ride:${serviceId}`;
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
      const cardFields = new Set([
        "token",
        "paymentMethodId",
        "cardholderName",
        "identificationNumber",
      ]);
      const invalidFields = [
        ...new Set(
          cardToken.error.issues.map((issue) => {
            const field = issue.path[0];
            return typeof field === "string" && cardFields.has(field)
              ? field
              : "request";
          }),
        ),
      ];
      const error =
        invalidFields.includes("token")
          ? "Não foi possível validar o token do cartão. Confira os dados e tente novamente."
          : invalidFields.includes("paymentMethodId")
            ? "Não foi possível identificar a bandeira do cartão. Confira os dados e tente novamente."
            : invalidFields.includes("cardholderName")
              ? "Informe o nome e sobrenome do titular como aparecem no cartão."
              : invalidFields.includes("identificationNumber")
                ? "Confira o CPF informado para o titular do cartão."
                : "Os dados enviados para salvar o cartão estão incompletos ou inválidos.";
      logger.warn("Mercado Pago card request validation failed", {
        userId: req.auth!.userId,
        invalidFields,
      });
      res.status(400).json({
        code: "MERCADOPAGO_CARD_DATA_INVALID",
        error,
        invalidFields,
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
    const user = await prisma.user.findUnique({
      where: { id: req.auth!.userId },
      select: { email: true },
    });
    if (!user?.email) {
      res
        .status(409)
        .json({ error: "Cadastre um e-mail antes de salvar o cartão" });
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

    const cardholder = cardholderIdentity(cardToken.data.cardholderName);
    const mercadoPagoCustomerData = {
      ...cardholder,
      identification: {
        type: "CPF",
        number: cardToken.data.identificationNumber,
      },
    };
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
          body: JSON.stringify({
            email: user.email,
            ...mercadoPagoCustomerData,
          }),
          signal: AbortSignal.timeout(15_000),
        });
      } catch (error) {
        logger.warn("Mercado Pago customer creation request failed", {
          userId: req.auth!.userId,
          error: error instanceof Error ? error.name : "unknown",
        });
        res
          .status(502)
          .json({ error: "Não foi possível preparar a carteira Mercado Pago" });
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
        res
          .status(502)
          .json({ error: "O Mercado Pago não aceitou criar a carteira" });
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
    } else {
      let updateCustomerResponse: Response;
      try {
        updateCustomerResponse = await fetch(
          `${mercadoPagoApi}/v1/customers/${encodeURIComponent(externalCustomerId)}`,
          {
            method: "PUT",
            headers: {
              Authorization: ["Bearer", config.mercadoPagoPlatformAccessToken].join(
                " ",
              ),
              "Content-Type": "application/json",
            },
            body: JSON.stringify(mercadoPagoCustomerData),
            signal: AbortSignal.timeout(15_000),
          },
        );
      } catch (error) {
        logger.warn("Mercado Pago customer identity update failed", {
          userId: req.auth!.userId,
          error: error instanceof Error ? error.name : "unknown",
        });
        res.status(502).json({
          error: "Não foi possível confirmar os dados do titular no Mercado Pago",
        });
        return;
      }
      if (!updateCustomerResponse.ok) {
        logger.warn("Mercado Pago customer identity update rejected", {
          status: updateCustomerResponse.status,
          userId: req.auth!.userId,
        });
        res.status(502).json({
          error: "Não foi possível confirmar os dados do titular no Mercado Pago",
        });
        return;
      }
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
    const cardResponseText = await cardResponse.text();
    let cardResponseBody: unknown = null;
    try {
      cardResponseBody = JSON.parse(cardResponseText);
    } catch (error) {
      if (!(error instanceof SyntaxError)) throw error;
    }
    const parsedCard = z
      .object({
        id: z.string().min(1),
        last_four_digits: z.string().regex(/^\d{4}$/),
        expiration_month: z.number().int().min(1).max(12).optional(),
        expiration_year: z.number().int().min(2000).max(2200).optional(),
        payment_method: z.object({ id: z.string().min(1) }),
      })
      .safeParse(cardResponse.ok ? cardResponseBody : null);
    if (
      !parsedCard.success ||
      parsedCard.data.payment_method.id !== cardToken.data.paymentMethodId
    ) {
      const requestId = cardResponse.headers.get("x-request-id");
      const providerDetails = mercadoPagoCardErrorDetails(cardResponseBody, [
        cardToken.data.token,
        cardToken.data.cardholderName,
        ...cardToken.data.cardholderName.split(/\s+/),
        cardToken.data.identificationNumber,
        user.email,
      ]);
      const ownerMismatch = cardOwnerMismatch(providerDetails);
      logger.warn("Mercado Pago card save rejected", {
        status: cardResponse.status,
        userId: req.auth!.userId,
        ...providerDetails,
        providerContentType: cardResponse.headers.get("content-type"),
        providerBodyLength: cardResponseText.length,
        ...(requestId && /^[A-Za-z0-9-]{1,100}$/.test(requestId)
          ? { providerRequestId: requestId }
          : {}),
      });
      res
        .status(ownerMismatch ? 422 : 502)
        .json({
          code: ownerMismatch
            ? "MERCADOPAGO_CARD_OWNER_MISMATCH"
            : "MERCADOPAGO_CARD_SAVE_REJECTED",
          error: ownerMismatch
            ? "Confira se o cartão pertence ao titular e se o nome completo e CPF informados correspondem aos dados do cartão."
            : "O Mercado Pago não aceitou salvar o cartão",
        });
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
      res
        .status(502)
        .json({ error: "O Mercado Pago não confirmou a remoção do cartão" });
      return;
    }
    await prisma.mercadoPagoSavedCard.delete({
      where: { id: customer.card.id },
    });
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
        providerPayload: true,
      },
    });
    if (!transaction || !service.provider?.mercadoPagoAccountId) {
      res.set("Cache-Control", "no-store, private");
      res.json({
        paymentStatus: service.paymentStatus,
        paymentId: transaction?.externalId ?? null,
      });
      return;
    }
    const connection = await accessTokenForOnlineProvider(service.provider.id);
    const externalReference = transactionExternalReference(
      transaction,
      service.id,
    );
    if (!transaction.externalId) {
      const payment = await findPaymentByExternalReference({
        externalReference,
        accessToken: connection.accessToken,
        serviceId: service.id,
      });
      if (!payment) {
        res.set("Cache-Control", "no-store, private");
        res.json({
          paymentStatus: transaction.status ?? service.paymentStatus,
          paymentId: null,
        });
        return;
      }
      const status = await storePaymentResult({
        transactionId: transaction.id,
        serviceId: service.id,
        payment,
        sellerAccountId: service.provider.mercadoPagoAccountId,
        expectedAmountCents: cents(Number(transaction.amount)),
        externalReference,
      });
      res.set("Cache-Control", "no-store, private");
      res.json({ paymentStatus: status, paymentId: String(payment.id) });
      return;
    }
    const status = await getPaymentStatus({
      paymentId: transaction.externalId,
      accessToken: connection.accessToken,
      serviceId: service.id,
      transactionId: transaction.id,
      sellerAccountId: service.provider.mercadoPagoAccountId,
      expectedAmountCents: cents(Number(transaction.amount)),
      externalReference,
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
    if (
      !rawIdempotencyKey ||
      rawIdempotencyKey.length < 8 ||
      rawIdempotencyKey.length > 100
    ) {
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
      !["IN_PROGRESS", "COMPLETED"].includes(service.status) ||
      service.paymentMethod !== cardPaymentMethod ||
      service.paymentStatus === "PAID" ||
      !service.provider?.mercadoPagoAccountId ||
      !service.client.email
    ) {
      res.status(409).json({
        error:
          "O pagamento com cartão está disponível após o embarque e com conta Mercado Pago conectada.",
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
        error:
          "Cadastre um cartão Mercado Pago válido antes de pagar a corrida.",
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
        providerPayload: true,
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
    if (
      service.paymentStatus === "PENDING" &&
      activeTransaction &&
      !transaction
    ) {
      res.status(409).json({
        code: "MERCADOPAGO_CARD_PAYMENT_PROCESSING",
        error: "Aguarde a confirmação da tentativa de pagamento anterior.",
      });
      return;
    }
    const connection = await accessTokenForOnlineProvider(service.provider.id);
    if (
      String(connection.provider.mercadoPagoAccountId) !==
      String(service.provider.mercadoPagoAccountId)
    ) {
      throw new Error("MERCADOPAGO_SELLER_ACCOUNT_MISMATCH");
    }

    if (transaction?.externalId) {
      const externalReference = transactionExternalReference(
        transaction,
        service.id,
      );
      const status = await getPaymentStatus({
        paymentId: transaction.externalId,
        accessToken: connection.accessToken,
        serviceId: service.id,
        transactionId: transaction.id,
        sellerAccountId: service.provider.mercadoPagoAccountId,
        expectedAmountCents: amountCents,
        externalReference,
      });
      res.set("Cache-Control", "no-store, private");
      res.json({
        paymentId: transaction.externalId,
        paymentStatus: status,
        amount,
      });
      return;
    }

    let customerResponse: Response;
    try {
      customerResponse = await fetch(
        `${mercadoPagoApi}/v1/customers/${encodeURIComponent(customer.externalCustomerId)}`,
        {
          headers: {
            Authorization: `Bearer ${config.mercadoPagoPlatformAccessToken}`,
          },
          signal: AbortSignal.timeout(15_000),
        },
      );
    } catch (error) {
      logger.warn("Mercado Pago saved customer lookup failed", {
        serviceId: service.id,
        error: error instanceof Error ? error.name : "unknown",
      });
      res.status(503).json({
        code: "MERCADOPAGO_SAVED_CARD_IDENTITY_UNAVAILABLE",
        error: "Não foi possível confirmar os dados salvos do cartão. Tente novamente.",
      });
      return;
    }
    let customerProfile: unknown = null;
    try {
      customerProfile = await customerResponse.json();
    } catch {
      customerProfile = null;
    }
    const identification =
      typeof customerProfile === "object" &&
      customerProfile !== null &&
      "identification" in customerProfile &&
      typeof customerProfile.identification === "object" &&
      customerProfile.identification !== null &&
      "type" in customerProfile.identification &&
      customerProfile.identification.type === "CPF" &&
      "number" in customerProfile.identification &&
      typeof customerProfile.identification.number === "string"
        ? customerProfile.identification.number
        : null;
    if (
      !customerResponse.ok ||
      !identification ||
      !isValidCpf(identification)
    ) {
      logger.warn("Mercado Pago saved customer identity is unavailable", {
        serviceId: service.id,
        status: customerResponse.status,
      });
      res.status(409).json({
        code: "MERCADOPAGO_SAVED_CARD_IDENTITY_UNAVAILABLE",
        error:
          "Não foi possível confirmar a identificação associada ao cartão salvo. Remova e cadastre o cartão novamente.",
      });
      return;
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
            externalReference: `ride:${service.id}:${key}`,
          },
        },
        select: {
          id: true,
          serviceRequestId: true,
          method: true,
          status: true,
          amount: true,
          externalId: true,
          providerPayload: true,
        },
      });
    }
    const externalReference = transactionExternalReference(
      transaction,
      service.id,
    );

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
          description: `Corrida Kelpy ${service.id}`,
          payment_method_id: customer.card.paymentMethodId,
          token: body.data.cardToken,
          installments: 1,
          application_fee: marketplaceFee,
          external_reference: externalReference,
          notification_url: config.mercadoPagoWebhookUrl,
          payer: {
            id: customer.externalCustomerId,
            email: service.client.email,
            identification: {
              type: "CPF",
              number: identification,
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
        error:
          "Estamos confirmando o resultado. Consulte o status antes de tentar novamente.",
      });
      return;
    }
    let providerBody: unknown = null;
    try {
      providerBody = await paymentResponse.json();
    } catch {
      providerBody = null;
    }
    const parsedPayment = mercadoPagoPaymentSchema.safeParse(
      paymentResponse.ok ? providerBody : null,
    );
    if (!paymentResponse.ok || !parsedPayment.success) {
      if (paymentResponse.status >= 500 || paymentResponse.ok) {
        logger.warn("Mercado Pago card payment response is uncertain", {
          serviceId: service.id,
          transactionId: transaction.id,
          status: paymentResponse.status,
        });
        res.status(202).json({
          code: "MERCADOPAGO_PAYMENT_OUTCOME_UNCERTAIN",
          paymentStatus: "PENDING",
          error:
            "Estamos confirmando o resultado. Consulte o status antes de tentar novamente.",
        });
        return;
      }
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
      const failure =
        typeof providerBody === "object" && providerBody !== null
          ? providerBody
          : null;
      logger.warn("Mercado Pago card payment rejected", {
        serviceId: service.id,
        transactionId: transaction.id,
        status: paymentResponse.status,
        responseCode:
          typeof failure === "object" &&
          failure !== null &&
          "message" in failure
            ? String(failure.message).slice(0, 80)
            : undefined,
      });
      res.status(502).json({
        code: "MERCADOPAGO_CARD_PAYMENT_REJECTED",
        error:
          "O Mercado Pago recusou a cobrança. Você pode escolher pagamento em dinheiro.",
      });
      return;
    }
    const status = await storePaymentResult({
      transactionId: transaction.id,
      serviceId: service.id,
      payment: parsedPayment.data,
      sellerAccountId: service.provider.mercadoPagoAccountId,
      expectedAmountCents: amountCents,
      externalReference,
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
  "/rides/:serviceId/cash-fallback",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const service = await prisma.serviceRequest.findUnique({
      where: { id: req.params.serviceId },
      select: {
        id: true,
        clientId: true,
        status: true,
        paymentMethod: true,
        paymentStatus: true,
      },
    });
    if (!service || service.clientId !== req.auth!.userId) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (
      !["IN_PROGRESS", "COMPLETED"].includes(service.status) ||
      service.paymentMethod !== cardPaymentMethod ||
      !["PENDING", "FAILED"].includes(service.paymentStatus)
    ) {
      res.status(409).json({
        code: "MERCADOPAGO_CARD_CASH_FALLBACK_UNAVAILABLE",
        error:
          "A troca para dinheiro só está disponível após uma recusa definitiva do cartão.",
      });
      return;
    }

    const result = await prisma.$transaction(async (tx) => {
      const pendingTransaction = await tx.paymentTransaction.findFirst({
        where: {
          serviceRequestId: service.id,
          method: cardPaymentMethod,
          status: { in: ["PENDING", "AUTHORIZED"] },
        },
        select: { id: true },
      });
      if (pendingTransaction) return "processing";

      const latestTransaction = await tx.paymentTransaction.findFirst({
        where: {
          serviceRequestId: service.id,
          method: cardPaymentMethod,
        },
        orderBy: { createdAt: "desc" },
        select: { id: true, status: true },
      });
      if (!latestTransaction || latestTransaction.status !== "FAILED") {
        return "not_failed";
      }

      const updated = await tx.serviceRequest.updateMany({
        where: {
          id: service.id,
          clientId: req.auth!.userId,
          status: { in: ["IN_PROGRESS", "COMPLETED"] },
          paymentMethod: cardPaymentMethod,
          paymentStatus: { in: ["PENDING", "FAILED"] },
        },
        data: {
          paymentMethod: "CASH",
          paymentStatus: "PENDING",
          paidAt: null,
          paymentExternalId: null,
          paymentGateway: null,
        },
      });
      if (updated.count !== 1) return "state_changed";

      await tx.auditLog.create({
        data: {
          id: randomUUID(),
          actorId: req.auth!.userId,
          action: "MERCADOPAGO_CARD_FALLBACK_TO_CASH",
          entityType: "ServiceRequest",
          entityId: service.id,
          metadata: {
            failedPaymentTransactionId: latestTransaction.id,
            from: cardPaymentMethod,
            to: "CASH",
          },
          ip: req.ip,
        },
      });
      return "updated";
    }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });

    if (result === "processing") {
      res.status(409).json({
        code: "MERCADOPAGO_CARD_PAYMENT_PROCESSING",
        error:
          "O pagamento ainda está sendo confirmado. Não troque para dinheiro para evitar uma cobrança dupla.",
      });
      return;
    }
    if (result !== "updated") {
      res.status(409).json({
        code: "MERCADOPAGO_CARD_CASH_FALLBACK_UNAVAILABLE",
        error:
          result === "not_failed"
            ? "O Mercado Pago ainda não confirmou uma recusa definitiva."
            : "O estado da corrida mudou. Atualize os dados antes de tentar novamente.",
      });
      return;
    }

    const paymentMethodChange = {
      serviceId: service.id,
      paymentMethod: "CASH",
      paymentStatus: "PENDING",
      rideStatus: service.status,
    };
    liveHub.sendToService(
      service.id,
      "service:payment-method",
      paymentMethodChange,
    );
    liveHub.sendToUser(
      service.clientId,
      "service:payment-method",
      paymentMethodChange,
    );
    res.set("Cache-Control", "no-store, private");
    res.json({
      serviceId: service.id,
      paymentMethod: "CASH",
      paymentStatus: "PENDING",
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
    const paymentId =
      body.success && body.data.data?.id !== undefined
        ? String(body.data.data.id)
        : typeof queryData?.id === "string" || typeof queryData?.id === "number"
          ? String(queryData.id)
          : typeof req.query["data.id"] === "string"
            ? req.query["data.id"]
            : undefined;
    const notificationType =
      (body.success ? (body.data.type ?? body.data.topic) : undefined) ??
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
    if (
      !config.mercadoPagoWebhookSecret ||
      !paymentId ||
      !/^\d+$/.test(paymentId) ||
      !sellerAccountId
    ) {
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
      res
        .status(401)
        .json({ error: "Conta Mercado Pago não corresponde ao pagamento" });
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
      externalReference: transactionExternalReference(transaction, service.id),
    });
    res.status(200).json({ received: true });
  }),
);

export default router;
