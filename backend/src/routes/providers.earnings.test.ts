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
          rideLocations: [
            { lat: 0, lng: 0, capturedAt: new Date('2026-09-30T08:00:00.000Z') },
            { lat: 0, lng: 0.01, capturedAt: new Date('2026-09-30T08:30:00.000Z') },
            { lat: 0, lng: 0.02, capturedAt: new Date('2026-09-30T09:00:00.000Z') },
          ],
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
          rideLocations: [],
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
        todayReceived: 15.25,
        todayCompletedTrips: 2,
        todayTrackedTrips: 1,
        todayWorkedSeconds: 3600,
        todayDistanceKm: 2.22,
        method: 'CASH',
      });
      expect(prismaMock.serviceOffer.findMany).toHaveBeenCalledWith(
        expect.objectContaining({
          select: expect.objectContaining({
            serviceRequest: expect.objectContaining({
              select: expect.objectContaining({
                rideLocations: expect.objectContaining({
                  where: {
                    role: 'PROVIDER',
                    capturedAt: { gte: new Date('2026-09-30T00:00:00.000Z') },
                  },
                }),
              }),
            }),
          }),
        }),
      );
    });
  });

  it('does not load GPS histories when daily metrics are not requested', async () => {
    prismaMock.serviceOffer.findMany.mockResolvedValueOnce([
      {
        id: 'offer-paid',
        price: 15.25,
        serviceRequest: {
          acceptedOfferId: 'offer-paid',
          paymentStatus: 'PAID',
          updatedAt: new Date('2026-09-30T12:00:00.000Z'),
          finalAmount: 15.25,
        },
      },
    ] as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/earnings`);
      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        received: 15.25,
        todayReceived: 0,
        todayCompletedTrips: 0,
        todayTrackedTrips: 0,
        todayWorkedSeconds: 0,
        todayDistanceKm: 0,
      });
    });

    expect(prismaMock.serviceOffer.findMany).toHaveBeenCalledWith(
      expect.objectContaining({
        select: expect.objectContaining({
          serviceRequest: expect.objectContaining({
            select: expect.objectContaining({ rideLocations: false }),
          }),
        }),
      }),
    );
  });
});