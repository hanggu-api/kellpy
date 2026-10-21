import { createHash, randomUUID } from "node:crypto";
import { Router } from "express";
import { Prisma } from "@prisma/client";
import Stripe from "stripe";
import { z } from "zod";
import { requireAuth, requireRole } from "../lib/auth";
import { asyncHandler } from "../lib/asyncHandler";
import { config } from "../lib/config";
import {
  decryptConnectProfile,
  encryptConnectProfile,
} from "../lib/connectProfileEncryption";
import {
  getStripeConnectAccountStatus,
  normalizeBrazilianPhone,
  stripeAccountTransfersEnabled,
  stripeConnectUserMessage,
} from "../lib/stripeConnectAccount";
import { STRIPE_CONNECT_DOCUMENT_CONSENT_VERSION } from "../lib/connectProfileConsent";
import { prisma } from "../lib/prisma";
import {
  createRideFareBalanceIntent,
  createRideTransfer,
  ensureStripeCustomer,
  getManagedRiskDriverNetCents,
  getStripe,
  setDefaultStripeCard,
  toStripeCents,
} from "../lib/stripe";
import {
  enqueueDriverPayout,
  enqueueDeferredDriverPayout,
  getWaitingConnectPayoutSummary,
  processWaitingConnectPayouts,
  processWaitingDriverPayouts,
  updateDriverPayoutFromStripe,
} from "../lib/stripePayout";
import { liveHub } from "../lib/ws";
import { checkoutSchema, parseBody } from "../lib/validation";
import logger from "../lib/logger";

const router = Router();
const stripeOffSessionConsentVersion = "ride-auto-charge-v1";
const connectAppDeepLink = "flowai:///provider/connect-onboarding";

router.use((req, res, next) => {
  const isPointRoute =
    req.path === "/mercadopago-point" ||
    req.path.startsWith("/mercadopago-point/");
  const isLegacyWebhook = req.path.startsWith("/webhooks/stripe");
  const isConnectReturn =
    req.path === "/connect/return" || req.path === "/connect/refresh";
  if (
    !config.ridePointOnly ||
    isPointRoute ||
    isLegacyWebhook ||
    isConnectReturn
  ) {
    next();
    return;
  }
  res.status(410).json({
    code: "STRIPE_FLOW_RETIRED",
    error: "Os fluxos Stripe foram desativados. Use pagamento presencial pela Point.",
  });
});

function sendConnectReturnPage(
  res: import("express").Response,
  isRefresh: boolean,
) {
  const heading = isRefresh
    ? "Continue a verificacao Stripe"
    : "Verificacao Stripe atualizada";
  const message = isRefresh
    ? "Este link expirou. Volte ao VeloDireto e gere um novo link para continuar."
    : "Volte ao VeloDireto para consultar o status da sua conta e dos repasses.";
  res
    .set("Cache-Control", "no-store")
    .type("html")
    .send(
      `<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${heading} - VeloDireto</title><body><main><h1>${heading}</h1><p>${message}</p><a href="${connectAppDeepLink}">Voltar ao app VeloDireto</a></main></body></html>`,
    );
}

const dateOfBirthSchema = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/)
  .refine((value) => {
    const date = new Date(`${value}T00:00:00.000Z`);
    if (
      !Number.isFinite(date.getTime()) ||
      date.toISOString().slice(0, 10) !== value
    )
      return false;
    const today = new Date();
    const eligibleDate = new Date(
      Date.UTC(
        today.getUTCFullYear() - 18,
        today.getUTCMonth(),
        today.getUTCDate(),
      ),
    );
    return date <= eligibleDate;
  }, "A data de nascimento deve ser válida e indicar idade mínima de 18 anos");
const connectProfileSchema = z
  .object({
    givenName: z.string().trim().min(1).max(80),
    surname: z.string().trim().min(1).max(120),
    dateOfBirth: dateOfBirthSchema,
    cpf: z
      .string()
      .max(20)
      .transform((value) => value.replace(/\D/g, ""))
      .refine((value) => isValidCpf(value), "CPF inválido"),
    politicalExposure: z.enum(["none", "existing"]),
    address: z.object({
      line1: z.string().trim().min(2).max(120),
      number: z.string().trim().min(1).max(20),
      complement: z.string().trim().max(80).optional().default(""),
      city: z.string().trim().min(2).max(80),
      state: z
        .string()
        .trim()
        .length(2)
        .transform((value) => value.toUpperCase()),
      postalCode: z
        .string()
        .max(16)
        .transform((value) => value.replace(/\D/g, ""))
        .refine((value) => /^\d{8}$/.test(value), "CEP inválido"),
    }),
    bank: z.object({
      bankCode: z.string().regex(/^\d{3}$/),
      branchNumber: z.string().regex(/^\d{1,5}$/),
      accountNumber: z
        .string()
        .trim()
        .toUpperCase()
        .regex(/^[A-Z0-9]{1,20}$/),
      accountDigit: z
        .string()
        .trim()
        .toUpperCase()
        .regex(/^[A-Z0-9]{1,2}$/),
    }),
    consent: z.literal(true),
  })
  .strict();
const connectOnboardRequestSchema = connectProfileSchema
  .partial({
    givenName: true,
    surname: true,
    cpf: true,
    address: true,
  })
  .extend({
    dateOfBirth: dateOfBirthSchema,
    politicalExposure: z.enum(["none", "existing"]),
    bank: connectProfileSchema.shape.bank,
    consent: z.literal(true),
  })
  .strict();

type ConnectProfile = z.infer<typeof connectProfileSchema> & {
  bankIdempotencyKey: string;
  stripeDocumentConsentVersion: string;
};
type SavedConnectProfile = Partial<ConnectProfile> & {
  givenName: string;
  surname: string;
  cpf: string;
  address: ConnectProfile["address"];
  consent: true;
};
const stripeV2ApiOptions = { apiVersion: "2026-09-30.preview" as const };

type SandboxConnectDefaults = {
  businessUrl: string;
  mcc: string;
  monthlyEstimatedRevenueAmount: number;
  monthlyEstimatedRevenueCurrency: string;
};

function getSandboxConnectDefaults(): SandboxConnectDefaults | null {
  const businessUrl = config.stripeSandboxConnectBusinessUrl;
  const mcc = config.stripeSandboxConnectMcc;
  const monthlyEstimatedRevenueAmount =
    config.stripeSandboxConnectMonthlyEstimatedRevenueAmount;
  const monthlyEstimatedRevenueCurrency =
    config.stripeSandboxConnectMonthlyEstimatedRevenueCurrency;

  if (
    !businessUrl ||
    !URL.canParse(businessUrl) ||
    !mcc ||
    !/^\d{4}$/.test(mcc) ||
    !Number.isSafeInteger(monthlyEstimatedRevenueAmount) ||
    monthlyEstimatedRevenueAmount < 0 ||
    !monthlyEstimatedRevenueCurrency ||
    !/^[a-z]{3}$/.test(monthlyEstimatedRevenueCurrency)
  ) {
    return null;
  }

  const parsedBusinessUrl = new URL(businessUrl);
  if (
    parsedBusinessUrl.protocol !== "https:" ||
    parsedBusinessUrl.username ||
    parsedBusinessUrl.password
  ) {
    return null;
  }

  return {
    businessUrl,
    mcc,
    monthlyEstimatedRevenueAmount,
    monthlyEstimatedRevenueCurrency,
  };
}

function isValidCpf(value: string): boolean {
  if (!/^\d{11}$/.test(value) || /^(\d)\1{10}$/.test(value)) return false;
  const digits = value.split("").map(Number);
  const checkDigit = (length: number): number => {
    const sum = digits
      .slice(0, length)
      .reduce((total, digit, index) => total + digit * (length + 1 - index), 0);
    const remainder = (sum * 10) % 11;
    return remainder === 10 ? 0 : remainder;
  };
  return checkDigit(9) === digits[9] && checkDigit(10) === digits[10];
}

