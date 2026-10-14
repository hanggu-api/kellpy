import { afterEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';

const adminMock = vi.hoisted(() => ({
  serviceRequest: {
    findUnique: vi.fn(),
    deleteMany: vi.fn(),
  },
  serviceOffer: { findMany: vi.fn() },
  notification: { deleteMany: vi.fn() },
  auditLog: { findMany: vi.fn(), deleteMany: vi.fn() },
  review: { aggregate: vi.fn() },
  provider: { findUnique: vi.fn(), update: vi.fn() },
  demoPayout: { findMany: vi.fn() },
  mercadoPagoPixPrepayment: { findMany: vi.fn(), updateMany: vi.fn() },
  user: { update: vi.fn() },
  $transaction: vi.fn(),
}));

vi.mock('../lib/prisma', () => ({ prisma: adminMock }));
vi.mock('../lib/auth', () => ({
  requireAuth: (req: { auth?: { userId: string; role: string } }, _res: unknown, next: () => void) => {
    req.auth = { userId: 'operator-1', role: 'ADMIN' };
    next();
  },
  requireRole: (...roles: string[]) =>
    (req: { auth?: { role: string } }, res: { status: (code: number) => { json: (body: unknown) => void } }, next: () => void) => {
      if (req.auth && roles.includes(req.auth.role)) next();
      else res.status(403).json({ error: 'Acesso negado' });
    },
}));
vi.mock('../lib/rateLimit', () => ({ userRateLimit: (_req: unknown, _res: unknown, next: () => void) => next() }));
vi.mock('../lib/audit', () => ({ writeAuditLog: vi.fn() }));
vi.mock('../lib/awsVerification', () => ({
  createVerificationAssetDownloadUrl: vi.fn(),
  verifyVerificationAsset: vi.fn(),
}));

import adminRouter from './admin';

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json());
  app.use('/admin', adminRouter);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    await run(`http://127.0.0.1:${(server.address() as AddressInfo).port}/admin`);
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
  }
}

afterEach(() => vi.clearAllMocks());

