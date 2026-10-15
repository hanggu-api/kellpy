import { afterEach, describe, expect, it, vi } from "vitest";

async function loadConfig() {
  vi.resetModules();
  return import("./config");
}

afterEach(() => {
  vi.unstubAllEnvs();
});

describe("Stripe payout configuration", () => {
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
  it("enables the 50-cent ride POC by default only in production", async () => {
    vi.stubEnv("NODE_ENV", "production");
    vi.stubEnv("DATABASE_URL", "postgresql://test:test@localhost:5432/test");
    vi.stubEnv("JWT_SECRET", "a".repeat(40));
    vi.stubEnv("CORS_ORIGIN", "https://example.test");
    vi.stubEnv("RIDE_FARE_POC_CENTS", "");

    const { config } = await loadConfig();

    expect(config.rideFarePocCents).toBe(50);
  });

  it("allows the production fare POC to be switched off", async () => {
    vi.stubEnv("NODE_ENV", "production");
    vi.stubEnv("DATABASE_URL", "postgresql://test:test@localhost:5432/test");
    vi.stubEnv("JWT_SECRET", "a".repeat(40));
    vi.stubEnv("CORS_ORIGIN", "https://example.test");
    vi.stubEnv("RIDE_FARE_POC_CENTS", "0");

    const { config } = await loadConfig();

    expect(config.rideFarePocCents).toBe(0);
  });

  it("rejects unsupported fare POC amounts", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("RIDE_FARE_POC_CENTS", "51");

    await expect(loadConfig()).rejects.toThrow(
      "RIDE_FARE_POC_CENTS deve ser 0 ou 50",
    );
  });

});
