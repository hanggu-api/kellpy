import { afterEach, describe, expect, it, vi } from "vitest";
import express from "express";
import type { AddressInfo } from "node:net";
import type { AuthUser } from "../lib/auth";
import Stripe from "stripe";
import { encryptConnectProfile } from "../lib/connectProfileEncryption";

const paymentMock = vi.hoisted(() => ({
  userId: "client-1",
  authRole: "CLIENT" as AuthUser["role"],
  config: {
    stripeSecretKey: "sk_test_example",
    stripePublishableKey: "pk_test_example",
    stripeWebhookSecret: "whsec_test_example",
    stripeConnectWebhookSecret: "whsec_test_connect_example",
    stripePixEnabled: false,
    stripeTransfersEnabled: false,
    stripePayoutsEnabled: false,
    stripeApplicationFeeCents: 50,
    stripeApplicationFeeCents: 50,
    stripeConnectReturnUrl: "https://app.example.test/connect/return",
    stripeConnectRefreshUrl: "https://app.example.test/connect/refresh",
    stripeConnectBusinessUrl: "https://velodireto-passageiro.pages.dev/",
    stripeConnectDataEncryptionKey: "a".repeat(64),
    stripeSandboxConnectBusinessUrl:
      "https://feat-ride-flow-investor-demo.velodireto-passageiro.pages.dev/",
    stripeSandboxConnectMcc: "4121",
    stripeSandboxConnectMonthlyEstimatedRevenueAmount: 500000,
    stripeSandboxConnectMonthlyEstimatedRevenueCurrency: "brl",
    stripeConnectDemoMode: false,
    ridePointOnly: false,
  },
  findService: vi.fn(),
  findTransaction: vi.fn(),
  upsertTransaction: vi.fn(),
  updateTransaction: vi.fn(),
  updateUser: vi.fn(),
  findProvider: vi.fn(),
  updateProvider: vi.fn(),
  findDemoPayouts: vi.fn(),
  createDemoPayout: vi.fn(),
  findUser: vi.fn(),
  ensureCustomer: vi.fn(async () => "cus_client_1"),
  setDefaultCard: vi.fn(),
  createFareBalanceIntent: vi.fn(),
  createTransfer: vi.fn(),
  enqueueDeferredDriverPayout: vi.fn(),
  processWaitingConnectPayouts: vi.fn(),
  getWaitingConnectPayoutSummary: vi.fn(async () => ({
    amountCents: 0,
    count: 0,
  })),
  processWaitingDriverPayouts: vi.fn(),
  updateDriverPayoutFromStripe: vi.fn(),
  stripe: {
    customers: { retrieve: vi.fn(), update: vi.fn(), create: vi.fn() },
    paymentMethods: { list: vi.fn(), retrieve: vi.fn(), detach: vi.fn() },
    setupIntents: { create: vi.fn() },
    paymentIntents: { create: vi.fn(), retrieve: vi.fn() },
    accounts: {
      create: vi.fn(),
      update: vi.fn(),
      retrieve: vi.fn(),
      createExternalAccount: vi.fn(),
    },
    accountLinks: { create: vi.fn() },
    v2: {
      core: {
        accounts: { create: vi.fn(), retrieve: vi.fn(), update: vi.fn() },
        accountLinks: { create: vi.fn() },
        accountLinks: { create: vi.fn() },
      },
    },
    transfers: { create: vi.fn() },
    webhooks: { constructEvent: vi.fn() },
  },
  logger: { info: vi.fn(), warn: vi.fn(), error: vi.fn() },
}));

vi.mock("../lib/prisma", () => ({
  prisma: {
    serviceRequest: {
      findUnique: paymentMock.findService,
      updateMany: vi.fn(async () => ({ count: 1 })),
    },
    paymentTransaction: {
      findUnique: paymentMock.findTransaction,
      upsert: paymentMock.upsertTransaction,
      update: paymentMock.updateTransaction,
      updateMany: vi.fn(async () => ({ count: 1 })),
    },
    user: {
      findUnique: paymentMock.findUser,
      update: paymentMock.updateUser,
      updateMany: vi.fn(async () => ({ count: 1 })),
    },
    provider: {
      findUnique: paymentMock.findProvider,
      update: paymentMock.updateProvider,
    },
    demoPayout: {
      findMany: paymentMock.findDemoPayouts,
      create: paymentMock.createDemoPayout,
    },
    serviceOutboxEvent: { createMany: vi.fn() },
    $transaction: (
      operation:
        | ((tx: Record<string, unknown>) => Promise<unknown>)
        | Promise<unknown>[],
    ) =>
      typeof operation === "function"
        ? operation({
            paymentTransaction: {
              update: paymentMock.updateTransaction,
              updateMany: vi.fn(async () => ({ count: 1 })),
            },
            serviceRequest: {
              update: paymentMock.findService,
              updateMany: vi.fn(async () => ({ count: 1 })),
            },
            user: {
              update: paymentMock.updateUser,
              updateMany: vi.fn(async () => ({ count: 1 })),
            },
            serviceOutboxEvent: { createMany: vi.fn() },
          })
        : Promise.all(operation),
  },
}));

vi.mock("../lib/config", () => ({ config: paymentMock.config }));
vi.mock("../lib/stripe", () => ({
  createRideFareBalanceIntent: paymentMock.createFareBalanceIntent,
  createRideTransfer: paymentMock.createTransfer,
  ensureStripeCustomer: paymentMock.ensureCustomer,
  getStripe: () => paymentMock.stripe,
  setDefaultStripeCard: paymentMock.setDefaultCard,
  toStripeCents: (amount: unknown) => Math.round(Number(amount) * 100),
}));
vi.mock("../lib/stripePayout", () => ({
  enqueueDriverPayout: vi.fn(),
  enqueueDeferredDriverPayout: paymentMock.enqueueDeferredDriverPayout,
  getWaitingConnectPayoutSummary: paymentMock.getWaitingConnectPayoutSummary,
  processWaitingConnectPayouts: paymentMock.processWaitingConnectPayouts,
  processWaitingDriverPayouts: paymentMock.processWaitingDriverPayouts,
  updateDriverPayoutFromStripe: paymentMock.updateDriverPayoutFromStripe,
}));
vi.mock("../lib/auth", () => ({
  requireAuth: (req: { auth?: AuthUser }, _res: unknown, next: () => void) => {
    req.auth = {
      userId: paymentMock.userId,
      role: paymentMock.authRole,
    } as AuthUser;
    next();
  },
  requireRole:
    (...roles: AuthUser["role"][]) =>
    (
      req: { auth?: AuthUser },
      res: { status: (code: number) => { json: (body: unknown) => void } },
      next: () => void,
    ) => {
      if (req.auth && roles.includes(req.auth.role)) next();
      else res.status(403).json({ error: "Acesso negado" });
    },
}));
vi.mock("../lib/ws", () => ({
  liveHub: { sendToService: vi.fn(), sendToUser: vi.fn() },
}));
vi.mock("../lib/audit", () => ({ writeAuditLog: vi.fn() }));
vi.mock("../lib/logger", () => ({ default: paymentMock.logger }));