describe('admin simulated payout history', () => {
  it('returns explicitly labeled demo payouts for a provider', async () => {
    const createdAt = new Date('2026-10-08T18:01:00.000Z');
    adminMock.provider.findUnique.mockResolvedValueOnce({ id: 'provider-1' });
    adminMock.demoPayout.findMany.mockResolvedValueOnce([
      {
        id: 'demo-payout-1',
        amountCents: 12500,
        currency: 'brl',
        createdAt,
      },
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/providers/provider-1/demo-payouts`);

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        data: [
          {
            id: 'demo-payout-1',
            amountCents: 12500,
            currency: 'brl',
            createdAt: createdAt.toISOString(),
            simulated: true,
            label: 'Repasse simulado — sem movimentação financeira',
          },
        ],
      });
    });
    expect(adminMock.demoPayout.findMany).toHaveBeenCalledWith({
      where: { providerId: 'provider-1' },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
      take: 100,
      select: { id: true, amountCents: true, currency: true, createdAt: true },
    });
  });
});

describe('admin Mercado Pago Pix settlements', () => {
  it('lists the pending manual settlements with ride and party details', async () => {
    const createdAt = new Date('2026-10-08T18:01:00.000Z');
    adminMock.mercadoPagoPixPrepayment.findMany.mockResolvedValueOnce([{
      id: 'pix-prepayment-1',
      amount: '0.50',
      currency: 'brl',
      createdAt,
      paidAt: createdAt,
      serviceRequest: {
        id: 'ride-1',
        status: 'COMPLETED',
        originAddress: 'Origem',
        destAddress: 'Destino',
      },
      provider: { id: 'provider-1', user: { name: 'Motorista', email: 'driver@example.test' } },
      client: { name: 'Passageiro', email: 'client@example.test' },
    }]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/mercadopago/pix-settlements`);

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        data: [{
          id: 'pix-prepayment-1',
          amount: 0.5,
          currency: 'brl',
          createdAt: createdAt.toISOString(),
          paidAt: createdAt.toISOString(),
          serviceRequest: {
            id: 'ride-1',
            status: 'COMPLETED',
            originAddress: 'Origem',
            destAddress: 'Destino',
          },
          provider: { id: 'provider-1', user: { name: 'Motorista', email: 'driver@example.test' } },
          client: { name: 'Passageiro', email: 'client@example.test' },
        }],
        label: 'Repasse manual ao motorista; nenhuma transferência foi iniciada pela API.',
      });
    });
    expect(adminMock.mercadoPagoPixPrepayment.findMany).toHaveBeenCalledWith(expect.objectContaining({
      where: { status: 'SETTLEMENT_DUE' },
      take: 100,
    }));
  });

  it('records a manual settlement reference exactly once', async () => {
    adminMock.mercadoPagoPixPrepayment.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/mercadopago/pix-settlements/pix-prepayment-1/settle`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ reference: 'TED-2026-1008' }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        id: 'pix-prepayment-1',
        status: 'SETTLED_MANUAL',
        reference: 'TED-2026-1008',
      });
    });
    expect(adminMock.mercadoPagoPixPrepayment.updateMany).toHaveBeenCalledWith(expect.objectContaining({
      where: { id: 'pix-prepayment-1', status: 'SETTLEMENT_DUE' },
      data: expect.objectContaining({
        status: 'SETTLED_MANUAL',
        settlementReference: 'TED-2026-1008',
        settlementActorId: 'operator-1',
      }),
    }));
  });
});

describe('admin service deletion', () => {
  it('permanently removes the ride references and refreshes the provider rating atomically', async () => {
    adminMock.serviceRequest.findUnique.mockResolvedValueOnce({
      id: 'ride-1',
      clientId: 'client-1',
      providerId: 'provider-1',
    });
    adminMock.serviceOffer.findMany.mockResolvedValueOnce([{ id: 'offer-1' }]);
    adminMock.serviceRequest.deleteMany.mockResolvedValueOnce({ count: 1 });
    adminMock.notification.deleteMany.mockResolvedValueOnce({ count: 2 });
    adminMock.auditLog.deleteMany.mockResolvedValueOnce({ count: 3 });
    adminMock.review.aggregate.mockResolvedValueOnce({ _avg: { rating: 4.55 }, _count: { _all: 2 } });
    adminMock.provider.update.mockResolvedValueOnce({});
    adminMock.user.update.mockResolvedValueOnce({});
    adminMock.$transaction.mockImplementation(
      async (callback: (tx: typeof adminMock) => Promise<boolean>) => callback(adminMock),
    );

    await withApi(async (url) => {
      const response = await fetch(`${url}/services/ride-1`, { method: 'DELETE' });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ deleted: true });
    });

    expect(adminMock.notification.deleteMany).toHaveBeenCalledWith({ where: { serviceId: 'ride-1' } });
    expect(adminMock.auditLog.deleteMany).toHaveBeenCalledWith({
      where: {
        OR: [
          { entityType: 'ServiceRequest', entityId: 'ride-1' },
          { entityType: 'ServiceOffer', entityId: { in: ['offer-1'] } },
        ],
      },
    });
    expect(adminMock.user.update).toHaveBeenCalledWith({
      where: { id: 'client-1' },
      data: { pendingCancellationFee: 0, pendingCardFareBalance: 0 },
    });
    expect(adminMock.provider.update).toHaveBeenCalledWith({
      where: { id: 'provider-1' },
      data: { ratingAvg: 4.6, ratingCount: 2 },
    });
  });

  it('returns 404 without deleting related records when the ride does not exist', async () => {
    adminMock.serviceRequest.findUnique.mockResolvedValueOnce(null);
    adminMock.$transaction.mockImplementation(
      async (callback: (tx: typeof adminMock) => Promise<boolean>) => callback(adminMock),
    );

    await withApi(async (url) => {
      const response = await fetch(`${url}/services/missing-ride`, { method: 'DELETE' });

      expect(response.status).toBe(404);
      expect(await response.json()).toEqual({ error: 'Viagem não encontrada' });
    });

    expect(adminMock.serviceRequest.deleteMany).not.toHaveBeenCalled();
    expect(adminMock.notification.deleteMany).not.toHaveBeenCalled();
    expect(adminMock.auditLog.deleteMany).not.toHaveBeenCalled();
  });
});