function connectIdentity(
  profile: ConnectProfile,
  email: string | null,
  phone: string | null,
  acceptedAt: Date,
  ip: string,
  userAgent: string | undefined,
) {
  const [year, month, day] = profile.dateOfBirth.split("-").map(Number);
  return {
    country: "BR",
    entity_type: "individual" as const,
    individual: {
      given_name: profile.givenName,
      surname: profile.surname,
      ...(email ? { email } : {}),
      ...(phone ? { phone } : {}),
      political_exposure: profile.politicalExposure,
      date_of_birth: { day, month, year },
      id_numbers: [{ type: "br_cpf" as const, value: profile.cpf }],
      address: {
        country: "BR",
        line1: `${profile.address.line1}, ${profile.address.number}`,
        line2: profile.address.complement || undefined,
        city: profile.address.city,
        state: profile.address.state,
        postal_code: profile.address.postalCode,
      },
    },
    attestations: {
      terms_of_service: {
        account: {
          date: acceptedAt.toISOString(),
          ip,
          ...(userAgent ? { user_agent: userAgent } : {}),
        },
      },
    },
  };
}

function driverBankAccount(
  profile: ConnectProfile,
): Stripe.AccountCreateExternalAccountParams.BankAccount {
  return {
    object: "bank_account",
    country: "BR",
    currency: "brl",
    account_holder_name: `${profile.givenName} ${profile.surname}`,
    account_holder_type: "individual",
    routing_number: `${profile.bank.bankCode}-${profile.bank.branchNumber}`,
    account_number: `${profile.bank.accountNumber}${profile.bank.accountDigit}`,
  };
}

function stripeAccountIdempotencyKey(
  providerId: string,
  params: object,
): string {
  const fingerprint = createHash("sha256")
    .update(JSON.stringify(params))
    .digest("hex");
  return `provider:${providerId}:stripe-connect-account:${fingerprint}`;
}

function dueRequirements(account: Stripe.V2.Core.Account): string[] {
  return (
    account.requirements?.entries
      ?.filter((entry) => entry.awaiting_action_from === "user")
      .map((entry) => entry.description) ?? []
  );
}

function redactStripeMessage(
  message: string,
  profile: ConnectProfile,
  email: string | null,
  phone: string | null,
  ip: string,
): string {
  const sensitiveValues = [
    ...Object.values(profile.address),
    ...Object.values(profile.bank),
    profile.givenName,
    profile.surname,
    profile.dateOfBirth,
    profile.cpf,
    `${profile.address.line1}, ${profile.address.number}`,
    `${profile.bank.bankCode}${profile.bank.branchNumber}`,
    `${profile.bank.accountNumber}${profile.bank.accountDigit}`,
    email,
    phone,
    ip,
  ].filter(
    (value): value is string => typeof value === "string" && value.length >= 2,
  );

  return [...new Set(sensitiveValues)]
    .sort((left, right) => right.length - left.length)
    .reduce(
      (redacted, value) => redacted.replaceAll(value, "[REDACTED]"),
      message,
    );
}

async function saveConnectOnboardingError(
  providerId: string,
  error: {
    code: string;
    type?: string;
    param?: string;
    status?: number;
    requestId?: string;
    message: string;
  },
) {
  await prisma.provider.update({
    where: { id: providerId },
    data: {
      stripeConnectLastErrorCode: error.code,
      stripeConnectLastErrorType: error.type ?? null,
      stripeConnectLastErrorParam: error.param ?? null,
      stripeConnectLastErrorStatus: error.status ?? null,
      stripeConnectLastErrorRequestId: error.requestId ?? null,
      stripeConnectLastErrorMessage: error.message,
      stripeConnectLastErrorAt: new Date(),
    },
  });
}

router.get("/public-config", (_req, res) => {
  res.json({
    provider: "stripe",
    publishableKey: config.stripePublishableKey ?? null,
    mode: config.stripeSecretKey?.startsWith("sk_test_")
      ? "test"
      : config.stripeSecretKey?.startsWith("sk_live_")
        ? "live"
        : "unconfigured",
    pixEnabled: config.stripePixEnabled,
    transfersEnabled: config.stripeTransfersEnabled,
    payoutsEnabled: config.stripePayoutsEnabled,
    applicationFeeCents: config.stripeApplicationFeeCents,
  });
});

router.get(
  "/connect/onboard",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    res.set("Cache-Control", "no-store, private");
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: {
        stripeConnectProfileEncrypted: true,
        stripeConnectTermsAcceptedAt: true,
      },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }

    const savedProfile = provider.stripeConnectProfileEncrypted
      ? decryptConnectProfile<SavedConnectProfile>(
          provider.stripeConnectProfileEncrypted,
        )
      : null;
    res.json({
      profile: savedProfile
        ? {
            givenName: savedProfile.givenName,
            surname: savedProfile.surname,
            dateOfBirth: savedProfile.dateOfBirth,
            politicalExposure: savedProfile.politicalExposure,
            cpf: savedProfile.cpf,
            address: savedProfile.address,
            bank: savedProfile.bank,
          }
        : null,
      consentAccepted: provider.stripeConnectTermsAcceptedAt !== null,
    });
  }),
);

