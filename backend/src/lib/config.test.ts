import { afterEach, describe, expect, it, vi } from "vitest";

async function loadConfig() {
  vi.resetModules();
  return import("./config");
}

function stubLiveProductionEnvironment() {
  vi.stubEnv("NODE_ENV", "production");
  vi.stubEnv("DATABASE_URL", "postgresql://localhost:5432/test");
  vi.stubEnv("JWT_SECRET", "a".repeat(40));
  vi.stubEnv("CORS_ORIGIN", "https://example.test");
  vi.stubEnv("STRIPE_SECRET_KEY", "sk_live_production");
  vi.stubEnv("STRIPE_PUBLISHABLE_KEY", "pk_live_production");
  vi.stubEnv("STRIPE_WEBHOOK_SECRET", "whsec_live_webhook");
  vi.stubEnv("STRIPE_CONNECT_WEBHOOK_SECRET", "whsec_live_connect_webhook");
  vi.stubEnv("STRIPE_TRANSFERS_ENABLED", "true");
  vi.stubEnv("STRIPE_LIVE_TRANSFERS_ENABLED", "true");
  vi.stubEnv("STRIPE_PIX_ENABLED", "true");
  vi.stubEnv("STRIPE_CONNECT_DATA_ENCRYPTION_KEY", "a".repeat(64));
  vi.stubEnv("STRIPE_CONNECT_RETURN_URL", "https://example.test/connect/return");
  vi.stubEnv("STRIPE_CONNECT_REFRESH_URL", "https://example.test/connect/refresh");
  vi.stubEnv("STRIPE_CONNECT_DEMO_MODE", "false");
  vi.stubEnv("RIDE_FARE_POC_CENTS", "");
}

afterEach(() => {
  vi.unstubAllEnvs();
});

