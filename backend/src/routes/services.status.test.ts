import { afterEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
import type { AuthUser } from '../lib/auth';
import { Prisma } from '@prisma/client';
import { findNearbyProviders, haversineKm } from '../lib/geo';
import { config } from '../lib/config';
import { quoteRide } from '../lib/rideQuote';
import {
  createRideFareQuoteToken,
  verifyRideFareQuoteToken,
} from '../lib/rideFareQuoteToken';

const prismaMock = vi.hoisted(() => {
  const tx = {
    serviceRequest: { updateMany: vi.fn(), create: vi.fn() },
    serviceOffer: { updateMany: vi.fn(), create: vi.fn() },
    provider: { findUnique: vi.fn() },
    rideStop: { create: vi.fn() },
    fareAdjustment: { create: vi.fn() },
    user: { update: vi.fn(), updateMany: vi.fn() },
    auditLog: { create: vi.fn(), count: vi.fn() },
    serviceOutboxEvent: {
      create: vi.fn(),
      createMany: vi.fn(),
      findFirst: vi.fn(async () => null),
      upsert: vi.fn(),
    },
    paymentTransaction: {
      create: vi.fn(),
      upsert: vi.fn(),
      update: vi.fn(),
      updateMany: vi.fn(),
      findUnique: vi.fn(),
    },
    rideIncident: {
      findFirst: vi.fn(),
      create: vi.fn(),
      update: vi.fn(),
      updateMany: vi.fn(),
    },
  };
  return {
    auth: { userId: 'client-1', role: 'CLIENT' as AuthUser['role'] },
    tx,
    prisma: {
      serviceRequest: { findUnique: vi.fn(), findMany: vi.fn(), create: vi.fn(), updateMany: vi.fn() },
      serviceOffer: { findUnique: vi.fn(), findMany: vi.fn(async () => []) },
      serviceOutboxEvent: {
        findMany: vi.fn(async () => []),
        findFirst: vi.fn(async () => null),
        updateMany: vi.fn(),
        update: vi.fn(),
      },
      provider: { findUnique: vi.fn(), findMany: vi.fn(async () => []) },
      mercadoPagoCustomer: { findUnique: vi.fn() },
      providerLocation: { findFirst: vi.fn(), findUnique: vi.fn() },
      user: { findUnique: vi.fn(), update: vi.fn() },
      rideLocation: { createMany: vi.fn(), deleteMany: vi.fn(), findFirst: vi.fn(async () => null) },
      paymentTransaction: {
        upsert: vi.fn(),
        update: vi.fn(),
        findUnique: vi.fn(),
        findMany: vi.fn(async () => []),
      },
      $transaction: vi.fn(async (callback: (client: typeof tx) => Promise<unknown>) => callback(tx)),
    },
  };
});
const wsMock = vi.hoisted(() => ({ sendToService: vi.fn(), sendToUser: vi.fn(), sendToUsers: vi.fn() }));
const notificationsMock = vi.hoisted(() => ({
  createRideNotification: vi.fn(async () => undefined),
}));
const farePocConfigMock = vi.hoisted(() => ({
  rideFarePocCents: 0,
  ridePointOnly: false,
  rideCashEnabled: false,
  rideInAppCardEnabled: true,
  stripeTransfersEnabled: false,
}));
const stripeMock = vi.hoisted(() => ({
  createRideAuthorizationIntent: vi.fn(),
  createRideOnSessionAuthorizationIntent: vi.fn(),
  createRideFareBalanceIntent: vi.fn(),
  createRideTransfer: vi.fn(),
  ensureStripeCustomer: vi.fn(),
  getDefaultStripeCard: vi.fn(),
  getStripe: vi.fn(),
  toStripeCents: vi.fn(),
}));
vi.mock('../lib/prisma', () => ({ prisma: prismaMock.prisma }));
vi.mock('../lib/auth', () => ({
  requireAuth: (req: { auth?: AuthUser }, _res: unknown, next: () => void) => {
    req.auth = { ...prismaMock.auth } as AuthUser;
    next();
  },
  requireRole: (...roles: AuthUser['role'][]) =>
    (req: { auth?: AuthUser }, res: { status: (code: number) => { json: (body: unknown) => void } }, next: () => void) => {
      if (req.auth && roles.includes(req.auth.role)) next();
      else res.status(403).json({ error: 'Acesso negado' });
    },
}));
vi.mock('../lib/rateLimit', () => ({ userRateLimit: (_req: unknown, _res: unknown, next: () => void) => next() }));
vi.mock('../lib/geo', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../lib/geo')>()),
  findNearbyProviders: vi.fn(async () => []),
  haversineKm: vi.fn(),
}));
vi.mock('../lib/ws', () => ({ liveHub: wsMock }));
vi.mock('../lib/notifications', () => notificationsMock);
vi.mock('../lib/stripe', () => stripeMock);
vi.mock('../lib/stripePayout', () => ({
  enqueueDeferredDriverPayout: vi.fn(),
}));
vi.mock('../lib/fcm', () => ({ sendPushToUser: vi.fn(async () => undefined) }));
vi.mock('../lib/rideQuote', () => ({
  quoteRide: vi.fn(async () => ({ baseFare: 10, distanceM: 1000, durationS: 180, source: 'test' })),
}));
vi.mock('../lib/audit', () => ({ writeAuditLog: vi.fn(async () => undefined) }));
vi.mock('../lib/logger', () => ({ default: { info: vi.fn(), warn: vi.fn(), error: vi.fn() } }));
vi.mock('../lib/config', async (importOriginal) => {
  const actual = await importOriginal<typeof import('../lib/config')>();
  return {
    ...actual,
    config: {
      ...actual.config,
      get rideFarePocCents() {
        return farePocConfigMock.rideFarePocCents;
      },
      get stripeTransfersEnabled() {
        return farePocConfigMock.stripeTransfersEnabled;
      },
      get ridePointOnly() {
        return farePocConfigMock.ridePointOnly;
      },
      get rideCashEnabled() {
        return farePocConfigMock.rideCashEnabled;
      },
      get rideInAppCardEnabled() {
        return farePocConfigMock.rideInAppCardEnabled;
      },
      mercadoPagoCardPaymentsAvailable: true,
      stripeSecretKey: 'sk_test_example',
      stripePixEnabled: true,
    },
  };
});
import router, { processDispatchOutbox, renewExpiredOffers } from './services';

const service = {
  id: 'service-1',
  clientId: 'client-1',
  title: 'Viagem',
  category: 'carro',
  originAddress: 'Origem',
  originLat: -7.1,
  originLng: -48.2,
  destAddress: 'Destino',
  destLat: -7.2,
  destLng: -48.3,
  suggestedPrice: null,
  paymentMethod: 'CASH',
  status: 'OFFERED',
  providerId: null,
  offers: [{ id: 'offer-1', status: 'PENDING', price: 10 }],
  negotiations: [],
  provider: null,
};

function fareQuoteToken(
  paymentMethod: 'CASH' | 'CARD' | 'MERCADOPAGO_POINT' | 'MERCADOPAGO_CARD' = 'CASH',
  balances: { cancellationFee?: number; cardFareBalance?: number } = {},
  expiresInMs = 5 * 60_000,
) {
  const issuedAt = Date.now();
  const pendingCancellationFee = balances.cancellationFee ?? 0;
  const pendingCardFareBalance = balances.cardFareBalance ?? 0;
  const baseFare = farePocConfigMock.rideFarePocCents > 0
    ? farePocConfigMock.rideFarePocCents / 100
    : 10;
  return createRideFareQuoteToken({
    version: 1,
    clientId: 'client-1',
    category: 'carro',
    originAddress: 'Origem',
    originLat: -7.1,
    originLng: -48.2,
    destAddress: 'Destino',
    destLat: -7.2,
    destLng: -48.3,
    paymentMethod,
    baseFare,
    pendingCancellationFee,
    pendingCardFareBalance,
    amount: farePocConfigMock.rideFarePocCents > 0
      ? baseFare
      : baseFare + pendingCancellationFee + pendingCardFareBalance,
    distanceM: 1000,
    durationS: 180,
    routePolyline: 'encoded-route',
    issuedAt,
    expiresAt: issuedAt + expiresInMs,
  }, config.jwtSecret);
}

function rideRequestBody(
  paymentMethod: 'CASH' | 'CARD' | 'MERCADOPAGO_POINT' | 'MERCADOPAGO_CARD' = 'CASH',
  balances: { cancellationFee?: number; cardFareBalance?: number } = {},
  title = 'Viagem',
  expiresInMs = 5 * 60_000,
) {
  return {
    title,
    category: 'carro',
    originAddress: 'Origem',
    originLat: -7.1,
    originLng: -48.2,
    destAddress: 'Destino',
    destLat: -7.2,
    destLng: -48.3,
    paymentMethod,
    fareQuoteToken: fareQuoteToken(paymentMethod, balances, expiresInMs),
  };
}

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

afterEach(() => {
  vi.clearAllMocks();
  notificationsMock.createRideNotification.mockReset().mockResolvedValue(undefined);
  prismaMock.prisma.serviceRequest.findUnique.mockReset();
  prismaMock.prisma.serviceOffer.findUnique.mockReset();
  prismaMock.prisma.provider.findUnique.mockReset();
  prismaMock.prisma.user.findUnique.mockReset();
  prismaMock.prisma.serviceRequest.updateMany.mockReset();
  prismaMock.prisma.paymentTransaction.upsert.mockReset();
  prismaMock.prisma.paymentTransaction.update.mockReset();
  prismaMock.prisma.paymentTransaction.findUnique.mockReset();
  prismaMock.prisma.paymentTransaction.findMany.mockReset().mockResolvedValue([]);
  prismaMock.tx.serviceRequest.create.mockReset();
  prismaMock.tx.serviceRequest.updateMany.mockReset();
  prismaMock.tx.serviceOffer.create.mockReset();
  prismaMock.tx.provider.findUnique.mockReset();
  vi.mocked(findNearbyProviders).mockReset().mockResolvedValue([]);
  prismaMock.tx.paymentTransaction.create.mockReset();
  prismaMock.tx.paymentTransaction.update.mockReset();
  prismaMock.tx.paymentTransaction.updateMany.mockReset();
  stripeMock.getStripe.mockReset();
  stripeMock.createRideAuthorizationIntent.mockReset();
  stripeMock.createRideOnSessionAuthorizationIntent.mockReset();
  stripeMock.ensureStripeCustomer.mockReset();
  stripeMock.getDefaultStripeCard.mockReset();
  stripeMock.toStripeCents.mockReset();
  prismaMock.auth.userId = 'client-1';
  prismaMock.auth.role = 'CLIENT';
  farePocConfigMock.rideFarePocCents = 0;
  farePocConfigMock.ridePointOnly = false;
  farePocConfigMock.rideCashEnabled = false;
  farePocConfigMock.rideInAppCardEnabled = true;
  farePocConfigMock.stripeTransfersEnabled = false;
});

