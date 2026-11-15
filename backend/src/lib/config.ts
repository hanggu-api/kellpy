import dotenv from "dotenv";

dotenv.config();

const isProduction = process.env.NODE_ENV === "production";
const databaseUrl = process.env.DATABASE_URL?.trim();
const jwtSecret = process.env.JWT_SECRET?.trim();
const stripeSecretKey = process.env.STRIPE_SECRET_KEY?.trim();
const stripePublishableKey = process.env.STRIPE_PUBLISHABLE_KEY?.trim();
const stripeWebhookSecret = process.env.STRIPE_WEBHOOK_SECRET?.trim();
const twilioAccountSid = process.env.TWILIO_ACCOUNT_SID?.trim();
const twilioAuthToken = process.env.TWILIO_AUTH_TOKEN?.trim();
const twilioFromNumber = process.env.TWILIO_FROM_NUMBER?.trim();
const publicRideTrackingBaseUrl = (
  process.env.PUBLIC_RIDE_TRACKING_BASE_URL?.trim() ||
  "https://velodireto-passageiro.pages.dev"
).replace(/\/+$/, "");
const stripeConnectWebhookSecret =
  process.env.STRIPE_CONNECT_WEBHOOK_SECRET?.trim();
const stripeConnectDataEncryptionKey =
  process.env.STRIPE_CONNECT_DATA_ENCRYPTION_KEY?.trim();
const stripeConnectReturnUrl = process.env.STRIPE_CONNECT_RETURN_URL?.trim();
const stripeConnectRefreshUrl = process.env.STRIPE_CONNECT_REFRESH_URL?.trim();
const stripeConnectBusinessUrl =
  process.env.STRIPE_CONNECT_BUSINESS_URL?.trim() ||
  "https://velodireto-passageiro.pages.dev/";
const cloudflareR2AccountId = process.env.CLOUDFLARE_R2_ACCOUNT_ID?.trim();
const cloudflareR2Bucket = process.env.CLOUDFLARE_R2_BUCKET?.trim();
const cloudflareR2AccessKeyId = process.env.CLOUDFLARE_R2_ACCESS_KEY_ID?.trim();
const cloudflareR2SecretAccessKey =
  process.env.CLOUDFLARE_R2_SECRET_ACCESS_KEY?.trim();
const awsRegion = process.env.AWS_REGION?.trim();
const verificationS3Bucket = process.env.VERIFICATION_S3_BUCKET?.trim();
const mercadoPagoEnvironment =
  process.env.MERCADOPAGO_ENVIRONMENT?.trim().toLowerCase() || "sandbox";
const mercadoPagoPointEnvironment =
  process.env.MERCADOPAGO_POINT_ENVIRONMENT?.trim().toLowerCase() ||
  mercadoPagoEnvironment;
const mercadoPagoClientId = process.env.MERCADOPAGO_CLIENT_ID?.trim();
const mercadoPagoClientSecret = process.env.MERCADOPAGO_CLIENT_SECRET?.trim();
const mercadoPagoRedirectUri = process.env.MERCADOPAGO_REDIRECT_URI?.trim();
const mercadoPagoPointClientId =
  process.env.MERCADOPAGO_POINT_CLIENT_ID?.trim() || mercadoPagoClientId;
const mercadoPagoPointClientSecret =
  process.env.MERCADOPAGO_POINT_CLIENT_SECRET?.trim() ||
  mercadoPagoClientSecret;
const mercadoPagoPointRedirectUri =
  process.env.MERCADOPAGO_POINT_REDIRECT_URI?.trim() ||
  mercadoPagoRedirectUri;
const mercadoPagoEncryptionKey = process.env.MERCADOPAGO_ENCRYPTION_KEY?.trim();
const mercadoPagoWebhookSecret = process.env.MERCADOPAGO_WEBHOOK_SECRET?.trim();
const mercadoPagoPointWebhookSecret =
  process.env.MERCADOPAGO_POINT_WEBHOOK_SECRET?.trim() ||
  mercadoPagoWebhookSecret;
const mercadoPagoWebhookUrl = process.env.MERCADOPAGO_WEBHOOK_URL?.trim();
const mercadoPagoPointWebhookUrl =
  process.env.MERCADOPAGO_POINT_WEBHOOK_URL?.trim() ||
  mercadoPagoWebhookUrl;
const mercadoPagoPointEnvironmentOverride =
  process.env.MERCADOPAGO_POINT_ENVIRONMENT?.trim();