describe("Mercado Pago integration configuration", () => {
  it("starts in production when Mercado Pago integrations are not configured", async () => {
    stubLiveProductionEnvironment();
    vi.stubEnv("MERCADOPAGO_ENVIRONMENT", "production");
    vi.stubEnv("MERCADOPAGO_POINT_ENVIRONMENT", "");
    vi.stubEnv("MERCADOPAGO_CLIENT_ID", "");
    vi.stubEnv("MERCADOPAGO_CLIENT_SECRET", "");
    vi.stubEnv("MERCADOPAGO_REDIRECT_URI", "");
    vi.stubEnv("MERCADOPAGO_WEBHOOK_SECRET", "");
    vi.stubEnv("MERCADOPAGO_WEBHOOK_URL", "");
    vi.stubEnv("MERCADOPAGO_ENCRYPTION_KEY", "");

    const { config } = await loadConfig();

    expect(config.mercadoPagoEnvironment).toBe("production");
    expect(config.mercadoPagoClientId).toBe("");
    expect(config.mercadoPagoCardPaymentsAvailable).toBe(false);
  });

  it("rejects an incomplete configured online production integration", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("MERCADOPAGO_ENVIRONMENT", "production");
    vi.stubEnv("MERCADOPAGO_CLIENT_ID", "online-client-id");
    vi.stubEnv("MERCADOPAGO_CLIENT_SECRET", "");
    vi.stubEnv("MERCADOPAGO_REDIRECT_URI", "");
    vi.stubEnv("MERCADOPAGO_WEBHOOK_SECRET", "");
    vi.stubEnv("MERCADOPAGO_WEBHOOK_URL", "");
    vi.stubEnv("MERCADOPAGO_ENCRYPTION_KEY", "");

    await expect(loadConfig()).rejects.toThrow(
      "Mercado Pago production exige credenciais OAuth, chave de criptografia e webhook HTTPS configurados",
    );
  });

  it("keeps Point credentials and environment separate from online payments", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("MERCADOPAGO_ENVIRONMENT", "sandbox");
    vi.stubEnv("MERCADOPAGO_CLIENT_ID", "online-client-id");
    vi.stubEnv("MERCADOPAGO_CLIENT_SECRET", "online-client-secret");
    vi.stubEnv("MERCADOPAGO_POINT_ENVIRONMENT", "production");
    vi.stubEnv("MERCADOPAGO_POINT_CLIENT_ID", "point-client-id");
    vi.stubEnv("MERCADOPAGO_POINT_CLIENT_SECRET", "point-client-secret");
    vi.stubEnv(
      "MERCADOPAGO_POINT_REDIRECT_URI",
      "https://api.example.test/point/callback",
    );
    vi.stubEnv("MERCADOPAGO_ENCRYPTION_KEY", "a".repeat(64));
    vi.stubEnv("MERCADOPAGO_POINT_WEBHOOK_SECRET", "point-webhook-secret");
    vi.stubEnv(
      "MERCADOPAGO_POINT_WEBHOOK_URL",
      "https://api.example.test/point/webhook",
    );

    const { config } = await loadConfig();

    expect(config).toMatchObject({
      mercadoPagoEnvironment: "sandbox",
      mercadoPagoClientId: "online-client-id",
      mercadoPagoClientSecret: "online-client-secret",
      mercadoPagoPointEnvironment: "production",
      mercadoPagoPointClientId: "point-client-id",
      mercadoPagoPointClientSecret: "point-client-secret",
      mercadoPagoPointWebhookSecret: "point-webhook-secret",
      mercadoPagoPointWebhookUrl: "https://api.example.test/point/webhook",
    });
  });

  it("preserves legacy shared Point configuration until separate credentials are set", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("MERCADOPAGO_ENVIRONMENT", "production");
    vi.stubEnv("MERCADOPAGO_CLIENT_ID", "legacy-client-id");
    vi.stubEnv("MERCADOPAGO_CLIENT_SECRET", "legacy-client-secret");
    vi.stubEnv("MERCADOPAGO_POINT_ENVIRONMENT", "");
    vi.stubEnv("MERCADOPAGO_POINT_CLIENT_ID", "");
    vi.stubEnv("MERCADOPAGO_POINT_CLIENT_SECRET", "");
    vi.stubEnv("MERCADOPAGO_POINT_REDIRECT_URI", "");
    vi.stubEnv("MERCADOPAGO_POINT_WEBHOOK_SECRET", "");
    vi.stubEnv("MERCADOPAGO_POINT_WEBHOOK_URL", "");
    vi.stubEnv(
      "MERCADOPAGO_REDIRECT_URI",
      "https://api.example.test/callback",
    );
    vi.stubEnv("MERCADOPAGO_WEBHOOK_SECRET", "legacy-webhook-secret");
    vi.stubEnv(
      "MERCADOPAGO_WEBHOOK_URL",
      "https://api.example.test/webhook",
    );
    vi.stubEnv("MERCADOPAGO_ENCRYPTION_KEY", "a".repeat(64));

    const { config } = await loadConfig();

    expect(config.mercadoPagoPointClientId).toBe("legacy-client-id");
    expect(config.mercadoPagoPointClientSecret).toBe("legacy-client-secret");
    expect(config.mercadoPagoPointWebhookSecret).toBe(
      "legacy-webhook-secret",
    );
    expect(config.mercadoPagoPointWebhookUrl).toBe(
      "https://api.example.test/webhook",
    );
  });

  it("requires dedicated Point production credentials and webhook settings", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("MERCADOPAGO_ENVIRONMENT", "sandbox");
    vi.stubEnv("MERCADOPAGO_POINT_ENVIRONMENT", "production");
    vi.stubEnv("MERCADOPAGO_CLIENT_ID", "online-client-id");
    vi.stubEnv("MERCADOPAGO_CLIENT_SECRET", "online-client-secret");
    vi.stubEnv("MERCADOPAGO_REDIRECT_URI", "");
    vi.stubEnv("MERCADOPAGO_WEBHOOK_SECRET", "");
    vi.stubEnv("MERCADOPAGO_WEBHOOK_URL", "");
    vi.stubEnv("MERCADOPAGO_POINT_CLIENT_ID", "");
    vi.stubEnv("MERCADOPAGO_POINT_CLIENT_SECRET", "");
    vi.stubEnv("MERCADOPAGO_POINT_REDIRECT_URI", "");
    vi.stubEnv("MERCADOPAGO_POINT_WEBHOOK_SECRET", "");
    vi.stubEnv("MERCADOPAGO_POINT_WEBHOOK_URL", "");
    vi.stubEnv("MERCADOPAGO_ENCRYPTION_KEY", "a".repeat(64));

    await expect(loadConfig()).rejects.toThrow(
      "Mercado Pago Point production exige credenciais OAuth, chave de criptografia e webhook HTTPS configurados",
    );
  });
});