describe('provider vehicle approval', () => {
  it('blocks unapproved drivers from sending ride offers', async () => {
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: 'PENDING',
    } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      vehicleVerificationStatus: 'PENDING',
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/offers`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ price: 10 }),
      });

      expect(response.status).toBe(403);
      await expect(response.json()).resolves.toMatchObject({
        code: 'VEHICLE_APPROVAL_REQUIRED',
      });
    });

    expect(prismaMock.prisma.serviceOffer.findUnique).not.toHaveBeenCalled();
  });

  it('blocks drivers whose vehicle approval was revoked from accepting an existing offer', async () => {
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceOffer.findUnique.mockResolvedValueOnce({
      id: 'offer-1',
      providerId: 'driver-user-1',
      serviceRequestId: 'service-1',
      status: 'PENDING',
      expiresAt: new Date(Date.now() + 60_000),
      serviceRequest: {
        ...service,
        status: 'OFFERED',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
      },
    } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      id: 'provider-1',
      vehicleVerificationStatus: 'PENDING',
      locations: null,
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/offers/offer-1/accept-provider`, {
        method: 'POST',
      });

      expect(response.status).toBe(403);
      await expect(response.json()).resolves.toMatchObject({
        code: 'VEHICLE_APPROVAL_REQUIRED',
      });
    });

    expect(prismaMock.prisma.$transaction).not.toHaveBeenCalled();
  });

  it('rechecks vehicle approval in the acceptance transaction', async () => {
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceOffer.findUnique.mockResolvedValueOnce({
      id: 'offer-1',
      providerId: 'driver-user-1',
      serviceRequestId: 'service-1',
      status: 'PENDING',
      expiresAt: new Date(Date.now() + 60_000),
      serviceRequest: {
        ...service,
        status: 'OFFERED',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
      },
    } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      id: 'provider-1',
      vehicleVerificationStatus: 'APPROVED',
      locations: null,
    } as never);
    prismaMock.tx.provider.findUnique.mockResolvedValueOnce({
      vehicleVerificationStatus: 'PENDING',
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/offers/offer-1/accept-provider`, {
        method: 'POST',
      });

      expect(response.status).toBe(403);
      await expect(response.json()).resolves.toMatchObject({
        code: 'VEHICLE_APPROVAL_REQUIRED',
      });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
  });
});

describe('service cancellation', () => {
  it('allows the assigned provider to confirm arrival within 80 metres', async () => {
    vi.mocked(haversineKm).mockReset();
    const acceptedRide = {
      ...service,
      status: 'ACCEPTED',
      providerId: 'provider-1',
    };
    const currentLocation = {
      lat: -7.102,
      lng: -48.2,
      updatedAt: new Date(),
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(acceptedRide as never)
      .mockResolvedValueOnce({ ...acceptedRide, status: 'ARRIVED' } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      userId: 'driver-user-1',
    } as never);
    prismaMock.prisma.providerLocation.findFirst.mockResolvedValueOnce(currentLocation as never);
    vi.mocked(haversineKm).mockReturnValueOnce(0.07).mockReturnValueOnce(0.07);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'ARRIVED' }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({ status: 'ARRIVED' });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({ status: 'ARRIVED' }),
      }),
    );
  });

  it('rejects assigned-provider arrival beyond 80 metres', async () => {
    vi.mocked(haversineKm).mockReset();
    const acceptedRide = {
      ...service,
      status: 'ACCEPTED',
      providerId: 'provider-1',
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(
      acceptedRide as never,
    );
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      userId: 'driver-user-1',
    } as never);
    prismaMock.prisma.providerLocation.findFirst.mockResolvedValueOnce({
      lat: -7.102,
      lng: -48.2,
      updatedAt: new Date(),
    } as never);
    vi.mocked(haversineKm).mockReturnValueOnce(0.081);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'ARRIVED' }),
      });

      expect(response.status).toBe(409);
      expect((await response.json()).error).toContain('distante');
    });

    expect(prismaMock.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
  });

  it('immediately dispatches to another driver when the assigned driver cancels before pickup', async () => {
    const acceptedRide = {
      ...service,
      status: 'ACCEPTED',
      providerId: 'provider-1',
      expiresAt: new Date(Date.now() + 60_000),
    };
    const requeuedRide = {
      ...acceptedRide,
      status: 'PENDING',
      providerId: null,
      offers: [],
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(acceptedRide as never)
      .mockResolvedValueOnce(requeuedRide as never)
      .mockResolvedValueOnce(requeuedRide as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({ userId: 'driver-user-1' } as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.prisma.serviceOutboxEvent.findMany
      .mockResolvedValueOnce([{
        id: 'requeue-event',
        eventKey: 'RIDE_DISPATCH:service-1:REQUEUED:test',
        serviceRequestId: 'service-1',
        type: 'RIDE_DISPATCH',
        payload: {
          reason: 'PROVIDER_CANCELLED',
          excludeProviderUserId: 'driver-user-1',
        },
      }] as never)
      .mockResolvedValueOnce([]);
    prismaMock.prisma.serviceOutboxEvent.updateMany.mockResolvedValueOnce({ count: 1 } as never);
    prismaMock.prisma.serviceOffer.findMany.mockResolvedValueOnce([] as never);
    prismaMock.tx.serviceOffer.create.mockResolvedValueOnce({ id: 'offer-for-next-driver' } as never);
    vi.mocked(findNearbyProviders).mockResolvedValueOnce([
      {
        providerId: 'provider-1',
        userId: 'driver-user-1',
        name: 'Motorista que cancelou',
        distanceKm: 1,
        ratingAvg: 5,
        serviceAreaRadiusKm: 50,
      },
      {
        providerId: 'provider-2',
        userId: 'driver-user-2',
        name: 'Outro motorista',
        distanceKm: 2,
        ratingAvg: 5,
        serviceAreaRadiusKm: 50,
      },
    ]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'CANCELLED', reason: 'Motorista cancelou' }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({ status: 'PENDING' });
    });

    expect(prismaMock.tx.serviceOutboxEvent.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        serviceRequestId: 'service-1',
        type: 'RIDE_DISPATCH',
        eventKey: expect.stringMatching(/^RIDE_DISPATCH:service-1:REQUEUED:/),
        payload: expect.objectContaining({
          reason: 'PROVIDER_CANCELLED',
          excludeProviderUserId: 'driver-user-1',
        }),
      }),
    });
    expect(prismaMock.prisma.serviceOutboxEvent.findMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: expect.objectContaining({ serviceRequestId: 'service-1' }),
      }),
    );
    expect(prismaMock.tx.serviceOffer.create).toHaveBeenCalledTimes(1);
    expect(prismaMock.tx.serviceOffer.create).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({ providerId: 'driver-user-2' }),
      }),
    );
    expect(wsMock.sendToService).not.toHaveBeenCalled();
  });

  it('queues a new dispatch attempt only for the owning client with an open ride', async () => {
    const searchingRide = {
      ...service,
      status: 'PENDING',
      providerId: null,
      expiresAt: new Date(Date.now() + 60_000),
    };
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(searchingRide as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/redispatch`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: '{}',
      });

      expect(response.status).toBe(202);
      expect(await response.json()).toMatchObject({
        serviceId: 'service-1',
        status: 'PENDING',
        dispatchQueued: true,
      });
    });

    expect(prismaMock.tx.serviceOutboxEvent.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        serviceRequestId: 'service-1',
        type: 'RIDE_DISPATCH',
        eventKey: expect.stringMatching(/^RIDE_DISPATCH:service-1:RETRY:/),
      }),
    });
  });

  it('does not queue a dispatch attempt for another client', async () => {
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      clientId: 'another-client',
      status: 'PENDING',
      providerId: null,
      expiresAt: new Date(Date.now() + 60_000),
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/redispatch`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: '{}',
      });

      expect(response.status).toBe(403);
    });

    expect(prismaMock.tx.serviceOutboxEvent.create).not.toHaveBeenCalled();
  });

  it('treats repeated manual dispatch attempts as already queued', async () => {
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: 'PENDING',
      providerId: null,
      expiresAt: new Date(Date.now() + 60_000),
    } as never);
    prismaMock.tx.serviceOutboxEvent.findFirst.mockResolvedValueOnce({ id: 'recent-retry' } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/redispatch`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: '{}',
      });

      expect(response.status).toBe(202);
      expect(await response.json()).toMatchObject({
        serviceId: 'service-1',
        status: 'PENDING',
        dispatchQueued: false,
        alreadyQueued: true,
      });
    });

    expect(prismaMock.tx.serviceOutboxEvent.create).not.toHaveBeenCalled();
  });

  it('does not re-dispatch a ride when the driver cancels after it started', async () => {
    const startedRide = {
      ...service,
      status: 'IN_PROGRESS',
      providerId: 'provider-1',
      driverMovedAt: new Date(),
      driverAcceptedAt: new Date(),
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(startedRide as never)
      .mockResolvedValueOnce({ ...startedRide, status: 'CANCELLED' } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({ userId: 'driver-user-1' } as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'CANCELLED', reason: 'Motorista encerrou' }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({ status: 'CANCELLED' });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(expect.objectContaining({
      where: { id: 'service-1', status: 'IN_PROGRESS' },
      data: expect.objectContaining({ status: 'CANCELLED' }),
    }));
    expect(findNearbyProviders).not.toHaveBeenCalled();
  });

  it('serializes financial fields and hides the PIN before cash payment', async () => {
    prismaMock.prisma.serviceRequest.findMany.mockResolvedValue([
      {
        ...service,
        paymentMethod: 'CARD',
        paymentStatus: 'PENDING',
        status: 'ARRIVED',
        providerId: 'provider-1',
        startPin: '1234',
        baseFare: '18.50',
        finalAmount: '21.00',
        waitingFee: '2.50',
      },
    ]);

    await withApi(async (url) => {
      const response = await fetch(url);
      expect(response.status).toBe(200);
      const body = await response.json() as Record<string, unknown>[];
      expect(body[0]).toMatchObject({
        baseFare: 18.5,
        finalAmount: 21,
        totalAmount: 21,
        waitingFee: 2.5,
        paymentMethod: 'CARD',
      });
      expect(body[0]).not.toHaveProperty('startPin');

      prismaMock.auth.userId = 'driver-user';
      prismaMock.auth.role = 'PROVIDER';
      const providerResponse = await fetch(url);
      const providerBody = await providerResponse.json() as Record<string, unknown>[];
      expect(providerBody[0]).not.toHaveProperty('startPin');
    });
  });

  it('rejects new rides using an unsupported payment method', async () => {
    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          title: 'Corrida de teste',
          category: 'moto',
          originAddress: 'Rua de origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Rua de destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'UNSUPPORTED_PAYMENT_METHOD',
        }),
      });

      expect(response.status).toBe(400);
      expect(prismaMock.tx.serviceRequest.create).not.toHaveBeenCalled();
    });

  });

  it(
    'lets the client switch a failed legacy card preauthorization to cash',
    async () => {
      const failedCardRide = {
        ...service,
        status: 'PAYMENT_AUTHORIZING',
        paymentMethod: 'CARD',
        paymentStatus: { not: 'PAID' },
        baseFare: 20,
        suggestedPrice: 20,
        finalAmount: 20,
        offers: [],
        fareAdjustments: [],
        negotiations: [],
      };
      const updatedRide = {
        ...failedCardRide,
        status: 'PENDING',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
      };
      prismaMock.prisma.serviceRequest.findUnique
        .mockResolvedValueOnce(failedCardRide as never)
        .mockResolvedValueOnce(updatedRide as never)
        .mockResolvedValueOnce(updatedRide as never);
      prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({
        count: 1,
      });

      await withApi(async (url) => {
        const response = await fetch(`${url}/service-1/payment-method`, {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({ method: 'CASH' }),
        });

        expect(response.status).toBe(200);
        expect(await response.json()).toMatchObject({
          status: 'PENDING',
          paymentMethod: 'CASH',
          paymentStatus: 'PENDING',
        });
      });

      expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
        expect.objectContaining({
          where: expect.objectContaining({
            status: 'PAYMENT_AUTHORIZING',
            paymentMethod: 'CARD',
            paymentStatus: { not: 'PAID' },
          }),
          data: expect.objectContaining({
            status: 'PENDING',
            paymentMethod: 'CASH',
            paymentStatus: 'PENDING',
          }),
        }),
      );
      const paymentChangeData =
        prismaMock.tx.serviceRequest.updateMany.mock.calls[0][0].data;
      expect(paymentChangeData).not.toHaveProperty('baseFare');
      expect(paymentChangeData).not.toHaveProperty('suggestedPrice');
      expect(paymentChangeData).not.toHaveProperty('finalAmount');
    },
  );

  it(
    'lets the client switch a declined legacy card payment at pickup to cash without changing driver or ride state',
    async () => {
      const failedCardRide = {
        ...service,
        status: 'ARRIVED',
        providerId: 'provider-1',
        paymentMethod: 'CARD',
        paymentStatus: 'FAILED',
        paymentExternalId: 'declined-order',
        baseFare: 20,
        suggestedPrice: 23,
        finalAmount: 25,
        offers: [],
        fareAdjustments: [],
        negotiations: [],
      };
      const updatedRide = {
        ...failedCardRide,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        paymentExternalId: null,
      };
      prismaMock.prisma.serviceRequest.findUnique
        .mockResolvedValueOnce(failedCardRide as never)
        .mockResolvedValueOnce(updatedRide as never)
        .mockResolvedValueOnce(updatedRide as never);
      prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({
        count: 1,
      });

      await withApi(async (url) => {
        const response = await fetch(`${url}/service-1/payment-method`, {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({ method: 'CASH' }),
        });

        expect(response.status).toBe(200);
        expect(await response.json()).toMatchObject({
          status: 'ARRIVED',
          providerId: 'provider-1',
          paymentMethod: 'CASH',
          paymentStatus: 'PENDING',
          baseFare: 20,
          suggestedPrice: 23,
          finalAmount: 25,
        });
      });

      expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
        expect.objectContaining({
          where: expect.objectContaining({
            status: 'ARRIVED',
            paymentMethod: 'CARD',
            paymentStatus: { not: 'PAID' },
          }),
          data: expect.objectContaining({
            paymentMethod: 'CASH',
            paymentStatus: 'PENDING',
            paymentExternalId: null,
          }),
        }),
      );
      const updateData =
        prismaMock.tx.serviceRequest.updateMany.mock.calls[0][0].data;
      expect(updateData).not.toHaveProperty('status');
      expect(updateData).not.toHaveProperty('baseFare');
      expect(prismaMock.tx.serviceOutboxEvent.createMany).not.toHaveBeenCalled();
      expect(findNearbyProviders).not.toHaveBeenCalled();
    },
  );

  it('rejects passenger payment-method changes after an assigned ride is completed', async () => {
    const unpaidRide = {
      ...service,
      status: 'COMPLETED',
      providerId: 'provider-1',
      paymentMethod: 'PIX',
      paymentStatus: 'FAILED',
      baseFare: 20,
      suggestedPrice: 23,
      finalAmount: 25,
      offers: [],
      fareAdjustments: [],
      negotiations: [],
    };
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(unpaidRide as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/payment-method`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ method: 'CASH' }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: 'PAYMENT_METHOD_CHANGE_UNAVAILABLE',
      });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
  });

  it('requires driver consent before a passenger can change an assigned Point ride to cash', async () => {
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: 'IN_PROGRESS',
      providerId: 'provider-1',
      paymentMethod: 'MERCADOPAGO_POINT',
      paymentStatus: 'PENDING',
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/payment-method`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ method: 'CASH' }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: 'PAYMENT_METHOD_CHANGE_UNAVAILABLE',
      });
    });

    expect(prismaMock.prisma.paymentTransaction.findMany).not.toHaveBeenCalled();
    expect(prismaMock.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
  });

  it('rejects changing a ride to an unavailable card payment method', async () => {
    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/payment-method`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ method: 'CARD' }),
      });

      expect(response.status).toBe(400);
    });

    expect(prismaMock.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
  });

  it('rejects changing a ride to cash while Point-only mode is active', async () => {
    farePocConfigMock.ridePointOnly = true;

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/payment-method`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ method: 'CASH' }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: 'RIDE_PAYMENT_METHOD_DISABLED',
      });
    });

    expect(prismaMock.prisma.serviceRequest.findUnique).not.toHaveBeenCalled();
  });

  it('rejects switching a ride away from Point while Point-only mode is active', async () => {
    farePocConfigMock.ridePointOnly = true;

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/payment-method`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ method: 'CASH' }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: 'RIDE_PAYMENT_METHOD_DISABLED',
      });
    });

    expect(prismaMock.prisma.serviceRequest.findUnique).not.toHaveBeenCalled();
  });

  it('blocks changing an assigned ride while a Stripe payment attempt is still active', async () => {
    const unpaidRide = {
      ...service,
      status: 'COMPLETED',
      providerId: 'provider-1',
      paymentMethod: 'CARD',
      paymentStatus: 'PENDING',
      paymentExternalId: 'pi-pending',
      offers: [],
      fareAdjustments: [],
      negotiations: [],
    };
    const updatedRide = {
      ...unpaidRide,
      paymentMethod: 'CASH',
      paymentStatus: 'PENDING',
      paymentExternalId: null,
    };
    const retrieve = vi.fn().mockResolvedValue({ id: 'pi-pending', status: 'requires_capture' });
    const cancel = vi.fn().mockResolvedValue({ id: 'pi-pending', status: 'canceled' });
    stripeMock.getStripe.mockReturnValue({
      paymentIntents: { retrieve, cancel },
    } as never);
    prismaMock.prisma.paymentTransaction.findMany.mockResolvedValueOnce([
      {
        id: 'attempt-1',
        method: 'CARD',
        status: 'AUTHORIZED',
        externalId: 'pi-pending',
        providerPayload: { provider: 'stripe' },
      },
    ] as never);
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(unpaidRide as never)
      .mockResolvedValueOnce(updatedRide as never)
      .mockResolvedValueOnce(updatedRide as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({
      count: 1,
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/payment-method`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ method: 'CASH' }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: 'PAYMENT_METHOD_CHANGE_UNAVAILABLE',
      });
    });

    expect(retrieve).not.toHaveBeenCalled();
    expect(cancel).not.toHaveBeenCalled();
    expect(prismaMock.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
  });

  it('exposes the boarding PIN to the owning client after driver arrival', async () => {
    prismaMock.prisma.serviceRequest.findMany.mockResolvedValueOnce([
      {
        ...service,
        status: 'ARRIVED',
        providerId: 'provider-1',
        paymentStatus: 'PAID',
        startPin: '1234',
      },
    ]);
    await withApi(async (url) => {
      const response = await fetch(url);
      expect(response.status).toBe(200);
      const body = await response.json() as Record<string, unknown>[];
      expect(body[0]).toHaveProperty('startPin', '1234');
    });
  });
  it('exposes the boarding PIN to the owning client after card authorization and driver arrival', async () => {
    prismaMock.prisma.serviceRequest.findMany.mockResolvedValueOnce([
      {
        ...service,
        status: 'ARRIVED',
        providerId: 'provider-1',
        paymentMethod: 'CARD',
        paymentStatus: 'AUTHORIZED',
        startPin: '1234',
      },
    ]);
    await withApi(async (url) => {
      const response = await fetch(url);
      expect(response.status).toBe(200);
      const body = await response.json() as Record<string, unknown>[];
      expect(body[0]).toHaveProperty('startPin', '1234');
    });
  });
  it('does not expose the boarding PIN before the driver arrives', async () => {
    prismaMock.prisma.serviceRequest.findMany.mockResolvedValueOnce([
      {
        ...service,
        status: 'ACCEPTED',
        providerId: 'provider-1',
        paymentStatus: 'PENDING',
        paymentMethod: 'CASH',
        startPin: '1234',
      },
    ]);
    await withApi(async (url) => {
      const response = await fetch(url);
      expect(response.status).toBe(200);
      const body = await response.json() as Record<string, unknown>[];
      expect(body[0]).not.toHaveProperty('startPin');
    });
  });
  it.each([
    ['ACCEPTED', false],
    ['MISSED_PICKUP', false],
    ['ARRIVED', true],
  ])(
    'reveals the boarding PIN for an assigned cash ride fetched by id in %s only after arrival',
    async (status, shouldRevealPin) => {
      prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
        ...service,
        status: String(status),
        providerId: 'provider-1',
        paymentStatus: 'PENDING',
        paymentMethod: 'CASH',
        startPin: '1234',
      } as never);

      await withApi(async (url) => {
        const response = await fetch(`${url}/service-1`);
        expect(response.status).toBe(200);
        const body = await response.json() as Record<string, unknown>;
        if (shouldRevealPin) {
          expect(body).toHaveProperty('startPin', '1234');
        } else {
          expect(body).not.toHaveProperty('startPin');
        }
      });
    },
  );
  it.each(['ACCEPTED', 'IN_PROGRESS', 'COMPLETED'])(
    'does not expose a paid ride PIN in the %s state',
    async (status) => {
      prismaMock.prisma.serviceRequest.findMany.mockResolvedValueOnce([
        {
          ...service,
          status,
          providerId: 'provider-1',
          paymentStatus: 'PAID',
          startPin: '1234',
        },
      ]);
      await withApi(async (url) => {
        const response = await fetch(url);
        expect(response.status).toBe(200);
        const body = await response.json() as Record<string, unknown>[];
        expect(body[0]).not.toHaveProperty('startPin');
      });
    },
  );
  it.each(['CARD', 'PIX'])(
    'does not expose the boarding PIN for an unpaid legacy %s ride',
    async (paymentMethod) => {
      prismaMock.prisma.serviceRequest.findMany.mockResolvedValueOnce([
        {
          ...service,
          status: 'ARRIVED',
          providerId: 'provider-1',
          paymentStatus: 'PENDING',
          paymentMethod,
          startPin: '1234',
        },
      ]);
      await withApi(async (url) => {
        const response = await fetch(url);
        expect(response.status).toBe(200);
        const body = await response.json() as Record<string, unknown>[];
        expect(body[0]).not.toHaveProperty('startPin');
      });
    },
  );
  it('does not expose an unpaid legacy Pix boarding PIN to the client', async () => {
    prismaMock.prisma.serviceRequest.findMany.mockResolvedValueOnce([
      {
        ...service,
        status: 'ARRIVED',
        providerId: 'provider-1',
        paymentStatus: 'PENDING',
        paymentMethod: 'PIX',
        startPin: '1234',
      },
    ]);
    await withApi(async (url) => {
      const response = await fetch(url);
      expect(response.status).toBe(200);
      const body = await response.json() as Record<string, unknown>[];
      expect(body[0]).not.toHaveProperty('startPin');
    });
  });
  it('exposes only active notified providers and their fresh locations to the owning client', async () => {
    prismaMock.prisma.serviceRequest.findMany.mockResolvedValueOnce([
      {
        ...service,
        startPin: '1234',
        offers: [
          {
            id: 'offer-1',
            providerId: 'user-driver-1',
            status: 'PENDING',
            expiresAt: new Date(Date.now() + 30_000),
          },
          { id: 'offer-declined', providerId: 'old-driver', status: 'DECLINED' },
          {
            id: 'offer-expired',
            providerId: 'expired-driver',
            status: 'PENDING',
            expiresAt: new Date(Date.now() - 1_000),
          },
        ],
      },
    ]);
    prismaMock.prisma.provider.findMany.mockResolvedValueOnce([
      {
        id: 'provider-1',
        vehicleType: 'carro',
        vehicleModel: 'Onix',
        vehicleColor: 'Prata',
        vehiclePlate: 'ABC1D23',
        services: [],
        locations: { lat: -7.11, lng: -48.21, updatedAt: new Date() },
        user: { name: 'Joao', avatarUrl: null },
      },
    ] as never);

    await withApi(async (url) => {
      const response = await fetch(url);
      expect(response.status).toBe(200);
      const body = await response.json() as Array<Record<string, unknown>>;
      expect(body[0].notifiedDrivers).toEqual([
        {
          id: 'provider-1',
          name: 'Joao',
          avatarUrl: null,
          vehicleType: 'carro',
          vehicleModel: 'Onix',
          vehicleColor: 'Prata',
          vehiclePlate: 'ABC1D23',
          lat: -7.11,
          lng: -48.21,
        },
      ]);
      // Nem telefone nem hash de senha podem vazar no resumo.
      expect(JSON.stringify(body[0].notifiedDrivers)).not.toContain('phone');
    });
    expect(prismaMock.prisma.provider.findMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { userId: { in: ['user-driver-1'] } },
      }),
    );
  });

  it('declines pending offers in the same transaction as cancellation', async () => {
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(service)
      .mockResolvedValueOnce({ ...service, status: 'CANCELLED' });
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.tx.serviceOffer.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'CANCELLED', reason: 'Teste' }),
      });

      expect(response.status).toBe(200);
      const body = await response.json() as { status: string };
      expect(body.status).toBe('CANCELLED');
      expect(prismaMock.tx.serviceOffer.updateMany).toHaveBeenCalledWith({
        where: { serviceRequestId: 'service-1', status: 'PENDING' },
        data: expect.objectContaining({ status: 'DECLINED' }),
      });
      expect(prismaMock.tx.auditLog.create).toHaveBeenCalledWith({
        data: expect.objectContaining({
          action: 'RIDE_STATUS_CANCELLED',
          entityId: 'service-1',
          metadata: expect.objectContaining({ from: 'OFFERED', to: 'CANCELLED' }),
        }),
      });
    });
  });

  it('upserts the card-release outbox event when cancelling a card ride', async () => {
    const cardRide = { ...service, paymentMethod: 'CARD' };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(cardRide as never)
      .mockResolvedValueOnce({ ...cardRide, status: 'CANCELLED' } as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.tx.serviceOffer.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'CANCELLED', reason: 'Teste' }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({ status: 'CANCELLED' });
    });

    expect(prismaMock.tx.serviceOutboxEvent.upsert).toHaveBeenCalledWith({
      where: { eventKey: 'RIDE_CARD_RELEASE:service-1' },
      create: {
        serviceRequestId: 'service-1',
        type: 'RIDE_CARD_RELEASE',
        eventKey: 'RIDE_CARD_RELEASE:service-1',
        availableAt: expect.any(Date),
      },
      update: {},
    });
  });

  it('dispatches a Mercado Pago card ride only to connected drivers', async () => {
    const authorizedRide = {
      ...service,
      id: 'mercadopago-card-ride',
      status: 'PENDING',
      paymentMethod: 'MERCADOPAGO_CARD',
      paymentStatus: 'PENDING',
      baseFare: 10,
      suggestedPrice: 10,
      finalAmount: 10,
      offers: [],
      negotiations: [],
      fareAdjustments: [],
    };
    prismaMock.prisma.serviceOutboxEvent.findMany.mockResolvedValueOnce([
      {
        id: 'dispatch-event-1',
        eventKey: 'RIDE_DISPATCH:authorized-card-ride:CREATED',
        serviceRequestId: authorizedRide.id,
        type: 'RIDE_DISPATCH',
        payload: null,
      },
    ] as never);
    prismaMock.prisma.serviceOutboxEvent.updateMany.mockResolvedValueOnce({
      count: 1,
    } as never);
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(
      authorizedRide as never,
    );
    prismaMock.prisma.serviceRequest.updateMany.mockResolvedValueOnce({
      count: 1,
    } as never);
    prismaMock.prisma.serviceOffer.findMany.mockResolvedValueOnce([] as never);
    prismaMock.tx.serviceOffer.create.mockResolvedValueOnce({
      id: 'driver-offer-1',
    } as never);
    vi.mocked(findNearbyProviders).mockResolvedValueOnce([
      {
        providerId: 'provider-1',
        userId: 'driver-user-1',
        name: 'Motorista de teste',
        distanceKm: 1,
        ratingAvg: 5,
        serviceAreaRadiusKm: 50,
      },
    ]);

    await processDispatchOutbox();

    expect(findNearbyProviders).toHaveBeenCalledWith(
      authorizedRide.originLat,
      authorizedRide.originLng,
      50,
      authorizedRide.category,
      false,
      true,
    );
    expect(prismaMock.tx.serviceOffer.create).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({
          serviceRequestId: authorizedRide.id,
          providerId: 'driver-user-1',
          message: 'Despacho automático',
        }),
      }),
    );
    expect(prismaMock.prisma.serviceRequest.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { id: authorizedRide.id, status: 'PENDING' },
        data: { status: 'OFFERED' },
      }),
    );
  });

  it('does not notify a driver about an offer that was revoked after cancellation', async () => {
    const revokedOfferEvent = {
      id: 'revoked-offer-notification',
      eventKey: 'DISPATCH_NOTIFICATION:revoked-offer',
      serviceRequestId: 'service-1',
      type: 'DISPATCH_NOTIFICATION',
      payload: {
        providerId: 'driver-user-1',
        offerId: 'revoked-offer',
        destination: 'Destino',
      },
    };
    prismaMock.prisma.serviceOutboxEvent.findMany
      .mockResolvedValueOnce([revokedOfferEvent] as never)
      .mockResolvedValueOnce([revokedOfferEvent] as never);
    prismaMock.prisma.serviceOutboxEvent.updateMany.mockResolvedValueOnce({
      count: 1,
    } as never);
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: 'PENDING',
      providerId: null,
      offers: [{
        id: 'revoked-offer',
        providerId: 'driver-user-1',
        status: 'DECLINED',
      }],
    } as never);

    await processDispatchOutbox('service-1');

    expect(wsMock.sendToUsers).not.toHaveBeenCalled();
    expect(notificationsMock.createRideNotification).not.toHaveBeenCalled();
    expect(prismaMock.prisma.serviceOutboxEvent.updateMany).toHaveBeenLastCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({
          processedAt: expect.any(Date),
          lastError: 'offer is no longer eligible for dispatch notification',
        }),
      }),
    );
  });

  it('captures an authorized card payment and completes the ride only after payment', async () => {
    const completedRide = {
      ...service,
      id: 'completed-card-ride',
      clientId: 'client-1',
      status: 'IN_PROGRESS',
      paymentMethod: 'CARD',
      paymentStatus: 'AUTHORIZED',
      finalAmount: 10,
    };
    const event = {
      id: 'capture-event-1',
      eventKey: 'RIDE_CARD_CAPTURE:completed-card-ride',
      serviceRequestId: 'completed-card-ride',
      type: 'RIDE_CARD_CAPTURE',
      payload: null,
    };
    const capture = vi.fn().mockResolvedValue({
      id: 'pi_authorized_ride',
      status: 'succeeded',
      amount_received: 1000,
      latest_charge: null,
    });

    prismaMock.prisma.serviceOutboxEvent.findMany.mockResolvedValueOnce([
      event,
    ] as never);
    prismaMock.prisma.serviceOutboxEvent.updateMany.mockResolvedValueOnce({
      count: 1,
    } as never);
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(
      completedRide as never,
    );
    prismaMock.prisma.paymentTransaction.findUnique.mockResolvedValueOnce({
      externalId: 'pi_authorized_ride',
      status: 'AUTHORIZED',
      amount: 10,
    } as never);
    prismaMock.tx.paymentTransaction.findUnique.mockResolvedValueOnce({
      status: 'AUTHORIZED',
    } as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValue({
      count: 1,
    } as never);
    stripeMock.toStripeCents.mockReturnValue(1000);
    stripeMock.getStripe.mockReturnValueOnce({
      paymentIntents: { capture },
    } as never);

    await processDispatchOutbox();

    expect(capture).toHaveBeenCalledWith(
      'pi_authorized_ride',
      { amount_to_capture: 1000 },
      { idempotencyKey: 'ride:completed-card-ride:capture' },
    );
    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { id: 'completed-card-ride', paymentStatus: { not: 'PAID' } },
        data: expect.objectContaining({ paymentStatus: 'PAID' }),
      }),
    );
    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: {
          id: 'completed-card-ride',
          status: 'IN_PROGRESS',
          paymentStatus: 'PAID',
        },
        data: expect.objectContaining({ status: 'COMPLETED' }),
      }),
    );
    expect(prismaMock.prisma.serviceOutboxEvent.update).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { id: 'capture-event-1' },
        data: expect.objectContaining({
          processedAt: expect.any(Date),
          lockedUntil: null,
          lastError: null,
        }),
      }),
    );
  });

  it('records the driver share for deferred transfer when Connect has not been set up', async () => {
    const { enqueueDeferredDriverPayout } = await import('../lib/stripePayout');
    farePocConfigMock.stripeTransfersEnabled = true;
    const completedRide = {
      ...service,
      id: 'completed-card-ride-without-connect',
      clientId: 'client-1',
      status: 'IN_PROGRESS',
      paymentMethod: 'CARD',
      paymentStatus: 'AUTHORIZED',
      finalAmount: 10,
      provider: { stripeAccountId: null },
    };
    const event = {
      id: 'capture-event-deferred-connect',
      eventKey: 'RIDE_CARD_CAPTURE:completed-card-ride-without-connect',
      serviceRequestId: completedRide.id,
      type: 'RIDE_CARD_CAPTURE',
      payload: null,
    };
    const capture = vi.fn().mockResolvedValue({
      id: 'pi_deferred_connect',
      status: 'succeeded',
      amount_received: 1000,
      currency: 'brl',
      latest_charge: 'ch_deferred_connect',
    });
    prismaMock.prisma.serviceOutboxEvent.findMany.mockResolvedValueOnce([
      event,
    ] as never);
    prismaMock.prisma.serviceOutboxEvent.updateMany.mockResolvedValueOnce({
      count: 1,
    } as never);
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(
      completedRide as never,
    );
    prismaMock.prisma.paymentTransaction.findUnique.mockResolvedValueOnce({
      id: 'authorization-transaction',
      externalId: 'pi_deferred_connect',
      status: 'AUTHORIZED',
      amount: 10,
    } as never);
    prismaMock.tx.paymentTransaction.findUnique.mockResolvedValueOnce({
      status: 'AUTHORIZED',
    } as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValue({
      count: 1,
    } as never);
    stripeMock.toStripeCents.mockReturnValue(1000);
    stripeMock.getStripe.mockReturnValueOnce({
      paymentIntents: { capture },
    } as never);

    await processDispatchOutbox();

    expect(enqueueDeferredDriverPayout).toHaveBeenCalledWith({
      paymentTransactionId: 'authorization-transaction',
      paymentIntentId: 'pi_deferred_connect',
      chargeId: 'ch_deferred_connect',
      amountCents: 950,
      currency: 'brl',
    });
    expect(stripeMock.createRideTransfer).not.toHaveBeenCalled();
  });

  it('does not report a status change as successful when its audit write fails', async () => {
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(service);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.tx.serviceOffer.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.tx.auditLog.create.mockRejectedValueOnce(new Error('audit unavailable'));

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'CANCELLED', reason: 'Teste' }),
      });

      expect(response.status).toBe(500);
      expect(prismaMock.tx.auditLog.create).toHaveBeenCalledTimes(1);
      expect(prismaMock.prisma.serviceRequest.findUnique).toHaveBeenCalledTimes(1);
    });
  });

  it('commits passenger cancellation debt and driver compensation with the cancellation', async () => {
    const waitingStartedAt = new Date(Date.now() - 6 * 60_000);
    const arrivedRide = {
      ...service,
      status: 'ARRIVED',
      providerId: 'provider-1',
      driverMovedAt: new Date(),
      driverAcceptedAt: new Date(),
      driverStartLat: -7.1,
      driverStartLng: -48.2,
      waitingStartedAt,
      suggestedPrice: 20,
      baseFare: 20,
      finalAmount: 20,
      paymentStatus: 'PENDING',
    };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(arrivedRide as never)
      .mockResolvedValueOnce({ ...arrivedRide, status: 'CANCELLED', paymentStatus: 'PAID' } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      userId: 'provider-user-1',
      vehicleType: 'carro',
    } as never);
    prismaMock.prisma.providerLocation.findFirst.mockResolvedValueOnce(null as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.tx.serviceOffer.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'CANCELLED', reason: 'Passageiro cancelou' }),
      });

      expect(response.status).toBe(200);
      expect(prismaMock.tx.user.update).toHaveBeenCalledWith({
        where: { id: 'client-1' },
        data: { pendingCancellationFee: { increment: 1.5 } },
      });
      expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(expect.objectContaining({
        data: expect.objectContaining({
          paymentStatus: 'PAID',
          paymentMethod: 'CANCELLATION',
          cancellationFee: 20,
        }),
      }));
      expect(prismaMock.tx.auditLog.create).toHaveBeenCalledWith({
        data: expect.objectContaining({ action: 'CANCELLATION_COMPENSATION_PAID' }),
      });
    });
  });
});

