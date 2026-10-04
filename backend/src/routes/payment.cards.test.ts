import { afterEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
import type { AuthUser } from '../lib/auth';

const paymentMock = vi.hoisted(() => ({
  userId: 'client-1',
  findCustomer: vi.fn(),
  findService: vi.fn(),
  findTransaction: vi.fn(),
  upsertTransaction: vi.fn(),
  updateService: vi.fn(),
  findUser: vi.fn(),
  upsertCustomer: vi.fn(),
  signatureValid: vi.fn(),
  paymentStatusFromOrder: vi.fn(),
  checkoutResultFromOrder: vi.fn(),
  createOrderPayload: vi.fn(),
  mercadoPagoRequest: vi.fn(),
  logger: { info: vi.fn(), warn: vi.fn(), error: vi.fn() },
}));

vi.mock('../lib/prisma', () => ({
  prisma: {
    mercadoPagoCustomer: {
      findUnique: paymentMock.findCustomer,
      upsert: paymentMock.upsertCustomer,
    },
    serviceRequest: { findUnique: paymentMock.findService, update: paymentMock.updateService },
    paymentTransaction: {
      findUnique: paymentMock.findTransaction,
      upsert: paymentMock.upsertTransaction,
    },
    user: { findUnique: paymentMock.findUser },
    $transaction: (
      operation: Promise<unknown>[] | ((tx: {
        paymentTransaction: { upsert: typeof paymentMock.upsertTransaction };
        serviceRequest: {
          update: typeof paymentMock.updateService;
          updateMany: () => Promise<{ count: number }>;
        };
        user: { update: () => Promise<void> };
        fareAdjustment: { aggregate: () => Promise<{ _sum: { amount: null } }> };
      }) => Promise<unknown>),
    ) => typeof operation === 'function'
      ? operation({
          paymentTransaction: { upsert: paymentMock.upsertTransaction },
          serviceRequest: {
            update: paymentMock.updateService,
            updateMany: async () => ({ count: 1 }),
          },
          user: { update: async () => {} },
          fareAdjustment: { aggregate: async () => ({ _sum: { amount: null } }) },
        })
      : Promise.all(operation),
  },
}));
vi.mock('../lib/config', () => ({
  config: {
    mercadoPagoAccessToken: 'test-token',
    mercadoPagoPublicKey: 'test-key',
    mercadoPagoWebhookSecret: 'test-webhook-secret',
  },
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
vi.mock('../lib/mercadoPago', () => ({
  isValidMercadoPagoSignature: paymentMock.signatureValid,
  mercadoPagoRequest: paymentMock.mercadoPagoRequest,
  MercadoPagoRequestError: class MercadoPagoRequestError extends Error {
    constructor(
      readonly statusCode: number,
      readonly providerCode?: string,
      readonly providerMessage?: string,
      readonly providerCauses?: Array<{ code?: string; description?: string }>,
      readonly providerRequestId?: string,
      readonly providerResponseKeys?: string[],
    ) {
      super(`Mercado Pago respondeu ${statusCode}`);
      this.name = 'MercadoPagoRequestError';
    }
  },
}));
vi.mock('../lib/mercadoPagoOrders', () => ({
  checkoutResultFromOrder: paymentMock.checkoutResultFromOrder,
  createOrderPayload: paymentMock.createOrderPayload,
  mercadoPagoOrderForStorage: (order: unknown) => order,
  paymentStatusFromOrder: paymentMock.paymentStatusFromOrder,
}));
vi.mock('../lib/ws', () => ({ liveHub: { sendToService: vi.fn(), sendToUser: vi.fn() } }));
vi.mock('../lib/audit', () => ({ writeAuditLog: vi.fn() }));
vi.mock('../lib/logger', () => ({ default: paymentMock.logger }));

import router from './payment';
import { MercadoPagoRequestError } from '../lib/mercadoPago';

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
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
});

describe('Mercado Pago order webhooks', () => {
  it('returns an error for a transient Mercado Pago lookup failure so the webhook can be retried', async () => {
    paymentMock.signatureValid.mockReturnValue(true);
    paymentMock.mercadoPagoRequest.mockRejectedValueOnce(
      new MercadoPagoRequestError(503, 'temporarily_unavailable'),
    );

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/mercadopago`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-signature': 'verified-signature',
          'x-request-id': 'mp-request-temporary-error',
        },
        body: JSON.stringify({ type: 'order', data: { id: 'order-1' } }),
      });
      expect(response.status).toBe(500);
    });

    expect(paymentMock.findService).not.toHaveBeenCalled();
  });

  it('acknowledges an order lookup that Mercado Pago confirms does not exist', async () => {
    paymentMock.signatureValid.mockReturnValue(true);
    paymentMock.mercadoPagoRequest.mockRejectedValueOnce(
      new MercadoPagoRequestError(404, 'resource_not_found'),
    );

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/mercadopago`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-signature': 'verified-signature',
          'x-request-id': 'mp-request-missing-order',
        },
        body: JSON.stringify({ type: 'order', data: { id: 'missing-order' } }),
      });
      expect(response.status).toBe(200);
    });
  });

  it('reconciles Mercado Pago chargeback notifications as Orders', async () => {
    paymentMock.signatureValid.mockReturnValue(true);
    paymentMock.paymentStatusFromOrder.mockReturnValue('REFUNDED');
    paymentMock.findService.mockResolvedValueOnce({
      clientId: 'client-1',
      finalAmount: '8.40',
      paymentMethod: 'CARD',
      paymentStatus: 'PAID',
    });
    paymentMock.findTransaction.mockResolvedValueOnce({
      id: 'transaction-1',
      serviceRequestId: 'ride-1',
      method: 'CARD',
      idempotencyKey: 'ride-1:checkout',
      externalId: 'order-1',
      amount: 8.4,
      status: 'PAID',
    });
    paymentMock.mercadoPagoRequest.mockResolvedValueOnce({
      id: 'order-1',
      external_reference: 'ride-1',
      total_amount: '8.40',
      status: 'charged_back',
      status_detail: 'settled',
      transactions: { payments: [{ status: 'charged_back', status_detail: 'settled' }] },
    });
    paymentMock.upsertTransaction.mockResolvedValueOnce({ id: 'transaction-1' });
    paymentMock.updateService.mockResolvedValueOnce({});

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/mercadopago`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-signature': 'verified-signature',
          'x-request-id': 'mp-request-chargeback',
        },
        body: JSON.stringify({
          type: 'chargebacks',
          action: 'order.charged_back',
          data: { id: 'order-1' },
        }),
      });
      expect(response.status).toBe(200);
    });

    expect(paymentMock.mercadoPagoRequest).toHaveBeenCalledWith(
      'test-token',
      '/v1/orders/order-1',
    );
    expect(paymentMock.updateService).toHaveBeenCalledWith({
      where: { id: 'ride-1' },
      data: { paymentStatus: 'REFUNDED', paymentExternalId: 'order-1' },
    });
  });

  it('creates the missing local transaction for a verified failed order', async () => {
    paymentMock.signatureValid.mockReturnValue(true);
    paymentMock.paymentStatusFromOrder.mockReturnValue('FAILED');
    paymentMock.findService.mockResolvedValueOnce({
      finalAmount: '8.40',
      paymentMethod: 'CARD',
      paymentStatus: 'PENDING',
    });
    paymentMock.findTransaction
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce(null);
    paymentMock.mercadoPagoRequest.mockResolvedValueOnce({
      id: 'order-1',
      external_reference: 'ride-1',
      total_amount: '8.40',
      status: 'failed',
      transactions: { payments: [{ status: 'failed', status_detail: 'processing_error' }] },
    });
    paymentMock.upsertTransaction.mockResolvedValueOnce({ id: 'transaction-1' });
    paymentMock.updateService.mockResolvedValueOnce({});

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/mercadopago`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-signature': 'verified-signature',
          'x-request-id': 'mp-request-1',
        },
        body: JSON.stringify({ type: 'order', data: { id: 'order-1' } }),
      });
      expect(response.status).toBe(200);
    });

    expect(paymentMock.upsertTransaction).toHaveBeenCalledWith({
      where: { idempotencyKey: 'mercadopago:order-1' },
      update: {
        status: 'FAILED',
        externalId: 'order-1',
        providerPayload: expect.objectContaining({ id: 'order-1' }),
      },
      create: {
        serviceRequestId: 'ride-1',
        method: 'CARD',
        amount: 8.4,
        idempotencyKey: 'mercadopago:order-1',
        externalId: 'order-1',
        status: 'FAILED',
        providerPayload: expect.objectContaining({ id: 'order-1' }),
      },
    });
    expect(paymentMock.updateService).toHaveBeenCalledWith({
      where: { id: 'ride-1' },
      data: { paymentStatus: 'FAILED', paymentExternalId: 'order-1' },
    });
  });

  it('reuses the pending ride authorization transaction when the order webhook arrives first', async () => {
    paymentMock.signatureValid.mockReturnValue(true);
    paymentMock.paymentStatusFromOrder.mockReturnValue('FAILED');
    paymentMock.findService.mockResolvedValueOnce({
      finalAmount: '10.15',
      paymentMethod: 'CARD',
      paymentStatus: 'FAILED',
    });
    paymentMock.findTransaction
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({
        id: 'authorization-transaction',
        serviceRequestId: 'ride-1',
        method: 'CARD',
        idempotencyKey: 'ride:ride-1:authorization',
        amount: 10.15,
        status: 'FAILED',
        externalId: null,
      });
    paymentMock.mercadoPagoRequest.mockResolvedValueOnce({
      id: 'order-authorization-1',
      external_reference: 'ride-1',
      total_amount: '10.15',
      status: 'failed',
    });
    paymentMock.upsertTransaction.mockResolvedValueOnce({ id: 'authorization-transaction' });
    paymentMock.updateService.mockResolvedValueOnce({});

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/mercadopago`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-signature': 'verified-signature',
          'x-request-id': 'mp-request-authorization',
        },
        body: JSON.stringify({ type: 'order', data: { id: 'order-authorization-1' } }),
      });
      expect(response.status).toBe(200);
    });

    expect(paymentMock.findTransaction).toHaveBeenNthCalledWith(1, {
      where: { externalId: 'order-authorization-1' },
    });
    expect(paymentMock.findTransaction).toHaveBeenNthCalledWith(2, {
      where: { idempotencyKey: 'ride:ride-1:authorization' },
    });
    expect(paymentMock.upsertTransaction).toHaveBeenCalledWith(expect.objectContaining({
      where: { idempotencyKey: 'ride:ride-1:authorization' },
      update: expect.objectContaining({
        status: 'FAILED',
        externalId: 'order-authorization-1',
      }),
    }));
  });

  it('does not let a delayed failed webhook overwrite an already paid transaction', async () => {
    paymentMock.signatureValid.mockReturnValue(true);
    paymentMock.paymentStatusFromOrder.mockReturnValue('FAILED');
    paymentMock.findService.mockResolvedValueOnce({
      finalAmount: 8.4,
      paymentMethod: 'CARD',
      paymentStatus: 'PAID',
    });
    paymentMock.findTransaction.mockResolvedValueOnce({
      id: 'transaction-1',
      serviceRequestId: 'ride-1',
      idempotencyKey: 'ride-1:checkout',
      amount: 8.4,
      status: 'PAID',
    });
    paymentMock.mercadoPagoRequest.mockResolvedValueOnce({
      id: 'order-1',
      external_reference: 'ride-1',
      total_amount: '8.40',
      status: 'failed',
      transactions: { payments: [{ status: 'failed' }] },
    });
    paymentMock.upsertTransaction.mockResolvedValueOnce({ id: 'transaction-1' });
    paymentMock.updateService.mockResolvedValueOnce({});

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/mercadopago`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-signature': 'verified-signature',
          'x-request-id': 'mp-request-2',
        },
        body: JSON.stringify({ type: 'order', data: { id: 'order-1' } }),
      });
      expect(response.status).toBe(200);
    });

    expect(paymentMock.upsertTransaction).toHaveBeenCalledWith(
      expect.objectContaining({
        update: expect.objectContaining({ status: 'PAID' }),
      }),
    );
    expect(paymentMock.updateService).toHaveBeenCalledWith({
      where: { id: 'ride-1' },
      data: { paymentStatus: 'PAID', paymentExternalId: 'order-1' },
    });
  });

  it('does not let a card webhook overwrite a ride switched to Pix after card failure', async () => {
    paymentMock.signatureValid.mockReturnValue(true);
    paymentMock.paymentStatusFromOrder.mockReturnValue('FAILED');
    paymentMock.findService.mockResolvedValueOnce({
      finalAmount: 8.4,
      paymentMethod: 'PIX',
      paymentStatus: 'PENDING',
    });
    paymentMock.findTransaction.mockResolvedValueOnce({
      id: 'transaction-1',
      serviceRequestId: 'ride-1',
      method: 'CARD',
      idempotencyKey: 'ride-1:authorization',
      amount: 8.4,
      status: 'FAILED',
    });
    paymentMock.mercadoPagoRequest.mockResolvedValueOnce({
      id: 'order-1',
      external_reference: 'ride-1',
      total_amount: '8.40',
      status: 'failed',
      transactions: { payments: [{ status: 'failed' }] },
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/mercadopago`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-signature': 'verified-signature',
          'x-request-id': 'mp-request-stale-card',
        },
        body: JSON.stringify({ type: 'order', data: { id: 'order-1' } }),
      });
      expect(response.status).toBe(200);
    });

    expect(paymentMock.updateService).not.toHaveBeenCalled();
    expect(paymentMock.upsertTransaction).not.toHaveBeenCalled();
  });

  it('does not persist an order when its amount does not match the ride', async () => {
    paymentMock.signatureValid.mockReturnValue(true);
    paymentMock.findService.mockResolvedValueOnce({
      finalAmount: '8.40',
      paymentMethod: 'CARD',
      paymentStatus: 'PENDING',
    });
    paymentMock.mercadoPagoRequest.mockResolvedValueOnce({
      id: 'order-1',
      external_reference: 'ride-1',
      total_amount: '18.40',
      status: 'failed',
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/webhooks/mercadopago`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-signature': 'verified-signature',
          'x-request-id': 'mp-request-3',
        },
        body: JSON.stringify({ type: 'order', data: { id: 'order-1' } }),
      });
      expect(response.status).toBe(200);
    });

    expect(paymentMock.upsertTransaction).not.toHaveBeenCalled();
    expect(paymentMock.updateService).not.toHaveBeenCalled();
  });
});

