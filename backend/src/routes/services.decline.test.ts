import { afterEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
import type { AuthUser } from '../lib/auth';

const prismaMock = vi.hoisted(() => {
  const tx = {
    serviceOffer: {
      updateMany: vi.fn(),
      update: vi.fn(),
      count: vi.fn(),
    },
    serviceRequest: {
      updateMany: vi.fn(),
      count: vi.fn(),
    },
    auditLog: { create: vi.fn() },
  };
  return {
    tx,
    prisma: {
      serviceOffer: {
        findUnique: vi.fn(),
        findMany: vi.fn(async () => []),
        count: vi.fn(),
      },
      serviceRequest: {
        findUnique: vi.fn(),
      },
      provider: { findUnique: vi.fn() },
      $transaction: vi.fn(async (callback: (client: typeof tx) => Promise<unknown>) => callback(tx)),
    },
  };
});

vi.mock('../lib/prisma', () => ({ prisma: prismaMock.prisma }));
vi.mock('../lib/auth', () => ({
  requireAuth: (req: { auth?: AuthUser }, _res: unknown, next: () => void) => {
    req.auth = { userId: 'provider-1', role: 'PROVIDER' };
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

const offer = {
  id: 'offer-1',
  providerId: 'provider-1',
  serviceRequestId: 'service-1',
  status: 'PENDING',
  serviceRequest: {
    id: 'service-1',
    clientId: 'client-1',
    status: 'OFFERED',
    paymentMethod: 'CASH',
    paymentStatus: 'AUTHORIZED',
  },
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

describe('provider offer decline', () => {
  it('rejects a provider that does not own the offer', async () => {
    prismaMock.prisma.serviceOffer.findUnique.mockResolvedValueOnce({
      ...offer,
      providerId: 'provider-2',
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/offers/${offer.id}/decline`, { method: 'POST' });
      expect(response.status).toBe(403);
      expect(prismaMock.tx.serviceOffer.updateMany).not.toHaveBeenCalled();
    });
  });

  it('atomically declines its pending offer and reopens the request when it is the last one', async () => {
    prismaMock.prisma.serviceOffer.findUnique.mockResolvedValueOnce(offer);
    prismaMock.tx.serviceOffer.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.tx.serviceOffer.count.mockResolvedValueOnce(0);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.prisma.serviceOffer.count.mockResolvedValueOnce(0);
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      id: 'service-1',
      status: 'PENDING',
      originLat: 0,
      originLng: 0,
      category: 'carro',
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/offers/${offer.id}/decline`, { method: 'POST' });
      expect(response.status).toBe(200);
      expect(prismaMock.tx.serviceOffer.updateMany).toHaveBeenCalledWith(expect.objectContaining({
        where: { id: offer.id, providerId: 'provider-1', status: 'PENDING' },
      }));
      expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith({
        where: { id: 'service-1', status: 'OFFERED' },
        data: { status: 'PENDING' },
      });
        expect(prismaMock.tx.auditLog.create).toHaveBeenCalledWith({
          data: expect.objectContaining({
            action: 'RIDE_OFFER_DECLINED',
            entityId: 'offer-1',
            metadata: expect.objectContaining({ serviceRequestId: 'service-1' }),
          }),
        });
    });
  });
});

describe('provider offer acceptance', () => {
  it('allows a provider to accept a cash ride before payment is collected', async () => {
    prismaMock.prisma.serviceOffer.findUnique.mockResolvedValueOnce({
      ...offer,
      serviceRequest: { ...offer.serviceRequest, paymentStatus: 'PENDING' },
    } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      id: 'provider-record-1',
      locations: { lat: -7.1, lng: -48.2 },
    } as never);
    prismaMock.tx.serviceRequest.count.mockResolvedValueOnce(0);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.tx.serviceOffer.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.tx.serviceOffer.update.mockResolvedValueOnce({} as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/offers/${offer.id}/accept-provider`, {
        method: 'POST',
      });

      expect(response.status).toBe(200);
      expect(prismaMock.prisma.provider.findUnique).toHaveBeenCalled();
      expect(prismaMock.tx.serviceRequest.count).toHaveBeenCalled();
    });
  });

  it('allows a provider to accept a card ride after payment authorization', async () => {
    prismaMock.prisma.serviceOffer.findUnique.mockResolvedValueOnce({
      ...offer,
      serviceRequest: {
        ...offer.serviceRequest,
        paymentMethod: 'CARD',
        paymentStatus: 'AUTHORIZED',
      },
    } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      id: 'provider-record-1',
      locations: { lat: -7.1, lng: -48.2 },
    } as never);
    prismaMock.tx.serviceRequest.count.mockResolvedValueOnce(0);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.tx.serviceOffer.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.tx.serviceOffer.update.mockResolvedValueOnce({} as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/offers/${offer.id}/accept-provider`, {
        method: 'POST',
      });

      expect(response.status).toBe(200);
      expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
        expect.objectContaining({
          data: expect.objectContaining({ status: 'ACCEPTED' }),
        }),
      );
    });
  });

  it('does not allow accepting a card ride before payment authorization', async () => {
    prismaMock.prisma.serviceOffer.findUnique.mockResolvedValueOnce({
      ...offer,
      serviceRequest: {
        ...offer.serviceRequest,
        paymentMethod: 'CARD',
        paymentStatus: 'PENDING',
      },
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/offers/${offer.id}/accept-provider`, {
        method: 'POST',
      });

      expect(response.status).toBe(410);
      expect(prismaMock.prisma.provider.findUnique).not.toHaveBeenCalled();
    });
  });

  it('writes the acceptance audit in the same transaction as the claim', async () => {
    prismaMock.prisma.serviceOffer.findUnique.mockResolvedValueOnce(offer as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      id: 'provider-record-1',
      locations: { lat: -7.1, lng: -48.2 },
    } as never);
    prismaMock.tx.serviceRequest.count.mockResolvedValueOnce(0);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.tx.serviceOffer.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/offers/${offer.id}/accept-provider`, {
        method: 'POST',
      });

      expect(response.status).toBe(200);
      expect(prismaMock.tx.auditLog.create).toHaveBeenCalledWith({
        data: expect.objectContaining({
          action: 'RIDE_ACCEPTED_BY_PROVIDER',
          entityId: 'service-1',
          metadata: expect.objectContaining({
            offerId: 'offer-1',
            providerId: 'provider-record-1',
          }),
        }),
      });
    });
  });
});