describe('ride telemetry collection', () => {
  it('refuses to start a card ride before payment is authorized even with the correct PIN', async () => {
    const unpaidRide = {
      ...service,
      status: 'ARRIVED',
      paymentMethod: 'CARD',
      paymentStatus: 'PENDING',
      providerId: 'provider-1',
      startPin: '1234',
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(unpaidRide as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({ userId: 'driver-user-1' } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'IN_PROGRESS', pin: '1234' }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({ code: 'PAYMENT_REQUIRED_BEFORE_START' });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
    expect(prismaMock.tx.auditLog.create).not.toHaveBeenCalled();
  });

  it('starts an authorized card ride with the correct boarding PIN', async () => {
    const arrivedRide = {
      ...service,
      status: 'ARRIVED',
      paymentMethod: 'CARD',
      paymentStatus: 'AUTHORIZED',
      paymentExternalId: 'pi_active_card_ride',
      providerId: 'provider-1',
      startPin: '1234',
      finalAmount: 10,
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(arrivedRide as never)
      .mockResolvedValueOnce({
        ...arrivedRide,
        status: 'IN_PROGRESS',
        offers: [],
        negotiations: [],
        fareAdjustments: [],
      } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      userId: 'driver-user-1',
      vehicleType: 'carro',
    } as never);
    prismaMock.prisma.providerLocation.findFirst.mockResolvedValueOnce(null as never);
    prismaMock.prisma.paymentTransaction.findUnique.mockResolvedValueOnce({
      externalId: 'pi_active_card_ride',
      status: 'AUTHORIZED',
      amount: 10,
    } as never);
    stripeMock.toStripeCents.mockReturnValue(1000);
    stripeMock.getStripe.mockReturnValueOnce({
      paymentIntents: {
        retrieve: vi.fn().mockResolvedValue({
          id: 'pi_active_card_ride',
          status: 'requires_capture',
          capture_method: 'manual',
          amount: 1000,
          metadata: {
            service_id: 'service-1',
            client_id: 'client-1',
            purpose: 'ride_authorization',
          },
        }),
      },
    } as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'IN_PROGRESS', pin: '1234' }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({ status: 'IN_PROGRESS' });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({ status: 'IN_PROGRESS' }),
      }),
    );
  });

  it('refuses to start a card ride if Stripe authorization has expired', async () => {
    const arrivedRide = {
      ...service,
      status: 'ARRIVED',
      paymentMethod: 'CARD',
      paymentStatus: 'AUTHORIZED',
      paymentExternalId: 'pi_expired_card_ride',
      providerId: 'provider-1',
      startPin: '1234',
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(
      arrivedRide as never,
    );
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      userId: 'driver-user-1',
    } as never);
    prismaMock.prisma.paymentTransaction.findUnique.mockResolvedValueOnce({
      externalId: 'pi_expired_card_ride',
      status: 'AUTHORIZED',
      amount: 10,
    } as never);
    stripeMock.toStripeCents.mockReturnValue(1000);
    stripeMock.getStripe.mockReturnValueOnce({
      paymentIntents: {
        retrieve: vi.fn().mockResolvedValue({
          id: 'pi_expired_card_ride',
          status: 'canceled',
          capture_method: 'manual',
          amount: 1000,
          metadata: {
            service_id: 'service-1',
            client_id: 'client-1',
            purpose: 'ride_authorization',
          },
        }),
      },
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'IN_PROGRESS', pin: '1234' }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: 'CARD_AUTHORIZATION_NOT_ACTIVE',
      });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
    expect(prismaMock.tx.auditLog.create).not.toHaveBeenCalled();
  });

  it(
    'allows a Mercado Pago card ride to start after the correct boarding PIN',
    async () => {
      const arrivedRide = {
        ...service,
        status: 'ARRIVED',
        paymentMethod: 'MERCADOPAGO_CARD',
        paymentStatus: 'PENDING',
        providerId: 'provider-1',
        startPin: '1234',
        finalAmount: 10,
      };
      prismaMock.auth.userId = 'driver-user-1';
      prismaMock.auth.role = 'PROVIDER';
      prismaMock.prisma.serviceRequest.findUnique
        .mockResolvedValueOnce(arrivedRide as never)
        .mockResolvedValueOnce({
          ...arrivedRide,
          status: 'IN_PROGRESS',
          offers: [],
          negotiations: [],
          fareAdjustments: [],
        } as never);
      prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
        userId: 'driver-user-1',
        vehicleType: 'carro',
      } as never);
      prismaMock.prisma.providerLocation.findFirst.mockResolvedValueOnce(null as never);
      prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });

      await withApi(async (url) => {
        const response = await fetch(`${url}/service-1/status`, {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({ status: 'IN_PROGRESS', pin: '1234' }),
        });

        expect(response.status).toBe(200);
        expect(await response.json()).toMatchObject({ status: 'IN_PROGRESS' });
      });

      expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
        expect.objectContaining({
          data: expect.objectContaining({ status: 'IN_PROGRESS' }),
        }),
      );
    },
  );

  it(
    'allows an unpaid cash ride to start and settle after drop-off',
    async () => {
    const arrivedRide = {
      ...service,
      status: 'ARRIVED',
      paymentMethod: 'CASH',
      paymentStatus: 'PENDING',
      providerId: 'provider-1',
      startPin: '1234',
      finalAmount: 10,
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(arrivedRide as never)
      .mockResolvedValueOnce({
        ...arrivedRide,
        status: 'IN_PROGRESS',
        offers: [],
        negotiations: [],
        fareAdjustments: [],
      } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      userId: 'driver-user-1',
      vehicleType: 'carro',
    } as never);
    prismaMock.prisma.providerLocation.findFirst.mockResolvedValueOnce(null as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'IN_PROGRESS', pin: '1234' }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({ status: 'IN_PROGRESS' });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({ status: 'IN_PROGRESS' }),
      }),
    );
    },
  );

  it('records a failed boarding PIN attempt without storing the submitted PIN', async () => {
    const arrivedRide = {
      ...service,
      status: 'ARRIVED',
      providerId: 'provider-1',
      startPin: '1234',
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(arrivedRide as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({ userId: 'driver-user-1' } as never);
    prismaMock.tx.auditLog.count.mockResolvedValueOnce(0);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'IN_PROGRESS', pin: '0000' }),
      });

      expect(response.status).toBe(400);
    });

    expect(prismaMock.tx.auditLog.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        action: 'RIDE_PIN_ATTEMPT',
        entityId: 'service-1',
        metadata: { attemptNumber: 1, valid: false },
      }),
    });
    expect(JSON.stringify(prismaMock.tx.auditLog.create.mock.calls)).not.toContain('0000');
  });

  it('raises a reviewable route incident only after two minutes of sustained deviation', async () => {
    const now = Date.now();
    const rideInProgress = {
      ...service,
      status: 'IN_PROGRESS',
      provider: { userId: 'driver-user-1' },
      plannedRoutePolyline: '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(rideInProgress as never);
    prismaMock.prisma.rideLocation.createMany.mockResolvedValueOnce({ count: 3 });
    prismaMock.prisma.rideLocation.findFirst.mockResolvedValueOnce(null as never);
    const candidate = {
      id: 'incident-1',
      serviceRequestId: 'service-1',
      eventKey: 'route-deviation',
      type: 'ROUTE_DEVIATION',
      status: 'OBSERVING',
      startedAt: new Date(now - 120_000),
      lastObservedAt: new Date(now - 120_000),
      maxDistanceM: 900,
    };
    prismaMock.tx.rideIncident.findFirst.mockResolvedValueOnce(null);
    prismaMock.tx.rideIncident.create.mockResolvedValueOnce(candidate as never);
    prismaMock.tx.rideIncident.update
      .mockResolvedValueOnce({ ...candidate, lastObservedAt: new Date(now - 60_000) } as never)
      .mockResolvedValueOnce({
        ...candidate,
        status: 'NEEDS_REVIEW',
        detectedAt: new Date(now),
        lastObservedAt: new Date(now),
      } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/locations`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          points: [0, 60, 120].map((seconds) => ({
            id: `point-${seconds}`,
            lat: 38.5,
            lng: -120.19,
            capturedAt: new Date(now - (120 - seconds) * 1000).toISOString(),
          })),
        }),
      });

      expect(response.status).toBe(200);
    });

    expect(prismaMock.tx.rideIncident.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        type: 'ROUTE_DEVIATION',
        status: 'OBSERVING',
        metadata: { thresholdMeters: 150, sustainedSeconds: 120 },
      }),
    });
    expect(prismaMock.tx.rideIncident.update).toHaveBeenLastCalledWith({
      where: { id: 'incident-1' },
      data: expect.objectContaining({
        status: 'NEEDS_REVIEW',
        detectedAt: expect.any(Date),
      }),
    });
  });
});

describe('direct cancellation atomicity', () => {
  it('commits cancellation fee, driver compensation, payment, and audit together', async () => {
    const waitingStartedAt = new Date(Date.now() - 6 * 60_000);
    const arrivedRide = {
      ...service,
      status: 'ARRIVED',
      providerId: 'provider-1',
      suggestedPrice: 20,
      baseFare: 20,
      finalAmount: 20,
      paymentStatus: 'PENDING',
      driverAcceptedAt: waitingStartedAt,
      waitingStartedAt,
    };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(arrivedRide as never)
      .mockResolvedValueOnce({ ...arrivedRide, status: 'CANCELLED', paymentStatus: 'PAID' } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({ userId: 'provider-user-1' } as never);
    prismaMock.prisma.providerLocation.findUnique.mockResolvedValueOnce(null as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.tx.serviceOffer.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/cancel`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ reason: 'Passageiro cancelou' }),
      });
      expect(response.status).toBe(200);
    });

    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(expect.objectContaining({
      data: expect.objectContaining({
        status: 'CANCELLED',
        paymentStatus: 'PAID',
        paymentMethod: 'CANCELLATION',
        cancellationFee: 20,
      }),
    }));
    expect(prismaMock.tx.user.update).toHaveBeenCalledWith({
      where: { id: 'client-1' },
      data: { pendingCancellationFee: { increment: 2.1 } },
    });
    expect(prismaMock.prisma.user.update).not.toHaveBeenCalled();
    expect(prismaMock.tx.auditLog.create).toHaveBeenCalledWith(expect.objectContaining({
      data: expect.objectContaining({ action: 'CANCELLATION_COMPENSATION_PAID' }),
    }));
    expect(prismaMock.tx.auditLog.create).toHaveBeenCalledWith(expect.objectContaining({
      data: expect.objectContaining({ action: 'RIDE_STATUS_CANCELLED' }),
    }));
  });
});

