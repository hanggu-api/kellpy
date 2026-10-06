import { afterEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
import type { AuthUser } from '../lib/auth';

const paymentMock = vi.hoisted(() => ({
  userId: 'client-1',
  config: {
    stripeSecretKey: 'sk_test_example',
    stripePublishableKey: 'pk_test_example',
    stripeWebhookSecret: 'whsec_test_example',
    stripePixEnabled: false,
    stripeApplicationFeeCents: 50,
    stripeConnectReturnUrl: 'https://app.example.test/connect/return',
    stripeConnectRefreshUrl: 'https://app.example.test/connect/refresh',
  },
  findService: vi.fn(),
  findTransaction: vi.fn(),
  updateTransaction: vi.fn(),
  updateUser: vi.fn(),
  findUser: vi.fn(),
  ensureCustomer: vi.fn(),
  setDefaultCard: vi.fn(),
  createFareBalanceIntent: vi.fn(),
  createTransfer: vi.fn(),
  stripe: {
    customers: { retrieve: vi.fn(), update: vi.fn(), create: vi.fn() },
    paymentMethods: { list: vi.fn(), retrieve: vi.fn(), detach: vi.fn() },
    setupIntents: { create: vi.fn() },
    paymentIntents: { create: vi.fn(), retrieve: vi.fn() },
    accounts: { create: vi.fn(), retrieve: vi.fn() },
    accountLinks: { create: vi.fn() },
    transfers: { create: vi.fn() },
    webhooks: { constructEvent: vi.fn() },
  },
  logger: { info: vi.fn(), warn: vi.fn(), error: vi.fn() },
}));

vi.mock('../lib/prisma', () => ({
  prisma: {
    serviceRequest: {
      findUnique: paymentMock.findService,
      updateMany: vi.fn(async () => ({ count: 1 })),
    },
    paymentTransaction: {
      findUnique: paymentMock.findTransaction,
      upsert: vi.fn(),
      update: paymentMock.updateTransaction,
      updateMany: vi.fn(async () => ({ count: 1 })),
    },
    user: {
      findUnique: paymentMock.findUser,
      update: paymentMock.updateUser,
      updateMany: vi.fn(async () => ({ count: 1 })),
    },
    provider: { findUnique: vi.fn(), update: vi.fn() },
    serviceOutboxEvent: { createMany: vi.fn() },
    $transaction: (operation: ((tx: Record<string, unknown>) => Promise<unknown>) | Promise<unknown>[]) =>
      typeof operation === 'function'
        ? operation({
            paymentTransaction: {
              update: paymentMock.updateTransaction,
              updateMany: vi.fn(async () => ({ count: 1 })),
            },
            serviceRequest: {
              update: paymentMock.findService,
              updateMany: vi.fn(async () => ({ count: 1 })),
            },
            user: { update: paymentMock.updateUser, updateMany: vi.fn(async () => ({ count: 1 })) },
            serviceOutboxEvent: { createMany: vi.fn() },
          })
        : Promise.all(operation),
  },
}));

vi.mock('../lib/config', () => ({ config: paymentMock.config }));
vi.mock('../lib/stripe', () => ({
  createRideFareBalanceIntent: paymentMock.createFareBalanceIntent,
  createRideTransfer: paymentMock.createTransfer,
  ensureStripeCustomer: paymentMock.ensureCustomer,
  getStripe: () => paymentMock.stripe,
  setDefaultStripeCard: paymentMock.setDefaultCard,
  toStripeCents: (amount: unknown) => Math.round(Number(amount) * 100),
}));
vi.mock('../lib/auth', () => ({
  requireAuth: (req: { auth?: AuthUser }, _res: unknown, next: () => void) => {
    req.auth = { userId: paymentMock.userId, role: 'CLIENT' } as AuthUser;
    next();
  },
  requireRole: (...roles: AuthUser['role'][]) =>
    (req: { auth?: AuthUser }, res: { status: (code: number) => { json: (body: unknown) => void } }, next: () => void) => {
      if (req.auth && roles.includes(req.auth.role)) next();
      else res.status(403).json({ error: 'Acesso negado' });
    },
}));
vi.mock('../lib/ws', () => ({ liveHub: { sendToService: vi.fn(), sendToUser: vi.fn() } }));
vi.mock('../lib/audit', () => ({ writeAuditLog: vi.fn() }));
vi.mock('../lib/logger', () => ({ default: paymentMock.logger }));

import router from './payment';

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use('/payments/webhooks/stripe', express.raw({ type: 'application/json' }), (req, _res, next) => {
    (req as typeof req & { rawBody?: Buffer }).rawBody = req.body as Buffer;
    next();
  });
  app.use(express.json());
  app.use('/payments', router);
  app.use((error: Error, _req, res, _next) => {
    res.status(500).json({ error: 'Erro interno do servidor' });
  });
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    await run(`http://127.0.0.1:${(server.address() as AddressInfo).port}/payments`);
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) =>
      server.close((error) => (error ? reject(error) : resolve())),
    );
  }
}