router.post(
  "/connect/onboard",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    const parsed = connectOnboardRequestSchema.safeParse(req.body);
    if (!parsed.success) {
      res
        .status(400)
        .json({
          error:
            parsed.error.issues[0]?.message ?? "Dados de cadastro inválidos",
        });
      return;
    }
    if (!config.stripeSecretKey) {
      res.status(503).json({ error: "Stripe não está configurado" });
      return;
    }
    if (
      !config.stripeConnectDataEncryptionKey ||
      !/^[a-f\d]{64}$/i.test(config.stripeConnectDataEncryptionKey)
    ) {
      res
        .status(503)
        .json({
          error:
            "A chave de criptografia dos dados Connect não está configurada na VPS",
        });
      return;
    }
    const useAccountsV2 = config.stripeSecretKey.startsWith("sk_test_");
    const sandboxConnectDefaults = useAccountsV2
      ? getSandboxConnectDefaults()
      : null;
    if (useAccountsV2 && !sandboxConnectDefaults) {
      res
        .status(503)
        .json({
          error:
            "A configuração de onboarding Connect sandbox está incompleta na VPS",
        });
      return;
    }
    const requesterIp = req.ip;
    if (!requesterIp) {
      res
        .status(400)
        .json({ error: "Não foi possível registrar o aceite dos termos" });
      return;
    }

    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      include: { user: { select: { email: true, phone: true } } },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }

    const previousProfile = provider.stripeConnectProfileEncrypted
      ? decryptConnectProfile<SavedConnectProfile>(
          provider.stripeConnectProfileEncrypted,
        )
      : null;
    const mergedProfile = connectProfileSchema.safeParse({
      ...(previousProfile
        ? {
            givenName: previousProfile.givenName,
            surname: previousProfile.surname,
            dateOfBirth: previousProfile.dateOfBirth,
            politicalExposure: previousProfile.politicalExposure,
            cpf: previousProfile.cpf,
            address: previousProfile.address,
            bank: previousProfile.bank,
            consent: previousProfile.consent,
          }
        : {}),
      ...parsed.data,
      address: parsed.data.address ?? previousProfile?.address,
    });
    if (!mergedProfile.success) {
      res.status(400).json({
        error:
          mergedProfile.error.issues[0]?.message ??
          "Dados de identidade salvos incompletos; confira seus dados no cadastro.",
      });
      return;
    }
    const profileData = mergedProfile.data;
    const sameBankDetails =
      previousProfile &&
      JSON.stringify(previousProfile.bank) === JSON.stringify(profileData.bank);
    const profile: ConnectProfile = {
      ...profileData,
      bankIdempotencyKey:
        sameBankDetails && previousProfile?.bankIdempotencyKey
          ? previousProfile.bankIdempotencyKey
          : randomUUID(),
      stripeDocumentConsentVersion: STRIPE_CONNECT_DOCUMENT_CONSENT_VERSION,
    };
    const acceptedAt = provider.stripeConnectTermsAcceptedAt ?? new Date();
    const phone = normalizeBrazilianPhone(provider.user.phone ?? '');
    await prisma.provider.update({
      where: { id: provider.id },
      data: {
        stripeConnectProfileEncrypted: encryptConnectProfile(profile),
        stripeConnectTermsAcceptedAt: acceptedAt,
      },
    });
    if (!phone) {
      const message =
        'Confira o telefone cadastrado com DDD antes de concluir a conta Stripe.';
      await saveConnectOnboardingError(provider.id, {
        code: 'invalid_phone',
        param: 'contact_phone',
        status: 400,
        message,
      });
      res.status(400).json({ error: message, code: 'invalid_phone', pending: true });
      return;
    }
    const identity = connectIdentity(
      profile,
      provider.user.email,
      phone,
      acceptedAt,
      requesterIp,
      req.get("user-agent"),
    );

    const stripe = getStripe();
    try {
      let accountId = provider.stripeAccountId;
      if (useAccountsV2) {
        if (!sandboxConnectDefaults) {
          throw new Error(
            "A configuração de onboarding Connect sandbox não foi validada",
          );
        }
        const sandboxIdentityWithBusinessDetails = {
          ...identity,
          business_details: {
            monthly_estimated_revenue: {
              amount: {
                value: sandboxConnectDefaults.monthlyEstimatedRevenueAmount,
                currency:
                  sandboxConnectDefaults.monthlyEstimatedRevenueCurrency,
              },
            },
          },
        };
        const configuration = {
          recipient: {
            capabilities: {
              stripe_balance: { stripe_transfers: { requested: true } },
            },
          },
          merchant: {
            mcc: sandboxConnectDefaults.mcc,
            support: { phone },
            capabilities: { card_payments: { requested: true } },
          },
        };
        const responsibilities = {
          fees_collector: "application" as const,
          losses_collector: "stripe" as const,
        };
        const include = [
          "configuration.recipient",
          "identity",
          "requirements",
        ] as Stripe.V2.Core.AccountCreateParams["include"];
        const accountParams: Stripe.V2.Core.AccountCreateParams = {
          contact_email: provider.user.email ?? undefined,
          contact_phone: phone,
          identity: sandboxIdentityWithBusinessDetails,
          configuration,
          defaults: {
            responsibilities,
            profile: {
              business_url: sandboxConnectDefaults.businessUrl,
              product_description:
                "Serviços de transporte de passageiros prestados por motorista parceiro da plataforma VeloDireto.",
            },
          },
          // Express sandbox onboarding requires Stripe to collect hosted
          // requirements and assume losses for the connected account.
          dashboard: "express" as const,
          metadata: { provider_id: provider.id, user_id: provider.userId },
          include,
        };
        const accountUpdateParams: Stripe.V2.Core.AccountUpdateParams = {
          contact_email: provider.user.email ?? undefined,
          contact_phone: phone,
          identity: sandboxIdentityWithBusinessDetails,
          configuration,
          defaults: {
            responsibilities,
            profile: {
              business_url: sandboxConnectDefaults.businessUrl,
              product_description:
                "Serviços de transporte de passageiros prestados por motorista parceiro da plataforma VeloDireto.",
            },
          },
          dashboard: "express",
          metadata: { provider_id: provider.id, user_id: provider.userId },
          include,
        };
        const account = accountId
          ? await stripe.v2.core.accounts.update(
              accountId,
              accountUpdateParams,
              stripeV2ApiOptions,
            )
          : await stripe.v2.core.accounts.create(accountParams, {
              ...stripeV2ApiOptions,
              idempotencyKey: stripeAccountIdempotencyKey(
                provider.id,
                accountParams,
              ),
            });
        accountId = account.id;
      } else {
        const accountParams: Stripe.AccountCreateParams = {
          country: "BR",
          email: provider.user.email ?? undefined,
          business_type: "individual",
          individual: {
            first_name: profile.givenName,
            last_name: profile.surname,
            email: provider.user.email ?? undefined,
            phone,
            dob: {
              day: Number(profile.dateOfBirth.slice(8, 10)),
              month: Number(profile.dateOfBirth.slice(5, 7)),
              year: Number(profile.dateOfBirth.slice(0, 4)),
            },
            id_number: profile.cpf,
            address: {
              line1: `${profile.address.line1}, ${profile.address.number}`,
              line2: profile.address.complement || undefined,
              city: profile.address.city,
              state: profile.address.state,
              postal_code: profile.address.postalCode,
              country: "BR",
            },
          },
          controller: {
            fees: { payer: "application" },
            losses: { payments: "application" },
            requirement_collection: "application",
            stripe_dashboard: { type: "none" },
          },
          business_profile: { url: config.stripeConnectBusinessUrl },
          capabilities: {
            card_payments: { requested: true },
            transfers: { requested: true },
          },
          tos_acceptance: {
            date: Math.floor(acceptedAt.getTime() / 1000),
            ip: requesterIp,
            ...(req.get("user-agent")
              ? { user_agent: req.get("user-agent") }
              : {}),
          },
          metadata: { provider_id: provider.id, user_id: provider.userId },
        };
        const accountUpdateParams: Stripe.AccountUpdateParams = {
          business_type: accountParams.business_type,
          individual: accountParams.individual,
          business_profile: accountParams.business_profile,
          capabilities: accountParams.capabilities,
          tos_acceptance: accountParams.tos_acceptance,
        };
        const account = accountId
          ? await stripe.accounts.update(accountId, accountUpdateParams)
          : await stripe.accounts.create(accountParams, {
              idempotencyKey: stripeAccountIdempotencyKey(
                provider.id,
                accountParams,
              ),
            });
        accountId = account.id;
      }

      if (!accountId)
        throw new Error("Stripe não retornou o identificador da conta Connect");
      if (!provider.stripeAccountId) {
        await prisma.provider.update({
          where: { id: provider.id },
          data: {
            stripeAccountId: accountId,
            stripeConnectLastErrorCode: null,
            stripeConnectLastErrorType: null,
            stripeConnectLastErrorParam: null,
            stripeConnectLastErrorStatus: null,
            stripeConnectLastErrorRequestId: null,
            stripeConnectLastErrorMessage: null,
            stripeConnectLastErrorAt: null,
          },
        });
      }
      await stripe.accounts.createExternalAccount(
        accountId,
        {
          external_account: driverBankAccount(profile),
          default_for_currency: true,
        },
        {
          idempotencyKey: `provider:${provider.id}:bank:${profile.bankIdempotencyKey}`,
        },
      );
      await prisma.provider.update({
        where: { id: provider.id },
        data: {
          stripeConnectLastErrorCode: null,
          stripeConnectLastErrorType: null,
          stripeConnectLastErrorParam: null,
          stripeConnectLastErrorStatus: null,
          stripeConnectLastErrorRequestId: null,
          stripeConnectLastErrorMessage: null,
          stripeConnectLastErrorAt: null,
        },
      });

      const connectStatus = await getStripeConnectAccountStatus(accountId);
      if (connectStatus.transfersEnabled) {
        await processWaitingConnectPayouts(accountId, true);
      }
      const pending = await getWaitingConnectPayoutSummary(provider.id);
      res.json({
        ...connectStatus,
        pendingConnectPayoutAmountCents: pending.amountCents,
        pendingConnectPayoutCount: pending.count,
      });
    } catch (error) {
      if (error instanceof Stripe.errors.StripeError) {
        logger.error("Stripe Connect in-app onboarding failed", {
          stripeCode: error.code,
          stripeType: error.type,
          stripeRawType: error.rawType,
          stripeParam: error.param,
          stripeStatusCode: error.statusCode,
          stripeMessage: redactStripeMessage(
            error.message,
            profile,
            provider.user.email,
            provider.user.phone,
            requesterIp,
          ),
          requestId: error.requestId,
        });
        const userMessage = stripeConnectUserMessage(error.param);
        await saveConnectOnboardingError(provider.id, {
          code: error.code ?? 'stripe_connect_error',
          type: error.type,
          param: error.param,
          status: error.statusCode,
          requestId: error.requestId,
          message: userMessage,
        });
        res.status(502).json({
          error: userMessage,
          code: error.code ?? "stripe_connect_error",
          pending: true,
        });
        return;
      }
      throw error;
    }
  }),
);

