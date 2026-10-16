import dotenv from "dotenv";

dotenv.config();

const isProduction = process.env.NODE_ENV === "production";
const databaseUrl = process.env.DATABASE_URL?.trim();
const jwtSecret = process.env.JWT_SECRET?.trim();
const stripeSecretKey = process.env.STRIPE_SECRET_KEY?.trim();
const stripePublishableKey = process.env.STRIPE_PUBLISHABLE_KEY?.trim();
const stripeWebhookSecret = process.env.STRIPE_WEBHOOK_SECRET?.trim();
const stripeConnectWebhookSecret =
  process.env.STRIPE_CONNECT_WEBHOOK_SECRET?.trim();
const stripeConnectDataEncryptionKey =
  process.env.STRIPE_CONNECT_DATA_ENCRYPTION_KEY?.trim();
const stripeConnectReturnUrl = process.env.STRIPE_CONNECT_RETURN_URL?.trim();
const stripeConnectRefreshUrl = process.env.STRIPE_CONNECT_REFRESH_URL?.trim();
const stripeConnectDemoMode =
  process.env.STRIPE_CONNECT_DEMO_MODE?.trim().toLowerCase() === "true";
const stripePixEnabled =
  process.env.STRIPE_PIX_ENABLED?.trim().toLowerCase() === "true";
const stripeTransfersRequested =
  process.env.STRIPE_TRANSFERS_ENABLED?.trim().toLowerCase() === "true";
const stripeLiveTransfersEnabled =
  process.env.STRIPE_LIVE_TRANSFERS_ENABLED?.trim().toLowerCase() === "true";
const stripePayoutsRequested =
  process.env.STRIPE_PAYOUTS_ENABLED?.trim().toLowerCase() === "true";
const stripeLivePayoutsEnabled =
  process.env.STRIPE_LIVE_PAYOUTS_ENABLED?.trim().toLowerCase() === "true";
const configuredStripeFeeCents = Number(
  process.env.STRIPE_APPLICATION_FEE_CENTS ?? 50,
);
const stripeSandboxConnectMonthlyEstimatedRevenueAmount = process.env
  .STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_AMOUNT
  ? Number(process.env.STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_AMOUNT)
  : Number.NaN;
const configuredRideFarePocValue = process.env.RIDE_FARE_POC_CENTS?.trim();
const configuredRideFarePocCents = Number(
  configuredRideFarePocValue || 0,
);
if (![0, 50].includes(configuredRideFarePocCents)) {
  throw new Error("RIDE_FARE_POC_CENTS deve ser 0 ou 50");
}
function isValidHttpsUrl(value?: string): boolean {
  if (!value) return false;
  try {
    const url = new URL(value);
    return url.protocol === "https:" && !url.username && !url.password;
  } catch {
    return false;
  }
}

if (isProduction && stripeConnectDemoMode) {
  throw new Error("STRIPE_CONNECT_DEMO_MODE não pode ser ativado em produção");
}
if (
  stripeTransfersRequested &&
  stripeSecretKey?.startsWith("sk_live_") &&
  !stripeLiveTransfersEnabled
) {
  throw new Error(
    "Transferências Stripe live exigem STRIPE_LIVE_TRANSFERS_ENABLED=true explicitamente",
  );
}
if (
  stripePayoutsRequested &&
  stripeSecretKey?.startsWith("sk_live_") &&
  !stripeLivePayoutsEnabled
) {
  throw new Error(
    "Payouts com Stripe live exigem STRIPE_LIVE_PAYOUTS_ENABLED=true explicitamente",
  );
}
if (stripeConnectDemoMode && !stripeSecretKey?.startsWith("sk_test_")) {
  throw new Error(
    "STRIPE_CONNECT_DEMO_MODE=true exige uma chave Stripe de teste sk_test_",
  );
}

