import { afterEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';

const prismaMock = vi.hoisted(() => ({
  rideShareAccess: { findFirst: vi.fn() },
}));

vi.mock('../lib/prisma', () => ({ prisma: prismaMock }));

import router from './public_tracking';

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use('/public', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    await run(`http://127.0.0.1:${(server.address() as AddressInfo).port}/public`);
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) =>
      server.close((error) => (error ? reject(error) : resolve())),
    );
  }
}

afterEach(() => vi.clearAllMocks());

describe('public ride tracking', () => {
  const token = 'a'.repeat(64);

  it('rejects malformed and unknown links without exposing a ride ID lookup', async () => {
    prismaMock.rideShareAccess.findFirst.mockResolvedValueOnce(null);

    await withApi(async (url) => {
      const malformed = await fetch(`${url}/track/ride-1`);
      expect(malformed.status).toBe(404);
      const unknown = await fetch(`${url}/track/${token}`);
      expect(unknown.status).toBe(404);
    });
    expect(prismaMock.rideShareAccess.findFirst).toHaveBeenCalledTimes(1);
  });

  it.each(['COMPLETED', 'CANCELLED'])(
    'omits route and vehicle data after a %s ride',
    async (status) => {
      prismaMock.rideShareAccess.findFirst.mockResolvedValueOnce({
        serviceRequest: {
          id: 'ride-1',
          status,
          stops: [],
        },
      });

      await withApi(async (url) => {
        const response = await fetch(`${url}/track/${token}`);
        expect(response.status).toBe(200);
        expect(await response.json()).toEqual({
          id: 'ride-1',
          status,
          driver: null,
          stops: [],
        });
      });
    },
  );

  it('returns minimum live-trip data only for a valid, unexpired token', async () => {
    prismaMock.rideShareAccess.findFirst.mockResolvedValueOnce({
      serviceRequest: {
        id: 'ride-1',
        status: 'IN_PROGRESS',
        originAddress: 'Origin',
        originLat: 1,
        originLng: 2,
        destAddress: 'Destination',
        destLat: 3,
        destLng: 4,
        stops: [{
          address: 'Stop',
          lat: 2,
          lng: 3,
          completedAt: null,
        }],
        provider: {
          user: { name: 'Do not expose', avatarUrl: 'https://example.test/avatar' },
          vehicleModel: 'Vehicle',
          vehicleColor: 'Blue',
          vehiclePlate: 'ABC123',
          ratingAvg: 5,
          locations: { lat: 5, lng: 6, heading: 7 },
        },
      },
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/track/${token}`);
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        id: 'ride-1',
        originAddress: 'Origin',
        originLat: 1,
        originLng: 2,
        destAddress: 'Destination',
        destLat: 3,
        destLng: 4,
        status: 'IN_PROGRESS',
        stops: [{ address: 'Stop', lat: 2, lng: 3, completed: false }],
        driver: {
          vehicleModel: 'Vehicle',
          vehicleColor: 'Blue',
          vehiclePlate: 'ABC123',
          currentLat: 5,
          currentLng: 6,
          heading: 7,
        },
      });
    });
    expect(prismaMock.rideShareAccess.findFirst).toHaveBeenCalledWith(
      expect.objectContaining({
        where: expect.objectContaining({
          tokenHash: expect.any(String),
          revokedAt: null,
          expiresAt: { gt: expect.any(Date) },
        }),
      }),
    );
  });
});
