import { describe, expect, it, vi } from 'vitest';

vi.mock(
  'cloudflare:workers',
  () => ({
    DurableObject: class {
      ctx: unknown;
      env: unknown;

      constructor(ctx: unknown, env: unknown) {
        this.ctx = ctx;
        this.env = env;
      }
    },
  }),
  { virtual: true },
);

import { RideRoom } from './rideRoom';

function createRoom(status: string) {
  const stored = new Map<string, unknown>();
  const writes: string[] = [];
  const ctx = {
    storage: {
      get: async <T>(key: string) => stored.get(key) as T | undefined,
      put: async (key: string, value: unknown) => {
        stored.set(key, value);
      },
      delete: async (key: string) => stored.delete(key),
    },
    getWebSockets: () => [],
    acceptWebSocket: vi.fn(),
  };
  const env = {
    DB: {
      prepare(sql: string) {
        const statement = {
          bind() {
            return statement;
          },
          async first() {
            return { status };
          },
          async run() {
            writes.push(sql);
            return { meta: { changes: 1 } };
          },
        };
        return statement;
      },
    },
    JWT_SECRET: 'test-secret',
    SELF: { fetch: vi.fn() },
  };

  return {
    room: new RideRoom(
      ctx as unknown as DurableObjectState,
      env as unknown as ConstructorParameters<typeof RideRoom>[1],
    ),
    stored,
    writes,
  };
}

function locationRequest() {
  return new Request('https://ride-room/location', {
    method: 'POST',
    body: JSON.stringify({
      scopeType: 'RIDE',
      trackingId: 'ride-1',
      role: 'PROVIDER',
      userId: 'driver-1',
      streamId: 'driver-stream',
      sequence: 1,
      capturedAt: new Date().toISOString(),
      lat: -5.51,
      lng: -47.45,
      accuracyM: 8,
    }),
  });
}

describe('RideRoom arrival location freeze', () => {
  it('ignores provider GPS after arrival without changing the saved point', async () => {
    const { room, stored, writes } = createRoom('ARRIVED');

    const response = await room.fetch(locationRequest());

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      accepted: false,
      frozen: true,
      reason: 'arrival_location_frozen',
    });
    expect(stored.size).toBe(0);
    expect(writes).toEqual([]);
  });

  it('continues accepting provider GPS while the ride is moving', async () => {
    const { room, stored } = createRoom('IN_PROGRESS');

    const response = await room.fetch(locationRequest());

    expect(response.status).toBe(200);
    const result = await response.json() as { accepted: boolean };
    expect(result).toMatchObject({ accepted: true });
    expect(result).not.toHaveProperty('frozen');
    expect(stored.get('location:PROVIDER')).toMatchObject({
      trackingId: 'ride-1',
      lat: -5.51,
      lng: -47.45,
    });
  });
});