if (isProduction) {
  if (!jwtSecret || jwtSecret.length < 32) {
    throw new Error("JWT_SECRET deve ter pelo menos 32 caracteres em produção");
  }
  if (!databaseUrl) {
    throw new Error("DATABASE_URL deve estar configurada em produção");
  }
  if (!stripeSecretKey?.startsWith("sk_live_")) {
    throw new Error("Produção exige STRIPE_SECRET_KEY live (sk_live_)");
  }
  if (!stripePublishableKey?.startsWith("pk_live_")) {
    throw new Error("Produção exige STRIPE_PUBLISHABLE_KEY live (pk_live_)");
  }
  if (!stripeWebhookSecret?.startsWith("whsec_")) {
    throw new Error("Produção exige STRIPE_WEBHOOK_SECRET live");
  }
  if (!stripeConnectWebhookSecret?.startsWith("whsec_")) {
    throw new Error("Produção exige STRIPE_CONNECT_WEBHOOK_SECRET live");
  }
  if (!stripeTransfersRequested || !stripeLiveTransfersEnabled) {
    throw new Error(
      "Produção exige STRIPE_TRANSFERS_ENABLED=true e STRIPE_LIVE_TRANSFERS_ENABLED=true",
    );
  }
  if (!stripePixEnabled) {
    throw new Error("Produção exige STRIPE_PIX_ENABLED=true para Pix live");
  }
  if (
    !stripeConnectDataEncryptionKey ||
    !/^[a-f\d]{64}$/i.test(stripeConnectDataEncryptionKey)
  ) {
    throw new Error(
      "Produção exige STRIPE_CONNECT_DATA_ENCRYPTION_KEY com 64 caracteres hexadecimais",
    );
  }
  if (
    !isValidHttpsUrl(stripeConnectReturnUrl) ||
    !isValidHttpsUrl(stripeConnectRefreshUrl)
  ) {
    throw new Error(
      "Produção exige STRIPE_CONNECT_RETURN_URL e STRIPE_CONNECT_REFRESH_URL HTTPS válidas",
    );
  }
}

// Em desenvolvimento, permite todas as origens — o Flutter Web dev server
// (Chrome) roda em uma porta dinâmica (ex: localhost:54342) e não pode ser
// listada estática no CORS_ORIGIN. Em produção, usa a lista restrita.
const configuredOrigins = (
  process.env.CORS_ORIGIN ?? (isProduction ? "" : "http://localhost:3000")
)
  .split(",")
  .map((origin) => origin.trim())
  .filter(Boolean);

if (isProduction && configuredOrigins.length === 0) {
  throw new Error("CORS_ORIGIN deve conter pelo menos uma origem em produção");
}

if (isProduction && configuredOrigins.length === 0) {
  throw new Error('CORS_ORIGIN deve conter pelo menos uma origem em produção');
}

export const config = {
  isProduction,
  databaseUrl,
  jwtSecret: jwtSecret || "uber_dev_secret_change_me",
  corsOrigins: isProduction ? configuredOrigins : "*",
  stripeSecretKey,
  stripePublishableKey,
  stripeWebhookSecret,
  stripeConnectWebhookSecret,
  stripeConnectDemoMode,
  rideFarePocCents: configuredRideFarePocCents,
  stripePixEnabled,
  stripeTransfersEnabled:
    stripeTransfersRequested &&
    (stripeSecretKey?.startsWith("sk_test_") === true ||
      stripeLiveTransfersEnabled),
  stripePayoutsEnabled:
    stripePayoutsRequested &&
    (stripeSecretKey?.startsWith("sk_test_") === true ||
      stripeLivePayoutsEnabled),
  stripeApplicationFeeCents:
    Number.isSafeInteger(configuredStripeFeeCents) &&
    configuredStripeFeeCents >= 0
      ? configuredStripeFeeCents
      : 50,
  stripeConnectReturnUrl,
  stripeConnectRefreshUrl,
  stripeConnectDataEncryptionKey,
  stripeSandboxConnectBusinessUrl:
    process.env.STRIPE_SANDBOX_CONNECT_BUSINESS_URL?.trim(),
  stripeSandboxConnectMcc: process.env.STRIPE_SANDBOX_CONNECT_MCC?.trim(),
  stripeSandboxConnectMonthlyEstimatedRevenueAmount,
  stripeSandboxConnectMonthlyEstimatedRevenueCurrency:
    process.env.STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_CURRENCY?.trim().toLowerCase(),
};