describe("Stripe payout configuration", () => {
  it("defaults new ride payments to Point and cash", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("RIDE_POINT_ONLY", "");
    vi.stubEnv("RIDE_CASH_ENABLED", "");
    vi.stubEnv("RIDE_IN_APP_CARD_ENABLED", "");

    const { config } = await loadConfig();

    expect(config.ridePointOnly).toBe(true);
    expect(config.rideCashEnabled).toBe(true);
    expect(config.rideInAppCardEnabled).toBe(true);
  });

  it("rejects an invalid ride payment mode setting", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("RIDE_POINT_ONLY", "cash");

    await expect(loadConfig()).rejects.toThrow(
      "RIDE_POINT_ONLY deve ser true ou false",
    );
  });

  it("allows cash while keeping in-app card rides disabled", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("RIDE_POINT_ONLY", "true");
    vi.stubEnv("RIDE_CASH_ENABLED", "true");
    vi.stubEnv("RIDE_IN_APP_CARD_ENABLED", "false");

    const { config } = await loadConfig();

    expect(config).toMatchObject({
      ridePointOnly: true,
      rideCashEnabled: true,
      rideInAppCardEnabled: false,
    });
  });

  it.each([
    ["RIDE_CASH_ENABLED", "RIDE_CASH_ENABLED deve ser true ou false"],
    [
      "RIDE_IN_APP_CARD_ENABLED",
      "RIDE_IN_APP_CARD_ENABLED deve ser true ou false",
    ],
  ])("rejects invalid %s values", async (key, error) => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv(key, "enabled");

    await expect(loadConfig()).rejects.toThrow(error);
  });

  it("requires all Cloudflare R2 credentials to be configured together", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("CLOUDFLARE_R2_ACCOUNT_ID", "a".repeat(32));
    vi.stubEnv("CLOUDFLARE_R2_BUCKET", "");
    vi.stubEnv("CLOUDFLARE_R2_ACCESS_KEY_ID", "");
    vi.stubEnv("CLOUDFLARE_R2_SECRET_ACCESS_KEY", "");

    await expect(loadConfig()).rejects.toThrow(
      "Cloudflare R2 exige Account ID, bucket, access key e secret configurados juntos",
    );
  });

  it("accepts a complete bucket-scoped Cloudflare R2 configuration", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("CLOUDFLARE_R2_ACCOUNT_ID", "a".repeat(32));
    vi.stubEnv("CLOUDFLARE_R2_BUCKET", "verification-prod");
    vi.stubEnv("CLOUDFLARE_R2_ACCESS_KEY_ID", "r2-access");
    vi.stubEnv("CLOUDFLARE_R2_SECRET_ACCESS_KEY", "r2-secret");

    const { config } = await loadConfig();

    expect(config).toMatchObject({
      cloudflareR2AccountId: "a".repeat(32),
      cloudflareR2Bucket: "verification-prod",
      cloudflareR2AccessKeyId: "r2-access",
      cloudflareR2SecretAccessKey: "r2-secret",
    });
  });

  it("uses the public Kelpy website by default for Connect", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("STRIPE_CONNECT_BUSINESS_URL", "");

    const { config } = await loadConfig();

    expect(config.stripeConnectBusinessUrl).toBe(
      "https://velodireto-passageiro.pages.dev/",
    );
  });

  it("allows an HTTPS business website to be configured for Connect", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("STRIPE_CONNECT_BUSINESS_URL", "https://business.example.test");

    const { config } = await loadConfig();

    expect(config.stripeConnectBusinessUrl).toBe(
      "https://business.example.test",
    );
  });

  it("rejects a non-HTTPS Connect business website", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("STRIPE_CONNECT_BUSINESS_URL", "http://business.example.test");

    await expect(loadConfig()).rejects.toThrow(
      "STRIPE_CONNECT_BUSINESS_URL deve ser uma URL HTTPS válida",
    );
  });

  it("keeps Connect demonstration mode disabled by default", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("STRIPE_SECRET_KEY", "sk_test_sandbox");
    vi.stubEnv("STRIPE_CONNECT_DEMO_MODE", "");

    const { config } = await loadConfig();

    expect(config.stripeConnectDemoMode).toBe(false);
  });

  it("allows Connect demonstration mode only with a Stripe test key", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("STRIPE_SECRET_KEY", "sk_test_sandbox");
    vi.stubEnv("STRIPE_CONNECT_DEMO_MODE", "true");

    const { config } = await loadConfig();

    expect(config.stripeConnectDemoMode).toBe(true);
  });

  it("refuses Connect demonstration mode with a live key", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("STRIPE_SECRET_KEY", "sk_live_production");
    vi.stubEnv("STRIPE_CONNECT_DEMO_MODE", "true");

    await expect(loadConfig()).rejects.toThrow(
      "STRIPE_CONNECT_DEMO_MODE=true exige uma chave Stripe de teste sk_test_",
    );
  });

  it("reads the Connect defaults used only by the Stripe sandbox", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv(
      "STRIPE_SANDBOX_CONNECT_BUSINESS_URL",
      "https://feat-ride-flow-investor-demo.velodireto-passageiro.pages.dev/",
    );
    vi.stubEnv("STRIPE_SANDBOX_CONNECT_MCC", "4121");
    vi.stubEnv(
      "STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_AMOUNT",
      "500000",
    );
    vi.stubEnv(
      "STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_CURRENCY",
      "BRL",
    );

    const { config } = await loadConfig();

    expect(config.stripeSandboxConnectBusinessUrl).toBe(
      "https://feat-ride-flow-investor-demo.velodireto-passageiro.pages.dev/",
    );
    expect(config.stripeSandboxConnectMcc).toBe("4121");
    expect(config.stripeSandboxConnectMonthlyEstimatedRevenueAmount).toBe(
      500000,
    );
    expect(config.stripeSandboxConnectMonthlyEstimatedRevenueCurrency).toBe(
      "brl",
    );
  });

  it("allows payouts with an explicit test-mode key and feature flag", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("STRIPE_SECRET_KEY", "sk_test_sandbox");
    vi.stubEnv("STRIPE_PAYOUTS_ENABLED", "true");
    vi.stubEnv("STRIPE_LIVE_PAYOUTS_ENABLED", "false");

    const { config } = await loadConfig();

    expect(config.stripePayoutsEnabled).toBe(true);
  });

  it("enables test Connect transfers independently from bank payouts", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("STRIPE_SECRET_KEY", "sk_test_sandbox");
    vi.stubEnv("STRIPE_TRANSFERS_ENABLED", "true");
    vi.stubEnv("STRIPE_LIVE_TRANSFERS_ENABLED", "false");
    vi.stubEnv("STRIPE_PAYOUTS_ENABLED", "false");

    const { config } = await loadConfig();

    expect(config.stripeTransfersEnabled).toBe(true);
    expect(config.stripePayoutsEnabled).toBe(false);
  });

  it("requires explicit approval for live Connect transfers", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("STRIPE_SECRET_KEY", "sk_live_production");
    vi.stubEnv("STRIPE_TRANSFERS_ENABLED", "true");
    vi.stubEnv("STRIPE_LIVE_TRANSFERS_ENABLED", "false");

    await expect(loadConfig()).rejects.toThrow(
      "Transferências Stripe live exigem STRIPE_LIVE_TRANSFERS_ENABLED=true explicitamente",
    );
  });

  it("does not enable transfers when only bank payouts are enabled", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("STRIPE_SECRET_KEY", "sk_test_sandbox");
    vi.stubEnv("STRIPE_TRANSFERS_ENABLED", "false");
    vi.stubEnv("STRIPE_PAYOUTS_ENABLED", "true");

    const { config } = await loadConfig();

    expect(config.stripeTransfersEnabled).toBe(false);
    expect(config.stripePayoutsEnabled).toBe(true);
  });

  it("refuses to start with payouts enabled on a live key without explicit live approval", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("STRIPE_SECRET_KEY", "sk_live_production");
    vi.stubEnv("STRIPE_PAYOUTS_ENABLED", "true");
    vi.stubEnv("STRIPE_LIVE_PAYOUTS_ENABLED", "false");

    await expect(loadConfig()).rejects.toThrow(
      "Payouts com Stripe live exigem STRIPE_LIVE_PAYOUTS_ENABLED=true explicitamente",
    );
  });

  it("keeps payouts disabled when the feature flag is off", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("STRIPE_SECRET_KEY", "sk_live_production");
    vi.stubEnv("STRIPE_PAYOUTS_ENABLED", "false");
    vi.stubEnv("STRIPE_LIVE_PAYOUTS_ENABLED", "false");

    const { config } = await loadConfig();

    expect(config.stripePayoutsEnabled).toBe(false);
  });
});

