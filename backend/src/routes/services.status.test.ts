import { afterEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
import type { AuthUser } from '../lib/auth';

const prismaMock = vi.hoisted(() => {
  const tx = {
    serviceRequest: { updateMany: vi.fn() },
    serviceOffer: { updateMany: vi.fn() },
  };
  return {
    tx,
    prisma: {
      serviceRequest: { findUnique: vi.fn() },
      serviceOffer: { findUnique: vi.fn() },
      provider: { findUnique: vi.fn() },
      $transaction: vi.fn(async (callback: (client: typeof tx) => Promise<unknown>) => callback(tx)),
    },
  };
});

vi.mock('../lib/prisma', () => ({ prisma: prismaMock.prisma }));
vi.mock('../lib/auth', () => ({
  requireAuth: (req: { auth?: AuthUser }, _res: unknown, next: () => void) => {
    req.auth = { userId: 'client-1', role: 'CLIENT' };
    next();
  },
  requireRole: (...roles: AuthUser['role'][]) =>
    (req: { auth?: AuthUser }, res: { status: (code: number) => { json: (body: unknown) => void } }, next: () => void) => {
      if (req.auth && roles.includes(req.auth.role)) next();
      else res.status(403).json({ error: 'Acesso negado' });
    },
}));
vi.mock('../lib/rateLimit', () => ({ userRateLimit: (_req: unknown, _res: unknown, next: () => void) => next() }));
vi.mock('../lib/geo', () => ({ findNearbyProviders: vi.fn(async () => []), haversineKm: vi.fn() }));
vi.mock('../lib/ws', () => ({ liveHub: { sendToService: vi.fn(), sendToUser: vi.fn() } }));
vi.mock('../lib/fcm', () => ({ sendPushToUser: vi.fn(async () => undefined) }));
vi.mock('../lib/audit', () => ({ writeAuditLog: vi.fn(async () => undefined) }));
vi.mock('../lib/logger', () => ({ default: { info: vi.fn(), warn: vi.fn(), error: vi.fn() } }));

import router from './services';

const service = {
  id: 'service-1',
  clientId: 'client-1',
  title: 'Viagem',
  category: 'carro',
  originAddress: 'Origem',
  originLat: -7.1,
  originLng: -48.2,
  destAddress: 'Destino',
  destLat: -7.2,
  destLng: -48.3,
  suggestedPrice: null,
  status: 'OFFERED',
  providerId: null,
  offers: [{ id: 'offer-1', status: 'PENDING', price: 10 }],
  negotiations: [],
  provider: null,
};

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json());
  app.use('/services', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    await run(`http://127.0.0.1:${(server.address() as AddressInfo).port}/services`);
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
  }
}

afterEach(() => vi.clearAllMocks());

describe('service cancellation', () => {
  it('declines pending offers in the same transaction as cancellation', async () => {
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(service)
      .mockResolvedValueOnce({ ...service, status: 'CANCELLED' });
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.tx.serviceOffer.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'CANCELLED', reason: 'Teste' }),
      });

      expect(response.status).toBe(200);
      const body = await response.json() as { status: string };
      expect(body.status).toBe('CANCELLED');
      expect(prismaMock.tx.serviceOffer.updateMany).toHaveBeenCalledWith({
        where: { serviceRequestId: 'service-1', status: 'PENDING' },
        data: expect.objectContaining({ status: 'DECLINED' }),
      });
    });
  });
});