describe('saved payment cards', () => {
  it('creates a fresh card order instead of capturing a failed ride authorization', async () => {
    paymentMock.findService.mockResolvedValueOnce({
      id: 'ride-1',
      clientId: 'client-1',
      status: 'COMPLETED',
      paymentStatus: 'FAILED',
      paymentMethod: 'CARD',
      finalAmount: 8.4,
      paymentExternalId: 'old-order',
      title: 'Corrida',
      category: 'transporte',
      originAddress: 'Origem',
      destAddress: 'Destino',
      client: { email: 'client@example.test', name: 'Client' },
    });
    paymentMock.findTransaction
      .mockResolvedValueOnce({
        idempotencyKey: 'ride:ride-1:authorization',
        externalId: 'old-order',
        amount: 8.4,
        status: 'FAILED',
      })
      .mockResolvedValueOnce(null);
    paymentMock.checkoutResultFromOrder.mockReturnValueOnce({
      paymentStatus: 'PENDING',
      paymentId: 'new-order',
    });
    paymentMock.createOrderPayload.mockReturnValueOnce({ order: 'fresh-card-payment' });
    paymentMock.mercadoPagoRequest.mockResolvedValueOnce({
      id: 'new-order',
      status: 'created',
    });
    paymentMock.upsertTransaction.mockResolvedValueOnce({ id: 'new-transaction', status: 'PENDING' });
    paymentMock.updateService.mockResolvedValueOnce({});

    await withApi(async (url) => {
      const response = await fetch(`${url}/checkout/ride-1`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'Idempotency-Key': 'ride-1:checkout:retry',
        },
        body: JSON.stringify({
          cardToken: 'fresh-card-token-123',
          paymentMethodId: 'visa',
          paymentMethodType: 'credit_card',
          installments: 1,
          identificationNumber: '12345678909',
        }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({ paymentStatus: 'PENDING' });
    });

    expect(paymentMock.mercadoPagoRequest).toHaveBeenCalledWith(
      'test-token',
      '/v1/orders',
      expect.objectContaining({ method: 'POST' }),
    );
    expect(paymentMock.mercadoPagoRequest.mock.calls[0][1]).not.toContain('/capture');
  });

  it('does not reuse an idempotency key belonging to another ride', async () => {
    paymentMock.findService.mockResolvedValueOnce({
      id: 'ride-1', clientId: 'client-1', status: 'COMPLETED', paymentStatus: 'PENDING',
      paymentMethod: 'CARD', finalAmount: 8.4, client: { email: 'client@example.test' },
    });
    paymentMock.findTransaction.mockResolvedValueOnce({
      id: 'transaction-1',
      serviceRequestId: 'ride-2',
      method: 'CARD',
      amount: 8.4,
      idempotencyKey: 'shared-checkout-key',
      externalId: 'order-2',
      providerPayload: { id: 'order-2' },
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/checkout/ride-1`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'Idempotency-Key': 'shared-checkout-key',
        },
        body: JSON.stringify({
          cardToken: 'temporary-token-123',
          paymentMethodId: 'visa',
          paymentMethodType: 'credit_card',
          installments: 1,
          identificationNumber: '12345678909',
        }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toEqual({
        error: 'Idempotency-Key já utilizada em outro pagamento',
      });
    });

    expect(paymentMock.mercadoPagoRequest).not.toHaveBeenCalled();
  });

  it('explains insufficient funds only when Mercado Pago returns that specific cause', async () => {
    paymentMock.findService.mockResolvedValueOnce({
      id: 'ride-1', clientId: 'client-1', status: 'COMPLETED', paymentStatus: 'PENDING',
      paymentMethod: 'CARD', finalAmount: 8.4, client: { email: 'client@example.test' },
    });
    paymentMock.findTransaction.mockResolvedValueOnce(null);
    paymentMock.mercadoPagoRequest.mockRejectedValueOnce(
      new MercadoPagoRequestError(
        402,
        'cc_rejected_insufficient_amount',
        undefined,
        [{ code: 'cc_rejected_insufficient_amount' }],
      ),
    );

    await withApi(async (url) => {
      const response = await fetch(`${url}/checkout/ride-1`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'Idempotency-Key': 'ride-1:checkout:insufficient',
        },
        body: JSON.stringify({
          cardToken: 'temporary-token-123',
          paymentMethodId: 'master',
          paymentMethodType: 'credit_card',
          installments: 1,
          identificationNumber: '12345678909',
        }),
      });

      expect(response.status).toBe(402);
      expect(await response.json()).toEqual({
        code: 'CARD_INSUFFICIENT_FUNDS',
        error: 'O pagamento não foi aprovado porque o cartão não tem limite ou saldo disponível suficiente. Verifique com o banco ou use outro meio de pagamento.',
      });
    });
  });

  it('returns a payment-specific error when Mercado Pago declines a saved card', async () => {
    paymentMock.findService.mockResolvedValueOnce({
      id: 'ride-1', clientId: 'client-1', status: 'COMPLETED', paymentStatus: 'PENDING',
      paymentMethod: 'CARD', finalAmount: 8.4, client: { email: 'client@example.test' },
    });
    paymentMock.findTransaction.mockResolvedValueOnce(null);
    paymentMock.mercadoPagoRequest.mockRejectedValueOnce(
      new MercadoPagoRequestError(
        402,
        'processing_error',
        'Issuer rejected transaction',
        [{ code: 'cc_rejected_other_reason', description: 'Contact card issuer' }],
        'mp-request-123',
      ),
    );

    await withApi(async (url) => {
      const response = await fetch(`${url}/checkout/ride-1`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'Idempotency-Key': 'ride-1:checkout:test',
          'X-Request-Id': '123e4567-e89b-42d3-a456-426614174000',
        },
        body: JSON.stringify({
          cardToken: 'temporary-token-123',
          paymentMethodId: 'master',
          paymentMethodType: 'credit_card',
          installments: 1,
          identificationNumber: '12345678909',
        }),
      });

      expect(response.status).toBe(402);
      expect(await response.json()).toEqual({
        code: 'CARD_PAYMENT_NOT_PROCESSED',
        error: 'O Mercado Pago não concluiu o processamento. Confira no app do banco se houve cobrança antes de tentar novamente; se não houver lançamento, tente mais tarde ou use outro meio de pagamento.',
      });
    });

    expect(paymentMock.logger.warn).toHaveBeenCalledWith(
      'Mercado Pago recusou pagamento da corrida',
      expect.objectContaining({
        requestId: '123e4567-e89b-42d3-a456-426614174000',
        serviceId: 'ride-1',
        providerStatus: 402,
        providerCode: 'processing_error',
        providerMessage: 'Issuer rejected transaction',
        providerCauses: [{ code: 'cc_rejected_other_reason', description: 'Contact card issuer' }],
        providerRequestId: 'mp-request-123',
      }),
    );
  });

  it('returns the authenticated customer saved-card IDs for an eligible ride', async () => {
    paymentMock.findService.mockResolvedValueOnce({
      id: 'ride-1', clientId: 'client-1', status: 'COMPLETED', paymentStatus: 'PENDING',
      paymentMethod: 'CARD', finalAmount: '42.75',
    });
    paymentMock.findCustomer.mockResolvedValueOnce({ externalCustomerId: 'mp-customer-1' });
    paymentMock.mercadoPagoRequest.mockResolvedValueOnce([
      {
        id: 'card-1', last_four_digits: '4242',
        payment_method: { id: 'visa', name: 'Visa', payment_type_id: 'credit_card' },
        security_code: { length: 3 },
      },
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/checkout/ride-1/config`);
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        amount: 42.75,
        customerId: 'mp-customer-1',
        cards: [{
          id: 'card-1', brand: 'Visa', last4: '4242',
          paymentMethodId: 'visa', paymentMethodType: 'credit_card',
          securityCodeLength: 3,
        }],
      });
    });

    expect(paymentMock.mercadoPagoRequest).toHaveBeenCalledWith(
      'test-token',
      '/v1/customers/mp-customer-1/cards',
    );
  });

  it('does not reveal saved-card configuration for another client ride', async () => {
    paymentMock.findService.mockResolvedValueOnce({
      id: 'ride-1', clientId: 'client-2', status: 'COMPLETED', paymentStatus: 'PENDING',
      paymentMethod: 'CARD', finalAmount: '42.75',
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/checkout/ride-1/config`);
      expect(response.status).toBe(404);
    });

    expect(paymentMock.findCustomer).not.toHaveBeenCalled();
    expect(paymentMock.mercadoPagoRequest).not.toHaveBeenCalled();
  });

  it('rejects adding a second card for the same customer', async () => {
    paymentMock.findUser.mockResolvedValueOnce({ email: 'client@example.test', name: 'Client' });
    paymentMock.findCustomer.mockResolvedValueOnce({ externalCustomerId: 'mp-customer-1' });
    paymentMock.mercadoPagoRequest.mockResolvedValueOnce([{ id: 'card-1' }]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/cards`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ token: 'temporary-token' }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({ error: expect.stringContaining('Remova-o') });
    });

    expect(paymentMock.mercadoPagoRequest).toHaveBeenCalledTimes(1);
    expect(paymentMock.mercadoPagoRequest).toHaveBeenCalledWith(
      'test-token',
      '/v1/customers/mp-customer-1/cards',
    );
  });

  it('saves a tokenized card with the request ID', async () => {
    paymentMock.findUser.mockResolvedValueOnce({
      email: 'client@example.test',
      name: 'Client',
    });
    paymentMock.findCustomer.mockResolvedValueOnce(null);
    paymentMock.upsertCustomer.mockResolvedValueOnce({
      externalCustomerId: 'mp-customer-1',
    });
    paymentMock.mercadoPagoRequest
      .mockResolvedValueOnce({ id: 'mp-customer-1' })
      .mockResolvedValueOnce([])
      .mockResolvedValueOnce({
        id: 'card-1',
        last_four_digits: '4242',
        payment_method: { id: 'visa', name: 'Visa' },
      });

    const requestId = '123e4567-e89b-42d3-a456-426614174000';
    await withApi(async (url) => {
      const response = await fetch(`${url}/cards`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-request-id': requestId,
        },
        body: JSON.stringify({ token: 'temporary-token-123' }),
      });

      expect(response.status).toBe(201);
      expect(await response.json()).toEqual({
        card: {
          id: 'card-1',
          brand: 'Visa',
          last4: '4242',
          paymentMethodId: 'visa',
          paymentMethodType: null,
          securityCodeLength: 3,
        },
      });
    });

    expect(paymentMock.logger.info).toHaveBeenCalledWith(
      'Cartão tokenizado salvo',
      { requestId },
    );
  });

  it('logs the failing customer persistence stage without exposing the token', async () => {
    paymentMock.findUser.mockResolvedValueOnce({
      email: 'client@example.test',
      name: 'Client',
    });
    paymentMock.findCustomer.mockResolvedValueOnce(null);
    paymentMock.mercadoPagoRequest.mockResolvedValueOnce({
      id: 'mp-customer-1',
    });
    paymentMock.upsertCustomer.mockRejectedValueOnce(
      new Error('database unavailable'),
    );

    const requestId = '123e4567-e89b-42d3-a456-426614174000';
    await withApi(async (url) => {
      const response = await fetch(`${url}/cards`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-request-id': requestId,
        },
        body: JSON.stringify({ token: 'temporary-token-123' }),
      });
      expect(response.status).toBe(500);
    });

    expect(paymentMock.logger.error).toHaveBeenCalledWith(
      'Falha ao cadastrar cartão tokenizado',
      expect.objectContaining({
        requestId,
        stage: 'persisting_payment_customer',
        error: 'database unavailable',
      }),
    );
  });

  it('logs sanitized Mercado Pago diagnostics when saving a tokenized card fails', async () => {
    paymentMock.findUser.mockResolvedValueOnce({
      email: 'client@example.test',
      name: 'Client',
    });
    paymentMock.findCustomer.mockResolvedValueOnce({
      externalCustomerId: 'mp-customer-1',
    });
    paymentMock.mercadoPagoRequest
      .mockResolvedValueOnce([])
      .mockRejectedValueOnce(new MercadoPagoRequestError(
        400,
        'cc_rejected_bad_filled_security_code',
        'Invalid card token',
        [{ code: '2034', description: 'The card security code is invalid' }],
        'mp-request-123',
        ['cause', 'message'],
      ));

    const requestId = '123e4567-e89b-42d3-a456-426614174000';
    await withApi(async (url) => {
      const response = await fetch(`${url}/cards`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-request-id': requestId,
        },
        body: JSON.stringify({ token: 'sensitive-card-token' }),
      });
      const responseBody = await response.text();
      expect(response.status, responseBody).toBe(500);
    });

    expect(paymentMock.logger.error).toHaveBeenCalledWith(
      'Falha ao cadastrar cartão tokenizado',
      expect.objectContaining({
        requestId,
        stage: 'saving_tokenized_card',
        providerStatus: 400,
        providerCode: 'cc_rejected_bad_filled_security_code',
        providerMessage: 'Invalid card token',
        providerCauses: [{ code: '2034', description: 'The card security code is invalid' }],
        providerRequestId: 'mp-request-123',
        providerResponseKeys: ['cause', 'message'],
      }),
    );
    expect(JSON.stringify(paymentMock.logger.error.mock.calls)).not.toContain('sensitive-card-token');
  });

  it('explains when Mercado Pago does not offer the card payment method', async () => {
    paymentMock.findUser.mockResolvedValueOnce({
      email: 'client@example.test',
      name: 'Client',
    });
    paymentMock.findCustomer.mockResolvedValueOnce({
      externalCustomerId: 'mp-customer-1',
    });
    paymentMock.mercadoPagoRequest
      .mockResolvedValueOnce([])
      .mockRejectedValueOnce(new MercadoPagoRequestError(
        400,
        '132',
        'payment method not available for this card',
        [{ code: '132', description: 'payment method not available for this card' }],
      ));

    await withApi(async (url) => {
      const response = await fetch(`${url}/cards`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ token: 'temporary-token-123' }),
      });

      expect(response.status).toBe(422);
      expect(await response.json()).toEqual({
        code: 'CARD_NOT_AVAILABLE',
        error: 'O Mercado Pago não aceita este cartão para cadastro. Confira se a bandeira é compatível com sua conta ou tente outro cartão de crédito.',
      });
    });
  });

  it('deletes only a card found under the authenticated customer', async () => {
    paymentMock.findCustomer.mockResolvedValueOnce({ externalCustomerId: 'mp-customer-1' });
    paymentMock.mercadoPagoRequest
      .mockResolvedValueOnce([{ id: 'card-1' }])
      .mockResolvedValueOnce({ id: 'card-1' });

    await withApi(async (url) => {
      const response = await fetch(`${url}/cards/card-1`, { method: 'DELETE' });
      expect(response.status).toBe(204);
    });

    expect(paymentMock.mercadoPagoRequest).toHaveBeenLastCalledWith(
      'test-token',
      '/v1/customers/mp-customer-1/cards/card-1',
      { method: 'DELETE' },
    );
  });

  it('does not delete a card that is not owned by the authenticated customer', async () => {
    paymentMock.findCustomer.mockResolvedValueOnce({ externalCustomerId: 'mp-customer-1' });
    paymentMock.mercadoPagoRequest.mockResolvedValueOnce([{ id: 'another-card' }]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/cards/card-1`, { method: 'DELETE' });
      expect(response.status).toBe(404);
    });

    expect(paymentMock.mercadoPagoRequest).toHaveBeenCalledTimes(1);
  });
});