router.post(
  "/connect/onboarding-link",
  requireAuth,
  requireRole("PROVIDER"),
  (_req, res) => {
    res.status(410).json({
      error:
        "O cadastro Stripe agora é feito dentro do app. Atualize o app e use a tela de recebimentos.",
    });
  },
);

router.post(
  "/connect/demo/face-verification",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    if (!config.stripeConnectDemoMode) {
      res.status(404).json({ error: "Demonstração Connect desativada" });
      return;
    }
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true, demoFaceVerifiedAt: true },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    const verifiedAt =
      provider.demoFaceVerifiedAt ??
      (
        await prisma.provider.update({
          where: { id: provider.id },
          data: { demoFaceVerifiedAt: new Date() },
          select: { demoFaceVerifiedAt: true },
        })
      ).demoFaceVerifiedAt;
    res.json({ verified: true, simulated: true, verifiedAt });
  }),
);

router.post(
  "/connect/demo/payouts",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    if (!config.stripeConnectDemoMode) {
      res.status(404).json({ error: "Demonstração Connect desativada" });
      return;
    }
    const parsed = z
      .object({
        amountCents: z.number().int().min(100).max(5_000_000),
      })
      .strict()
      .safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({
        error: "Informe um valor de demonstração entre R$ 1,00 e R$ 50.000,00",
      });
      return;
    }
    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: { id: true, demoFaceVerifiedAt: true },
    });
    if (!provider) {
      res.status(404).json({ error: "Perfil de motorista não encontrado" });
      return;
    }
    if (!provider.demoFaceVerifiedAt) {
      res.status(409).json({
        error: "Conclua a validação facial simulada antes de registrar o repasse",
      });
      return;
    }
    const payout = await prisma.demoPayout.create({
      data: {
        providerId: provider.id,
        amountCents: parsed.data.amountCents,
      },
      select: {
        id: true,
        amountCents: true,
        currency: true,
        createdAt: true,
      },
    });
    res.status(201).json({
      ...payout,
      simulated: true,
      label: "Repasse simulado — sem movimentação financeira",
    });
  }),
);

router.get("/connect/return", (_req, res) => {
  sendConnectReturnPage(res, false);
});

router.get("/connect/refresh", (_req, res) => {
  sendConnectReturnPage(res, true);
});

router.post(
  "/connect/verification-link",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    if (!config.stripeSecretKey) {
      res.status(503).json({ error: "Stripe não está configurado" });
      return;
    }

    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: {
        id: true,
        stripeAccountId: true,
        demoFaceVerifiedAt: true,
      },
    });
    if (!provider?.stripeAccountId) {
      res
        .status(409)
        .json({
          error:
            "Conecte sua conta de recebimento pelo app antes de verificar a identidade.",
        });
      return;
    }

    const stripe = getStripe();
    const useAccountsV2 = config.stripeSecretKey.startsWith("sk_test_");
    const sandboxDefaults = useAccountsV2 ? getSandboxConnectDefaults() : null;
    let requirementsDue: string[];
    try {
      if (useAccountsV2) {
        const account = await stripe.v2.core.accounts.retrieve(
          provider.stripeAccountId,
          { include: ["requirements"] },
          stripeV2ApiOptions,
        );
        requirementsDue = dueRequirements(account);
      } else {
        const account = await stripe.accounts.retrieve(
          provider.stripeAccountId,
        );
        requirementsDue = account.requirements?.currently_due ?? [];
      }

      const livenessRequirement =
        "identity.individual.verification.proof_of_liveness";
      if (
        requirementsDue.length !== 1 ||
        requirementsDue[0] !== livenessRequirement
      ) {
        res.status(409).json({
          error: requirementsDue.includes(livenessRequirement)
            ? "Conclua os outros dados pendentes no app antes da verificação hospedada."
            : "A Stripe não está solicitando prova de vida para esta conta.",
        });
        return;
      }

      const fallbackUrl = sandboxDefaults?.businessUrl;
      const refreshUrl = config.stripeConnectRefreshUrl ?? fallbackUrl;
      const returnUrl = config.stripeConnectReturnUrl ?? fallbackUrl;
      if (!refreshUrl || !returnUrl) {
        res
          .status(503)
          .json({
            error:
              "Os endereços de retorno da verificação Stripe não estão configurados.",
          });
        return;
      }

      const accountLink = useAccountsV2
        ? await stripe.v2.core.accountLinks.create(
            {
              account: provider.stripeAccountId,
              use_case: {
                type: "account_onboarding",
                account_onboarding: {
                  refresh_url: refreshUrl,
                  return_url: returnUrl,
                  collection_options: {
                    fields: "currently_due",
                    future_requirements: "omit",
                  },
                },
              },
            },
            stripeV2ApiOptions,
          )
        : await stripe.accountLinks.create({
            account: provider.stripeAccountId,
            type: "account_update",
            refresh_url: refreshUrl,
            return_url: returnUrl,
            collection_options: {
              fields: "currently_due",
              future_requirements: "omit",
            },
          });

      res.json({ url: accountLink.url });
    } catch (error) {
      if (error instanceof Stripe.errors.StripeError) {
        logger.error("Stripe Connect liveness verification link failed", {
          stripeCode: error.code,
          stripeType: error.type,
          stripeStatusCode: error.statusCode,
          requestId: error.requestId,
        });
        res.status(502).json({
          error:
            "A Stripe não conseguiu abrir a verificação de identidade. Tente novamente pelo app.",
          code: error.code ?? "stripe_connect_verification_link_error",
        });
        return;
      }
      throw error;
    }
  }),
);