const mercadoPagoPlatformAccessToken =
  process.env.MERCADOPAGO_PLATFORM_ACCESS_TOKEN?.trim() ||
  process.env.MERCADOPAGO_ACCESS_TOKEN?.trim();
const mercadoPagoPlatformPublicKey =
  process.env.MERCADOPAGO_PLATFORM_PUBLIC_KEY?.trim() ||
  process.env.MERCADOPAGO_PUBLIC_KEY?.trim();
const hasMercadoPagoOnlineSettings = [
  mercadoPagoClientId,
  mercadoPagoClientSecret,
  mercadoPagoRedirectUri,
  mercadoPagoWebhookSecret,
  mercadoPagoWebhookUrl,
].some(Boolean);
const hasMercadoPagoPointSettings = Boolean(
  mercadoPagoPointEnvironmentOverride ||
    process.env.MERCADOPAGO_POINT_CLIENT_ID?.trim() ||
    process.env.MERCADOPAGO_POINT_CLIENT_SECRET?.trim() ||
    process.env.MERCADOPAGO_POINT_REDIRECT_URI?.trim() ||
    process.env.MERCADOPAGO_POINT_WEBHOOK_SECRET?.trim() ||
    process.env.MERCADOPAGO_POINT_WEBHOOK_URL?.trim(),
);
const configuredMercadoPagoFeeCents = Number(
  process.env.MERCADOPAGO_MARKETPLACE_FEE_CENTS ?? 50,
);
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
if (![0, 50, 110].includes(configuredRideFarePocCents)) {
  throw new Error("RIDE_FARE_POC_CENTS deve ser 0, 50 ou 110");
}
const configuredRidePointOnly =
  process.env.RIDE_POINT_ONLY?.trim().toLowerCase() || "true";
if (!["true", "false"].includes(configuredRidePointOnly)) {
  throw new Error("RIDE_POINT_ONLY deve ser true ou false");
}
const ridePointOnly = configuredRidePointOnly === "true";
const configuredRideCashEnabled =
  process.env.RIDE_CASH_ENABLED?.trim().toLowerCase() || "true";
if (!["true", "false"].includes(configuredRideCashEnabled)) {
  throw new Error("RIDE_CASH_ENABLED deve ser true ou false");
}
const rideCashEnabled = configuredRideCashEnabled === "true";
const configuredInAppCardEnabled =
  process.env.RIDE_IN_APP_CARD_ENABLED?.trim().toLowerCase() || "true";
if (!["true", "false"].includes(configuredInAppCardEnabled)) {
  throw new Error("RIDE_IN_APP_CARD_ENABLED deve ser true ou false");
}
const rideInAppCardEnabled = configuredInAppCardEnabled === "true";
function isValidHttpsUrl(value?: string): boolean {
  if (!value) return false;
  try {
    const url = new URL(value);
    return url.protocol === "https:" && !url.username && !url.password;
  } catch {
    return false;
  }
}

if (!["sandbox", "production"].includes(mercadoPagoEnvironment)) {
  throw new Error("MERCADOPAGO_ENVIRONMENT deve ser sandbox ou production");
}
if (!["sandbox", "production"].includes(mercadoPagoPointEnvironment)) {
  throw new Error("MERCADOPAGO_POINT_ENVIRONMENT deve ser sandbox ou production");
}
if (
  !Number.isSafeInteger(configuredMercadoPagoFeeCents) ||
  configuredMercadoPagoFeeCents < 0
) {
  throw new Error("MERCADOPAGO_MARKETPLACE_FEE_CENTS deve ser um inteiro não negativo");
}
if (
  (mercadoPagoPointRedirectUri &&
    !isValidHttpsUrl(mercadoPagoPointRedirectUri)) ||
  (mercadoPagoPointWebhookUrl &&
    !isValidHttpsUrl(mercadoPagoPointWebhookUrl))
) {
  throw new Error(
    "MERCADOPAGO_POINT_REDIRECT_URI e MERCADOPAGO_POINT_WEBHOOK_URL devem ser URLs HTTPS válidas",
  );
}
if (
  mercadoPagoEnvironment === "production" &&
  hasMercadoPagoOnlineSettings &&
  (!mercadoPagoClientId ||
    !mercadoPagoClientSecret ||
    !isValidHttpsUrl(mercadoPagoRedirectUri) ||
    !mercadoPagoEncryptionKey ||
    !/^[a-f\d]{64}$/i.test(mercadoPagoEncryptionKey) ||
    !mercadoPagoWebhookSecret ||
    !isValidHttpsUrl(mercadoPagoWebhookUrl))
) {
  throw new Error(
    "Mercado Pago production exige credenciais OAuth, chave de criptografia e webhook HTTPS configurados",
  );
}
if (
  mercadoPagoPointEnvironment === "production" &&
  hasMercadoPagoPointSettings &&
  (!mercadoPagoPointClientId ||
    !mercadoPagoPointClientSecret ||
    !isValidHttpsUrl(mercadoPagoPointRedirectUri) ||
    !mercadoPagoEncryptionKey ||
    !/^[a-f\d]{64}$/i.test(mercadoPagoEncryptionKey) ||
    !mercadoPagoPointWebhookSecret ||
    !isValidHttpsUrl(mercadoPagoPointWebhookUrl))
) {
  throw new Error(
    "Mercado Pago Point production exige credenciais OAuth, chave de criptografia e webhook HTTPS configurados",
  );
}

