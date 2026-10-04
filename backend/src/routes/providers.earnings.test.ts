import { afterEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';

const prismaMock = vi.hoisted(() => ({
  serviceOffer: { findMany: vi.fn() },
}));

vi.mock('../lib/prisma', () => ({ prisma: prismaMock }));
vi.mock('../lib/auth', () => ({
  requireAuth: (req: { auth?: unknown }, _res: unknown, next: () => void) => {
    req.auth = { userId: 'provider-user-1', role: 'PROVIDER' };
    next();
  },
  requireRole: (..._roles: unknown[]) => (_req: unknown, _res: unknown, next: () => void) => next(),
}));
vi.mock('../lib/rateLimit', () => ({
  userRateLimit: (_req: unknown, _res: unknown, next: () => void) => next(),
}));
vi.mock('../lib/fcm', () => ({ sendPushToUser: vi.fn(async () => undefined) }));
vi.mock('../lib/ws', () => ({ liveHub: { sendToService: vi.fn(), sendToUser: vi.fn(), broadcastToProviders: vi.fn() } }));
vi.mock('../lib/logger', () => ({ default: { info: vi.fn(), warn: vi.fn(), error: vi.fn() } }));

import router from './providers';

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use('/providers', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    await run(`http://127.0.0.1:${(server.address() as AddressInfo).port}/providers`);
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
  }
}

afterEach(() => vi.clearAllMocks());

describe('provider earnings', () => {
  it('uses each completed ride final amount for paid, pending, and net totals', async () => {
    prismaMock.serviceOffer.findMany.mockResolvedValueOnce([
      {
        id: 'offer-paid',
        price: 12,
        serviceRequest: {
          acceptedOfferId: 'offer-paid',
          paymentStatus: 'PAID',
          updatedAt: new Date('2026-09-30T12:00:00.000Z'),
          finalAmount: 15.25,
        },
      },
      {
        id: 'offer-pending',
        price: 18,
        serviceRequest: {
          acceptedOfferId: 'offer-pending',
          paymentStatus: 'PENDING',
          updatedAt: new Date('2026-09-30T12:00:00.000Z'),
          finalAmount: 20,
        },
      },
    ] as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/earnings?dayStart=2026-09-30T00:00:00.000Z`);
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        received: 15.25,
        pending: 20,
        completedTrips: 2,
        todayNet: 34.37,
        method: 'CASH',
      });
    });
  });
});