describe("ride fare test configuration", () => {
  it("uses real calculated fares by default in production", async () => {
    stubLiveProductionEnvironment();
    vi.stubEnv("NODE_ENV", "production");
    vi.stubEnv("DATABASE_URL", "postgresql://test:test@localhost:5432/test");
    vi.stubEnv("JWT_SECRET", "a".repeat(40));
    vi.stubEnv("CORS_ORIGIN", "https://example.test");
    const { config } = await loadConfig();

    expect(config.rideFarePocCents).toBe(0);
  });

  it("allows the production fare POC to be switched off", async () => {
    stubLiveProductionEnvironment();
    vi.stubEnv("NODE_ENV", "production");
    vi.stubEnv("DATABASE_URL", "postgresql://test:test@localhost:5432/test");
    vi.stubEnv("JWT_SECRET", "a".repeat(40));
    vi.stubEnv("CORS_ORIGIN", "https://example.test");
    vi.stubEnv("RIDE_FARE_POC_CENTS", "0");

    const { config } = await loadConfig();

    expect(config.rideFarePocCents).toBe(0);
  });

  it("allows the production fare POC to use R$ 1,10", async () => {
    stubLiveProductionEnvironment();
    vi.stubEnv("RIDE_FARE_POC_CENTS", "110");

    const { config } = await loadConfig();

    expect(config.rideFarePocCents).toBe(110);
  });

  it("rejects unsupported fare POC amounts", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("RIDE_FARE_POC_CENTS", "51");

    await expect(loadConfig()).rejects.toThrow(
      "RIDE_FARE_POC_CENTS deve ser 0, 50 ou 110",
    );
  });

});