describe('waiting fare refresh', () => {
  it('does not overwrite a status transition with a stale ARRIVED read', async () => {
    const waitingStartedAt = new Date(Date.now() - 4 * 60_000);
    const staleRide = { ...service, status: 'ARRIVED', waitingStartedAt, waitingSeconds: 0, waitingFee: 0 };
    const latestRide = { ...staleRide, status: 'IN_PROGRESS', waitingSeconds: 240, waitingFee: 0.2 };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(staleRide as never)
      .mockResolvedValueOnce(latestRide as never);
    prismaMock.prisma.serviceRequest.updateMany.mockResolvedValueOnce({ count: 0 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1`);
      expect(response.status).toBe(200);
      const body = await response.json() as Record<string, unknown>;
      expect(body.status).toBe('IN_PROGRESS');
    });

    expect(prismaMock.prisma.serviceRequest.updateMany).toHaveBeenCalledWith(expect.objectContaining({
      where: { id: 'service-1', status: 'ARRIVED', waitingStartedAt },
    }));
  });
});

describe('fixed ride fare during waiting', () => {
  it('records wait time without increasing the confirmed fare', async () => {
    const now = Date.now();
    const waitingStartedAt = new Date(now - 180_000);
    const arrivedRide = {
      ...service,
      status: 'ARRIVED',
      paymentStatus: 'PAID',
      providerId: 'provider-1',
      startPin: '1234',
      waitingStartedAt,
      waitingFreeUntil: new Date(waitingStartedAt.getTime() + 120_000),
      baseFare: 20,
      finalAmount: 20,
    };
    prismaMock.auth.userId = 'provider-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(arrivedRide as never)
      .mockResolvedValueOnce({ ...arrivedRide, status: 'IN_PROGRESS', waitingSeconds: 180, waitingFee: 0, finalAmount: 20 } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({ userId: 'provider-user-1', vehicleType: 'carro' } as never);
    prismaMock.prisma.providerLocation.findFirst.mockResolvedValueOnce(null as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'IN_PROGRESS', pin: '1234' }),
      });
      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({ finalAmount: 20 });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(expect.objectContaining({
      data: expect.objectContaining({
        status: 'IN_PROGRESS',
        waitingSeconds: 180,
        waitingFee: 0,
      }),
    }));
    expect(prismaMock.tx.fareAdjustment.create).not.toHaveBeenCalled();
    expect(prismaMock.tx.auditLog.create).toHaveBeenCalledWith(expect.objectContaining({
      data: expect.objectContaining({
        action: 'RIDE_STATUS_IN_PROGRESS',
        metadata: expect.objectContaining({
          waitingPolicy: expect.objectContaining({ version: 'fixed-ride-fare-v1', waitingSeconds: 180, waitingFee: 0 }),
        }),
      }),
    }));
  });
});

describe('route change concurrency', () => {
  it('keeps an unreviewed route alert pending when the route changes', async () => {
    const serviceInProgress = {
      ...service,
      status: 'IN_PROGRESS',
      provider: { locations: { lat: -7.15, lng: -48.25, updatedAt: new Date() } },
    };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(serviceInProgress as never)
      .mockResolvedValueOnce({ ...serviceInProgress, fareAdjustments: [], negotiations: [] } as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/route-change`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ destAddress: 'Novo destino', destLat: -7.3, destLng: -48.4 }),
      });
      expect(response.status).toBe(200);
    });

    expect(prismaMock.tx.rideIncident.updateMany).toHaveBeenNthCalledWith(1, {
      where: {
        serviceRequestId: 'service-1',
        type: 'ROUTE_DEVIATION',
        endedAt: null,
        status: 'OBSERVING',
      },
      data: { endedAt: expect.any(Date), status: 'CLEARED' },
    });
    expect(prismaMock.tx.rideIncident.updateMany).toHaveBeenNthCalledWith(2, {
      where: {
        serviceRequestId: 'service-1',
        type: 'ROUTE_DEVIATION',
        endedAt: null,
        status: 'NEEDS_REVIEW',
      },
      data: { endedAt: expect.any(Date) },
    });
    const updateData = prismaMock.tx.serviceRequest.updateMany.mock.calls[0][0].data;
    expect(updateData).not.toHaveProperty('finalAmount');
    expect(prismaMock.tx.fareAdjustment.create).not.toHaveBeenCalled();
  });

  it('allows a current destination on the equator', async () => {
    const serviceInProgress = {
      ...service,
      status: 'IN_PROGRESS',
      destLat: 0,
      destLng: -48.3,
      provider: { locations: { lat: -7.15, lng: -48.25, updatedAt: new Date() } },
    };
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(serviceInProgress as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 0 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/route-change`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ destAddress: 'Novo destino', destLat: -7.3, destLng: -48.4 }),
      });
      expect(response.status).toBe(409);
    });

    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(expect.objectContaining({
      where: { id: 'service-1', status: 'IN_PROGRESS' },
    }));
  });

  it('rejects a route change if the ride leaves IN_PROGRESS before commit', async () => {
    const serviceInProgress = {
      ...service,
      status: 'IN_PROGRESS',
      destLat: -7.2,
      destLng: -48.3,
      provider: { locations: { lat: -7.15, lng: -48.25, updatedAt: new Date() } },
    };
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(serviceInProgress as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 0 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/route-change`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ destAddress: 'Novo destino', destLat: -7.3, destLng: -48.4 }),
      });
      expect(response.status).toBe(409);
    });

    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(expect.objectContaining({
      where: { id: 'service-1', status: 'IN_PROGRESS' },
    }));
    expect(prismaMock.tx.auditLog.create).not.toHaveBeenCalled();
  });

  it('rejects a stop if the ride leaves IN_PROGRESS before commit', async () => {
    const serviceInProgress = {
      ...service,
      status: 'IN_PROGRESS',
      destLat: -7.2,
      destLng: -48.3,
      provider: { locations: { lat: -7.15, lng: -48.25, updatedAt: new Date() } },
    };
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(serviceInProgress as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 0 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/stops`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ destAddress: 'Parada', destLat: -7.3, destLng: -48.4 }),
      });
      expect(response.status).toBe(409);
    });

    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(expect.objectContaining({
      where: { id: 'service-1', status: 'IN_PROGRESS' },
    }));
    expect(prismaMock.tx.rideStop.create).not.toHaveBeenCalled();
    expect(prismaMock.tx.auditLog.create).not.toHaveBeenCalled();
  });

  it('records a stop without increasing the agreed ride fare', async () => {
    const serviceInProgress = {
      ...service,
      status: 'IN_PROGRESS',
      baseFare: 10,
      finalAmount: 10,
      destLat: -7.2,
      destLng: -48.3,
      provider: { locations: { lat: -7.15, lng: -48.25, updatedAt: new Date() } },
    };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(serviceInProgress as never)
      .mockResolvedValueOnce({
        ...serviceInProgress,
        fareAdjustments: [],
        stops: [{ address: 'Parada', routeFee: 0 }],
      } as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/stops`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ destAddress: 'Parada', destLat: -7.3, destLng: -48.4 }),
      });
      expect(response.status).toBe(201);
      expect(await response.json()).toMatchObject({ finalAmount: 10 });
    });

    const updateData = prismaMock.tx.serviceRequest.updateMany.mock.calls[0][0].data;
    expect(updateData).not.toHaveProperty('finalAmount');
    expect(prismaMock.tx.rideStop.create).toHaveBeenCalledWith({
      data: expect.objectContaining({ routeFee: 0 }),
    });
    expect(prismaMock.tx.fareAdjustment.create).not.toHaveBeenCalled();
  });
});