router.get(
  "/connect/status",
  requireAuth,
  requireRole("PROVIDER"),
  asyncHandler(async (req, res) => {
    if (config.stripeConnectDemoMode) {
      const provider = await prisma.provider.findUnique({
        where: { userId: req.auth!.userId },
        select: { id: true, demoFaceVerifiedAt: true },
      });
      const simulatedPayouts = provider
        ? await prisma.demoPayout.findMany({
            where: { providerId: provider.id },
            orderBy: [{ createdAt: "desc" }, { id: "desc" }],
            take: 50,
            select: {
              id: true,
              amountCents: true,
              currency: true,
              createdAt: true,
            },
          })
        : [];
      res.json({
        demoMode: true,
        connected: false,
        detailsSubmitted: provider?.demoFaceVerifiedAt != null,
        transfersEnabled: false,
        faceVerified: provider?.demoFaceVerifiedAt != null,
        requirementsDue: [],
        simulatedPayouts,
        pendingConnectPayoutAmountCents: 0,
        pendingConnectPayoutCount: 0,
      });
      return;
    }

    const provider = await prisma.provider.findUnique({
      where: { userId: req.auth!.userId },
      select: {
        id: true,
        stripeAccountId: true,
        stripeConnectLastErrorMessage: true,
        stripeConnectLastErrorAt: true,
      },
    });
    if (!provider) {
      res.json({
        connected: false,
        detailsSubmitted: false,
        transfersEnabled: false,
        requirementsDue: [],
        requirementsPastDue: [],
        requirementsPendingVerification: [],
        requirementsEventuallyDue: [],
        requirementErrors: [],
        disabledReason: null,
        onboardingError: null,
        pendingConnectPayoutAmountCents: 0,
        pendingConnectPayoutCount: 0,
      });
      return;
    }
    if (!provider.stripeAccountId) {
      const pending = await getWaitingConnectPayoutSummary(provider.id);
      res.json({
        connected: false,
        detailsSubmitted: false,
        transfersEnabled: false,
        requirementsDue: [],
        requirementsPastDue: [],
        requirementsPendingVerification: [],
        requirementsEventuallyDue: [],
        requirementErrors: [],
        disabledReason: null,
        onboardingError: provider.stripeConnectLastErrorMessage
          ? {
              message: provider.stripeConnectLastErrorMessage,
              occurredAt: provider.stripeConnectLastErrorAt,
            }
          : null,
        pendingConnectPayoutAmountCents: pending.amountCents,
        pendingConnectPayoutCount: pending.count,
      });
      return;
    }
    const connectStatus = await getStripeConnectAccountStatus(
      provider.stripeAccountId,
    );
    if (connectStatus.transfersEnabled) {
      await processWaitingConnectPayouts(provider.stripeAccountId, true);
    }
    const pending = await getWaitingConnectPayoutSummary(provider.id);
    res.json({
      ...connectStatus,
      onboardingError: provider.stripeConnectLastErrorMessage
        ? {
            message: provider.stripeConnectLastErrorMessage,
            occurredAt: provider.stripeConnectLastErrorAt,
          }
        : null,
      pendingConnectPayoutAmountCents: pending.amountCents,
      pendingConnectPayoutCount: pending.count,
    });
  }),
);

function stripeCardSummary(card: Stripe.PaymentMethod, isDefault: boolean) {
  return {
    id: card.id,
    brand: card.card?.display_brand ?? card.card?.brand ?? "Cartão",
    last4: card.card?.last4 ?? "",
    expMonth: card.card?.exp_month ?? null,
    expYear: card.card?.exp_year ?? null,
    isDefault,
  };
}

const offSessionConsentSchema = z
  .object({ enabled: z.boolean() })
  .strict();

function toAmount(value: unknown): number {
  const amount = typeof value === "number" ? value : Number(String(value ?? 0));
  return Number.isFinite(amount) ? amount : 0;
}

async function postDeferredCardFareBalance(
  tx: Prisma.TransactionClient,
  serviceId: string,
  clientId: string,
  amount: number,
): Promise<void> {
  const deferredAmount = Math.max(0, amount);
  const posted = await tx.serviceRequest.updateMany({
    where: { id: serviceId, deferredCardFareBalancePostedAt: null },
    data: {
      deferredCardFareBalance: deferredAmount,
      deferredCardFareBalancePostedAt: new Date(),
    },
  });
  if (posted.count === 1 && deferredAmount > 0) {
    await tx.user.update({
      where: { id: clientId },
      data: { pendingCardFareBalance: { increment: deferredAmount } },
    });
  }
}

router.get(
  "/cards",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    if (!config.stripeSecretKey) {
      res.status(503).json({ error: "Stripe não está configurado" });
      return;
    }
    const user = await prisma.user.findUnique({
      where: { id: req.auth!.userId },
      select: {
        stripeCustomerId: true,
        stripeDefaultPaymentMethodId: true,
        stripeOffSessionConsentAt: true,
      },
    });
    if (!user?.stripeCustomerId) {
      res.json({
        cards: [],
        defaultPaymentMethodId: null,
        offSessionConsent: Boolean(user?.stripeOffSessionConsentAt),
      });
      return;
    }

    const stripe = getStripe();
    const customerId = await ensureStripeCustomer(req.auth!.userId);
    const [customer, cards] = await Promise.all([
      stripe.customers.retrieve(customerId),
      stripe.paymentMethods.list({
        customer: customerId,
        type: "card",
        limit: 100,
      }),
    ]);
    if (customer.deleted) {
      res.json({
        cards: [],
        defaultPaymentMethodId: null,
        offSessionConsent: Boolean(user.stripeOffSessionConsentAt),
      });
      return;
    }
    const customerDefault = customer.invoice_settings.default_payment_method;
    let defaultPaymentMethodId =
      user.stripeDefaultPaymentMethodId ??
      (typeof customerDefault === "string"
        ? customerDefault
        : customerDefault?.id) ??
      null;
    if (!cards.data.some((card) => card.id === defaultPaymentMethodId)) {
      defaultPaymentMethodId = cards.data[0]?.id ?? null;
      if (defaultPaymentMethodId)
        await setDefaultStripeCard(req.auth!.userId, defaultPaymentMethodId);
    }
    res.json({
      cards: cards.data
        .filter((card) => card.type === "card" && card.card)
        .map((card) =>
          stripeCardSummary(card, card.id === defaultPaymentMethodId),
        ),
      defaultPaymentMethodId,
      offSessionConsent: Boolean(user.stripeOffSessionConsentAt),
    });
  }),
);

router.get(
  "/cards/off-session-consent",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const user = await prisma.user.findUnique({
      where: { id: req.auth!.userId },
      select: { stripeOffSessionConsentAt: true },
    });
    res.json({ enabled: Boolean(user?.stripeOffSessionConsentAt) });
  }),
);

router.post(
  "/cards/off-session-consent",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    const parsed = offSessionConsentSchema.safeParse(req.body ?? {});
    if (!parsed.success) {
      res.status(400).json({ error: "Preferência de cobrança inválida" });
      return;
    }
    const enabled = parsed.data.enabled;
    await prisma.user.update({
      where: { id: req.auth!.userId },
      data: enabled
        ? {
            stripeOffSessionConsentAt: new Date(),
            stripeOffSessionConsentVersion: stripeOffSessionConsentVersion,
          }
        : {
            stripeOffSessionConsentAt: null,
            stripeOffSessionConsentVersion: null,
          },
    });
    res.json({ enabled });
  }),
);

router.post(
  "/cards/setup-intent",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    if (!config.stripeSecretKey) {
      res.status(503).json({ error: "Stripe não está configurado" });
      return;
    }
    const userId = req.auth!.userId;
    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: { stripeOffSessionConsentAt: true },
    });
    const hasOffSessionConsent = Boolean(user?.stripeOffSessionConsentAt);
    const customerId = await ensureStripeCustomer(userId);
    const requestKey = req.header("Idempotency-Key")?.trim() || randomUUID();
    if (requestKey.length < 8 || requestKey.length > 100) {
      res.status(400).json({ error: "Idempotency-Key inválida" });
      return;
    }
    const setupIntent = await getStripe().setupIntents.create(
      {
        customer: customerId,
        usage: hasOffSessionConsent ? "off_session" : "on_session",
        allowed_payment_method_types: ["card"],
        metadata: {
          user_id: userId,
          purpose: "saved_ride_card",
          ...(hasOffSessionConsent
            ? {
                off_session_consent_version:
                  stripeOffSessionConsentVersion,
              }
            : {}),
        },
      },
      { idempotencyKey: `card-setup:${userId}:${requestKey}` },
    );
    if (!setupIntent.client_secret) {
      throw new Error(
        "Stripe não retornou a sessão segura para cadastrar o cartão",
      );
    }
    res.json({ setupIntentClientSecret: setupIntent.client_secret });
  }),
);