import router from "./payment";

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(
    "/payments/webhooks/stripe",
    express.raw({ type: "application/json" }),
    (req, _res, next) => {
      (req as typeof req & { rawBody?: Buffer }).rawBody = req.body as Buffer;
      next();
    },
  );
  app.use(express.json());
  app.use("/payments", router);
  app.use((error: Error, _req, res, _next) => {
    res.status(500).json({ error: "Erro interno do servidor" });
  });
  const server = app.listen(0, "127.0.0.1");
  await new Promise<void>((resolve) => server.once("listening", resolve));
  try {
    await run(
      `http://127.0.0.1:${(server.address() as AddressInfo).port}/payments`,
    );
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) =>
      server.close((error) => (error ? reject(error) : resolve())),
    );
  }
}

async function fetchOnboard(payload: unknown): Promise<Response> {
  let result: Response | undefined;
  await withApi(async (url) => {
    result = await fetch(`${url}/connect/onboard`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(payload),
    });
  });
  if (!result) throw new Error("Onboarding request did not return a response");
  return result;
}

async function fetchSavedOnboardProfile(): Promise<Response> {
  let result: Response | undefined;
  await withApi(async (url) => {
    result = await fetch(`${url}/connect/onboard`);
  });
  if (!result)
    throw new Error("Saved onboarding profile request did not return a response");
  return result;
}

async function fetchVerificationLink(): Promise<Response> {
  let result: Response | undefined;
  await withApi(async (url) => {
    result = await fetch(`${url}/connect/verification-link`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({}),
    });
  });
  if (!result)
    throw new Error("Verification link request did not return a response");
  return result;
}

afterEach(() => {
  vi.clearAllMocks();
  paymentMock.userId = "client-1";
  paymentMock.authRole = "CLIENT";
  paymentMock.config.stripePixEnabled = false;
  paymentMock.config.stripeTransfersEnabled = false;
  paymentMock.config.stripeSecretKey = "sk_test_example";
  paymentMock.config.stripeConnectDataEncryptionKey = "a".repeat(64);
  paymentMock.config.stripeSandboxConnectBusinessUrl =
    "https://feat-ride-flow-investor-demo.velodireto-passageiro.pages.dev/";
  paymentMock.config.stripeSandboxConnectMcc = "4121";
  paymentMock.config.stripeSandboxConnectMonthlyEstimatedRevenueAmount = 500000;
  paymentMock.config.stripeSandboxConnectMonthlyEstimatedRevenueCurrency =
    "brl";
  paymentMock.config.stripeConnectDemoMode = false;
});

describe("Stripe Connect browser return pages", () => {
  it("offers a deep link back to onboarding after Stripe returns", async () => {
    await withApi(async (url) => {
      const response = await fetch(`${url}/connect/return`);
      const body = await response.text();

      expect(response.status).toBe(200);
      expect(response.headers.get("content-type")).toContain("text/html");
      expect(response.headers.get("cache-control")).toBe("no-store");
      expect(body).toContain("Verificacao Stripe atualizada");
      expect(body).toContain('href="flowai:///provider/connect-onboarding"');
    });
  });

  it("explains that an expired verification link must be recreated", async () => {
    await withApi(async (url) => {
      const response = await fetch(`${url}/connect/refresh`);
      const body = await response.text();

      expect(response.status).toBe(200);
      expect(body).toContain("Este link expirou");
      expect(body).toContain('href="flowai:///provider/connect-onboarding"');
    });
  });
});