describe('expired offer renewal', () => {
  it('commits the renewed offer, audit entry, and retry event together', async () => {
    const expiresAt = new Date(Date.now() + 60_000);
    prismaMock.prisma.serviceRequest.findMany.mockResolvedValueOnce([] as never);
    prismaMock.prisma.serviceOffer.findMany.mockResolvedValueOnce([{
      id: 'offer-expired',
      serviceRequestId: 'service-1',
      providerId: 'provider-user-1',
      attempts: 1,
      serviceRequest: { expiresAt },
    }] as never);
    prismaMock.tx.serviceOffer.updateMany.mockResolvedValueOnce({ count: 1 });

    await renewExpiredOffers();

    expect(prismaMock.tx.serviceOffer.updateMany).toHaveBeenCalledWith(expect.objectContaining({
      where: expect.objectContaining({ id: 'offer-expired', status: 'PENDING', expiresAt: expect.any(Object) }),
      data: expect.objectContaining({ attempts: { increment: 1 }, respondedAt: null }),
    }));
    expect(prismaMock.tx.auditLog.create).toHaveBeenCalledWith(expect.objectContaining({
      data: expect.objectContaining({ action: 'OFFER_RENEWED', entityId: 'offer-expired' }),
    }));
    expect(prismaMock.tx.serviceOutboxEvent.create).toHaveBeenCalledWith(expect.objectContaining({
      data: expect.objectContaining({
        serviceRequestId: 'service-1',
        type: 'OFFER_RENEWED_NOTIFICATION',
        eventKey: 'OFFER_RENEWED:offer-expired:2',
      }),
    }));
    expect(wsMock.sendToUser).not.toHaveBeenCalled();
  });

  it('replays a pending retry event and acknowledges it after publishing', async () => {
    const event = {
      id: 'outbox-1',
      serviceRequestId: 'service-1',
      type: 'OFFER_RENEWED_NOTIFICATION',
      eventKey: 'OFFER_RENEWED:offer-expired:2',
      payload: { offerId: 'offer-expired', providerId: 'provider-user-1', attempt: 2 },
    };
    prismaMock.prisma.serviceOutboxEvent.findMany.mockResolvedValueOnce([event] as never);
    prismaMock.prisma.serviceOutboxEvent.updateMany.mockResolvedValueOnce({ count: 1 });
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: 'OFFERED',
      offers: [{ id: 'offer-expired', status: 'PENDING', providerId: 'provider-user-1' }],
    } as never);

    await processDispatchOutbox();

    expect(wsMock.sendToUser).toHaveBeenCalledWith('provider-user-1', 'service:dispatch', {
      serviceId: 'service-1',
      offerId: 'offer-expired',
      retry: true,
    });
    expect(prismaMock.prisma.serviceOutboxEvent.update).toHaveBeenCalledWith(expect.objectContaining({
      where: { id: 'outbox-1' },
      data: expect.objectContaining({ processedAt: expect.any(Date), lockedUntil: null, lastError: null }),
    }));
  });

  it('broadcasts all eligible driver offers together before awaiting push notifications', async () => {
    const dispatchEvents = [
      {
        id: 'dispatch-1',
        serviceRequestId: 'service-1',
        type: 'DISPATCH_NOTIFICATION',
        eventKey: 'DISPATCH:service-1:offer-1',
        payload: { providerId: 'driver-1', offerId: 'offer-1', amount: 10, destination: 'Destino' },
      },
      {
        id: 'dispatch-2',
        serviceRequestId: 'service-1',
        type: 'DISPATCH_NOTIFICATION',
        eventKey: 'DISPATCH:service-1:offer-2',
        payload: { providerId: 'driver-2', offerId: 'offer-2', amount: 10, destination: 'Destino' },
      },
    ];
    let activeNotifications = 0;
    let maxConcurrentNotifications = 0;
    const operationOrder: string[] = [];
    wsMock.sendToUsers.mockImplementation(() => operationOrder.push('websocket'));
    notificationsMock.createRideNotification.mockImplementation(async () => {
      operationOrder.push('push');
      activeNotifications++;
      maxConcurrentNotifications = Math.max(maxConcurrentNotifications, activeNotifications);
      await new Promise((resolve) => setTimeout(resolve, 5));
      activeNotifications--;
    });
    prismaMock.prisma.serviceOutboxEvent.findMany
      .mockResolvedValueOnce(dispatchEvents as never)
      .mockResolvedValueOnce(dispatchEvents as never);
    prismaMock.prisma.serviceOutboxEvent.updateMany
      .mockResolvedValueOnce({ count: 1 })
      .mockResolvedValueOnce({ count: 1 });
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: 'OFFERED',
      finalAmount: 10,
      suggestedPrice: 10,
      offers: [
        { id: 'offer-1', providerId: 'driver-1', status: 'PENDING' },
        { id: 'offer-2', providerId: 'driver-2', status: 'PENDING' },
      ],
    } as never);

    await processDispatchOutbox();

    expect(wsMock.sendToUsers).toHaveBeenCalledTimes(1);
    expect(wsMock.sendToUsers).toHaveBeenCalledWith([
      {
        userId: 'driver-1',
        event: 'service:dispatch',
        data: { serviceId: 'service-1', offerId: 'offer-1' },
      },
      {
        userId: 'driver-2',
        event: 'service:dispatch',
        data: { serviceId: 'service-1', offerId: 'offer-2' },
      },
    ]);
    expect(operationOrder[0]).toBe('websocket');
    expect(maxConcurrentNotifications).toBe(2);
    expect(prismaMock.prisma.serviceOutboxEvent.update).toHaveBeenCalledTimes(2);
  });

  it('cancels all losing driver offers together and pushes the cancellation in parallel', async () => {
    const cancellationEvents = [
      {
        id: 'cancel-1',
        serviceRequestId: 'service-1',
        type: 'DISPATCH_CANCELLED_NOTIFICATION',
        eventKey: 'DISPATCH_CANCELLED:service-1:offer-2',
        payload: { providerId: 'driver-2', offerId: 'offer-2' },
      },
      {
        id: 'cancel-2',
        serviceRequestId: 'service-1',
        type: 'DISPATCH_CANCELLED_NOTIFICATION',
        eventKey: 'DISPATCH_CANCELLED:service-1:offer-3',
        payload: { providerId: 'driver-3', offerId: 'offer-3' },
      },
    ];
    let activeNotifications = 0;
    let maxConcurrentNotifications = 0;
    notificationsMock.createRideNotification.mockImplementation(async () => {
      activeNotifications++;
      maxConcurrentNotifications = Math.max(maxConcurrentNotifications, activeNotifications);
      await new Promise((resolve) => setTimeout(resolve, 5));
      activeNotifications--;
    });
    prismaMock.prisma.serviceOutboxEvent.findMany
      .mockResolvedValueOnce(cancellationEvents as never)
      .mockResolvedValueOnce(cancellationEvents as never);
    prismaMock.prisma.serviceOutboxEvent.updateMany
      .mockResolvedValueOnce({ count: 1 })
      .mockResolvedValueOnce({ count: 1 });
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      id: 'service-1',
      status: 'ACCEPTED',
      providerId: 'provider-record-1',
      acceptedOfferId: 'offer-1',
      offers: [
        { id: 'offer-1', providerId: 'driver-1', status: 'ACCEPTED' },
        { id: 'offer-2', providerId: 'driver-2', status: 'DECLINED' },
        { id: 'offer-3', providerId: 'driver-3', status: 'DECLINED' },
      ],
    } as never);

    await processDispatchOutbox('service-1');

    expect(wsMock.sendToUsers).toHaveBeenCalledWith([
      {
        userId: 'driver-2',
        event: 'service:dispatch',
        data: { serviceId: 'service-1', offerId: 'offer-2', cancelled: true },
      },
      {
        userId: 'driver-3',
        event: 'service:dispatch',
        data: { serviceId: 'service-1', offerId: 'offer-3', cancelled: true },
      },
    ]);
    expect(notificationsMock.createRideNotification).toHaveBeenCalledTimes(2);
    expect(notificationsMock.createRideNotification).toHaveBeenCalledWith(expect.objectContaining({
      type: 'DISPATCH',
      title: 'Oferta cancelada',
      body: 'Esta oferta não está mais disponível.',
    }));
    expect(maxConcurrentNotifications).toBe(2);
    expect(prismaMock.prisma.serviceOutboxEvent.update).toHaveBeenCalledTimes(2);
  });

  it('retries a failed cancellation notification without blocking other offers', async () => {
    const cancellationEvents = [
      {
        id: 'cancel-failed',
        serviceRequestId: 'service-1',
        type: 'DISPATCH_CANCELLED_NOTIFICATION',
        eventKey: 'DISPATCH_CANCELLED:service-1:offer-2',
        payload: { providerId: 'driver-2', offerId: 'offer-2' },
      },
      {
        id: 'cancel-success',
        serviceRequestId: 'service-1',
        type: 'DISPATCH_CANCELLED_NOTIFICATION',
        eventKey: 'DISPATCH_CANCELLED:service-1:offer-3',
        payload: { providerId: 'driver-3', offerId: 'offer-3' },
      },
    ];
    notificationsMock.createRideNotification.mockImplementation(async ({ userId }) => {
      if (userId === 'driver-2') throw new Error('temporary notification failure');
    });
    prismaMock.prisma.serviceOutboxEvent.findMany
      .mockResolvedValueOnce(cancellationEvents as never)
      .mockResolvedValueOnce(cancellationEvents as never);
    prismaMock.prisma.serviceOutboxEvent.updateMany
      .mockResolvedValueOnce({ count: 1 })
      .mockResolvedValueOnce({ count: 1 });
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      id: 'service-1',
      status: 'ACCEPTED',
      providerId: 'provider-record-1',
      acceptedOfferId: 'offer-1',
      offers: [
        { id: 'offer-2', providerId: 'driver-2', status: 'DECLINED' },
        { id: 'offer-3', providerId: 'driver-3', status: 'DECLINED' },
      ],
    } as never);

    await processDispatchOutbox('service-1');

    expect(notificationsMock.createRideNotification).toHaveBeenCalledTimes(2);
    expect(prismaMock.prisma.serviceOutboxEvent.update).toHaveBeenCalledWith(expect.objectContaining({
      where: { id: 'cancel-failed' },
      data: expect.objectContaining({
        lockedUntil: null,
        availableAt: expect.any(Date),
        lastError: 'Error: temporary notification failure',
      }),
    }));
    expect(prismaMock.prisma.serviceOutboxEvent.update).toHaveBeenCalledWith(expect.objectContaining({
      where: { id: 'cancel-success' },
      data: expect.objectContaining({ processedAt: expect.any(Date), lastError: null }),
    }));
  });
});

