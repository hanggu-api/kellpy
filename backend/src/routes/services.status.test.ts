import { afterEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
import type { AuthUser } from '../lib/auth';
import { Prisma } from '@prisma/client';
import { findNearbyProviders } from '../lib/geo';

const prismaMock = vi.hoisted(() => {
  const tx = {
    serviceRequest: { updateMany: vi.fn(), create: vi.fn() },
    serviceOffer: { updateMany: vi.fn() },
    rideStop: { create: vi.fn() },
    fareAdjustment: { create: vi.fn() },
    user: { update: vi.fn(), updateMany: vi.fn() },
    auditLog: { create: vi.fn(), count: vi.fn() },
    serviceOutboxEvent: { create: vi.fn(), createMany: vi.fn() },
    paymentTransaction: { upsert: vi.fn(), update: vi.fn(), findUnique: vi.fn() },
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
      serviceOutboxEvent: { findMany: vi.fn(async () => []), updateMany: vi.fn(), update: vi.fn() },
      provider: { findUnique: vi.fn(), findMany: vi.fn(async () => []) },
      providerLocation: { findFirst: vi.fn(), findUnique: vi.fn() },
      user: { findUnique: vi.fn(), update: vi.fn() },
      rideLocation: { createMany: vi.fn(), deleteMany: vi.fn(), findFirst: vi.fn(async () => null) },
      paymentTransaction: { upsert: vi.fn(), update: vi.fn() },
      $transaction: vi.fn(async (callback: (client: typeof tx) => Promise<unknown>) => callback(tx)),
    },
  };
});
const wsMock = vi.hoisted(() => ({ sendToService: vi.fn(), sendToUser: vi.fn() }));
const stripeMock = vi.hoisted(() => ({
  createRideAuthorizationIntent: vi.fn(),
  createRideFareBalanceIntent: vi.fn(),
  createRideTransfer: vi.fn(),
  getDefaultStripeCard: vi.fn(),
  getStripe: vi.fn(),
  stripe: {
    paymentIntents: { retrieve: vi.fn(), capture: vi.fn(), cancel: vi.fn() },
    accounts: { retrieve: vi.fn() },
  },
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
    config: { ...actual.config, stripeSecretKey: 'sk_test_example', stripePixEnabled: true },
  };
});
vi.mock('../lib/stripe', () => ({
  createRideAuthorizationIntent: stripeMock.createRideAuthorizationIntent,
  createRideFareBalanceIntent: stripeMock.createRideFareBalanceIntent,
  createRideTransfer: stripeMock.createRideTransfer,
  getDefaultStripeCard: stripeMock.getDefaultStripeCard,
  getStripe: () => stripeMock.stripe,
  toStripeCents: (amount: unknown) => Math.round(Number(amount) * 100),
}));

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
  prismaMock.prisma.serviceRequest.findUnique.mockReset();
  prismaMock.prisma.user.findUnique.mockReset();
  prismaMock.prisma.serviceRequest.updateMany.mockReset();
  prismaMock.prisma.paymentTransaction.upsert.mockReset();
  prismaMock.tx.serviceRequest.updateMany.mockReset();
  stripeMock.getDefaultStripeCard.mockReset();
  stripeMock.createRideAuthorizationIntent.mockReset();
  stripeMock.stripe.paymentIntents.cancel.mockReset();
  prismaMock.auth.userId = 'client-1';
  prismaMock.auth.role = 'CLIENT';
});

