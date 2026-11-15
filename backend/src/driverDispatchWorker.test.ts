import { describe, expect, it, vi } from 'vitest';
import type { D1Database } from '@cloudflare/workers-types';
import {
  dispatchRideToDrivers,
  type DriverNotification,
} from './driverDispatchWorker';

const favoriteId = 'favorite-provider';
const networkId = 'network-provider';
const nearbyId = 'nearby-provider';

const ride = {
  id: 'ride-1',
  clientId: 'client-1',
  clientName: 'Passageiro',
  title: 'Corrida',
  category: 'carro',
  originAddress: 'Origem',
  originLat: -5.53,
  originLng: -47.47,
  destAddress: 'Destino',
  destLat: -5.55,
  destLng: -47.49,
  routeDistanceM: 3400,
  suggestedPrice: 20,
  finalAmount: 20,
  preferredProviderId: favoriteId,
  status: 'PENDING',
  providerId: null,
  expiresAt: new Date(Date.now() + 15 * 60_000).toISOString(),
};

function candidate(id: string, overrides: Record<string, unknown> = {}) {
  return {
    id,
    userId: `${id}-user`,
    name: id,
    vehicleType: 'carro',
    vehicleModel: 'Sedan',
    vehicleColor: 'Preto',
    lat: -5.54,
    lng: -47.47,
    serviceAreaRadiusKm: 20,
    updatedAt: new Date().toISOString(),
    ...overrides,
  };
}

