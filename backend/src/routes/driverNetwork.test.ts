import { afterEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
import type { AuthUser } from '../lib/auth';

const mocks = vi.hoisted(() => ({
  providerFindUnique: vi.fn(),
  providerFindFirst: vi.fn(),
  providerFindMany: vi.fn(),
  queryRaw: vi.fn(),
  referralClickUpsert: vi.fn(),
  connectionFindFirst: vi.fn(),
  connectionFindMany: vi.fn(),
  connectionUpdateMany: vi.fn(),
  createRideNotification: vi.fn(async () => undefined),
  sendToUser: vi.fn(),
}));

vi.mock('../lib/prisma', () => ({
  prisma: {
    $queryRaw: mocks.queryRaw,
    provider: {
      findUnique: mocks.providerFindUnique,
      findFirst: mocks.providerFindFirst,
      findMany: mocks.providerFindMany,
    },
    driverReferralClick: { upsert: mocks.referralClickUpsert },
    driverNetworkConnection: {
      findFirst: mocks.connectionFindFirst,
      findMany: mocks.connectionFindMany,
      updateMany: mocks.connectionUpdateMany,
    },
  },
}));
vi.mock('../lib/auth', () => ({
  requireAuth: (req: { auth?: AuthUser }, _res: unknown, next: () => void) => {
    req.auth = { userId: 'user-recipient', role: 'PROVIDER' };
    next();
  },
  requireRole: (...roles: AuthUser['role'][]) =>
    (req: { auth?: AuthUser }, res: { status: (code: number) => { json: (body: unknown) => void } }, next: () => void) => {
      if (req.auth && roles.includes(req.auth.role)) next();
      else res.status(403).json({ error: 'Acesso negado' });
    },
}));
vi.mock('../lib/rateLimit', () => ({ userRateLimit: (_req: unknown, _res: unknown, next: () => void) => next() }));
vi.mock('../lib/asyncHandler', () => ({
  asyncHandler: (handler: (req: unknown, res: unknown, next: unknown) => Promise<void>) =>
    (req: unknown, res: unknown, next: (error?: unknown) => void) =>
      Promise.resolve(handler(req, res, next)).catch(next),
}));
vi.mock('../lib/notifications', () => ({
  createRideNotification: mocks.createRideNotification,
}));
vi.mock('../lib/ws', () => ({
  liveHub: { sendToUser: mocks.sendToUser },
}));
vi.mock('../lib/logger', () => ({
  default: { warn: vi.fn(), info: vi.fn(), error: vi.fn() },
}));

import router from './driverNetwork';

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json());
  app.use('/driver-network', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    await run(`http://127.0.0.1:${(server.address() as AddressInfo).port}/driver-network`);
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) =>
      server.close((error) => error ? reject(error) : resolve()),
    );
  }
}

afterEach(() => {
  vi.resetAllMocks();
});