router.post(
  "/cards/:cardId/default",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    if (!config.stripeSecretKey) {
      res.status(503).json({ error: "Stripe não está configurado" });
      return;
    }
    await setDefaultStripeCard(req.auth!.userId, req.params.cardId);
    res.sendStatus(204);
  }),
);

router.delete(
  "/cards/:cardId",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    if (!config.stripeSecretKey) {
      res.status(503).json({ error: "Stripe não está configurado" });
      return;
    }
    const user = await prisma.user.findUnique({
      where: { id: req.auth!.userId },
      select: { stripeCustomerId: true, stripeDefaultPaymentMethodId: true },
    });
    if (!user?.stripeCustomerId) {
      res.status(404).json({ error: "Cartão não encontrado" });
      return;
    }
    const customerId = user.stripeCustomerId;
    const stripe = getStripe();
    const card = await stripe.paymentMethods.retrieve(req.params.cardId);
    const attachedCustomer =
      typeof card.customer === "string" ? card.customer : card.customer?.id;
    if (!card.card || attachedCustomer !== customerId) {
      res.status(404).json({ error: "Cartão não encontrado" });
      return;
    }
    const remaining = await stripe.paymentMethods.list({
      customer: customerId,
      type: "card",
      limit: 100,
    });
    const nextDefault =
      remaining.data.find((item) => item.id !== card.id)?.id ?? null;
    if (user.stripeDefaultPaymentMethodId === card.id) {
      await stripe.customers.update(customerId, {
        invoice_settings: { default_payment_method: nextDefault ?? "" },
      });
      await prisma.user.update({
        where: { id: req.auth!.userId },
        data: { stripeDefaultPaymentMethodId: nextDefault },
      });
    }
    await stripe.paymentMethods.detach(card.id);
    res.sendStatus(204);
  }),
);

router.post(
  "/checkout/:serviceId",
  requireAuth,
  requireRole("CLIENT"),
  asyncHandler(async (req, res) => {
    if (!config.stripeSecretKey) {
      res.status(503).json({ error: "Stripe não está configurado" });
      return;
    }
    const parsed = parseBody(checkoutSchema, req.body ?? {});
    if (parsed.error || !parsed.data) {
      res.status(400).json({ error: parsed.error ?? "Dados inválidos" });
      return;
    }
    const service = await prisma.serviceRequest.findUnique({
      where: { id: req.params.serviceId },
      include: {
        client: { select: { email: true, name: true, stripeCustomerId: true } },
        provider: { select: { stripeAccountId: true } },
      },
    });
    if (!service || service.clientId !== req.auth!.userId) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    if (
      (service.paymentGateway != null && service.paymentGateway !== "STRIPE") ||
      service.status !== "COMPLETED" ||
      !["PIX", "CARD"].includes(service.paymentMethod)
    ) {
      res
        .status(409)
        .json({ error: "Esta corrida não está disponível para pagamento" });
      return;
    }
    if (service.paymentMethod === "PIX" && !config.stripePixEnabled) {
      res
        .status(503)
        .json({ error: "Pix ainda não está habilitado na conta Stripe" });
      return;
    }
    if (service.paymentStatus === "PAID") {
      res.status(409).json({ error: "A corrida já foi paga" });
      return;
    }

    const authorization =
      service.paymentMethod === "CARD"
        ? await prisma.paymentTransaction.findUnique({
            where: { idempotencyKey: `ride:${service.id}:authorization` },
          })
        : null;
    const outstandingBalance =
      authorization?.status === "PAID"
        ? toAmount(service.deferredCardFareBalance)
        : 0;
    if (service.paymentMethod === "CARD" && outstandingBalance <= 0) {
      if (
        authorization?.status === "AUTHORIZED" ||
        authorization?.status === "PENDING"
      ) {
        res.json({
          serviceId: service.id,
          amount: toAmount(authorization.amount),
          paymentStatus: authorization.status,
        });
        return;
      }
    }

    const amount =
      outstandingBalance > 0
        ? outstandingBalance
        : toAmount(service.finalAmount);
    const amountCents = toStripeCents(amount);
    if (amountCents < 50) {
      res
        .status(409)
        .json({ error: "Valor final indisponível para pagamento Stripe" });
      return;
    }
    const providedKey =
      req.header("Idempotency-Key")?.trim() || `ride:${service.id}:checkout`;
    if (providedKey.length < 8 || providedKey.length > 100) {
      res.status(400).json({ error: "Idempotency-Key inválida" });
      return;
    }
    const idempotencyKey = `ride:${service.id}:payment:${providedKey}`;
    let transaction = await prisma.paymentTransaction.findUnique({
      where: { idempotencyKey },
    });
    if (
      transaction &&
      (transaction.serviceRequestId !== service.id ||
        transaction.method !== service.paymentMethod ||
        Math.abs(toAmount(transaction.amount) - amount) > 0.01)
    ) {
      res
        .status(409)
        .json({ error: "Idempotency-Key já utilizada em outro pagamento" });
      return;
    }

    let intent: Stripe.PaymentIntent;
    if (transaction?.externalId) {
      intent = await getStripe().paymentIntents.retrieve(
        transaction.externalId,
      );
    } else {
      transaction = await prisma.paymentTransaction.upsert({
        where: { idempotencyKey },
        update: { amount, method: service.paymentMethod },
        create: {
          serviceRequestId: service.id,
          method: service.paymentMethod,
          amount,
          idempotencyKey,
          status: "PENDING",
        },
      });
      const common = {
        amount: amountCents,
        currency: "brl" as const,
        metadata: {
          service_id: service.id,
          client_id: service.clientId,
          purpose:
            outstandingBalance > 0
              ? "ride_balance_settlement"
              : "ride_checkout",
        },
        transfer_group: `ride_${service.id}`,
        description: `Pagamento da corrida ${service.id}`,
      };
      intent =
        service.paymentMethod === "PIX"
          ? await getStripe().paymentIntents.create(
              {
                ...common,
                allowed_payment_method_types: ["pix"],
                payment_method_data: {
                  type: "pix",
                  billing_details: {
                    ...(service.client.name
                      ? { name: service.client.name }
                      : {}),
                    ...(service.client.email
                      ? { email: service.client.email }
                      : {}),
                  },
                },
                confirm: true,
              },
              { idempotencyKey },
            )
          : ((await createRideFareBalanceIntent({
              serviceId: service.id,
              clientId: service.clientId,
              amountCents,
              idempotencyKey,
              purpose:
                outstandingBalance > 0
                  ? "ride_balance_settlement"
                  : "ride_checkout",
            })) as Stripe.PaymentIntent);
      if (!intent) {
        res
          .status(409)
          .json({
            error: "Cadastre um cartão válido antes de quitar o saldo pendente",
          });
        return;
      }
    }

    const pixDetails = intent.next_action?.pix_display_qr_code;
    const checkoutStatus =
      intent.status === "succeeded"
        ? "PAID"
        : intent.status === "requires_payment_method"
          ? "FAILED"
          : "PENDING";
    await prisma.paymentTransaction.update({
      where: { id: transaction.id },
      data: {
        externalId: intent.id,
        amount,
        status: checkoutStatus,
        checkoutUrl: pixDetails?.hosted_instructions_url ?? undefined,
        providerPayload: {
          provider: "stripe",
          paymentIntentId: intent.id,
          paymentIntentStatus: intent.status,
        } as Prisma.InputJsonValue,
      },
    });
    await prisma.serviceRequest.updateMany({
      where: { id: service.id, paymentStatus: { not: "PAID" } },
      data: {
        paymentStatus: checkoutStatus,
        paymentExternalId: intent.id,
        ...(checkoutStatus === "PAID" ? { paidAt: new Date() } : {}),
      },
    });
    res.json({
      serviceId: service.id,
      amount,
      paymentIntentClientSecret:
        service.paymentMethod === "CARD"
          ? intent.client_secret
          : undefined,
      paymentStatus: checkoutStatus,
      ...(pixDetails
        ? {
            pix: {
              qrCode: pixDetails.data,
              qrCodeImageUrl: pixDetails.image_url_png,
              ticketUrl: pixDetails.hosted_instructions_url,
              expiresAt: pixDetails.expires_at,
            },
          }
        : {}),
    });
  }),
);