describe("production Stripe configuration", () => {
  it("allows cash and Point-only operation without Stripe integration credentials", async () => {
    stubLiveProductionEnvironment();
    vi.stubEnv("RIDE_POINT_ONLY", "true");
    vi.stubEnv("RIDE_CASH_ENABLED", "true");
    vi.stubEnv("STRIPE_SECRET_KEY", "");
    vi.stubEnv("STRIPE_PUBLISHABLE_KEY", "");
    vi.stubEnv("STRIPE_WEBHOOK_SECRET", "");
    vi.stubEnv("STRIPE_CONNECT_WEBHOOK_SECRET", "");
    vi.stubEnv("STRIPE_TRANSFERS_ENABLED", "false");
    vi.stubEnv("STRIPE_LIVE_TRANSFERS_ENABLED", "false");
    vi.stubEnv("STRIPE_PIX_ENABLED", "false");
    vi.stubEnv("STRIPE_CONNECT_DATA_ENCRYPTION_KEY", "");
    vi.stubEnv("STRIPE_CONNECT_RETURN_URL", "");
    vi.stubEnv("STRIPE_CONNECT_REFRESH_URL", "");

    const { config } = await loadConfig();

    expect(config).toMatchObject({
      ridePointOnly: true,
      rideCashEnabled: true,
      stripeSecretKey: "",
      stripePixEnabled: false,
      stripeTransfersEnabled: false,
    });
  });

  it("accepts complete live credentials and enables Pix and Connect transfers", async () => {
    stubLiveProductionEnvironment();

    const { config } = await loadConfig();

    expect(config.stripeSecretKey).toBe("sk_live_production");
    expect(config.stripeTransfersEnabled).toBe(true);
    expect(config.stripePixEnabled).toBe(true);
    expect(config.stripePayoutsEnabled).toBe(false);
    expect(config.stripeApplicationFeeCents).toBe(50);
  });

  it("rejects test credentials in production", async () => {
    stubLiveProductionEnvironment();
    vi.stubEnv("STRIPE_SECRET_KEY", "sk_test_sandbox");

    await expect(loadConfig()).rejects.toThrow(
      "Produção exige STRIPE_SECRET_KEY live (sk_live_)",
    );
  });

  it("requires a webhook secret before production can start", async () => {
    stubLiveProductionEnvironment();
    vi.stubEnv("STRIPE_WEBHOOK_SECRET", "");

    await expect(loadConfig()).rejects.toThrow(
      "Produção exige STRIPE_WEBHOOK_SECRET live",
    );
  });

  it("requires a separate Connect webhook secret in production", async () => {
    stubLiveProductionEnvironment();
    vi.stubEnv("STRIPE_CONNECT_WEBHOOK_SECRET", "");

    await expect(loadConfig()).rejects.toThrow(
      "Produção exige STRIPE_CONNECT_WEBHOOK_SECRET live",
    );
  });

  it("rejects Connect demo mode in production", async () => {
    stubLiveProductionEnvironment();
    vi.stubEnv("STRIPE_CONNECT_DEMO_MODE", "true");

    await expect(loadConfig()).rejects.toThrow(
      "STRIPE_CONNECT_DEMO_MODE não pode ser ativado em produção",
    );
  });
});
