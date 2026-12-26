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
    'expires the share link after a %s ride',
    async (status) => {
      prismaMock.rideShareAccess.findFirst.mockResolvedValueOnce({
        serviceRequest: {
          status,
          stops: [],
        },
      });

      await withApi(async (url) => {
        const response = await fetch(`${url}/track/${token}`);
        expect(response.status).toBe(404);
        expect(await response.json()).toEqual({
          error: 'Link de acompanhamento inválido ou expirado.',
        });
        expect(response.headers.get('cache-control')).toBe('no-store, private');
        expect(response.headers.get('x-robots-tag')).toBe('noindex, nofollow');
      });
    },
  );

  it('returns only selected live-trip data for a valid, unexpired token', async () => {
    prismaMock.rideShareAccess.findFirst.mockResolvedValueOnce({
      serviceRequest: {
        status: 'IN_PROGRESS',
        originLat: 1,
        originLng: 2,
        destLat: 3,
        destLng: 4,
        stops: [{
          lat: 2,
          lng: 3,
          completedAt: null,
        }],
        provider: {
          locations: {
            lat: 5,
            lng: 6,
            heading: 7,
          },
        },
      },
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/track/${token}`);
      expect(response.status).toBe(200);
      expect(response.headers.get('cache-control')).toBe('no-store, private');
      expect(response.headers.get('referrer-policy')).toBe('no-referrer');
      expect(response.headers.get('x-robots-tag')).toBe('noindex, nofollow');
      const body = await response.json() as Record<string, unknown>;
      expect(body).toEqual({
        originLat: 1,
        originLng: 2,
        destLat: 3,
        destLng: 4,
        status: 'IN_PROGRESS',
        stops: [{ lat: 2, lng: 3, completed: false }],
        currentLocation: {
          lat: 5,
          lng: 6,
          heading: 7,
        },
      });
      expect(body).not.toHaveProperty('id');
      expect(body).not.toHaveProperty('originAddress');
      expect(body).not.toHaveProperty('destAddress');
      expect(body).not.toHaveProperty('driver');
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