router.post(
  "/webhooks/stripe",
  asyncHandler(async (req, res) => {
    const rawBody = (req as typeof req & { rawBody?: Buffer }).rawBody;
    const signature = req.header("stripe-signature");
    if (!config.stripeWebhookSecret || !rawBody || !signature) {
      res.status(401).json({ error: "Assinatura Stripe ausente ou inválida" });
      return;
    }

    let event: Stripe.Event | undefined;
    const webhookSecrets = [
      config.stripeWebhookSecret,
      config.stripeConnectWebhookSecret,
    ].filter((secret): secret is string => Boolean(secret));
    for (const secret of webhookSecrets) {
      try {
        event = getStripe().webhooks.constructEvent(rawBody, signature, secret);
        break;
      } catch {
        continue;
      }
    }
    if (!event) {
      logger.warn("Webhook Stripe rejeitado por assinatura inválida", {
        event: "signature_verification_failed",
      });
      res.status(401).json({ error: "Assinatura inválida" });
      return;
    }

    if (event.type === "setup_intent.succeeded") {
      const setupIntent = event.data.object as Stripe.SetupIntent;
      const userId = setupIntent.metadata?.user_id;
      const customerId =
        typeof setupIntent.customer === "string"
          ? setupIntent.customer
          : setupIntent.customer?.id;
      const paymentMethodId =
        typeof setupIntent.payment_method === "string"
          ? setupIntent.payment_method
          : setupIntent.payment_method?.id;
      if (!userId || !customerId || !paymentMethodId) {
        res.sendStatus(204);
        return;
      }
      const user = await prisma.user.findUnique({
        where: { id: userId },
        select: { stripeCustomerId: true, stripeDefaultPaymentMethodId: true },
      });
      if (!user || user.stripeCustomerId !== customerId) {
        res.sendStatus(204);
        return;
      }
      if (!user.stripeDefaultPaymentMethodId)
        await setDefaultStripeCard(userId, paymentMethodId);
      res.sendStatus(200);
      return;
    }

    if (event.type === "account.updated") {
      if (event.account) {
        const account = event.data.object as Stripe.Account;
        if (account.capabilities?.transfers === "active") {
          await processWaitingConnectPayouts(event.account, true);
        }
        res.sendStatus(200);
      } else {
        res.sendStatus(204);
      }
      return;
    }

    if (event.type === "balance.available") {
      if (event.account) {
        await processWaitingDriverPayouts(event.account);
        res.sendStatus(200);
      } else {
        res.sendStatus(204);
      }
      return;
    }

    if (
      ["payout.paid", "payout.failed", "payout.canceled"].includes(event.type)
    ) {
      const payout = event.data.object as Stripe.Payout;
      const updated = await updateDriverPayoutFromStripe(payout);
      if (!updated) {
        res
          .status(503)
          .json({ error: "Payout Stripe ainda não foi registrado" });
        return;
      }
      res.sendStatus(200);
      return;
    }

    if (!event.type.startsWith("payment_intent.")) {
      res.sendStatus(204);
      return;
    }
    const intent = event.data.object as Stripe.PaymentIntent;
    const transaction = await prisma.paymentTransaction.findUnique({
      where: { externalId: intent.id },
      include: {
        serviceRequest: {
          include: { provider: { select: { stripeAccountId: true } } },
        },
      },
    });
    if (!transaction?.serviceRequest) {
      if (intent.metadata?.service_id) {
        res
          .status(503)
          .json({ error: "Transação Stripe ainda não foi registrada" });
        return;
      }
      res.sendStatus(204);
      return;
    }
    const service = transaction.serviceRequest;
    const purpose = intent.metadata?.purpose;
    const managedRisk = intent.metadata?.managed_risk === "true";
    if (
      managedRisk &&
      (!event.account ||
        event.account !== intent.metadata?.connected_account_id ||
        event.account !== service.provider?.stripeAccountId)
    ) {
      logger.error(
        "Webhook Managed Risk recebido com conta Connect incompatível",
        {
          paymentIntentId: intent.id,
          eventAccountId: event.account ?? null,
          serviceId: service.id,
        },
      );
      res
        .status(400)
        .json({ error: "Conta Connect do webhook não corresponde à cobrança" });
      return;
    }

    if (event.type === "payment_intent.amount_capturable_updated") {
      if (
        intent.status !== "requires_capture" ||
        transaction.idempotencyKey !== `ride:${service.id}:authorization`
      ) {
        res.sendStatus(204);
        return;
      }
      const changed = await prisma.$transaction(
        async (tx) => {
          await tx.paymentTransaction.update({
            where: { id: transaction.id },
            data: {
              status: "AUTHORIZED",
              providerPayload: {
                provider: "stripe",
                paymentIntentId: intent.id,
                paymentIntentStatus: intent.status,
                captureMethod: "manual",
              } as Prisma.InputJsonValue,
            },
          });
          if (managedRisk) {
            const result = await tx.serviceRequest.updateMany({
              where: {
                id: service.id,
                status: {
                  in: ["ACCEPTED", "MISSED_PICKUP", "ARRIVED", "IN_PROGRESS"],
                },
              },
              data: {
                paymentStatus: "AUTHORIZED",
                paymentExternalId: intent.id,
              },
            });
            return result.count === 1;
          }
          const result = await tx.serviceRequest.updateMany({
            where: { id: service.id, status: "PAYMENT_AUTHORIZING" },
            data: {
              status: "PENDING",
              paymentStatus: "AUTHORIZED",
              paymentExternalId: intent.id,
            },
          });
          if (result.count === 1) {
            await tx.serviceOutboxEvent.createMany({
              data: [
                {
                  serviceRequestId: service.id,
                  type: "RIDE_DISPATCH",
                  eventKey: `RIDE_DISPATCH:${service.id}:CREATED`,
                  availableAt: new Date(),
                },
                {
                  serviceRequestId: service.id,
                  type: "RIDE_CREATED_NOTIFICATION",
                  eventKey: `RIDE_CREATED_NOTIFICATION:${service.id}`,
                  availableAt: new Date(),
                },
              ],
              skipDuplicates: true,
            });
          }
          return result.count === 1;
        },
        { isolationLevel: Prisma.TransactionIsolationLevel.Serializable },
      );
      if (changed) {
        liveHub.sendToUser(service.clientId, "service:payment", {
          serviceId: service.id,
          paymentStatus: "AUTHORIZED",
        });
      }
      res.sendStatus(200);
      return;
    }

    if (
      event.type === "payment_intent.payment_failed" ||
      event.type === "payment_intent.canceled"
    ) {
      await prisma.$transaction(
        async (tx) => {
          await tx.paymentTransaction.updateMany({
            where: { id: transaction.id, status: { not: "PAID" } },
            data: {
              status: "FAILED",
              providerPayload: {
                provider: "stripe",
                paymentIntentId: intent.id,
                paymentIntentStatus: intent.status,
                errorCode: intent.last_payment_error?.code ?? null,
              } as Prisma.InputJsonValue,
            },
          });
          await tx.serviceRequest.updateMany({
            where: { id: service.id },
            data: {
              ...(purpose === "ride_fare_balance" ||
              purpose === "ride_completion_charge" ||
              purpose === "ride_saved_card_retry" ||
              purpose === "ride_balance_settlement"
                ? { paymentStatus: "FAILED" }
                : (managedRisk || service.status === "PAYMENT_AUTHORIZING") &&
                    service.paymentStatus !== "PAID"
                  ? { paymentStatus: "FAILED" }
                  : {}),
            },
          });
          if (purpose === "ride_fare_balance") {
            await postDeferredCardFareBalance(
              tx,
              service.id,
              service.clientId,
              toAmount(transaction.amount),
            );
          }
        },
        { isolationLevel: Prisma.TransactionIsolationLevel.Serializable },
      );
      liveHub.sendToUser(service.clientId, "service:payment", {
        serviceId: service.id,
        paymentStatus: "FAILED",
      });
      res.sendStatus(200);
      return;
    }

    if (event.type === "payment_intent.succeeded") {
      const isBalanceSettlement = purpose === "ride_balance_settlement";
      const isAutomaticBalanceCharge = purpose === "ride_fare_balance";
      const settlementAmount = isBalanceSettlement
        ? Math.min(
            toAmount(service.deferredCardFareBalance),
            intent.amount_received / 100,
          )
        : 0;
      const remainingDue = Math.max(
        0,
        toAmount(service.deferredCardFareBalance) - settlementAmount,
      );
      const ridePaymentStatus = isBalanceSettlement
        ? remainingDue > 0
          ? "FAILED"
          : "PAID"
        : purpose === "ride_authorization" &&
            toAmount(service.deferredCardFareBalance) > 0
          ? service.deferredCardFareBalancePostedAt
            ? "FAILED"
            : "PENDING"
          : "PAID";
      let transfer: Stripe.Transfer | null = null;
      let deferredPayout: {
        chargeId: string;
        amountCents: number;
        currency: string;
      } | null = null;
      if (
        !managedRisk &&
        service.status === "COMPLETED" &&
        intent.latest_charge
      ) {
        const chargeId =
          typeof intent.latest_charge === "string"
            ? intent.latest_charge
            : intent.latest_charge.id;
        if (config.stripeTransfersEnabled && !service.provider) {
          throw new Error(
            `Corrida concluída ${service.id} não possui motorista para receber o repasse`,
          );
        }
        const stripeAccountId = service.provider?.stripeAccountId;
        const transfersEnabled =
          stripeAccountId && config.stripeTransfersEnabled
            ? await stripeAccountTransfersEnabled(stripeAccountId)
            : false;
        if (config.stripeTransfersEnabled && service.provider && !transfersEnabled) {
          const platformFeeCents = Math.min(
            intent.amount_received,
            config.stripeApplicationFeeCents,
          );
          deferredPayout = {
            chargeId,
            amountCents: intent.amount_received - platformFeeCents,
            currency: intent.currency,
          };
        } else if (transfersEnabled) {
          transfer = await createRideTransfer({
            serviceId: service.id,
            paymentIntentId: intent.id,
            chargeId,
            grossAmountCents: intent.amount_received,
          });
        }
      }
      const directPayoutAmountCents =
        managedRisk && service.status === "COMPLETED"
          ? await getManagedRiskDriverNetCents(intent, event.account!)
          : null;
      await prisma.$transaction(
        async (tx) => {
          const currentPayload =
            transaction.providerPayload &&
            typeof transaction.providerPayload === "object"
              ? (transaction.providerPayload as Record<string, unknown>)
              : {};
          await tx.paymentTransaction.update({
            where: { id: transaction.id },
            data: {
              status: "PAID",
              providerPayload: {
                ...currentPayload,
                provider: "stripe",
                paymentIntentId: intent.id,
                paymentIntentStatus: intent.status,
                transferId: transfer?.id ?? currentPayload.transferId ?? null,
              } as Prisma.InputJsonValue,
            },
          });
          if (
            isAutomaticBalanceCharge &&
            !service.deferredCardFareBalancePostedAt
          ) {
            await tx.serviceRequest.updateMany({
              where: { id: service.id, deferredCardFareBalancePostedAt: null },
              data: {
                deferredCardFareBalance: 0,
                deferredCardFareBalancePostedAt: new Date(),
              },
            });
          }
          if (isBalanceSettlement && settlementAmount > 0) {
            const settled = await tx.serviceRequest.updateMany({
              where: {
                id: service.id,
                deferredCardFareBalance: { gte: settlementAmount },
              },
              data: {
                deferredCardFareBalance: { decrement: settlementAmount },
              },
            });
            if (settled.count === 1) {
              await tx.user.updateMany({
                where: {
                  id: service.clientId,
                  pendingCardFareBalance: { gte: settlementAmount },
                },
                data: {
                  pendingCardFareBalance: { decrement: settlementAmount },
                },
              });
            }
          }
          await tx.serviceRequest.updateMany({
            where: { id: service.id },
            data: {
              paymentStatus: ridePaymentStatus,
              ...(ridePaymentStatus === "PAID"
                ? { paidAt: new Date() }
                : { paidAt: null }),
              paymentExternalId: intent.id,
            },
          });
        },
        { isolationLevel: Prisma.TransactionIsolationLevel.Serializable },
      );
      if (transfer) {
        const stripeAccountId =
          typeof transfer.destination === "string"
            ? transfer.destination
            : transfer.destination?.id;
        if (!stripeAccountId) {
          throw new Error(
            `Transferência Stripe ${transfer.id} sem conta Connect de destino`,
          );
        }
        await enqueueDriverPayout({
          paymentTransactionId: transaction.id,
          stripeAccountId,
          transfer,
        });
      } else if (deferredPayout) {
        await enqueueDeferredDriverPayout({
          paymentTransactionId: transaction.id,
          paymentIntentId: intent.id,
          chargeId: deferredPayout.chargeId,
          amountCents: deferredPayout.amountCents,
          currency: deferredPayout.currency,
        });
      } else if (
        managedRisk &&
        directPayoutAmountCents != null &&
        event.account
      ) {
        await enqueueDriverPayout({
          paymentTransactionId: transaction.id,
          stripeAccountId: event.account,
          paymentIntentId: intent.id,
          amountCents: directPayoutAmountCents,
          currency: intent.currency,
        });
      }
      liveHub.sendToService(service.id, "service:payment", {
        serviceId: service.id,
        paymentStatus: ridePaymentStatus,
      });
      liveHub.sendToUser(service.clientId, "service:payment", {
        serviceId: service.id,
        paymentStatus: ridePaymentStatus,
      });
      res.sendStatus(200);
      return;
    }
    res.sendStatus(204);
  }),
);

router.post(
  "/pix/verify",
  requireAuth,
  asyncHandler(async (req, res) => {
    const serviceRequestId =
      typeof req.body?.serviceRequestId === "string"
        ? req.body.serviceRequestId
        : "";
    if (!serviceRequestId) {
      res.status(400).json({ error: "serviceRequestId é obrigatório" });
      return;
    }
    const serviceRequest = await prisma.serviceRequest.findUnique({
      where: { id: serviceRequestId },
    });
    if (!serviceRequest || serviceRequest.clientId !== req.auth!.userId) {
      res.status(404).json({ error: "Corrida não encontrada" });
      return;
    }
    res.json({
      serviceRequestId,
      paymentStatus: serviceRequest.paymentStatus,
      paidAt: serviceRequest.paidAt,
    });
  }),
);

export default router;
