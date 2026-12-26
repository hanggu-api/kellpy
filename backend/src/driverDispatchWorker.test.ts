import { describe, expect, it, vi } from 'vitest';
import type { D1Database } from '@cloudflare/workers-types';
import {
  dispatchRideToDrivers,
  processDriverDispatchMaintenance,
  type DriverNotification,
} from './driverDispatchWorker';

const favoriteId = 'favorite-provider';
const networkId = 'network-provider';
const nearbyId = 'nearby-provider';
const passengerCases = [
  ['A', favoriteId, networkId],
  ['B', favoriteId, networkId],
  ['C', favoriteId, networkId],
  ['D', favoriteId, networkId],
  ['E', networkId, favoriteId],
  ['F', networkId, favoriteId],
  ['G', networkId, favoriteId],
  ['H', networkId, favoriteId],
] as const;

const ride = {
  id: 'ride-1',
  createdAt: new Date().toISOString(),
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
  driverCancelledProviderIds?: string[];
  connectedProviderIds?: string[];
  favoriteUserId?: string;
} = {}) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const offers: Array<Record<string, unknown>> = [];
  const driverCancelledOffers = new Map(
    (options.driverCancelledProviderIds ?? []).map((providerId, index) => [
      providerId,
      {
        id: `driver-cancelled-offer-${index}`,
        serviceRequestId: (options.currentRide?.id as string | undefined) ?? ride.id,
        providerId,
        status: 'DRIVER_CANCELLED',
        attempts: 1,
      },
    ]),
  );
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
          if (sql.includes('FROM "ServiceOffer"') && sql.includes("'DRIVER_CANCELLED'")) {
            const found = [...driverCancelledOffers.values()].find((offer) =>
              offer.serviceRequestId === statement.values[0] &&
              offer.providerId === statement.values[1],
            );
            return found ?? null;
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
          if (sql.includes('FROM "ServiceRequest" ride') && sql.includes('"preferredProviderId" IS NOT NULL')) {
            const cutoff = Date.parse(String(statement.values[0]));
            const createdAt = Date.parse(String(currentRide.createdAt));
            return {
              results: createdAt <= cutoff ? [{ id: currentRide.id }] : [],
            };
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
          if (sql.includes('UPDATE "ServiceOffer"') && sql.includes("'DRIVER_CANCELLED'")) {
            const [price, , createdAt, expiresAt, attempts, isFavoriteDriver, offerId] = statement.values;
            const offer = [...driverCancelledOffers.values()].find((item) => item.id === offerId);
            if (!offer) return { meta: { changes: 0 } };
            Object.assign(offer, {
              price,
              status: 'PENDING',
              createdAt,
              respondedAt: null,
              expiresAt,
              attempts,
              isFavoriteDriver,
            });
            alreadyOffered.add(String(offer.providerId));
            offers.push(offer);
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
    ride: currentRide,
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
    const candidateQuery = fixture.statements.find(({ sql }) =>
      sql.includes('FROM "Provider" p') && sql.includes('JOIN "ProviderLocation"'),
    )?.sql;
    expect(candidateQuery).toContain('p."mercadoPagoPointAccountId" IS NOT NULL');
    expect(candidateQuery).toContain('p."mercadoPagoPointCredentialsEncrypted" IS NOT NULL');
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

  it.each(passengerCases)(
    'keeps the priority offer for passenger %s and broadcasts to nearby drivers after 10 seconds',
    async (passengerId, preferredProviderId, connectedProviderId) => {
      const start = new Date('2026-12-07T12:00:00.000Z');
      vi.useFakeTimers();
      vi.setSystemTime(start);
      try {
        const fixture = createEnv({
          currentRide: {
            id: `ride-${passengerId}`,
            clientId: `passenger-${passengerId}`,
            preferredProviderId,
            createdAt: new Date(start.getTime() - 9_000).toISOString(),
            expiresAt: new Date(start.getTime() + 15 * 60_000).toISOString(),
          },
          connectedProviderIds: [connectedProviderId],
        });

        await dispatchRideToDrivers(fixture.env, fixture.ride.id, fixture.notify);
        await processDriverDispatchMaintenance(fixture.env, fixture.notify);

        expect(fixture.offers.map((offer) => offer.providerId)).toEqual([preferredProviderId]);

        vi.setSystemTime(new Date(start.getTime() + 2_000));
        await processDriverDispatchMaintenance(fixture.env, fixture.notify);

        expect(fixture.offers.map((offer) => offer.providerId)).toEqual([
          preferredProviderId,
          ...[favoriteId, networkId, nearbyId].filter((providerId) => providerId !== preferredProviderId),
        ]);
        expect(fixture.offers[0]).toMatchObject({
          status: 'PENDING',
          expiresAt: new Date(start.getTime() + 15 * 60_000).toISOString(),
        });
        expect(fixture.notifications.map(({ userId }) => userId)).toEqual(
          fixture.offers.map((offer) => `${offer.providerId}-user`),
        );
      } finally {
        vi.useRealTimers();
      }
    },
  );

  it('uses the deferred Worker task to broadcast exactly when the priority window ends', async () => {
    const start = new Date('2026-12-07T12:00:00.000Z');
    const scheduled: Promise<unknown>[] = [];
    vi.useFakeTimers();
    vi.setSystemTime(start);
    try {
      const fixture = createEnv({
        currentRide: {
          createdAt: start.toISOString(),
          expiresAt: new Date(start.getTime() + 15 * 60_000).toISOString(),
        },
      });

      await dispatchRideToDrivers(fixture.env, fixture.ride.id, fixture.notify, {
        scheduleBroadcast: (task) => scheduled.push(task),
      });
      await vi.advanceTimersByTimeAsync(9_999);
      expect(fixture.offers).toHaveLength(1);

      await vi.advanceTimersByTimeAsync(1);
      await Promise.all(scheduled);

      expect(fixture.offers.map((offer) => offer.providerId)).toEqual([
        favoriteId,
        networkId,
        nearbyId,
      ]);
    } finally {
      vi.useRealTimers();
    }
  });

  it('broadcasts to every eligible nearby candidate beyond the normal batch cap', async () => {
    const nearbyCandidates = Array.from({ length: 35 }, (_, index) =>
      candidate(`nearby-${index}`, { lat: -5.54 - index * 0.00001 }),
    );
    const fixture = createEnv({
      candidates: [candidate(favoriteId), ...nearbyCandidates],
    });

    await dispatchRideToDrivers(fixture.env, fixture.ride.id, fixture.notify);
    const created = await dispatchRideToDrivers(fixture.env, fixture.ride.id, fixture.notify, {
      broadcastNearby: true,
    });

    expect(created).toBe(35);
    expect(fixture.offers).toHaveLength(36);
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

  it('reoffers a canceled driver without reopening offers declined by other drivers', async () => {
    const fixture = createEnv({
      currentRide: { preferredProviderId: null },
      candidates: [candidate(favoriteId), candidate(networkId)],
      previousProviderIds: [networkId],
      driverCancelledProviderIds: [favoriteId],
    });

    const created = await dispatchRideToDrivers(fixture.env, ride.id, fixture.notify, {
      broadcastNearby: true,
    });

    expect(created).toBe(1);
    expect(fixture.offers).toHaveLength(1);
    expect(fixture.offers[0]).toMatchObject({
      id: 'driver-cancelled-offer-0',
      providerId: favoriteId,
      status: 'PENDING',
      attempts: 2,
    });
    expect(fixture.notifications[0]?.notification.dedupeKey).toBe(
      'DISPATCH:driver-cancelled-offer-0:2',
    );
  });

  it('offers first to the closest eligible driver in the shared network', async () => {
    const fixture = createEnv({
      candidates: [
        candidate(favoriteId, { updatedAt: new Date(Date.now() - 5 * 60_000).toISOString() }),
        candidate(networkId, { lat: -5.60 }),
        candidate(nearbyId),
      ],
      connectedProviderIds: [networkId, nearbyId],
    });

    expect(await dispatchRideToDrivers(fixture.env, ride.id, fixture.notify)).toBe(1);
    expect(fixture.offers.map((offer) => offer.providerId)).toEqual([nearbyId]);
    expect(fixture.offers[0].expiresAt).toBe(ride.expiresAt);
  });

  it('uses nearby drivers when no eligible network driver is available', async () => {
    const start = new Date('2026-12-07T12:00:00.000Z');
    vi.useFakeTimers();
    vi.setSystemTime(start);
    try {
      const fixture = createEnv({
        currentRide: { createdAt: new Date(start.getTime() - 9_000).toISOString() },
        previousProviderIds: [favoriteId],
        connectedProviderIds: [networkId],
        candidates: [
          candidate(favoriteId),
          candidate(networkId, { updatedAt: new Date(start.getTime() - 5 * 60_000).toISOString() }),
          candidate(nearbyId),
        ],
      });

      expect(await dispatchRideToDrivers(fixture.env, ride.id, fixture.notify, {
        fallbackOnly: true,
      })).toBe(0);
      await processDriverDispatchMaintenance(fixture.env, fixture.notify);
      expect(fixture.offers).toHaveLength(0);

      vi.setSystemTime(new Date(start.getTime() + 2_000));
      await processDriverDispatchMaintenance(fixture.env, fixture.notify);

      expect(fixture.offers.map((offer) => offer.providerId)).toEqual([nearbyId]);
    } finally {
      vi.useRealTimers();
    }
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
    expect(fixture.offers[0].expiresAt).toBe(ride.expiresAt);
    expect(fixture.events.map((event) => event.event)).toContain('service:favorite-info');
  });
});