afterEach(() => {
  vi.clearAllMocks();
  paymentMock.userId = 'client-1';
  paymentMock.config.stripePixEnabled = false;
});

describe('Stripe payments API', () => {
  it('exposes only the publishable key and the Pix availability flag', async () => {
    await withApi(async (url) => {
      const response = await fetch(`${url}/public-config`);
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        provider: 'stripe',
        publishableKey: 'pk_test_example',
        pixEnabled: false,
      });
    });
  });

  it('requires explicit consent before creating a saved-card SetupIntent', async () => {
    await withApi(async (url) => {
      const response = await fetch(`${url}/cards/setup-intent`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ consent: false }),
      });
      expect(response.status).toBe(400);
      expect(paymentMock.ensureCustomer).not.toHaveBeenCalled();
      expect(paymentMock.stripe.setupIntents.create).not.toHaveBeenCalled();
    });
  });

  it('creates an off-session SetupIntent and records the consent version', async () => {
    paymentMock.ensureCustomer.mockResolvedValue('cus_client_1');
    paymentMock.stripe.setupIntents.create.mockResolvedValue({
      id: 'seti_1',
      client_secret: 'seti_secret',
    });
    paymentMock.updateUser.mockResolvedValue({});

    await withApi(async (url) => {
      const response = await fetch(`${url}/cards/setup-intent`, {
        method: 'POST',
        headers: { 'content-type': 'application/json', 'Idempotency-Key': 'card-setup-test-1' },
        body: JSON.stringify({ consent: true }),
      });
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ setupIntentClientSecret: 'seti_secret' });
    });

    expect(paymentMock.stripe.setupIntents.create).toHaveBeenCalledWith(expect.objectContaining({
      customer: 'cus_client_1',
      usage: 'off_session',
      allowed_payment_method_types: ['card'],
    }), expect.objectContaining({ idempotencyKey: expect.stringContaining('card-setup-test-1') }));
    expect(paymentMock.updateUser).toHaveBeenCalledWith(expect.objectContaining({
      data: expect.objectContaining({ stripeOffSessionConsentVersion: 'ride-auto-charge-v1' }),
    }));
  });

  it('returns Stripe-saved card summaries without exposing payment details', async () => {
    paymentMock.findUser.mockResolvedValue({
      stripeCustomerId: 'cus_client_1',
      stripeDefaultPaymentMethodId: 'pm_default',
      stripeOffSessionConsentAt: new Date(),
    });
    paymentMock.stripe.customers.retrieve.mockResolvedValue({
      deleted: false,
      invoice_settings: { default_payment_method: 'pm_default' },
    });
    paymentMock.stripe.paymentMethods.list.mockResolvedValue({
      data: [{
        id: 'pm_default',
        type: 'card',
        card: { brand: 'visa', last4: '4242', exp_month: 12, exp_year: 2030 },
      }],
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/cards`);
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        cards: [{
          id: 'pm_default',
          brand: 'visa',
          last4: '4242',
          expMonth: 12,
          expYear: 2030,
          isDefault: true,
        }],
        defaultPaymentMethodId: 'pm_default',
      });
    });
  });

  it('rejects Pix checkout while the Stripe Pix capability is disabled', async () => {
    paymentMock.findService.mockResolvedValue({
      id: 'ride-1',
      clientId: 'client-1',
      status: 'COMPLETED',
      paymentMethod: 'PIX',
      paymentStatus: 'PENDING',
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/checkout/ride-1`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({}),
      });
      expect(response.status).toBe(503);
      expect(await response.json()).toMatchObject({ error: 'Pix ainda não está habilitado na conta Stripe' });
    });
    expect(paymentMock.stripe.paymentIntents.create).not.toHaveBeenCalled();
  });

  it('rejects webhook events with an invalid Stripe signature', async () => {
    paymentMock.stripe.webhooks.constructEvent.mockImplementation(() => {
      throw new Error('signature mismatch');
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/stripe`, {
        method: 'POST',
        headers: { 'content-type': 'application/json', 'stripe-signature': 'invalid' },
        body: JSON.stringify({ id: 'evt_test', type: 'payment_intent.succeeded', data: { object: {} } }),
      });
      expect(response.status).toBe(401);
      expect(await response.json()).toMatchObject({ error: 'Assinatura inválida' });
    });
  });
});