if (!isValidHttpsUrl(stripeConnectBusinessUrl)) {
  throw new Error("STRIPE_CONNECT_BUSINESS_URL deve ser uma URL HTTPS válida");
}

const cloudflareR2Settings = [
  cloudflareR2AccountId,
  cloudflareR2Bucket,
  cloudflareR2AccessKeyId,
  cloudflareR2SecretAccessKey,
];
if (cloudflareR2Settings.some(Boolean) && !cloudflareR2Settings.every(Boolean)) {
  throw new Error(
    "Cloudflare R2 exige Account ID, bucket, access key e secret configurados juntos",
  );
}
if (
  cloudflareR2AccountId &&
  !/^[a-f\d]{32}$/i.test(cloudflareR2AccountId)
) {
  throw new Error("CLOUDFLARE_R2_ACCOUNT_ID inválido");
}
if (
  cloudflareR2Bucket &&
  !/^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$/.test(cloudflareR2Bucket)
) {
  throw new Error("CLOUDFLARE_R2_BUCKET inválido");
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

const stripeIntegrationRequired =
  !ridePointOnly ||
  stripeTransfersRequested ||
  stripePayoutsRequested ||
  stripePixEnabled;

if (isProduction) {
  if (!jwtSecret || jwtSecret.length < 32) {
    throw new Error("JWT_SECRET deve ter pelo menos 32 caracteres em produção");
  }
  if (!databaseUrl) {
    throw new Error("DATABASE_URL deve estar configurada em produção");
  }
}

if (isProduction && stripeIntegrationRequired) {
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
  twilioAccountSid,
  twilioAuthToken,
  twilioFromNumber,
  publicRideTrackingBaseUrl,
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
  stripeConnectBusinessUrl,
  stripeConnectDataEncryptionKey,
  cloudflareR2AccountId,
  cloudflareR2Bucket,
  cloudflareR2AccessKeyId,
  cloudflareR2SecretAccessKey,
  awsRegion,
  verificationS3Bucket,
  mercadoPagoEnvironment,
  mercadoPagoPointEnvironment,
  mercadoPagoClientId,
  mercadoPagoClientSecret,
  mercadoPagoRedirectUri,
  mercadoPagoPointClientId,
  mercadoPagoPointClientSecret,
  mercadoPagoPointRedirectUri,
  mercadoPagoPlatformAccessToken,
  mercadoPagoPlatformPublicKey,
  mercadoPagoEncryptionKey,
  mercadoPagoWebhookSecret,
  mercadoPagoPointWebhookSecret,
  mercadoPagoWebhookUrl,
  mercadoPagoPointWebhookUrl,
  mercadoPagoMarketplaceFeeCents: configuredMercadoPagoFeeCents,
  mercadoPagoCardPaymentsAvailable: Boolean(
    mercadoPagoPlatformAccessToken &&
      mercadoPagoPlatformPublicKey &&
      mercadoPagoWebhookSecret &&
      mercadoPagoWebhookUrl &&
      mercadoPagoEncryptionKey,
  ),
  stripeSandboxConnectBusinessUrl:
    process.env.STRIPE_SANDBOX_CONNECT_BUSINESS_URL?.trim(),
  stripeSandboxConnectMcc: process.env.STRIPE_SANDBOX_CONNECT_MCC?.trim(),
  stripeSandboxConnectMonthlyEstimatedRevenueAmount,
  stripeSandboxConnectMonthlyEstimatedRevenueCurrency:
    process.env.STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_CURRENCY?.trim().toLowerCase(),
  ridePointOnly,
  rideCashEnabled,
  rideInAppCardEnabled,
};