describe('service cancellation', () => {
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

  it('serializes the ride contract with normalized financial fields and exposes the PIN to its client', async () => {
    prismaMock.prisma.serviceRequest.findMany.mockResolvedValueOnce([
      { ...service, startPin: '1234', baseFare: '18.50', finalAmount: '21.00', waitingFee: '2.50' },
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
        paymentMethod: 'CASH',
      });
      expect(body[0]).toHaveProperty('startPin', '1234');
    });
  });

  it('exposes the boarding PIN to the owning client in ride listings', async () => {
    prismaMock.prisma.serviceRequest.findMany.mockResolvedValueOnce([
      { ...service, startPin: '1234' },
    ]);
    await withApi(async (url) => {
      const response = await fetch(url);
      expect(response.status).toBe(200);
      const body = await response.json() as Record<string, unknown>[];
      expect(body[0]).toHaveProperty('startPin', '1234');
    });
  });
  it('exposes the notified providers vehicle to the owning client only', async () => {
    prismaMock.prisma.serviceRequest.findMany.mockResolvedValueOnce([
      { ...service, startPin: '1234', offers: [{ id: 'offer-1', providerId: 'user-driver-1', status: 'PENDING' }] },
    ]);
    prismaMock.prisma.provider.findMany.mockResolvedValueOnce([
      {
        id: 'provider-1',
        vehicleType: 'carro',
        vehicleModel: 'Onix',
        vehicleColor: 'Prata',
        vehiclePlate: 'ABC1D23',
        services: [],
        locations: { lat: -7.11, lng: -48.21 },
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

describe('card authorization lifecycle', () => {
  it('returns the same failed ride when Stripe rejects its card authorization', async () => {
    const authorizingRide = {
      ...service,
      id: 'http-402-card-ride',
      paymentMethod: 'CARD',
      paymentStatus: 'PENDING',
      status: 'PAYMENT_AUTHORIZING',
      baseFare: 10.5,
      finalAmount: 10.5,
      offers: [],
      negotiations: [],
      fareAdjustments: [],
    };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({ status: 'PAYMENT_AUTHORIZING' } as never);
    prismaMock.prisma.user.findUnique
      .mockResolvedValueOnce({
        pendingCancellationFee: 0,
        pendingCardFareBalance: 0,
        email: 'passenger@example.com',
      } as never)
      .mockResolvedValueOnce({ email: 'passenger@example.com' } as never);
    prismaMock.tx.serviceRequest.create.mockResolvedValueOnce(authorizingRide as never);
    prismaMock.prisma.paymentTransaction.upsert.mockResolvedValueOnce({ externalId: null });
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    stripeMock.getDefaultStripeCard.mockResolvedValue({
      customerId: 'cus_client_1', paymentMethodId: 'pm_client_1', last4: '4242',
    });
    stripeMock.createRideAuthorizationIntent.mockResolvedValueOnce({
      id: 'pi_declined_card',
      status: 'requires_payment_method',
      client_secret: null,
    });

    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: { 'content-type': 'application/json', 'Idempotency-Key': 'ride:http-402-card' },
        body: JSON.stringify({
          title: 'Viagem',
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'CARD',
        }),
      });

      expect(response.status).toBe(402);
      expect(await response.json()).toMatchObject({
        code: 'CARD_PREAUTHORIZATION_FAILED',
        serviceId: 'http-402-card-ride',
      });
    });

    expect(prismaMock.prisma.paymentTransaction.update).toHaveBeenCalledWith(expect.objectContaining({
      where: { idempotencyKey: 'ride:http-402-card-ride:authorization' },
      data: expect.objectContaining({ status: 'FAILED', amount: 10.5 }),
    }));
    expect(prismaMock.prisma.serviceRequest.updateMany).toHaveBeenCalledWith(expect.objectContaining({
      where: { id: 'http-402-card-ride', status: 'PAYMENT_AUTHORIZING' },
      data: expect.objectContaining({ paymentStatus: 'FAILED' }),
    }));
    expect(findNearbyProviders).not.toHaveBeenCalled();
  });

  it('keeps a ride recoverable when card preauthorization fails', async () => {
    const authorizingRide = {
      ...service,
      id: 'failed-card-ride',
      paymentMethod: 'CARD',
      paymentStatus: 'FAILED',
      status: 'PAYMENT_AUTHORIZING',
      baseFare: 10.5,
      finalAmount: 10.5,
      offers: [],
      negotiations: [],
      fareAdjustments: [],
    };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({ status: 'PAYMENT_AUTHORIZING' } as never);
    prismaMock.prisma.user.findUnique
      .mockResolvedValueOnce({
        pendingCancellationFee: 0,
        pendingCardFareBalance: 0,
        email: 'passenger@example.com',
      } as never)
      .mockResolvedValueOnce({ email: 'passenger@example.com' } as never);
    prismaMock.tx.serviceRequest.create.mockResolvedValueOnce(authorizingRide as never);
    prismaMock.prisma.paymentTransaction.upsert.mockResolvedValueOnce({ externalId: null });
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });
    stripeMock.getDefaultStripeCard.mockResolvedValue({
      customerId: 'cus_client_1', paymentMethodId: 'pm_client_1', last4: '4242',
    });
    stripeMock.createRideAuthorizationIntent.mockResolvedValueOnce({
      id: 'pi_declined_card',
      status: 'requires_payment_method',
      client_secret: null,
      last_payment_error: { code: 'card_declined' },
    });

    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: { 'content-type': 'application/json', 'Idempotency-Key': 'ride:failed-card' },
        body: JSON.stringify({
          title: 'Viagem',
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'CARD',
        }),
      });

      const body = await response.json();
      expect({ status: response.status, body }).toMatchObject({
        status: 402,
        body: {
          code: 'CARD_PREAUTHORIZATION_FAILED',
          serviceId: 'failed-card-ride',
        },
      });
    });

    expect(prismaMock.prisma.serviceRequest.updateMany).toHaveBeenCalledWith(expect.objectContaining({
      where: { id: 'failed-card-ride', status: 'PAYMENT_AUTHORIZING' },
      data: expect.objectContaining({ paymentStatus: 'FAILED', paymentExternalId: 'pi_declined_card' }),
    }));
    expect(prismaMock.prisma.serviceRequest.updateMany.mock.calls[0][0].data).not.toHaveProperty('status', 'CANCELLED');
    expect(findNearbyProviders).not.toHaveBeenCalled();
  });

  it('releases a Stripe authorization if the ride was cancelled during authorization', async () => {
    const authorizingRide = {
      ...service,
      id: 'cancelled-during-authorization',
      paymentMethod: 'CARD',
      paymentStatus: 'PENDING',
      status: 'PAYMENT_AUTHORIZING',
      finalAmount: 10.5,
      offers: [],
      negotiations: [],
      fareAdjustments: [],
    };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({ status: 'CANCELLED' } as never);
    prismaMock.prisma.user.findUnique
      .mockResolvedValueOnce({
        pendingCancellationFee: 0,
        pendingCardFareBalance: 0,
        email: 'passenger@example.com',
      } as never)
      .mockResolvedValueOnce({ email: 'passenger@example.com' } as never);
    prismaMock.tx.serviceRequest.create.mockResolvedValueOnce(authorizingRide as never);
    prismaMock.prisma.paymentTransaction.upsert.mockResolvedValueOnce({ externalId: null });
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 0 });
    stripeMock.getDefaultStripeCard.mockResolvedValue({
      customerId: 'cus_client_1', paymentMethodId: 'pm_client_1', last4: '4242',
    });
    stripeMock.createRideAuthorizationIntent.mockResolvedValueOnce({
      id: 'pi_authorization_1',
      status: 'requires_capture',
      client_secret: null,
    });
    stripeMock.stripe.paymentIntents.cancel.mockResolvedValueOnce({ id: 'pi_authorization_1', status: 'canceled' });

    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'Idempotency-Key': 'ride:cancelled-during-auth',
        },
        body: JSON.stringify({
          title: 'Viagem',
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'CARD',
        }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({ code: 'RIDE_CANCELLED' });
    });

    expect(stripeMock.stripe.paymentIntents.cancel).toHaveBeenCalled();
    expect(prismaMock.prisma.paymentTransaction.update).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({ status: 'FAILED' }),
      }),
    );
    expect(findNearbyProviders).not.toHaveBeenCalled();
  });

  it('queues capture when an authorized card ride is completed', async () => {
    const rideInProgress = {
      ...service,
      status: 'IN_PROGRESS',
      paymentMethod: 'CARD',
      paymentStatus: 'AUTHORIZED',
      paymentExternalId: 'order-1',
      providerId: 'provider-1',
      clientId: 'client-1',
    };
    prismaMock.auth.userId = 'driver-user-1';
    prismaMock.auth.role = 'PROVIDER';
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(rideInProgress as never)
      .mockResolvedValueOnce({ ...rideInProgress, status: 'COMPLETED' } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({ userId: 'driver-user-1' } as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/status`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'COMPLETED' }),
      });
      expect(response.status).toBe(200);
    });

    expect(prismaMock.tx.serviceOutboxEvent.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        serviceRequestId: 'service-1',
        type: 'RIDE_CARD_CAPTURE',
        eventKey: 'RIDE_CARD_CAPTURE:service-1',
      }),
    });
  });
});

describe('ride payment method change', () => {
  it('allows the owner to switch a declined card ride to PIX and dispatches the same ride', async () => {
    const method = 'PIX';
    const adjustedFare = 10.25;
    const failedRide = {
      ...service,
      id: 'failed-card-ride',
      clientId: 'client-1',
      paymentMethod: 'CARD',
      paymentStatus: 'FAILED',
      status: 'PAYMENT_AUTHORIZING',
      baseFare: 10.5,
      finalAmount: 10.5,
      offers: [],
      negotiations: [],
      fareAdjustments: [],
    };
    const switchedRide = {
      ...failedRide,
      paymentMethod: method,
      paymentStatus: 'PENDING',
      status: 'PENDING',
      baseFare: adjustedFare,
      suggestedPrice: adjustedFare,
      finalAmount: adjustedFare,
    };
    prismaMock.prisma.serviceRequest.findUnique
      .mockResolvedValueOnce(failedRide as never)
      .mockResolvedValue(switchedRide as never);
    prismaMock.tx.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/failed-card-ride/payment-method`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ method }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        id: 'failed-card-ride',
        paymentMethod: method,
        paymentStatus: 'PENDING',
      });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(expect.objectContaining({
      where: expect.objectContaining({
        id: 'failed-card-ride',
        status: 'PAYMENT_AUTHORIZING',
        paymentMethod: 'CARD',
        paymentStatus: 'FAILED',
      }),
      data: expect.objectContaining({
        status: 'PENDING',
        paymentMethod: method,
        paymentStatus: 'PENDING',
        paymentExternalId: null,
        baseFare: adjustedFare,
        suggestedPrice: adjustedFare,
        finalAmount: adjustedFare,
      }),
    }));
    expect(prismaMock.tx.serviceOutboxEvent.createMany).toHaveBeenCalledOnce();
  });

  it('rejects a method change when the card was not declined', async () => {
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      clientId: 'client-1',
      paymentMethod: 'CARD',
      paymentStatus: 'AUTHORIZED',
      status: 'PENDING',
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-1/payment-method`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ method: 'PIX' }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({ code: 'PAYMENT_METHOD_CHANGE_UNAVAILABLE' });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).not.toHaveBeenCalled();
  });
});

describe('ride telemetry collection', () => {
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

describe('waiting fare accounting', () => {
  it('adds the server-calculated wait to the final amount when the driver enters the PIN', async () => {
    const now = Date.now();
    const waitingStartedAt = new Date(now - 180_000);
    const arrivedRide = {
      ...service,
      status: 'ARRIVED',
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
      .mockResolvedValueOnce({ ...arrivedRide, status: 'IN_PROGRESS', waitingSeconds: 180, waitingFee: 0.1, finalAmount: 20.1 } as never);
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
      expect(await response.json()).toMatchObject({ finalAmount: 20.1 });
    });

    expect(prismaMock.tx.serviceRequest.updateMany).toHaveBeenCalledWith(expect.objectContaining({
      data: expect.objectContaining({
        status: 'IN_PROGRESS',
        waitingSeconds: 180,
        waitingFee: 0.1,
        finalAmount: { increment: 0.1 },
      }),
    }));
    expect(prismaMock.tx.fareAdjustment.create).toHaveBeenCalledWith(expect.objectContaining({
      data: expect.objectContaining({
        type: 'WAITING',
        amount: 0.1,
        metadata: expect.objectContaining({ ruleVersion: 'waiting-v1', freeMinutes: 2, ratePerMinute: 0.1 }),
      }),
    }));
    expect(prismaMock.tx.auditLog.create).toHaveBeenCalledWith(expect.objectContaining({
      data: expect.objectContaining({
        action: 'RIDE_STATUS_IN_PROGRESS',
        metadata: expect.objectContaining({
          waitingPolicy: expect.objectContaining({ version: 'waiting-v1', waitingSeconds: 180, waitingFee: 0.1 }),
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
});

describe('service creation idempotency', () => {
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
        body: JSON.stringify({
          title: 'Viagem',
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'PIX',
        }),
      });

      expect(response.status).toBe(201);
      expect(prismaMock.tx.serviceRequest.create).toHaveBeenCalledTimes(1);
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
        body: JSON.stringify({
          title: 'Viagem',
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'PIX',
        }),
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
      paymentMethod: 'PIX',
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
        body: JSON.stringify({
          title: 'Viagem',
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'PIX',
        }),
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
      paymentMethod: 'PIX',
    } as never);

    await withApi(async (url) => {
      const response = await fetch(url, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'Idempotency-Key': 'ride:retry-key',
        },
        body: JSON.stringify({
          title: 'Viagem editada',
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'PIX',
        }),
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
      paymentMethod: 'PIX',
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
        body: JSON.stringify({
          title: 'Viagem',
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'PIX',
        }),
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
          where: { id: 'service-direct-cash', paymentStatus: 'PENDING' },
          data: expect.objectContaining({
            paymentMethod: 'DIRECT',
            paymentStatus: 'PAID',
          }),
        }),
      );
    });
  });

  it('accepts driver-received cash for a ride originally requested with PIX', async () => {
    const pixRide = {
      ...service,
      id: 'service-pix-paid-directly',
      status: 'COMPLETED',
      paymentMethod: 'PIX',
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
      .mockResolvedValueOnce(pixRide as never)
      .mockResolvedValueOnce(pixRide as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValueOnce({ userId: 'driver-user-1' } as never);
    prismaMock.prisma.serviceRequest.updateMany.mockResolvedValueOnce({ count: 1 } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/service-pix-paid-directly/payment`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ method: 'CASH' }),
      });

      expect(response.status).toBe(200);
      expect(prismaMock.prisma.serviceRequest.updateMany).toHaveBeenCalledWith(
        expect.objectContaining({
          where: { id: 'service-pix-paid-directly', paymentStatus: 'PENDING' },
          data: expect.objectContaining({
            paymentMethod: 'CASH',
            paymentStatus: 'PAID',
          }),
        }),
      );
    });
  });
});

describe('ride quote', () => {
  it('returns the server-calculated card amount including carried balances', async () => {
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
          originLat: -7.1,
          originLng: -48.2,
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'CARD',
        }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({
        baseFare: 10.5,
        pendingCancellationFee: 2,
        pendingCardFareBalance: 3.25,
        amount: 15.75,
        distanceM: 1000,
        durationS: 180,
      });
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
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValueOnce({
      ...service,
      status: 'IN_PROGRESS',
      updatedAt: new Date('2026-09-30T12:00:00.000Z'),
      createdAt: new Date('2026-09-29T11:00:00.000Z'),
      provider: { userId: 'driver-1' },
    } as never);
    prismaMock.prisma.rideLocation.findFirst.mockResolvedValueOnce({
      capturedAt: new Date('2026-09-29T12:05:00.000Z'),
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
            capturedAt: '2026-09-29T12:00:00.000Z',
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
            capturedAt: '2026-09-29T12:00:00.000Z',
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
          capturedAt: new Date('2026-09-29T12:00:00.000Z'),
        }],
        skipDuplicates: true,
      });
    });
  });
});