describe('service creation idempotency', () => {
  it('rejects expired quotes and quotes for a different route', async () => {
    await withApi(async (url) => {
      const expired = await fetch(url, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify(rideRequestBody('CASH', {}, 'Viagem', -1000)),
      });
      expect(expired.status).toBe(409);
      expect(await expired.json()).toMatchObject({
        code: 'RIDE_QUOTE_EXPIRED_OR_INVALID',
      });

      const mismatchedBody = {
        ...rideRequestBody(),
        destAddress: 'Outro destino',
      };
      const mismatched = await fetch(url, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify(mismatchedBody),
      });
      expect(mismatched.status).toBe(409);
      expect(await mismatched.json()).toMatchObject({
        code: 'RIDE_QUOTE_EXPIRED_OR_INVALID',
      });
    });

    expect(prismaMock.prisma.user.findUnique).not.toHaveBeenCalled();
    expect(prismaMock.tx.serviceRequest.create).not.toHaveBeenCalled();
  });

  it('creates the ride and its audit entry in one transaction', async () => {
    const created = {
      ...service,
      id: 'created-ride',
      status: 'PENDING',
      baseFare: 10,
      finalAmount: 10,
      suggestedPrice: 10,
      offers: [],
      negotiations: [],
      fareAdjustments: [],
    };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce(created as never);
    prismaMock.prisma.user.findUnique.mockResolvedValueOnce({ pendingCancellationFee: 0 } as never);
    prismaMock.tx.serviceRequest.create.mockResolvedValueOnce(created as never);

    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'Idempotency-Key': 'ride:create-key',
        },
        body: JSON.stringify(rideRequestBody()),
      });

      expect(response.status).toBe(201);
      expect(prismaMock.tx.serviceRequest.create).toHaveBeenCalledWith(
        expect.objectContaining({
          data: expect.objectContaining({
            baseFare: 10,
            suggestedPrice: 10,
            finalAmount: 10,
            plannedRoutePolyline: 'encoded-route',
            routeDistanceM: 1000,
            routeDurationS: 180,
          }),
        }),
      );
      expect(quoteRide).not.toHaveBeenCalled();
      expect(prismaMock.tx.auditLog.create).toHaveBeenCalledWith({
        data: expect.objectContaining({
          action: 'RIDE_CREATED',
          entityType: 'ServiceRequest',
          entityId: 'created-ride',
        }),
      });
      expect(prismaMock.tx.serviceOutboxEvent.create).toHaveBeenCalledWith({
        data: expect.objectContaining({
          eventKey: 'RIDE_DISPATCH:created-ride:CREATED',
          serviceRequestId: 'created-ride',
          type: 'RIDE_DISPATCH',
        }),
      });
      expect(prismaMock.tx.serviceOutboxEvent.create).toHaveBeenCalledWith({
        data: expect.objectContaining({
          eventKey: 'RIDE_CREATED_NOTIFICATION:created-ride',
          serviceRequestId: 'created-ride',
          type: 'RIDE_CREATED_NOTIFICATION',
        }),
      });
    });
  });

      it('does not dispatch a card ride until Stripe authorization succeeds', async () => {
        const created = {
          ...service,
          id: 'created-card-ride',
          paymentMethod: 'CARD',
          paymentGateway: 'STRIPE',
          paymentStatus: 'PENDING',
          status: 'PAYMENT_AUTHORIZING',
          baseFare: 10,
          finalAmount: 10,
          suggestedPrice: 10,
          offers: [],
          negotiations: [],
          fareAdjustments: [],
        };
        prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(null);
        prismaMock.prisma.user.findUnique.mockResolvedValueOnce({
          pendingCancellationFee: 0,
          pendingCardFareBalance: 0,
          stripeCustomerId: 'cus_client_1',
          stripeOffSessionConsentAt: null,
        } as never);
        prismaMock.tx.serviceRequest.create.mockResolvedValueOnce(created as never);
        prismaMock.tx.paymentTransaction.create.mockResolvedValueOnce({
          id: 'transaction-1',
        } as never);
        stripeMock.ensureStripeCustomer.mockResolvedValueOnce('cus_client_1');
        stripeMock.createRideOnSessionAuthorizationIntent.mockResolvedValueOnce({
          id: 'pi_card_ride',
          client_secret: 'pi_card_ride_secret',
          status: 'requires_payment_method',
        });

        await withApi(async (url) => {
          const response = await fetch(url, {
            method: 'POST',
            headers: {
              'content-type': 'application/json',
              'Idempotency-Key': 'ride:card-create',
            },
            body: JSON.stringify(rideRequestBody('CARD')),
          });

          expect(response.status).toBe(201);
          expect(await response.json()).toMatchObject({
            id: 'created-card-ride',
            status: 'PAYMENT_AUTHORIZING',
            paymentMethod: 'CARD',
            paymentGateway: 'STRIPE',
            paymentIntentClientSecret: 'pi_card_ride_secret',
          });
        });

        expect(prismaMock.tx.serviceRequest.create).toHaveBeenCalledWith(
          expect.objectContaining({
            data: expect.objectContaining({
              status: 'PAYMENT_AUTHORIZING',
              paymentMethod: 'CARD',
              paymentGateway: 'STRIPE',
            }),
          }),
        );
        expect(prismaMock.tx.paymentTransaction.create).toHaveBeenCalledWith(
          expect.objectContaining({
            data: expect.objectContaining({
              idempotencyKey: 'ride:created-card-ride:authorization',
              method: 'CARD',
              amount: 10,
              status: 'PENDING',
            }),
          }),
        );
        expect(stripeMock.createRideOnSessionAuthorizationIntent).toHaveBeenCalledWith(
          expect.objectContaining({
            serviceId: 'created-card-ride',
            customerId: 'cus_client_1',
            amount: 10,
          }),
        );
        expect(prismaMock.tx.serviceOutboxEvent.create).not.toHaveBeenCalledWith(
          expect.objectContaining({
            data: expect.objectContaining({ type: 'RIDE_DISPATCH' }),
          }),
        );
      });

      it('uses the consented default card and dispatches only after off-session authorization', async () => {
        const created = {
          ...service,
          id: 'created-off-session-card-ride',
          paymentMethod: 'CARD',
          paymentGateway: 'STRIPE',
          paymentStatus: 'PENDING',
          status: 'PAYMENT_AUTHORIZING',
          baseFare: 10,
          finalAmount: 10,
          suggestedPrice: 10,
          offers: [],
          negotiations: [],
          fareAdjustments: [],
        };
        prismaMock.prisma.serviceRequest.findUnique
          .mockResolvedValueOnce(null)
          .mockResolvedValueOnce({
            ...created,
            status: 'PENDING',
            paymentStatus: 'AUTHORIZED',
          } as never);
        prismaMock.prisma.user.findUnique.mockResolvedValueOnce({
          pendingCancellationFee: 0,
          pendingCardFareBalance: 0,
          stripeCustomerId: 'cus_client_1',
          stripeDefaultPaymentMethodId: 'pm_card_1',
          stripeOffSessionConsentAt: new Date(),
        } as never);
        prismaMock.tx.serviceRequest.create.mockResolvedValueOnce(created as never);
        prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
        stripeMock.getDefaultStripeCard.mockResolvedValueOnce({
          customerId: 'cus_client_1',
          paymentMethodId: 'pm_card_1',
          last4: '4242',
        });
        stripeMock.createRideAuthorizationIntent.mockResolvedValueOnce({
          id: 'pi_off_session_card_ride',
          status: 'requires_capture',
          amount: 1000,
          metadata: {
            service_id: 'created-off-session-card-ride',
            client_id: 'client-1',
            purpose: 'ride_authorization',
          },
        });

        await withApi(async (url) => {
          const response = await fetch(url, {
            method: 'POST',
            headers: {
              'content-type': 'application/json',
              'Idempotency-Key': 'ride:card-off-session',
            },
            body: JSON.stringify(rideRequestBody('CARD')),
          });

          expect(response.status).toBe(201);
          expect(await response.json()).toMatchObject({
            id: 'created-off-session-card-ride',
            status: 'PENDING',
            paymentStatus: 'AUTHORIZED',
          });
        });

        expect(stripeMock.createRideAuthorizationIntent).toHaveBeenCalledWith(
          expect.objectContaining({
            serviceId: 'created-off-session-card-ride',
            customerId: 'cus_client_1',
            paymentMethodId: 'pm_card_1',
            amount: 10,
          }),
        );
        expect(stripeMock.createRideOnSessionAuthorizationIntent).not.toHaveBeenCalled();
        expect(prismaMock.tx.serviceOutboxEvent.createMany).toHaveBeenCalledWith(
          expect.objectContaining({
            data: expect.arrayContaining([
              expect.objectContaining({ type: 'RIDE_DISPATCH' }),
            ]),
            skipDuplicates: true,
          }),
        );
      });

      it('dispatches a card ride only after its PaymentIntent is authorized', async () => {
        const authorizingRide = {
          ...service,
          id: 'card-ride-1',
          clientId: 'client-1',
          paymentMethod: 'CARD',
          paymentGateway: 'STRIPE',
          paymentStatus: 'PENDING',
          status: 'PAYMENT_AUTHORIZING',
        };
        const stripe = {
          paymentIntents: {
            retrieve: vi.fn().mockResolvedValue({
              id: 'pi_card_ride',
              status: 'requires_capture',
              metadata: {
                service_id: 'card-ride-1',
                client_id: 'client-1',
                purpose: 'ride_authorization',
              },
            }),
          },
        };
        stripeMock.getStripe.mockReturnValueOnce(stripe);
        prismaMock.prisma.serviceRequest.findUnique
          .mockResolvedValueOnce(authorizingRide as never)
          .mockResolvedValueOnce({
            ...authorizingRide,
            status: 'PENDING',
            paymentStatus: 'AUTHORIZED',
          } as never);
        prismaMock.prisma.paymentTransaction.findUnique.mockResolvedValueOnce({
          id: 'transaction-1',
          externalId: 'pi_card_ride',
          idempotencyKey: 'ride:card-ride-1:authorization',
          status: 'PENDING',
          serviceRequestId: 'card-ride-1',
          amount: 10,
        } as never);
        prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({
          count: 1,
        });

        await withApi(async (url) => {
          const response = await fetch(`${url}/card-ride-1/payment-authorization`, {
            method: 'POST',
          });
          expect(response.status).toBe(200);
          expect(await response.json()).toMatchObject({
            status: 'PENDING',
            paymentStatus: 'AUTHORIZED',
          });
        });

        expect(stripe.paymentIntents.retrieve).toHaveBeenCalledWith('pi_card_ride');
        expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
          expect.objectContaining({
            where: expect.objectContaining({
              id: 'card-ride-1',
              status: 'PAYMENT_AUTHORIZING',
            }),
            data: expect.objectContaining({
              status: 'PENDING',
              paymentStatus: 'AUTHORIZED',
              paymentExternalId: 'pi_card_ride',
            }),
          }),
        );
        expect(prismaMock.tx.serviceOutboxEvent.createMany).toHaveBeenCalledWith(
          expect.objectContaining({
            data: expect.arrayContaining([
              expect.objectContaining({
                type: 'RIDE_DISPATCH',
                eventKey: 'RIDE_DISPATCH:card-ride-1:CREATED',
              }),
            ]),
            skipDuplicates: true,
          }),
        );
      });

  it('rejects a quote when a pending balance changed after it was issued', async () => {
    prismaMock.prisma.user.findUnique.mockResolvedValueOnce({
      pendingCancellationFee: 0,
      pendingCardFareBalance: 3.25,
      email: 'passenger@example.com',
    } as never);

    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify(rideRequestBody()),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: 'PENDING_RIDE_BALANCE_CHANGED',
      });
    });

    expect(prismaMock.tx.user.updateMany).not.toHaveBeenCalled();
    expect(prismaMock.tx.serviceRequest.create).not.toHaveBeenCalled();
  });

  it('does not create a ride when a pending balance changes before it is claimed', async () => {
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(null);
    prismaMock.prisma.user.findUnique.mockResolvedValueOnce({
      pendingCancellationFee: 0,
      pendingCardFareBalance: 3.25,
      email: 'passenger@example.com',
    } as never);
    prismaMock.tx.user.updateMany.mockResolvedValueOnce({ count: 0 });

    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'Idempotency-Key': 'ride:balance-race',
        },
        body: JSON.stringify(rideRequestBody('CASH', { cardFareBalance: 3.25 })),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: 'PENDING_RIDE_BALANCE_CHANGED',
      });
    });

    expect(prismaMock.tx.user.updateMany).toHaveBeenCalledWith({
      where: {
        id: 'client-1',
        pendingCancellationFee: 0,
        pendingCardFareBalance: 3.25,
      },
      data: { pendingCardFareBalance: 0 },
    });
    expect(prismaMock.tx.serviceRequest.create).not.toHaveBeenCalled();
  });

  it('retries dispatch for the same active request after an ambiguous response', async () => {
    const pendingRequest = {
      ...service,
      status: 'PENDING',
      expiresAt: new Date(Date.now() + 60_000),
      idempotencyKey: 'ride:retry-key',
      paymentMethod: 'CASH',
      offers: [],
    };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(pendingRequest as never)
      .mockResolvedValueOnce(pendingRequest as never);

    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'Idempotency-Key': 'ride:retry-key',
        },
        body: JSON.stringify(rideRequestBody()),
      });

      expect(response.status).toBe(200);
      expect(findNearbyProviders).toHaveBeenCalledTimes(1);
      expect(prismaMock.prisma.serviceRequest.findUnique).toHaveBeenCalledTimes(2);
    });
  });

  it('rejects reusing an idempotency key with a different ride payload', async () => {
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: 'PENDING',
      idempotencyKey: 'ride:retry-key',
      title: 'Viagem original',
      paymentMethod: 'CASH',
    } as never);

    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'Idempotency-Key': 'ride:retry-key',
        },
        body: JSON.stringify(rideRequestBody('CASH', {}, 'Viagem editada')),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({ code: 'IDEMPOTENCY_KEY_REUSED' });
      expect(findNearbyProviders).not.toHaveBeenCalled();
    });
  });

  it('recovers the winning request after a concurrent unique-key collision', async () => {
    const existing = {
      ...service,
      id: 'winner-ride',
      status: 'PENDING',
      expiresAt: new Date(Date.now() + 60_000),
      idempotencyKey: 'ride:collision-key',
      title: 'Viagem',
      paymentMethod: 'CASH',
      offers: [],
      fareAdjustments: [],
    };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce(existing as never)
      .mockResolvedValueOnce(existing as never);
    prismaMock.prisma.user.findUnique.mockResolvedValueOnce({ pendingCancellationFee: 0 } as never);
    prismaMock.tx.serviceRequest.create.mockRejectedValueOnce(
      new Prisma.PrismaClientKnownRequestError('unique collision', {
        code: 'P2002',
        clientVersion: 'test',
      }),
    );

    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'Idempotency-Key': 'ride:collision-key',
        },
        body: JSON.stringify(rideRequestBody()),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({ id: 'winner-ride' });
      expect(findNearbyProviders).toHaveBeenCalledTimes(1);
    });
  });

  it('accepts legacy direct payment confirmation for existing rides', async () => {
    const directRide = {
      ...service,
      id: 'service-direct-cash',
      status: 'COMPLETED',
      paymentMethod: 'DIRECT',
      paymentStatus: 'PENDING',
      providerId: 'provider-1',
      offers: [],
      negotiations: [],
      fareAdjustments: [],
      provider: { user: { id: 'driver-user-1' }, services: [], locations: null },
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(directRide as never)
      .mockResolvedValueOnce(directRide as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({ userId: 'driver-user-1' } as never);
    prismaMock.prisma.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-direct-cash/payment`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
        },
        body: JSON.stringify({ method: 'DIRECT' }),
      });

      expect(response.status).toBe(200);
      expect(prismaMock.prisma.serviceRequest.updateMany).toHaveBeenCalledWith(
        expect.objectContaining({
          where: {
            id: 'service-direct-cash',
            status: { in: ['IN_PROGRESS', 'COMPLETED'] },
            paymentStatus: 'PENDING',
          },
          data: expect.objectContaining({
            paymentMethod: 'DIRECT',
            paymentStatus: 'PAID',
          }),
        }),
      );
    });

  });

  it('does not allow cash payment confirmation before the ride is completed', async () => {
    const cashRide = {
      ...service,
      id: 'service-pix-paid-directly',
      status: 'ARRIVED',
      paymentMethod: 'CASH',
      paymentStatus: 'PENDING',
      finalAmount: 10,
      providerId: 'provider-1',
      offers: [],
      negotiations: [],
      fareAdjustments: [],
      provider: { user: { id: 'driver-user-1' }, services: [], locations: null },
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(
      cashRide as never,
    );
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({ userId: 'driver-user-1' } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-pix-paid-directly/payment`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ method: 'CASH', cashTendered: 20 }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        error: 'O dinheiro só pode ser confirmado durante ou após a corrida',
      });
    });
    expect(prismaMock.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
    expect(prismaMock.tx.paymentTransaction.upsert).not.toHaveBeenCalled();
  });

  it('does not complete an in-progress cash ride before payment is confirmed', async () => {
    const unpaidRide = {
      ...service,
      status: 'IN_PROGRESS',
      providerId: 'provider-1',
      paymentMethod: 'CASH',
      paymentStatus: 'PENDING',
      offers: [],
      negotiations: [],
      fareAdjustments: [],
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(
      unpaidRide as never,
    );
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      userId: 'driver-user-1',
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'COMPLETED' }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: 'PAYMENT_REQUIRED_BEFORE_COMPLETE',
      });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
  });

  it('completes a Point ride before starting its terminal charge', async () => {
    const unpaidPointRide = {
      ...service,
      status: 'IN_PROGRESS',
      providerId: 'provider-1',
      paymentMethod: 'MERCADOPAGO_POINT',
      paymentStatus: 'PENDING',
      startPin: '1234',
      offers: [],
      negotiations: [],
      fareAdjustments: [],
    };
    const completedRide = { ...unpaidPointRide, status: 'COMPLETED' };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(unpaidPointRide as never)
      .mockResolvedValueOnce(completedRide as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      userId: 'driver-user-1',
    } as never);
    prismaMock.prisma.providerLocation.findFirst.mockResolvedValueOnce(null);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({
      count: 1,
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'COMPLETED' }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        status: 'COMPLETED',
        paymentMethod: 'MERCADOPAGO_POINT',
        paymentStatus: 'PENDING',
      });
    });

    expect(prismaMock.prisma.paymentTransaction.findUnique).not.toHaveBeenCalled();
    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({ status: 'COMPLETED' }),
      }),
    );
  });

  it('allows a declined Mercado Pago card ride to complete for cash fallback', async () => {
    const unpaidCardRide = {
      ...service,
      status: 'IN_PROGRESS',
      providerId: 'provider-1',
      paymentMethod: 'MERCADOPAGO_CARD',
      paymentStatus: 'FAILED',
      startPin: '1234',
      offers: [],
      negotiations: [],
      fareAdjustments: [],
    };
    const completedRide = { ...unpaidCardRide, status: 'COMPLETED' };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(unpaidCardRide as never)
      .mockResolvedValueOnce(completedRide as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      userId: 'driver-user-1',
    } as never);
    prismaMock.prisma.providerLocation.findFirst.mockResolvedValueOnce(null);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({
      count: 1,
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'COMPLETED' }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        status: 'COMPLETED',
        paymentMethod: 'MERCADOPAGO_CARD',
        paymentStatus: 'FAILED',
      });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({ status: 'COMPLETED' }),
      }),
    );
  });

  it('keeps an authorized card ride in progress while scheduling capture', async () => {
    const authorizedRide = {
      ...service,
      status: 'IN_PROGRESS',
      providerId: 'provider-1',
      paymentMethod: 'CARD',
      paymentStatus: 'AUTHORIZED',
      offers: [],
      negotiations: [],
      fareAdjustments: [],
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce(
      authorizedRide as never,
    );
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      userId: 'driver-user-1',
    } as never);
    prismaMock.prisma.paymentTransaction.findUnique.mockResolvedValueOnce({
      externalId: 'pi_authorized',
      status: 'AUTHORIZED',
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'COMPLETED' }),
      });

      expect(response.status).toBe(202);
      expect(await response.json()).toMatchObject({
        status: 'IN_PROGRESS',
        paymentStatus: 'AUTHORIZED',
        code: 'CARD_PAYMENT_PROCESSING',
      });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
    expect(prismaMock.tx.serviceOutboxEvent.upsert).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { eventKey: 'RIDE_CARD_CAPTURE:service-1' },
      }),
    );
  });

  it('confirms cash and completes an in-progress ride in the same flow', async () => {
    const cashRide = {
      ...service,
      id: 'service-in-progress-cash',
      status: 'IN_PROGRESS',
      paymentMethod: 'CASH',
      paymentStatus: 'PENDING',
      finalAmount: 10,
      providerId: 'provider-1',
      offers: [],
      negotiations: [],
      fareAdjustments: [],
      provider: { user: { id: 'driver-user-1' }, services: [], locations: null },
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    const paidRide = { ...cashRide, paymentStatus: 'PAID' };
    const completedRide = { ...paidRide, status: 'COMPLETED' };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(cashRide as never)
      .mockResolvedValueOnce(paidRide as never)
      .mockResolvedValueOnce(paidRide as never)
      .mockResolvedValueOnce(completedRide as never);
    prismaMock.prisma.provider.findUnique
      .mockResolvedValueOnce({ userId: 'driver-user-1' } as never)
      .mockResolvedValueOnce({ userId: 'driver-user-1' } as never);
    prismaMock.tx.serviceRequest.updateMany
      .mockResolvedValueOnce({ count: 1 } as never)
      .mockResolvedValueOnce({ count: 1 } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-in-progress-cash/payment`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ method: 'CASH', cashTendered: 10 }),
      });

      expect(response.status).toBe(200);
      expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
        expect.objectContaining({
          where: {
            id: 'service-in-progress-cash',
            status: { in: ['IN_PROGRESS', 'COMPLETED'] },
            paymentStatus: 'PENDING',
          },
          data: expect.objectContaining({ paymentStatus: 'PAID' }),
        }),
      );

      const completion = await fetch(`${url}/service-in-progress-cash/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'COMPLETED' }),
      });

      expect(completion.status).toBe(200);
      expect(await completion.json()).toMatchObject({
        status: 'COMPLETED',
        paymentStatus: 'PAID',
      });
    });
  });

  it('confirms cash payment after a completed ride when the amount was not paid yet', async () => {
    const cashRide = {
      ...service,
      id: 'service-completed-cash',
      status: 'COMPLETED',
      paymentMethod: 'CASH',
      paymentStatus: 'PENDING',
      finalAmount: 10,
      providerId: 'provider-1',
      offers: [],
      negotiations: [],
      fareAdjustments: [],
      provider: { user: { id: 'driver-user-1' }, services: [], locations: null },
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(cashRide as never)
      .mockResolvedValueOnce({ ...cashRide, paymentStatus: 'PAID' } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({
      userId: 'driver-user-1',
    } as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({
      count: 1,
    } as never);

    await withApi(async (url) => {
      const response = await fetch(
        `${url}/service-completed-cash/payment`,
        {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({ method: 'CASH', cashTendered: 10 }),
        },
      );

      expect(response.status).toBe(200);
      expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(
        expect.objectContaining({
          where: {
            id: 'service-completed-cash',
            status: { in: ['IN_PROGRESS', 'COMPLETED'] },
            paymentStatus: 'PENDING',
          },
          data: expect.objectContaining({
            paymentStatus: 'PAID',
          }),
        }),
      );
    });
  });
});

describe('ride quote', () => {
  it.each(['CARD', 'CASH'] as const)('rejects %s quotes while Point-only mode is active', async (method) => {
    farePocConfigMock.ridePointOnly = true;

    await withApi(async (url) => {
      const response = await fetch(`${url}/quote`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: method,
        }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: 'RIDE_PAYMENT_METHOD_DISABLED',
      });
    });

    expect(prismaMock.prisma.user.findUnique).not.toHaveBeenCalled();
  });

  it('continues to return Point quotes while Point-only mode is active', async () => {
    farePocConfigMock.ridePointOnly = true;
    prismaMock.prisma.user.findUnique.mockResolvedValueOnce({
      pendingCancellationFee: 0,
      pendingCardFareBalance: 0,
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/quote`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'MERCADOPAGO_POINT',
        }),
      });

      expect(response.status).toBe(200);
      expect((await response.json()).fareQuoteToken).toEqual(expect.any(String));
    });
  });

  it('returns the currently configured pilot fare without gateway details', async () => {
    farePocConfigMock.rideFarePocCents = 50;
    farePocConfigMock.ridePointOnly = true;

    await withApi(async (url) => {
      const response = await fetch(`${url}/pricing-config`);

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        rideFarePocCents: 50,
        availablePaymentMethods: ['MERCADOPAGO_POINT'],
      });
    });
  });

  it('enables cash rides alongside Point-only mode when cash is explicitly enabled', async () => {
    farePocConfigMock.ridePointOnly = true;
    farePocConfigMock.rideCashEnabled = true;
    farePocConfigMock.rideFarePocCents = 50;

    await withApi(async (url) => {
      const response = await fetch(`${url}/pricing-config`);

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        rideFarePocCents: 50,
        availablePaymentMethods: ['MERCADOPAGO_POINT', 'CASH'],
      });
    });
  });

  it('returns the server-calculated cash amount including carried balances', async () => {
    prismaMock.prisma.user.findUnique.mockResolvedValueOnce({
      pendingCancellationFee: 2,
      pendingCardFareBalance: 3.25,
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/quote`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'CASH',
        }),
      });

      expect(response.status).toBe(200);
      const quote = await response.json();
      expect(quote).toMatchObject({
        baseFare: 10,
        pendingCancellationFee: 2,
        pendingCardFareBalance: 3.25,
        amount: 15.25,
        distanceM: 1000,
        durationS: 180,
      });
      expect(quote.fareQuoteToken).toEqual(expect.any(String));
      expect(
        verifyRideFareQuoteToken(quote.fareQuoteToken, config.jwtSecret),
      ).toMatchObject({
        clientId: 'client-1',
        originAddress: 'Origem',
        destAddress: 'Destino',
        baseFare: 10,
        amount: 15.25,
        pendingCancellationFee: 2,
        pendingCardFareBalance: 3.25,
      });
    });
  });

  it('quotes the POC total at R$ 0,50 without adding pending balances', async () => {
    farePocConfigMock.rideFarePocCents = 50;
    prismaMock.prisma.user.findUnique.mockResolvedValueOnce({
      pendingCancellationFee: 2,
      pendingCardFareBalance: 3.25,
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/quote`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'CASH',
        }),
      });

      expect(response.status).toBe(200);
      const quote = await response.json();
      expect(quote).toMatchObject({
        baseFare: 0.5,
        pendingCancellationFee: 2,
        pendingCardFareBalance: 3.25,
        amount: 0.5,
        distanceM: 1000,
        durationS: 180,
      });
      expect(quote.fareQuoteToken).toEqual(expect.any(String));
    });
  });

  it.each(['CASH', 'CARD', 'MERCADOPAGO_POINT', 'MERCADOPAGO_CARD'] as const)(
    'quotes every enabled payment method at R$ 1,10 in the temporary fare mode (%s)',
    async (paymentMethod) => {
      farePocConfigMock.rideFarePocCents = 110;
      prismaMock.prisma.user.findUnique.mockResolvedValueOnce({
        pendingCancellationFee: 0,
        pendingCardFareBalance: 0,
      } as never);
      if (paymentMethod === 'MERCADOPAGO_CARD') {
        prismaMock.prisma.mercadoPagoCustomer.findUnique.mockResolvedValueOnce({
          card: { id: 'saved-card-1' },
        } as never);
      }

      await withApi(async (url) => {
        const response = await fetch(`${url}/quote`, {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({
            category: 'carro',
            originAddress: 'Origem',
            originLat: -7.1,
            originLng: -48.2,
            destAddress: 'Destino',
            destLat: -7.2,
            destLng: -48.3,
            paymentMethod,
          }),
        });

        expect(response.status).toBe(200);
        expect(await response.json()).toMatchObject({
          baseFare: 1.1,
          amount: 1.1,
        });
      });
    },
  );
});

describe('ride fare POC creation', () => {
  it.each(['CARD', 'CASH'] as const)('rejects new %s rides while Point-only mode is active', async (method) => {
    farePocConfigMock.ridePointOnly = true;

    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify(rideRequestBody(method)),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: 'RIDE_PAYMENT_METHOD_DISABLED',
      });
    });

    expect(prismaMock.tx.serviceRequest.create).not.toHaveBeenCalled();
  });

  it('creates a cash ride for R$ 0,50 and leaves prior balances untouched', async () => {
    farePocConfigMock.rideFarePocCents = 50;
    farePocConfigMock.ridePointOnly = true;
    farePocConfigMock.rideCashEnabled = true;
    const created = {
      ...service,
      id: 'created-poc-ride',
      status: 'PENDING',
      paymentMethod: 'CASH',
      paymentStatus: 'PENDING',
      baseFare: 0.5,
      finalAmount: 0.5,
      suggestedPrice: 0.5,
      carriedCardFareBalance: 0,
      carriedCancellationFee: 0,
      offers: [],
      negotiations: [],
      fareAdjustments: [],
    };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce(created as never);
    prismaMock.prisma.user.findUnique.mockResolvedValueOnce({
      pendingCancellationFee: 2,
      pendingCardFareBalance: 3.25,
      email: 'passenger@example.test',
    } as never);
    prismaMock.tx.serviceRequest.create.mockResolvedValueOnce(created as never);

    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'Idempotency-Key': 'ride:poc-key',
        },
        body: JSON.stringify(
          rideRequestBody(
            'CASH',
            { cancellationFee: 2, cardFareBalance: 3.25 },
            'Viagem de teste',
          ),
        ),
      });

      expect(response.status).toBe(201);
      expect(prismaMock.tx.serviceRequest.create).toHaveBeenCalledWith(
        expect.objectContaining({
          data: expect.objectContaining({
            paymentMethod: 'CASH',
            baseFare: 0.5,
            suggestedPrice: 0.5,
            finalAmount: 0.5,
            carriedCardFareBalance: 0,
            carriedCancellationFee: 0,
          }),
        }),
      );
      expect(prismaMock.tx.user.updateMany).not.toHaveBeenCalled();
      expect(prismaMock.tx.auditLog.create).not.toHaveBeenCalledWith(
        expect.objectContaining({
          data: expect.objectContaining({
            action: 'CANCELLATION_FEE_APPLIED_TO_NEXT_RIDE',
          }),
        }),
      );
    });
  });

  it('allows Point and cash but rejects in-app card when only direct payments are enabled', async () => {
    farePocConfigMock.ridePointOnly = true;
    farePocConfigMock.rideCashEnabled = true;
    farePocConfigMock.rideInAppCardEnabled = false;

    await withApi(async (url) => {
      for (const method of ['MERCADOPAGO_POINT', 'CASH']) {
        const response = await fetch(`${url}/quote`, {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({
            category: 'carro',
            originAddress: 'Origem',
            originLat: -7.1,
            originLng: -48.2,
            destAddress: 'Destino',
            destLat: -7.2,
            destLng: -48.3,
            paymentMethod: method,
          }),
        });
        expect(response.status).toBe(200);
      }

      const cardResponse = await fetch(`${url}/quote`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'MERCADOPAGO_CARD',
        }),
      });
      expect(cardResponse.status).toBe(409);
      expect(await cardResponse.json()).toMatchObject({
        code: 'RIDE_PAYMENT_METHOD_DISABLED',
      });
    });
  });

  it('creates a Mercado Pago card ride for R$ 1,10 in the temporary fare mode', async () => {
    farePocConfigMock.rideFarePocCents = 110;
    stripeMock.toStripeCents.mockImplementation((amount: number) => Math.round(amount * 100));
    const created = {
      ...service,
      id: 'created-poc-card-ride',
      status: 'PENDING',
      paymentMethod: 'MERCADOPAGO_CARD',
      paymentStatus: 'PENDING',
      baseFare: 1.1,
      finalAmount: 1.1,
      suggestedPrice: 1.1,
      carriedCardFareBalance: 0,
      carriedCancellationFee: 0,
      offers: [],
      negotiations: [],
      fareAdjustments: [],
    };
    prismaMock.prisma.mercadoPagoCustomer.findUnique.mockResolvedValueOnce({
      card: { id: 'saved-card-1' },
    } as never);
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce(created as never);
    prismaMock.prisma.user.findUnique.mockResolvedValueOnce({
      pendingCancellationFee: 0,
      pendingCardFareBalance: 0,
      email: 'passenger@example.test',
    } as never);
    prismaMock.tx.serviceRequest.create.mockResolvedValueOnce(created as never);

    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'Idempotency-Key': 'ride:poc-card-key',
        },
        body: JSON.stringify(rideRequestBody('MERCADOPAGO_CARD')),
      });

      expect(response.status, JSON.stringify(await response.json())).toBe(201);
      expect(prismaMock.tx.serviceRequest.create).toHaveBeenCalledWith(
        expect.objectContaining({
          data: expect.objectContaining({
            paymentMethod: 'MERCADOPAGO_CARD',
            baseFare: 1.1,
            suggestedPrice: 1.1,
            finalAmount: 1.1,
          }),
        }),
      );
    });
  });
});

describe('ride location sync', () => {
  it('rejects new location samples captured after a terminal ride state', async () => {
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: 'COMPLETED',
      updatedAt: new Date('2026-09-30T12:00:00.000Z'),
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/locations`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          points: [{
            id: 'late-point',
            lat: -7.11,
            lng: -48.21,
            capturedAt: '2026-09-30T12:00:01.000Z',
          }],
        }),
      });

      expect(response.status).toBe(409);
      expect(prismaMock.prisma.rideLocation.createMany).not.toHaveBeenCalled();
    });
  });

  it('does not broadcast an incoming location older than the persisted latest point', async () => {
    const now = Date.now();
    const incomingCapturedAt = new Date(now - 60_000);
    const persistedCapturedAt = new Date(now - 30_000);
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: 'IN_PROGRESS',
      updatedAt: new Date(now),
      createdAt: new Date(now - 60 * 60_000),
      provider: { userId: 'driver-1' },
    } as never);
    prismaMock.prisma.rideLocation.findFirst.mockResolvedValueOnce({
      capturedAt: persistedCapturedAt,
    } as never);
    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/locations`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          points: [{
            id: 'out-of-order-point',
            lat: -7.11,
            lng: -48.21,
            capturedAt: incomingCapturedAt.toISOString(),
          }],
        }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({ stored: 0 });
      expect(prismaMock.prisma.rideLocation.createMany).not.toHaveBeenCalled();
      expect(wsMock.sendToService).not.toHaveBeenCalled();
    });
  });

  it('rejects precise passenger locations before a driver accepts the ride', async () => {
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: 'OFFERED',
      providerId: null,
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/locations`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          points: [{
            id: 'pre-accept-location',
            lat: -7.11,
            lng: -48.21,
            capturedAt: new Date().toISOString(),
          }],
        }),
      });

      expect(response.status).toBe(409);
      expect(prismaMock.prisma.rideLocation.createMany).not.toHaveBeenCalled();
    });
  });

  it('does not expose stored participant coordinates to an unassigned provider', async () => {
    prismaMock.auth.userId = 'unassigned-provider-user';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      providerId: null,
      status: 'OFFERED',
      rideLocations: [
        {
          id: 'passenger-point',
          role: 'CLIENT',
          lat: -7.11,
          lng: -48.21,
          capturedAt: new Date('2026-09-29T12:00:00.000Z'),
        },
      ],
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1`);
      expect(response.status).toBe(200);
      const body = await response.json() as Record<string, unknown>;
      expect(body).not.toHaveProperty('rideLocations');
      expect(body).not.toHaveProperty('passengerLocation');
      expect(JSON.stringify(body)).not.toContain('passenger-point');
    });
  });

  it('stores client samples idempotently for the authenticated ride owner', async () => {
    const capturedAt = new Date(Date.now() - 1_000);
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      clientId: 'client-1',
      providerId: 'provider-1',
      status: 'IN_PROGRESS',
      provider: { userId: 'driver-1' },
    } as never);
    prismaMock.prisma.rideLocation.createMany.mockResolvedValueOnce({ count: 1 } as never);
    prismaMock.prisma.rideLocation.deleteMany.mockResolvedValueOnce({ count: 0 } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/locations`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          points: [{
            id: 'point-1',
            lat: -7.11,
            lng: -48.21,
            capturedAt: capturedAt.toISOString(),
          }],
        }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({ stored: 1 });
      expect(prismaMock.prisma.rideLocation.createMany).toHaveBeenCalledWith({
        data: [{
          id: 'point-1',
          serviceRequestId: 'service-1',
          userId: 'client-1',
          role: 'CLIENT',
          lat: -7.11,
          lng: -48.21,
          capturedAt,
        }],
        skipDuplicates: true,
      });
    });
  });
});