function createEnv(options: {
  currentRide?: Record<string, unknown>;
  candidates?: Array<Record<string, unknown>>;
  previousProviderIds?: string[];
  connectedProviderIds?: string[];
  favoriteUserId?: string;
} = {}) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const offers: Array<Record<string, unknown>> = [];
  const events: Array<Record<string, unknown>> = [];
  const currentRide = { ...ride, ...options.currentRide };
  const candidates = options.candidates ?? [
    candidate(favoriteId),
    candidate(networkId),
    candidate(nearbyId),
  ];
  const alreadyOffered = new Set(options.previousProviderIds ?? []);
  const connected = new Set(options.connectedProviderIds ?? [networkId]);
  const DB = {
    prepare(sql: string) {
      const statement = {
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          statements.push({ sql, values: statement.values });
          if (sql.includes('FROM "ServiceRequest" sr')) return currentRide;
          if (sql.includes('FROM "ServiceOffer"') && sql.includes('"expiresAt">?')) {
            const found = offers.find((offer) =>
              offer.status === 'PENDING' &&
              (offer.expiresAt == null || String(offer.expiresAt) > String(statement.values[1])),
            );
            return found ? { id: found.id } : null;
          }
          if (sql.includes('SELECT p."userId" FROM "Provider" p')) {
            return options.favoriteUserId ? { userId: options.favoriteUserId } : null;
          }
          return null;
        },
        async all() {
          statements.push({ sql, values: statement.values });
          if (sql.includes('FROM "Provider" p') && sql.includes('JOIN "ProviderLocation"')) {
            return { results: candidates };
          }
          if (sql.includes('SELECT "providerId" FROM "ServiceOffer"')) {
            return { results: [...alreadyOffered].map((providerId) => ({ providerId })) };
          }
          if (sql.includes('FROM "DriverNetworkConnection"')) {
            return { results: [...connected].map((providerId) => ({ providerId })) };
          }
          return { results: [] };
        },
        async run() {
          statements.push({ sql, values: statement.values });
          if (sql.includes('INSERT OR IGNORE INTO "ServiceOffer"')) {
            const [id, serviceRequestId, providerId, , , status, , expiresAt, , isFavoriteDriver] = statement.values;
            if (alreadyOffered.has(String(providerId))) return { meta: { changes: 0 } };
            alreadyOffered.add(String(providerId));
            offers.push({ id, serviceRequestId, providerId, status, expiresAt, isFavoriteDriver });
            return { meta: { changes: 1 } };
          }
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
  };
  const RIDE_ROOMS = {
    idFromName: (name: string) => name,
    get: (name: string) => ({
      fetch: async (request: Request) => {
        events.push({ name, ...(await request.json() as Record<string, unknown>) });
        return Response.json({ delivered: 1 });
      },
    }),
  };
  const notifications: Array<{ userId: string; notification: DriverNotification }> = [];
  const notify = vi.fn(async (userId: string, notification: DriverNotification) => {
    notifications.push({ userId, notification });
  });
  return {
    env: { DB: DB as unknown as D1Database, RIDE_ROOMS },
    statements,
    offers,
    events,
    notifications,
    notify,
  };
}

describe('Cloudflare driver dispatch notifications', () => {
  it('notifies the favorite driver first and leaves the network for fallback', async () => {
    const fixture = createEnv();

    const created = await dispatchRideToDrivers(fixture.env, ride.id, fixture.notify);

    expect(created).toBe(1);
    expect(fixture.offers).toHaveLength(1);
    expect(fixture.offers[0]).toMatchObject({
      providerId: favoriteId,
      isFavoriteDriver: 1,
    });
    expect(fixture.notifications).toHaveLength(1);
    expect(fixture.notifications[0]).toMatchObject({
      userId: `${favoriteId}-user`,
      notification: {
        type: 'DISPATCH',
        serviceId: ride.id,
        amount: 20,
        extraData: expect.objectContaining({
          type: 'DISPATCH',
          serviceId: ride.id,
          offerId: fixture.offers[0].id,
          amount: '20.00',
          originAddress: 'Origem',
          destination: 'Destino',
          distanceToPickupKm: expect.stringMatching(/^1\.1$/),
          distanceTotalKm: '3.4',
          expiresAt: expect.any(String),
        }),
      },
    });
    expect(fixture.events).toHaveLength(1);

    expect(await dispatchRideToDrivers(fixture.env, ride.id, fixture.notify, {
      fallbackOnly: true,
    })).toBe(0);
    expect(fixture.offers).toHaveLength(1);
  });

  it('falls back to connected drivers before other nearby drivers', async () => {
    const fixture = createEnv({
      previousProviderIds: [favoriteId],
      connectedProviderIds: [networkId],
    });

    const created = await dispatchRideToDrivers(fixture.env, ride.id, fixture.notify, {
      fallbackOnly: true,
    });

    expect(created).toBe(1);
    expect(fixture.offers.map((offer) => offer.providerId)).toEqual([networkId]);
    expect(fixture.notifications.map(({ userId }) => userId)).toEqual([`${networkId}-user`]);
  });

  it('uses nearby drivers when no eligible network driver is available', async () => {
    const fixture = createEnv({
      previousProviderIds: [favoriteId],
      connectedProviderIds: [networkId],
      candidates: [
        candidate(favoriteId),
        candidate(networkId, { updatedAt: new Date(Date.now() - 5 * 60_000).toISOString() }),
        candidate(nearbyId),
      ],
    });

    const created = await dispatchRideToDrivers(fixture.env, ride.id, fixture.notify, {
      fallbackOnly: true,
    });

    expect(created).toBe(1);
    expect(fixture.offers.map((offer) => offer.providerId)).toEqual([nearbyId]);
  });

  it('sends the favorite information card when the favorite cannot receive an offer', async () => {
    const fixture = createEnv({
      candidates: [candidate(networkId)],
      favoriteUserId: 'favorite-user',
    });

    const created = await dispatchRideToDrivers(fixture.env, ride.id, fixture.notify);

    expect(created).toBe(1);
    expect(fixture.notifications).toHaveLength(2);
    expect(fixture.notifications[0]).toMatchObject({
      userId: 'favorite-user',
      notification: {
        type: 'FAVORITE_RIDE_INFO',
        extraData: {
          type: 'FAVORITE_RIDE_INFO',
          serviceId: ride.id,
          destination: 'Destino',
        },
      },
    });
    expect(fixture.offers.map((offer) => offer.providerId)).toEqual([networkId]);
    expect(fixture.events.map((event) => event.event)).toContain('service:favorite-info');
  });
});
