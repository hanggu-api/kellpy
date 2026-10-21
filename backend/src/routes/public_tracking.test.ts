import { afterEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';

const prismaMock = vi.hoisted(() => ({
  serviceRequest: { findUnique: vi.fn() },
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
  it.each(['COMPLETED', 'CANCELLED'])(
    'omits passenger, route, and driver details for %s rides',
    async (status) => {
      prismaMock.serviceRequest.findUnique.mockResolvedValueOnce({
        id: 'ride-1',
        status,
        client: { name: 'Passenger Name' },
        originAddress: 'Private origin',
        originLat: 1,
        originLng: 2,
        destAddress: 'Private destination',
        destLat: 3,
        destLng: 4,
        provider: {
          user: { name: 'Driver Name', avatarUrl: 'https://example.test/avatar' },
          vehicleModel: 'Private vehicle',
          vehicleColor: 'Private color',
          vehiclePlate: 'PRIVATE',
          ratingAvg: 5,
          locations: { lat: 5, lng: 6, heading: 7 },
        },
      });

      await withApi(async (url) => {
        const response = await fetch(`${url}/track/ride-1`);
        expect(response.status).toBe(200);
        expect(await response.json()).toEqual({
          id: 'ride-1',
          status,
          driver: null,
        });
      });
    },
  );

  it('continues returning active ride details for shared tracking', async () => {
    prismaMock.serviceRequest.findUnique.mockResolvedValueOnce({
      id: 'ride-1',
      status: 'IN_PROGRESS',
      client: { name: 'Passenger Name' },
      originAddress: 'Origin',
      originLat: 1,
      originLng: 2,
      destAddress: 'Destination',
      destLat: 3,
      destLng: 4,
      provider: {
        user: { name: 'Driver Name', avatarUrl: null },
        vehicleModel: 'Vehicle',
        vehicleColor: 'Blue',
        vehiclePlate: 'ABC123',
        ratingAvg: 5,
        locations: { lat: 5, lng: 6, heading: 7 },
      },
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/track/ride-1`);
      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        id: 'ride-1',
        passengerName: 'Passenger Name',
        originAddress: 'Origin',
        destAddress: 'Destination',
        status: 'IN_PROGRESS',
        driver: {
          name: 'Driver Name',
          vehiclePlate: 'ABC123',
          currentLat: 5,
          currentLng: 6,
        },
      });
    });
  });
});