describe('driver network invitations', () => {
  it('returns activity metrics in driver search results', async () => {
    const registeredAt = new Date('2024-01-02T03:04:05.000Z');
    mocks.providerFindUnique.mockResolvedValueOnce({
      id: 'provider-current',
      userId: 'user-recipient',
    });
    mocks.providerFindMany.mockResolvedValueOnce([{
      id: 'provider-result',
      vehicleType: 'carro',
      vehicleModel: 'Polo',
      ratingAvg: 4.8,
      ratingCount: 12,
      bio: null,
      user: {
        id: 'user-result',
        name: 'Motorista',
        avatarUrl: null,
        createdAt: registeredAt,
      },
    }]);
    mocks.queryRaw.mockImplementation((query: { sql: string }) =>
      Promise.resolve(
        query.sql.includes('MIN(TRIM')
          ? [{
              providerId: 'provider-result',
              city: 'Imperatriz',
              tripCount: 23n,
              latestTripAt: new Date('2024-05-01T00:00:00.000Z'),
            }]
          : [{ providerId: 'provider-result', passengerCount: 8n }],
      ),
    );

    await withApi(async (url) => {
      const response = await fetch(`${url}/drivers/search?q=Motorista`);
      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject([{
        completedTrips: 23,
        passengerCount: 8,
        registeredAt: registeredAt.toISOString(),
        operatingCity: 'Imperatriz',
      }]);
    });
    expect(mocks.queryRaw).toHaveBeenCalledTimes(2);
  });

  it('includes activity metrics on incoming invitations', async () => {
    const registeredAt = new Date('2024-01-02T03:04:05.000Z');
    mocks.providerFindUnique.mockResolvedValueOnce({
      id: 'provider-current',
      userId: 'user-recipient',
    });
    mocks.connectionFindMany.mockResolvedValueOnce([{
      id: 'connection-1',
      status: 'PENDING',
      firstProviderId: 'provider-sender',
      secondProviderId: 'provider-current',
      requestedByProviderId: 'provider-sender',
      createdAt: new Date('2024-02-01T00:00:00.000Z'),
      firstProvider: {
        id: 'provider-sender',
        vehicleType: 'carro',
        vehicleModel: 'Polo',
        ratingAvg: 4.8,
        ratingCount: 12,
        bio: null,
        user: {
          id: 'user-sender',
          name: 'Motorista',
          avatarUrl: null,
          createdAt: registeredAt,
        },
      },
      secondProvider: {
        id: 'provider-current',
        vehicleType: 'carro',
        vehicleModel: 'Polo',
        ratingAvg: 4.8,
        ratingCount: 12,
        bio: null,
        user: {
          id: 'user-recipient',
          name: 'Destinatário',
          avatarUrl: null,
          createdAt: registeredAt,
        },
      },
    }]);
    mocks.queryRaw.mockImplementation((query: { sql: string }) =>
      Promise.resolve(
        query.sql.includes('MIN(TRIM')
          ? [{
              providerId: 'provider-sender',
              city: 'Imperatriz',
              tripCount: 23n,
              latestTripAt: new Date('2024-05-01T00:00:00.000Z'),
            }]
          : [{ providerId: 'provider-sender', passengerCount: 8n }],
      ),
    );

    await withApi(async (url) => {
      const response = await fetch(`${url}/connections`);
      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        incoming: [{
          counterpart: {
            completedTrips: 23,
            passengerCount: 8,
            registeredAt: registeredAt.toISOString(),
            operatingCity: 'Imperatriz',
          },
        }],
      });
    });
    expect(mocks.queryRaw).toHaveBeenCalledTimes(2);
  });

  it('records an anonymized unique referral click without requiring authentication', async () => {
    mocks.providerFindFirst.mockResolvedValueOnce({ id: 'provider-referrer' });
    mocks.referralClickUpsert.mockResolvedValueOnce({});

    await withApi(async (url) => {
      const response = await fetch(`${url}/referrals/abc123/click`, {
        method: 'POST',
        headers: { 'user-agent': 'test-browser' },
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ ok: true });
    });

    const upsert = mocks.referralClickUpsert.mock.calls[0][0];
    expect(upsert.where.providerId_visitorKey.providerId).toBe('provider-referrer');
    expect(upsert.where.providerId_visitorKey.visitorKey).toMatch(/^[a-f0-9]{64}$/);
    expect(upsert.where.providerId_visitorKey.visitorKey).not.toContain('test-browser');
  });

  it('allows the second canonical provider to accept an incoming invitation', async () => {
    mocks.providerFindUnique.mockResolvedValueOnce({
      id: 'provider-z',
      userId: 'user-recipient',
    });
    mocks.connectionFindFirst.mockResolvedValueOnce({
      id: 'connection-1',
      status: 'PENDING',
      firstProviderId: 'provider-a',
      secondProviderId: 'provider-z',
      requestedByProvider: { userId: 'user-sender' },
    });
    mocks.connectionUpdateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/connections/connection-1/respond`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ accept: true }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        id: 'connection-1',
        status: 'ACTIVE',
      });
    });

    const where = mocks.connectionFindFirst.mock.calls[0][0].where;
    expect(where.OR).toEqual([
      { firstProviderId: 'provider-z' },
      { secondProviderId: 'provider-z' },
    ]);
    expect(mocks.connectionUpdateMany).toHaveBeenCalledOnce();
    expect(mocks.createRideNotification).toHaveBeenCalledOnce();
  });
});