describe("Stripe payments API", () => {
  it("retires Stripe API flows while Point-only ride payments are enabled", async () => {
    paymentMock.config.ridePointOnly = true;
    try {
      await withApi(async (url) => {
        const response = await fetch(`${url}/cards/setup-intent`, {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({}),
        });

        expect(response.status).toBe(410);
        expect(await response.json()).toMatchObject({
          code: "STRIPE_FLOW_RETIRED",
        });
      });
    } finally {
      paymentMock.config.ridePointOnly = false;
    }
  });

  it("returns only the authenticated driver's decrypted Connect form data", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    paymentMock.findProvider.mockResolvedValue({
      stripeConnectProfileEncrypted: encryptConnectProfile({
        givenName: "Maria",
        surname: "Silva",
        dateOfBirth: "1990-04-12",
        politicalExposure: "none",
        cpf: "52998224725",
        address: {
          line1: "Rua das Flores",
          number: "123",
          complement: "",
          city: "São Paulo",
          state: "SP",
          postalCode: "01001000",
        },
        bank: {
          bankCode: "110",
          branchNumber: "0000",
          accountNumber: "000123",
          accountDigit: "4",
        },
        consent: true,
        bankIdempotencyKey: "internal-bank-idempotency-key",
        stripeDocumentConsentVersion: "internal-document-version",
      }),
      stripeConnectTermsAcceptedAt: new Date("2025-01-01T00:00:00.000Z"),
    });

    const response = await fetchSavedOnboardProfile();

    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toBe("no-store, private");
    expect(await response.json()).toEqual({
      profile: {
        givenName: "Maria",
        surname: "Silva",
        dateOfBirth: "1990-04-12",
        politicalExposure: "none",
        cpf: "52998224725",
        address: {
          line1: "Rua das Flores",
          number: "123",
          complement: "",
          city: "São Paulo",
          state: "SP",
          postalCode: "01001000",
        },
        bank: {
          bankCode: "110",
          branchNumber: "0000",
          accountNumber: "000123",
          accountDigit: "4",
        },
      },
      consentAccepted: true,
    });
    expect(paymentMock.findProvider).toHaveBeenCalledWith({
      where: { userId: "provider-user-1" },
      select: {
        stripeConnectProfileEncrypted: true,
        stripeConnectTermsAcceptedAt: true,
      },
    });
  });

  it("returns an empty onboarding profile for a driver with no saved draft", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    paymentMock.findProvider.mockResolvedValue({
      stripeConnectProfileEncrypted: null,
      stripeConnectTermsAcceptedAt: null,
    });

    const response = await fetchSavedOnboardProfile();

    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({
      profile: null,
      consentAccepted: false,
    });
  });

  it("exposes only the publishable key and the Pix availability flag", async () => {
    await withApi(async (url) => {
      const response = await fetch(`${url}/public-config`);
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        provider: "stripe",
        publishableKey: "pk_test_example",
        mode: "test",
        pixEnabled: false,
        transfersEnabled: false,
        payoutsEnabled: false,
        applicationFeeCents: 50,
      });
    });
  });

  it("retires the external Stripe onboarding link in favor of the in-app flow", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    await withApi(async (url) => {
      const response = await fetch(`${url}/connect/onboarding-link`, {
        method: "POST",
      });
      expect(response.status).toBe(410);
      expect(await response.json()).toEqual({
        error:
          "O cadastro Stripe agora é feito dentro do app. Atualize o app e use a tela de recebimentos.",
      });
    });
    expect(paymentMock.stripe.v2.core.accounts.create).not.toHaveBeenCalled();
    expect(paymentMock.stripe.accountLinks.create).not.toHaveBeenCalled();
  });

  it("creates the Connect account in-app, encrypts the submitted data, and attaches the Brazilian bank account", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    paymentMock.findProvider.mockResolvedValue({
      id: "provider-1",
      userId: "provider-user-1",
      stripeAccountId: null,
      stripeConnectProfileEncrypted: null,
      stripeConnectTermsAcceptedAt: new Date("2025-01-01T00:00:00.000Z"),
      user: { email: "driver@example.test", phone: "+5511999999999" },
    });
    paymentMock.updateProvider.mockResolvedValue({});
    paymentMock.stripe.v2.core.accounts.create.mockResolvedValue({
      id: "acct_connect_app",
    });
    paymentMock.stripe.accounts.createExternalAccount.mockResolvedValue({
      id: "ba_connect_app",
    });
    paymentMock.stripe.v2.core.accounts.retrieve.mockResolvedValue({
      configuration: {
        recipient: {
          capabilities: {
            stripe_balance: { stripe_transfers: { status: "pending" } },
          },
        },
      },
      requirements: {
        entries: [
          {
            awaiting_action_from: "user",
            description: "Documento de identidade",
          },
        ],
      },
    });
    const payload = {
      givenName: "Maria",
      surname: "Silva",
      dateOfBirth: "1990-04-12",
      politicalExposure: "existing",
      cpf: "52998224725",
      address: {
        line1: "Rua das Flores",
        number: "123",
        complement: "Casa 2",
        city: "São Paulo",
        state: "SP",
        postalCode: "01001000",
      },
      bank: {
        bankCode: "123",
        branchNumber: "4567",
        accountNumber: "12345X",
        accountDigit: "X",
      },
      consent: true,
    };

    await withApi(async (url) => {
      for (let attempt = 0; attempt < 2; attempt += 1) {
        const response = await fetch(`${url}/connect/onboard`, {
          method: "POST",
          headers: {
            "content-type": "application/json",
            "user-agent": "VeloDireto/1.0",
          },
          body: JSON.stringify(payload),
        });
        expect(response.status).toBe(200);
        expect(await response.json()).toEqual({
          connected: true,
          detailsSubmitted: false,
          transfersEnabled: false,
          payoutsEnabled: false,
          requirementsDue: ["Documento de identidade"],
          requirementsPastDue: [],
          requirementsPendingVerification: [],
          requirementsEventuallyDue: [],
          requirementErrors: [],
          disabledReason: null,
          pendingConnectPayoutAmountCents: 0,
          pendingConnectPayoutCount: 0,
        });
      }
    });

    const savedProfile = paymentMock.updateProvider.mock.calls.find(
      (call) => call[0]?.data?.stripeConnectProfileEncrypted,
    )?.[0]?.data?.stripeConnectProfileEncrypted;
    const savedTermsAcceptance = paymentMock.updateProvider.mock.calls.find(
      (call) => call[0]?.data?.stripeConnectProfileEncrypted,
    )?.[0]?.data?.stripeConnectTermsAcceptedAt as Date | undefined;
    expect(savedProfile).toMatch(/^v1\./);
    expect(savedProfile).not.toContain("52998224725");
    expect(savedTermsAcceptance).toEqual(
      new Date("2025-01-01T00:00:00.000Z"),
    );
    expect(paymentMock.stripe.v2.core.accounts.create).toHaveBeenCalledWith(
      expect.objectContaining({
        dashboard: "express",
        defaults: expect.objectContaining({
          responsibilities: {
            fees_collector: "application",
            losses_collector: "stripe",
          },
          profile: {
            business_url:
              "https://feat-ride-flow-investor-demo.velodireto-passageiro.pages.dev/",
            product_description:
              "Serviços de transporte de passageiros prestados por motorista parceiro da plataforma VeloDireto.",
          },
        }),
        identity: expect.objectContaining({
          country: "BR",
          entity_type: "individual",
          attestations: {
            terms_of_service: {
              account: expect.objectContaining({
                date: expect.any(String),
                ip: expect.any(String),
                user_agent: expect.any(String),
              }),
            },
          },
          business_details: {
            monthly_estimated_revenue: {
              amount: { value: 500000, currency: "brl" },
            },
          },
          individual: expect.objectContaining({
            political_exposure: "existing",
            id_numbers: [{ type: "br_cpf", value: "52998224725" }],
          }),
        }),
        configuration: expect.objectContaining({
          recipient: {
            capabilities: {
              stripe_balance: { stripe_transfers: { requested: true } },
            },
          },
          merchant: {
            mcc: "4121",
            support: { phone: "+5511999999999" },
            capabilities: { card_payments: { requested: true } },
          },
        }),
      }),
      expect.objectContaining({
        idempotencyKey: expect.stringMatching(
          /^provider:provider-1:stripe-connect-account:[a-f0-9]{64}$/,
        ),
      }),
    );
    const accountCreationCalls =
      paymentMock.stripe.v2.core.accounts.create.mock.calls;
    expect(accountCreationCalls).toHaveLength(2);
    expect(accountCreationCalls[0][1]?.idempotencyKey).toBe(
      accountCreationCalls[1][1]?.idempotencyKey,
    );
    expect(
      paymentMock.stripe.accounts.createExternalAccount,
    ).toHaveBeenCalledWith(
      "acct_connect_app",
      expect.objectContaining({
        external_account: expect.objectContaining({
          object: "bank_account",
          country: "BR",
          currency: "brl",
          routing_number: "123-4567",
          account_number: "12345XX",
        }),
        default_for_currency: true,
      }),
      expect.objectContaining({
        idempotencyKey: expect.stringMatching(/^provider:provider-1:bank:/),
      }),
    );
  });

  it("requests card payments together with transfers for Brazilian Connect accounts", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    paymentMock.config.stripeSecretKey = "sk_live_example";
    paymentMock.findProvider
      .mockResolvedValueOnce({
        id: "provider-1",
        userId: "provider-user-1",
        stripeAccountId: null,
        stripeConnectProfileEncrypted: null,
        stripeConnectTermsAcceptedAt: null,
        user: { email: "driver@example.test", phone: "+5511999999999" },
      })
      .mockResolvedValueOnce({
        id: "provider-1",
        userId: "provider-user-1",
        stripeAccountId: "acct_connect_live",
        stripeConnectProfileEncrypted: null,
        stripeConnectTermsAcceptedAt: null,
        user: { email: "driver@example.test", phone: "+5511999999999" },
      });
    paymentMock.updateProvider.mockResolvedValue({});
    paymentMock.stripe.accounts.create.mockResolvedValue({
      id: "acct_connect_live",
    });
    paymentMock.stripe.accounts.update.mockResolvedValue({
      id: "acct_connect_live",
    });
    paymentMock.stripe.accounts.retrieve.mockResolvedValue({
      id: "acct_connect_live",
      details_submitted: false,
      capabilities: { transfers: "pending" },
      payouts_enabled: false,
      requirements: { currently_due: [] },
    });
    paymentMock.stripe.accounts.createExternalAccount.mockResolvedValue({
      id: "ba_connect_live",
    });

    const payload = {
      givenName: "Maria",
      surname: "Silva",
      dateOfBirth: "1990-04-12",
      politicalExposure: "none",
      cpf: "52998224725",
      address: {
        line1: "Rua das Flores",
        number: "123",
        complement: "",
        city: "São Paulo",
        state: "SP",
        postalCode: "01001000",
      },
      bank: {
        bankCode: "123",
        branchNumber: "4567",
        accountNumber: "12345",
        accountDigit: "6",
      },
      consent: true,
    };
    const response = await fetchOnboard(payload);

    expect(response.status).toBe(200);
    expect(paymentMock.stripe.accounts.create).toHaveBeenCalledWith(
      expect.objectContaining({
        country: "BR",
        business_profile: {
          url: "https://velodireto-passageiro.pages.dev/",
        },
        capabilities: {
          card_payments: { requested: true },
          transfers: { requested: true },
        },
      }),
      expect.objectContaining({
        idempotencyKey: expect.stringMatching(
          /^provider:provider-1:stripe-connect-account:[a-f0-9]{64}$/,
        ),
      }),
    );

    const retryResponse = await fetchOnboard(payload);
    expect(retryResponse.status).toBe(200);
    expect(paymentMock.stripe.accounts.update).toHaveBeenCalledWith(
      "acct_connect_live",
      expect.objectContaining({
        business_profile: {
          url: "https://velodireto-passageiro.pages.dev/",
        },
      }),
    );
  });

  it("rejects invalid CPF before persisting sensitive Connect data", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    const response = await fetchOnboard({
      givenName: "Maria",
      surname: "Silva",
      dateOfBirth: "1990-04-12",
      politicalExposure: "none",
      cpf: "11111111111",
      address: {
        line1: "Rua das Flores",
        number: "123",
        city: "São Paulo",
        state: "SP",
        postalCode: "01001000",
      },
      bank: {
        bankCode: "123",
        branchNumber: "4567",
        accountNumber: "123456",
        accountDigit: "8",
      },
      consent: true,
    });
    expect(response.status).toBe(400);
    expect(paymentMock.findProvider).not.toHaveBeenCalled();
    expect(paymentMock.updateProvider).not.toHaveBeenCalled();
  });

  it("refuses sandbox Connect onboarding when the approved defaults are incomplete", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    paymentMock.config.stripeSandboxConnectBusinessUrl = undefined;

    const response = await fetchOnboard({
      givenName: "Maria",
      surname: "Silva",
      dateOfBirth: "1990-04-12",
      politicalExposure: "none",
      cpf: "52998224725",
      address: {
        line1: "Rua das Flores",
        number: "123",
        city: "São Paulo",
        state: "SP",
        postalCode: "01001000",
      },
      bank: {
        bankCode: "123",
        branchNumber: "4567",
        accountNumber: "123456",
        accountDigit: "8",
      },
      consent: true,
    });

    expect(response.status).toBe(503);
    expect(await response.json()).toEqual({
      error:
        "A configuração de onboarding Connect sandbox está incompleta na VPS",
    });
    expect(paymentMock.findProvider).not.toHaveBeenCalled();
    expect(paymentMock.stripe.v2.core.accounts.create).not.toHaveBeenCalled();
  });

  it("creates a Stripe-hosted link only when liveness is the sole pending requirement", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    paymentMock.findProvider.mockResolvedValue({
      stripeAccountId: "acct_liveness",
    });
    paymentMock.stripe.v2.core.accounts.retrieve.mockResolvedValue({
      requirements: {
        entries: [
          {
            description: "identity.individual.verification.proof_of_liveness",
            awaiting_action_from: "user",
          },
        ],
      },
    });
    paymentMock.stripe.v2.core.accountLinks.create.mockResolvedValue({
      url: "https://connect.stripe.com/setup/test-liveness",
    });

    const response = await fetchVerificationLink();

    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({
      url: "https://connect.stripe.com/setup/test-liveness",
    });
    expect(paymentMock.stripe.v2.core.accountLinks.create).toHaveBeenCalledWith(
      {
        account: "acct_liveness",
        use_case: {
          type: "account_onboarding",
          account_onboarding: {
            refresh_url: "https://app.example.test/connect/refresh",
            return_url: "https://app.example.test/connect/return",
            collection_options: {
              fields: "currently_due",
              future_requirements: "omit",
            },
          },
        },
      },
      { apiVersion: "2026-09-30.preview" },
    );
  });

  it("keeps other pending Connect requirements in the in-app flow", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    paymentMock.findProvider.mockResolvedValue({
      stripeAccountId: "acct_liveness",
    });
    paymentMock.stripe.v2.core.accounts.retrieve.mockResolvedValue({
      requirements: {
        entries: [
          {
            description: "identity.individual.verification.proof_of_liveness",
            awaiting_action_from: "user",
          },
          {
            description:
              "identity.business_details.monthly_estimated_revenue.amount",
            awaiting_action_from: "user",
          },
        ],
      },
    });

    const response = await fetchVerificationLink();

    expect(response.status).toBe(409);
    expect(await response.json()).toEqual({
      error:
        "Conclua os outros dados pendentes no app antes da verificação hospedada.",
    });
    expect(
      paymentMock.stripe.v2.core.accountLinks.create,
    ).not.toHaveBeenCalled();
  });

  it("retries attaching bank details after a previous Stripe validation failure", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    const priorProfile = {
      givenName: "Maria",
      surname: "Silva",
      dateOfBirth: "1990-04-12",
      politicalExposure: "none",
      cpf: "52998224725",
      address: {
        line1: "Rua das Flores",
        number: "123",
        complement: "",
        city: "São Paulo",
        state: "SP",
        postalCode: "01001000",
      },
      bank: {
        bankCode: "110",
        branchNumber: "0000",
        accountNumber: "000123",
        accountDigit: "4",
      },
      consent: true,
      bankIdempotencyKey: "bank-existing-key",
      stripeDocumentConsentVersion: "documents-conditional-v1",
    };
    paymentMock.findProvider.mockResolvedValue({
      id: "provider-1",
      userId: "provider-user-1",
      stripeAccountId: "acct_existing_connect",
      stripeConnectProfileEncrypted: encryptConnectProfile(priorProfile),
      stripeConnectTermsAcceptedAt: new Date("2025-01-01T00:00:00.000Z"),
      user: { email: "driver@example.test", phone: "+5511999999999" },
    });
    paymentMock.stripe.v2.core.accounts.update.mockResolvedValue({
      id: "acct_existing_connect",
    });
    paymentMock.stripe.accounts.createExternalAccount.mockResolvedValue({
      id: "ba_retry",
    });
    paymentMock.stripe.v2.core.accounts.retrieve.mockResolvedValue({
      configuration: {
        recipient: {
          capabilities: {
            stripe_balance: { stripe_transfers: { status: "pending" } },
          },
        },
      },
      requirements: { entries: [] },
    });

    const response = await fetchOnboard({
      givenName: priorProfile.givenName,
      surname: priorProfile.surname,
      dateOfBirth: priorProfile.dateOfBirth,
      politicalExposure: "none",
      cpf: priorProfile.cpf,
      address: priorProfile.address,
      bank: {
        bankCode: "110",
        branchNumber: "0000",
        accountNumber: "000123",
        accountDigit: "4",
      },
      consent: true,
    });

    expect(response.status).toBe(200);
    expect(paymentMock.stripe.v2.core.accounts.update).toHaveBeenCalledWith(
      "acct_existing_connect",
      expect.objectContaining({
        defaults: expect.objectContaining({
          responsibilities: {
            fees_collector: "application",
            losses_collector: "stripe",
          },
          profile: {
            business_url:
              "https://feat-ride-flow-investor-demo.velodireto-passageiro.pages.dev/",
            product_description:
              "Serviços de transporte de passageiros prestados por motorista parceiro da plataforma VeloDireto.",
          },
        }),
        identity: expect.objectContaining({
          attestations: {
            terms_of_service: {
              account: expect.objectContaining({
                date: expect.any(String),
                ip: expect.any(String),
                user_agent: expect.any(String),
              }),
            },
          },
          business_details: {
            monthly_estimated_revenue: {
              amount: { value: 500000, currency: "brl" },
            },
          },
        }),
        configuration: expect.objectContaining({
          recipient: {
            capabilities: {
              stripe_balance: { stripe_transfers: { requested: true } },
            },
          },
          merchant: {
            mcc: "4121",
            support: { phone: "+5511999999999" },
            capabilities: { card_payments: { requested: true } },
          },
        }),
      }),
      expect.objectContaining({ apiVersion: "2026-09-30.preview" }),
    );
    expect(
      paymentMock.stripe.accounts.createExternalAccount,
    ).toHaveBeenCalledWith(
      "acct_existing_connect",
      expect.objectContaining({
        external_account: expect.objectContaining({
          routing_number: "110-0000",
          account_number: "0001234",
        }),
      }),
      { idempotencyKey: "provider:provider-1:bank:bank-existing-key" },
    );
  });

  it("logs sanitized Stripe error details needed to diagnose Connect setup failures", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    paymentMock.findProvider.mockResolvedValue({
      id: "provider-1",
      userId: "provider-user-1",
      stripeAccountId: null,
      stripeConnectProfileEncrypted: null,
      stripeConnectTermsAcceptedAt: null,
      user: { email: "driver@example.test", phone: "+5511999999999" },
    });
    const stripeError = Object.assign(
      new Error("Invalid value 52998224725 for CPF with bank route 1234567"),
      {
        code: "parameter_invalid",
        param: "identity.individual.id_numbers[0].value",
        rawType: "invalid_request_error",
        requestId: "req_connect_invalid",
        statusCode: 400,
      },
    );
    Object.setPrototypeOf(
      stripeError,
      Stripe.errors.StripeInvalidRequestError.prototype,
    );
    paymentMock.stripe.v2.core.accounts.create.mockRejectedValue(stripeError);

    const response = await fetchOnboard({
      givenName: "Maria",
      surname: "Silva",
      dateOfBirth: "1990-04-12",
      politicalExposure: "none",
      cpf: "52998224725",
      address: {
        line1: "Rua das Flores",
        number: "123",
        city: "São Paulo",
        state: "SP",
        postalCode: "01001000",
      },
      bank: {
        bankCode: "123",
        branchNumber: "4567",
        accountNumber: "123456",
        accountDigit: "8",
      },
      consent: true,
    });

    expect(response.status).toBe(502);
    expect(await response.json()).toMatchObject({ code: "parameter_invalid" });
    const [message, metadata] = paymentMock.logger.error.mock.calls[0] ?? [];
    expect(message).toBe("Stripe Connect in-app onboarding failed");
    expect(metadata).toMatchObject({
      stripeCode: "parameter_invalid",
      stripeParam: "identity.individual.id_numbers[0].value",
      stripeStatusCode: 400,
      requestId: "req_connect_invalid",
    });
    expect(metadata.stripeMessage).toContain("[REDACTED]");
    expect(metadata.stripeMessage).not.toContain("52998224725");
    expect(metadata.stripeMessage).not.toContain("1234567");
  });

  it("reads transfer readiness from the test recipient account", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    paymentMock.findProvider.mockResolvedValue({
      stripeAccountId: "acct_v2_driver",
    });
    paymentMock.stripe.v2.core.accounts.retrieve.mockResolvedValue({
      configuration: {
        recipient: {
          capabilities: {
            stripe_balance: {
              stripe_transfers: { status: "active" },
            },
          },
        },
      },
      requirements: { entries: [] },
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/connect/status`);
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        connected: true,
        detailsSubmitted: true,
        transfersEnabled: true,
        payoutsEnabled: true,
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
    });

    expect(paymentMock.stripe.v2.core.accounts.retrieve).toHaveBeenCalledWith(
      "acct_v2_driver",
      {
        include: ["configuration.recipient", "requirements"],
      },
      { apiVersion: "2026-09-30.preview" },
    );
    expect(paymentMock.stripe.accounts.retrieve).not.toHaveBeenCalled();
  });

  it("shows driver earnings waiting for Connect before an account exists", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    paymentMock.findProvider.mockResolvedValue({
      id: "provider-1",
      stripeAccountId: null,
    });
    paymentMock.getWaitingConnectPayoutSummary.mockResolvedValueOnce({
      amountCents: 9_500,
      count: 1,
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/connect/status`);
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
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
        pendingConnectPayoutAmountCents: 9_500,
        pendingConnectPayoutCount: 1,
      });
    });

    expect(paymentMock.getWaitingConnectPayoutSummary).toHaveBeenCalledWith(
      "provider-1",
    );
    expect(paymentMock.stripe.v2.core.accounts.retrieve).not.toHaveBeenCalled();
  });

  it("serves the isolated demo state without querying Stripe", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    paymentMock.config.stripeConnectDemoMode = true;
    const verifiedAt = new Date("2026-10-08T18:00:00.000Z");
    paymentMock.findProvider.mockResolvedValue({
      id: "provider-1",
      stripeAccountId: null,
      demoFaceVerifiedAt: verifiedAt,
    });
    paymentMock.findDemoPayouts.mockResolvedValue([
      {
        id: "demo-payout-1",
        amountCents: 12500,
        currency: "brl",
        createdAt: verifiedAt,
      },
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/connect/status`);
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        demoMode: true,
        connected: false,
        detailsSubmitted: true,
        transfersEnabled: false,
        faceVerified: true,
        requirementsDue: [],
        simulatedPayouts: [
          {
            id: "demo-payout-1",
            amountCents: 12500,
            currency: "brl",
            createdAt: verifiedAt.toISOString(),
          },
        ],
        pendingConnectPayoutAmountCents: 0,
        pendingConnectPayoutCount: 0,
      });
    });

    expect(paymentMock.stripe.v2.core.accounts.retrieve).not.toHaveBeenCalled();
    expect(paymentMock.stripe.transfers.create).not.toHaveBeenCalled();
  });

  it("records a simulation-only face step without changing Stripe identity status", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    paymentMock.config.stripeConnectDemoMode = true;
    paymentMock.findProvider.mockResolvedValue({
      id: "provider-1",
      demoFaceVerifiedAt: null,
    });
    const verifiedAt = new Date("2026-10-08T18:00:00.000Z");
    paymentMock.updateProvider.mockResolvedValue({
      demoFaceVerifiedAt: verifiedAt,
    });

    await withApi(async (url) => {
      const response = await fetch(
        `${url}/connect/demo/face-verification`,
        { method: "POST" },
      );
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        verified: true,
        simulated: true,
        verifiedAt: verifiedAt.toISOString(),
      });
    });

    expect(paymentMock.updateProvider).toHaveBeenCalledWith({
      where: { id: "provider-1" },
      data: { demoFaceVerifiedAt: expect.any(Date) },
      select: { demoFaceVerifiedAt: true },
    });
    expect(paymentMock.stripe.v2.core.accounts.update).not.toHaveBeenCalled();
  });

  it("only records clearly labeled payout demos after the simulated face step", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";
    paymentMock.config.stripeConnectDemoMode = true;
    paymentMock.findProvider
      .mockResolvedValueOnce({
        id: "provider-1",
        demoFaceVerifiedAt: null,
      })
      .mockResolvedValueOnce({
        id: "provider-1",
        demoFaceVerifiedAt: new Date("2026-10-08T18:00:00.000Z"),
      });
    paymentMock.createDemoPayout.mockResolvedValue({
      id: "demo-payout-2",
      amountCents: 5000,
      currency: "brl",
      createdAt: new Date("2026-10-08T18:01:00.000Z"),
    });

    await withApi(async (url) => {
      const blocked = await fetch(`${url}/connect/demo/payouts`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ amountCents: 5000 }),
      });
      expect(blocked.status).toBe(409);
      expect(paymentMock.createDemoPayout).not.toHaveBeenCalled();

      const response = await fetch(`${url}/connect/demo/payouts`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ amountCents: 5000 }),
      });
      expect(response.status).toBe(201);
      expect(await response.json()).toEqual({
        id: "demo-payout-2",
        amountCents: 5000,
        currency: "brl",
        createdAt: "2026-10-08T18:01:00.000Z",
        simulated: true,
        label: "Repasse simulado — sem movimentação financeira",
      });
    });

    expect(paymentMock.createDemoPayout).toHaveBeenCalledWith({
      data: { providerId: "provider-1", amountCents: 5000 },
      select: { id: true, amountCents: true, currency: true, createdAt: true },
    });
    expect(paymentMock.stripe.transfers.create).not.toHaveBeenCalled();
  });

  it("does not expose demo actions when the server-side switch is off", async () => {
    paymentMock.userId = "provider-user-1";
    paymentMock.authRole = "PROVIDER";

    await withApi(async (url) => {
      const response = await fetch(`${url}/connect/demo/face-verification`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: "{}",
      });
      expect(response.status).toBe(404);
      expect(await response.json()).toEqual({
        error: "Demonstração Connect desativada",
      });
    });

    expect(paymentMock.findProvider).not.toHaveBeenCalled();
    expect(paymentMock.updateProvider).not.toHaveBeenCalled();
  });

  it("creates an on-session SetupIntent when automatic charges are not authorized", async () => {
    paymentMock.findUser.mockResolvedValue({ stripeOffSessionConsentAt: null });
    paymentMock.ensureCustomer.mockResolvedValue("cus_client_1");
    paymentMock.stripe.setupIntents.create.mockResolvedValue({
      id: "seti_on_session",
      client_secret: "seti_secret",
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/cards/setup-intent`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({}),
      });
      expect(response.status).toBe(200);
    });

    expect(paymentMock.stripe.setupIntents.create).toHaveBeenCalledWith(
      expect.objectContaining({
        customer: "cus_client_1",
        usage: "on_session",
        metadata: {
          user_id: "client-1",
          purpose: "saved_ride_card",
        },
      }),
      expect.any(Object),
    );
    expect(paymentMock.updateUser).not.toHaveBeenCalled();
  });

  it("creates an off-session SetupIntent only with stored consent", async () => {
    paymentMock.findUser.mockResolvedValue({
      stripeOffSessionConsentAt: new Date(),
    });
    paymentMock.ensureCustomer.mockResolvedValue("cus_client_1");
    paymentMock.stripe.setupIntents.create.mockResolvedValue({
      id: "seti_1",
      client_secret: "seti_secret",
    });
    paymentMock.updateUser.mockResolvedValue({});

    await withApi(async (url) => {
      const response = await fetch(`${url}/cards/setup-intent`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "Idempotency-Key": "card-setup-test-1",
        },
        body: JSON.stringify({}),
      });
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        setupIntentClientSecret: "seti_secret",
      });
    });

    expect(paymentMock.stripe.setupIntents.create).toHaveBeenCalledWith(
      expect.objectContaining({
        customer: "cus_client_1",
        usage: "off_session",
        allowed_payment_method_types: ["card"],
        metadata: {
          user_id: "client-1",
          purpose: "saved_ride_card",
          off_session_consent_version: "ride-auto-charge-v1",
        },
      }),
      expect.objectContaining({
        idempotencyKey: expect.stringContaining("card-setup-test-1"),
      }),
    );
    expect(paymentMock.updateUser).not.toHaveBeenCalled();
  });

  it("allows card listing after off-session consent is revoked", async () => {
    paymentMock.findUser.mockResolvedValue({
      stripeCustomerId: "cus_client_1",
      stripeDefaultPaymentMethodId: "pm_default",
      stripeOffSessionConsentAt: null,
    });
    paymentMock.stripe.customers.retrieve.mockResolvedValue({
      deleted: false,
      invoice_settings: { default_payment_method: "pm_default" },
    });
    paymentMock.stripe.paymentMethods.list.mockResolvedValue({
      data: [
        {
          id: "pm_default",
          type: "card",
          card: { brand: "visa", last4: "4242", exp_month: 12, exp_year: 2030 },
        },
      ],
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/cards`);
      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        cards: [{ id: "pm_default", isDefault: true }],
        offSessionConsent: false,
      });
    });
  });

  it("updates and revokes off-session consent explicitly", async () => {
    paymentMock.updateUser.mockResolvedValue({});

    paymentMock.findUser.mockResolvedValue({ stripeOffSessionConsentAt: null });
    await withApi(async (url) => {
      const response = await fetch(`${url}/cards/off-session-consent`);
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ enabled: false });
    });

    await withApi(async (url) => {
      const enabled = await fetch(`${url}/cards/off-session-consent`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ enabled: true }),
      });
      expect(enabled.status).toBe(200);
      expect(await enabled.json()).toEqual({ enabled: true });
    });

    expect(paymentMock.updateUser).toHaveBeenLastCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({
          stripeOffSessionConsentAt: expect.any(Date),
          stripeOffSessionConsentVersion: "ride-auto-charge-v1",
        }),
      }),
    );

    await withApi(async (url) => {
      const disabled = await fetch(`${url}/cards/off-session-consent`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ enabled: false }),
      });
      expect(disabled.status).toBe(200);
      expect(await disabled.json()).toEqual({ enabled: false });
    });

    expect(paymentMock.updateUser).toHaveBeenLastCalledWith(
      expect.objectContaining({
        data: {
          stripeOffSessionConsentAt: null,
          stripeOffSessionConsentVersion: null,
        },
      }),
    );
  });

  it("does not restore off-session consent from a completed SetupIntent webhook", async () => {
    paymentMock.findUser.mockResolvedValue({
      stripeCustomerId: "cus_client_1",
      stripeDefaultPaymentMethodId: null,
      stripeOffSessionConsentAt: null,
    });
    paymentMock.stripe.webhooks.constructEvent.mockReturnValue({
      type: "setup_intent.succeeded",
      data: {
        object: {
          customer: "cus_client_1",
          payment_method: "pm_default",
          metadata: {
            user_id: "client-1",
            purpose: "saved_ride_card",
          },
        },
      },
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/stripe`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "stripe-signature": "valid",
        },
        body: JSON.stringify({ id: "evt_setup", type: "setup_intent.succeeded" }),
      });
      expect(response.status).toBe(200);
    });

    expect(paymentMock.updateUser).not.toHaveBeenCalled();
    expect(paymentMock.setDefaultCard).toHaveBeenCalledWith(
      "client-1",
      "pm_default",
    );
  });

  it("returns Stripe-saved card summaries without exposing payment details", async () => {
    paymentMock.findUser.mockResolvedValue({
      stripeCustomerId: "cus_client_1",
      stripeDefaultPaymentMethodId: "pm_default",
      stripeOffSessionConsentAt: new Date(),
    });
    paymentMock.stripe.customers.retrieve.mockResolvedValue({
      deleted: false,
      invoice_settings: { default_payment_method: "pm_default" },
    });
    paymentMock.stripe.paymentMethods.list.mockResolvedValue({
      data: [
        {
          id: "pm_default",
          type: "card",
          card: { brand: "visa", last4: "4242", exp_month: 12, exp_year: 2030 },
        },
      ],
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/cards`);
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        cards: [
          {
            id: "pm_default",
            brand: "visa",
            last4: "4242",
            expMonth: 12,
            expYear: 2030,
            isDefault: true,
          },
        ],
        defaultPaymentMethodId: "pm_default",
        offSessionConsent: true,
      });
    });
  });

  it("repairs a Stripe customer missing from the active Stripe environment", async () => {
    paymentMock.findUser.mockResolvedValue({
      stripeCustomerId: "cus_from_previous_environment",
      stripeDefaultPaymentMethodId: "pm_from_previous_environment",
      stripeOffSessionConsentAt: null,
    });
    paymentMock.ensureCustomer.mockResolvedValueOnce("cus_recreated");
    paymentMock.stripe.customers.retrieve.mockResolvedValue({
      deleted: false,
      invoice_settings: { default_payment_method: null },
    });
    paymentMock.stripe.paymentMethods.list.mockResolvedValue({ data: [] });

    await withApi(async (url) => {
      const response = await fetch(`${url}/cards`);
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        cards: [],
        defaultPaymentMethodId: null,
        offSessionConsent: false,
      });
    });

    expect(paymentMock.ensureCustomer).toHaveBeenCalledWith("client-1");
    expect(paymentMock.stripe.paymentMethods.list).toHaveBeenCalledWith({
      customer: "cus_recreated",
      type: "card",
      limit: 100,
    });
  });

  it("rejects Pix checkout while the Stripe Pix capability is disabled", async () => {
    paymentMock.findService.mockResolvedValue({
      id: "ride-1",
      clientId: "client-1",
      status: "COMPLETED",
      paymentMethod: "PIX",
      paymentGateway: "STRIPE",
      paymentStatus: "PENDING",
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/checkout/ride-1`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({}),
      });
      expect(response.status).toBe(503);
      expect(await response.json()).toMatchObject({
        error: "Pix ainda não está habilitado na conta Stripe",
      });
    });
    expect(paymentMock.stripe.paymentIntents.create).not.toHaveBeenCalled();
  });

  it("creates Pix checkout on the platform account after ride completion", async () => {
    paymentMock.config.stripePixEnabled = true;
    paymentMock.findService.mockResolvedValue({
      id: "ride-platform-pix",
      clientId: "client-1",
      status: "COMPLETED",
      paymentMethod: "PIX",
      paymentGateway: "STRIPE",
      paymentStatus: "PENDING",
      finalAmount: 12,
      client: { name: "Passageiro", email: "client@example.test" },
      provider: { stripeAccountId: "acct_recipient" },
    });
    paymentMock.findTransaction.mockResolvedValue(null);
    paymentMock.upsertTransaction.mockResolvedValue({ id: "transaction-1" });
    paymentMock.updateTransaction.mockResolvedValue({});
    paymentMock.stripe.paymentIntents.create.mockResolvedValue({
      id: "pi_platform_pix",
      status: "requires_action",
      next_action: {
        pix_display_qr_code: {
          data: "000201-test-pix",
          hosted_instructions_url: "https://pay.stripe.com/pix/test",
        },
      },
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/checkout/ride-platform-pix`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "Idempotency-Key": "checkout-platform-pix",
        },
        body: JSON.stringify({}),
      });
      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        serviceId: "ride-platform-pix",
        paymentStatus: "PENDING",
        pix: { qrCode: "000201-test-pix" },
      });
    });

    expect(paymentMock.stripe.paymentIntents.create).toHaveBeenCalledWith(
      expect.objectContaining({
        amount: 1200,
        currency: "brl",
        allowed_payment_method_types: ["pix"],
        transfer_group: "ride_ride-platform-pix",
        metadata: expect.objectContaining({
          service_id: "ride-platform-pix",
          purpose: "ride_checkout",
        }),
      }),
      {
        idempotencyKey: "ride:ride-platform-pix:payment:checkout-platform-pix",
      },
    );
    expect(
      paymentMock.stripe.paymentIntents.create.mock.calls[0]?.[0],
    ).not.toHaveProperty("application_fee_amount");
  });

  it("does not route unsupported gateway rides through Stripe checkout", async () => {
    paymentMock.findService.mockResolvedValue({
      id: "ride-unsupported-card",
      clientId: "client-1",
      status: "COMPLETED",
      paymentMethod: "CARD",
      paymentGateway: "UNSUPPORTED",
      paymentStatus: "PENDING",
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/checkout/ride-unsupported-card`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({}),
      });
      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        error: "Esta corrida não está disponível para pagamento",
      });
    });

    expect(paymentMock.stripe.paymentIntents.create).not.toHaveBeenCalled();
    expect(paymentMock.createFareBalanceIntent).not.toHaveBeenCalled();
  });

  it("rejects webhook events with an invalid Stripe signature", async () => {
    paymentMock.stripe.webhooks.constructEvent.mockImplementation(() => {
      throw new Error("signature mismatch");
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/stripe`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "stripe-signature": "invalid",
        },
        body: JSON.stringify({
          id: "evt_test",
          type: "payment_intent.succeeded",
          data: { object: {} },
        }),
      });
      expect(response.status).toBe(401);
      expect(await response.json()).toMatchObject({
        error: "Assinatura inválida",
      });
    });
  });

  it("validates Connect webhook signatures with the Connect endpoint secret", async () => {
    paymentMock.stripe.webhooks.constructEvent.mockImplementation(
      (_payload, _signature, secret) => {
        if (secret !== "whsec_test_connect_example") {
          throw new Error("signature mismatch");
        }
        return {
          type: "account.updated",
          account: "acct_driver_1",
          data: {
            object: {
              id: "acct_driver_1",
              capabilities: { transfers: "active" },
            },
          },
        } as Stripe.Event;
      },
    );

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/stripe`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "stripe-signature": "connect-valid",
        },
        body: JSON.stringify({
          id: "evt_connect",
          type: "account.updated",
        }),
      });
      expect(response.status).toBe(200);
    });

    expect(paymentMock.stripe.webhooks.constructEvent).toHaveBeenNthCalledWith(
      1,
      expect.any(Buffer),
      "connect-valid",
      "whsec_test_example",
    );
    expect(paymentMock.stripe.webhooks.constructEvent).toHaveBeenNthCalledWith(
      2,
      expect.any(Buffer),
      "connect-valid",
      "whsec_test_connect_example",
    );
    expect(paymentMock.processWaitingConnectPayouts).toHaveBeenCalledWith(
      "acct_driver_1",
      true,
    );
  });

  it("keeps a completed ride payout pending while an existing Connect account is not transfer-ready", async () => {
    paymentMock.config.stripeTransfersEnabled = true;
    paymentMock.findTransaction.mockResolvedValue({
      id: "transaction-1",
      idempotencyKey: "ride:ride-1:checkout",
      providerPayload: null,
      serviceRequest: {
        id: "ride-1",
        clientId: "client-1",
        status: "COMPLETED",
        paymentStatus: "PENDING",
        provider: { stripeAccountId: "acct_pending" },
      },
    });
    paymentMock.stripe.webhooks.constructEvent.mockReturnValue({
      type: "payment_intent.succeeded",
      data: {
        object: {
          id: "pi_ride_1",
          status: "succeeded",
          amount_received: 10000,
          currency: "brl",
          latest_charge: "ch_ride_1",
          metadata: {
            service_id: "ride-1",
            purpose: "ride_checkout",
          },
        },
      },
    });
    paymentMock.stripe.v2.core.accounts.retrieve.mockResolvedValue({
      configuration: {
        recipient: {
          capabilities: {
            stripe_balance: { stripe_transfers: { status: "pending" } },
          },
        },
      },
    });
    paymentMock.updateTransaction.mockResolvedValue({});

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/stripe`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "stripe-signature": "valid",
        },
        body: JSON.stringify({
          id: "evt_ride_payment",
          type: "payment_intent.succeeded",
        }),
      });
      expect(response.status).toBe(200);
    });

    expect(paymentMock.enqueueDeferredDriverPayout).toHaveBeenCalledWith({
      paymentTransactionId: "transaction-1",
      paymentIntentId: "pi_ride_1",
      chargeId: "ch_ride_1",
      amountCents: 9950,
      currency: "brl",
    });
    expect(paymentMock.createTransfer).not.toHaveBeenCalled();
  });

  it("retries waiting driver payouts for a connected account balance event", async () => {
    paymentMock.stripe.webhooks.constructEvent.mockReturnValue({
      type: "balance.available",
      account: "acct_driver_1",
      data: { object: {} },
    });
    paymentMock.processWaitingDriverPayouts.mockResolvedValue(undefined);

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/stripe`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "stripe-signature": "valid",
        },
        body: JSON.stringify({ id: "evt_balance", type: "balance.available" }),
      });
      expect(response.status).toBe(200);
    });

    expect(paymentMock.processWaitingDriverPayouts).toHaveBeenCalledWith(
      "acct_driver_1",
    );
  });

  it("retries deferred transfers when Stripe activates Connect transfers", async () => {
    paymentMock.stripe.webhooks.constructEvent.mockReturnValue({
      type: "account.updated",
      account: "acct_driver_1",
      data: {
        object: {
          id: "acct_driver_1",
          capabilities: { transfers: "active" },
        },
      },
    });
    paymentMock.processWaitingConnectPayouts.mockResolvedValue(undefined);

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/stripe`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "stripe-signature": "valid",
        },
        body: JSON.stringify({
          id: "evt_account_updated",
          type: "account.updated",
        }),
      });
      expect(response.status).toBe(200);
    });

    expect(paymentMock.processWaitingConnectPayouts).toHaveBeenCalledWith(
      "acct_driver_1",
      true,
    );
  });

  it("records Stripe payout completion events and asks Stripe to retry unknown payouts", async () => {
    paymentMock.stripe.webhooks.constructEvent.mockReturnValue({
      type: "payout.paid",
      account: "acct_driver_1",
      data: { object: { id: "po_test_1", status: "paid" } },
    });
    paymentMock.updateDriverPayoutFromStripe.mockResolvedValueOnce(true);
    paymentMock.updateDriverPayoutFromStripe.mockResolvedValueOnce(false);

    await withApi(async (url) => {
      const first = await fetch(`${url}/webhooks/stripe`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "stripe-signature": "valid",
        },
        body: JSON.stringify({ id: "evt_payout_paid", type: "payout.paid" }),
      });
      expect(first.status).toBe(200);

      const second = await fetch(`${url}/webhooks/stripe`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "stripe-signature": "valid",
        },
        body: JSON.stringify({
          id: "evt_payout_paid_retry",
          type: "payout.paid",
        }),
      });
      expect(second.status).toBe(503);
    });

    expect(paymentMock.updateDriverPayoutFromStripe).toHaveBeenCalledTimes(2);
  });
});
