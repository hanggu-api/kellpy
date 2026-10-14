import dotenv from "dotenv";

dotenv.config();

const isProduction = process.env.NODE_ENV === "production";
const databaseUrl = process.env.DATABASE_URL?.trim();
const jwtSecret = process.env.JWT_SECRET?.trim();
const stripeSecretKey = process.env.STRIPE_SECRET_KEY?.trim();
const stripePublishableKey = process.env.STRIPE_PUBLISHABLE_KEY?.trim();
const stripeWebhookSecret = process.env.STRIPE_WEBHOOK_SECRET?.trim();
const pagbankApplicationFeeCents = Number(
  process.env.PAGBANK_APPLICATION_FEE_CENTS ?? 50,
);
const stripeConnectDemoMode =
  process.env.STRIPE_CONNECT_DEMO_MODE?.trim().toLowerCase() === "true";
const stripePixEnabled =
  process.env.STRIPE_PIX_ENABLED?.trim().toLowerCase() === "true";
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
  configuredRideFarePocValue || (isProduction ? 50 : 0),
);
if (![0, 50].includes(configuredRideFarePocCents)) {
  throw new Error("RIDE_FARE_POC_CENTS deve ser 0 ou 50");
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

export const config = {
  isProduction,
  databaseUrl,
  jwtSecret: jwtSecret || "uber_dev_secret_change_me",
  corsOrigins: isProduction ? configuredOrigins : "*",
  stripeSecretKey,
  stripePublishableKey,
  stripeWebhookSecret,
  pagbankPlatformAccessToken:
    process.env.PAGBANK_PLATFORM_ACCESS_TOKEN?.trim(),
  pagbankPublicKey: process.env.PAGBANK_PUBLIC_KEY?.trim(),
  pagbankConnectClientId: process.env.PAGBANK_CONNECT_CLIENT_ID?.trim(),
  pagbankConnectClientSecret:
    process.env.PAGBANK_CONNECT_CLIENT_SECRET?.trim(),
  pagbankConnectRedirectUri:
    process.env.PAGBANK_CONNECT_REDIRECT_URI?.trim(),
  pagbankEncryptionKey: process.env.PAGBANK_ENCRYPTION_KEY?.trim(),
  pagbankWebhookUrl: process.env.PAGBANK_WEBHOOK_URL?.trim(),
  pagbankWebhookSecret: process.env.PAGBANK_WEBHOOK_SECRET?.trim(),
  pagbankSandboxMode:
    process.env.PAGBANK_SANDBOX_MODE?.trim().toLowerCase() !== "false",
  pagbankPaymentsEnabled:
    process.env.PAGBANK_PAYMENTS_ENABLED?.trim().toLowerCase() === "true",
  pagbankApplicationFeeCents:
    Number.isSafeInteger(pagbankApplicationFeeCents) &&
    pagbankApplicationFeeCents >= 0
      ? pagbankApplicationFeeCents
      : 50,
  stripeConnectDemoMode,
  mercadoPagoClientId: process.env.MERCADOPAGO_CLIENT_ID?.trim(),
  mercadoPagoClientSecret: process.env.MERCADOPAGO_CLIENT_SECRET?.trim(),
  mercadoPagoRedirectUri: process.env.MERCADOPAGO_REDIRECT_URI?.trim(),
  mercadoPagoEncryptionKey: process.env.MERCADOPAGO_ENCRYPTION_KEY?.trim(),
  mercadoPagoSandboxMode:
    process.env.MERCADOPAGO_SANDBOX_MODE?.trim().toLowerCase() === "true",
  mercadoPagoPlatformAccessToken:
    process.env.MERCADOPAGO_PLATFORM_ACCESS_TOKEN?.trim(),
  mercadoPagoPlatformPublicKey:
    process.env.MERCADOPAGO_PLATFORM_PUBLIC_KEY?.trim(),
  mercadoPagoSavedCardsEnabled:
    process.env.MERCADOPAGO_SAVED_CARDS_ENABLED?.trim().toLowerCase() ===
    "true",
  mercadoPagoWebhookSecret:
    process.env.MERCADOPAGO_WEBHOOK_SECRET?.trim(),
  mercadoPagoWebhookUrl: process.env.MERCADOPAGO_WEBHOOK_URL?.trim(),
  rideFarePocCents: configuredRideFarePocCents,
  stripePixEnabled,
  stripePayoutsEnabled:
    stripePayoutsRequested &&
    (stripeSecretKey?.startsWith("sk_test_") === true ||
      stripeLivePayoutsEnabled),
  stripeApplicationFeeCents:
    Number.isSafeInteger(configuredStripeFeeCents) &&
    configuredStripeFeeCents >= 0
      ? configuredStripeFeeCents
      : 50,
  stripeConnectReturnUrl: process.env.STRIPE_CONNECT_RETURN_URL?.trim(),
  stripeConnectRefreshUrl: process.env.STRIPE_CONNECT_REFRESH_URL?.trim(),
  stripeConnectDataEncryptionKey:
    process.env.STRIPE_CONNECT_DATA_ENCRYPTION_KEY?.trim(),
  stripeSandboxConnectBusinessUrl:
    process.env.STRIPE_SANDBOX_CONNECT_BUSINESS_URL?.trim(),
  stripeSandboxConnectMcc: process.env.STRIPE_SANDBOX_CONNECT_MCC?.trim(),
  stripeSandboxConnectMonthlyEstimatedRevenueAmount,
  stripeSandboxConnectMonthlyEstimatedRevenueCurrency:
    process.env.STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_CURRENCY?.trim().toLowerCase(),
};
