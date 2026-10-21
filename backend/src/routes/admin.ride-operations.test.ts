import { afterEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';

const adminMock = vi.hoisted(() => ({
  serviceRequest: {
    findUnique: vi.fn(),
    findFirst: vi.fn(),
    findMany: vi.fn(),
    groupBy: vi.fn(),
    count: vi.fn(),
  },
  auditLog: { findMany: vi.fn() },
  user: { findMany: vi.fn() },
  rideIncident: { count: vi.fn(), findMany: vi.fn(), findFirst: vi.fn(), updateMany: vi.fn() },
  verificationAsset: { findUnique: vi.fn() },
  writeAuditLog: vi.fn(),
}));

vi.mock('../lib/prisma', () => ({ prisma: adminMock }));
vi.mock('../lib/auth', () => ({
  requireAuth: (req: { auth?: { userId: string; role: string } }, _res: unknown, next: () => void) => {
    req.auth = { userId: 'operator-1', role: 'ADMIN' };
    next();
  },
  requireRole: (...roles: string[]) =>
    (req: { auth?: { role: string } }, res: { status: (code: number) => { json: (body: unknown) => void } }, next: () => void) => {
      if (req.auth && roles.includes(req.auth.role)) next();
      else res.status(403).json({ error: 'Acesso negado' });
    },
}));
vi.mock('../lib/rateLimit', () => ({ userRateLimit: (_req: unknown, _res: unknown, next: () => void) => next() }));
vi.mock('../lib/audit', () => ({ writeAuditLog: adminMock.writeAuditLog }));
vi.mock('../lib/verificationStorage', () => ({
  createVerificationAssetDownloadUrl: vi.fn(),
  verifyVerificationAsset: vi.fn(),
}));

import adminRouter from './admin';

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json());
  app.use('/admin', adminRouter);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    await run(`http://127.0.0.1:${(server.address() as AddressInfo).port}/admin`);
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
  }
}

afterEach(() => vi.clearAllMocks());

describe('admin ride audit', () => {
  it('returns computed timeline metrics without revealing the boarding PIN or route secret', async () => {
    const start = new Date('2026-10-03T12:00:00.000Z');
    const service = {
      id: 'ride-1',
      title: 'Viagem',
      status: 'COMPLETED',
      paymentStatus: 'PAID',
      paymentMethod: 'CARD',
      createdAt: start,
      updatedAt: new Date('2026-10-03T12:40:00.000Z'),
      driverAcceptedAt: new Date('2026-10-03T12:01:00.000Z'),
      driverMovedAt: new Date('2026-10-03T12:02:00.000Z'),
      arrivedAt: new Date('2026-10-03T12:12:00.000Z'),
      pinVerifiedAt: new Date('2026-10-03T12:15:00.000Z'),
      paidAt: new Date('2026-10-03T12:40:00.000Z'),
      routeDistanceM: 1000,
      plannedRoutePolyline: '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
      providerId: 'provider-1',
      startPin: '1234',
      originAddress: 'Origem',
      destAddress: 'Destino',
      client: { id: 'client-1', name: 'Passageiro', phone: null, email: null, active: true },
      provider: { id: 'provider-1', user: { id: 'driver-1', name: 'Motorista', phone: null, active: true } },
      reviews: [],
      offers: [],
      stops: [],
      fareAdjustments: [],
      paymentTransactions: [],
      incidents: [],
      rideLocations: [
        { id: 'gps-1', lat: 38.5, lng: -120.2, capturedAt: new Date('2026-10-03T12:16:00.000Z') },
        { id: 'gps-2', lat: 38.5, lng: -120.199, capturedAt: new Date('2026-10-03T12:30:00.000Z') },
      ],
    };
    adminMock.serviceRequest.findUnique.mockResolvedValueOnce(service);
    adminMock.serviceRequest.findFirst.mockResolvedValueOnce({
      driverMovedAt: new Date('2026-10-03T13:00:00.000Z'),
    });
    adminMock.auditLog.findMany.mockResolvedValueOnce([
      { id: 'event-1', actorId: 'driver-1', action: 'RIDE_PIN_ATTEMPT', metadata: { valid: false }, createdAt: start },
      { id: 'event-2', actorId: 'driver-1', action: 'RIDE_PIN_ATTEMPT', metadata: { valid: true }, createdAt: start },
      { id: 'event-3', actorId: 'driver-1', action: 'RIDE_STATUS_COMPLETED', metadata: null, createdAt: new Date('2026-10-03T12:35:00.000Z') },
    ]);
    adminMock.user.findMany.mockResolvedValueOnce([{ id: 'driver-1', name: 'Motorista', role: 'PROVIDER' }]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/services/ride-1`);
      const body = await response.json();

      expect(response.status).toBe(200);
      expect(body).not.toHaveProperty('startPin');
      expect(body).not.toHaveProperty('plannedRoutePolyline');
      expect(body.plannedRoute).toHaveLength(3);
      expect(body.calculated).toMatchObject({
        secondsFromRequestToAcceptance: 60,
        secondsFromDriverDepartureToPickup: 600,
        secondsFromArrivalToBoarding: 180,
        tripDurationSeconds: 1200,
        secondsFromDropoffToPayment: 300,
        secondsFromDropoffToNextMovement: 1500,
        pinAttempts: { total: 2, incorrect: 1 },
        routeDeviationMonitoringAvailable: true,
        providerLocationSamples: 2,
      });
    });
  });

  it('returns summary counters and elapsed-time averages for the selected period', async () => {
    adminMock.serviceRequest.groupBy.mockResolvedValueOnce([
      { status: 'IN_PROGRESS', _count: { _all: 2 } },
      { status: 'ACCEPTED', _count: { _all: 1 } },
    ]);
    adminMock.rideIncident.count.mockResolvedValueOnce(3);
    adminMock.serviceRequest.count.mockResolvedValueOnce(4).mockResolvedValueOnce(5);
    adminMock.serviceRequest.findMany.mockResolvedValueOnce([]);

    await withApi(async (url) => {
      const response = await fetch(`${url}/ride-operations?days=7`);
      const body = await response.json();

      expect(response.status).toBe(200);
      expect(body).toMatchObject({
        days: 7,
        activeByStatus: { IN_PROGRESS: 2, ACCEPTED: 1 },
        incidentsToReview: 3,
        failedPayments: 4,
        completedUnpaid: 5,
        averages: {
          requestToAcceptance: { seconds: null, sampleSize: 0 },
          tripDuration: { seconds: null, sampleSize: 0 },
        },
      });
    });
  });

  it('lists only route incidents waiting for operator review', async () => {
    adminMock.rideIncident.findMany.mockResolvedValueOnce([{
      id: 'incident-1',
      type: 'ROUTE_DEVIATION',
      status: 'NEEDS_REVIEW',
      startedAt: new Date('2026-10-03T12:00:00.000Z'),
      detectedAt: new Date('2026-10-03T12:02:00.000Z'),
      maxDistanceM: 184,
      serviceRequest: {
        id: 'ride-1',
        title: 'Viagem',
        status: 'IN_PROGRESS',
        originAddress: 'Origem',
        destAddress: 'Destino',
        client: { name: 'Passageiro' },
        provider: { user: { name: 'Motorista' } },
      },
    }]);
    adminMock.rideIncident.count.mockResolvedValueOnce(1);

    await withApi(async (url) => {
      const response = await fetch(`${url}/ride-operations/incidents`);
      const body = await response.json();

      expect(response.status).toBe(200);
      expect(body.total).toBe(1);
      expect(body.data[0]).toMatchObject({
        id: 'incident-1',
        status: 'NEEDS_REVIEW',
        serviceRequest: { id: 'ride-1', provider: { user: { name: 'Motorista' } } },
      });
    });

    expect(adminMock.rideIncident.findMany).toHaveBeenCalledWith(expect.objectContaining({
      where: { type: 'ROUTE_DEVIATION', status: 'NEEDS_REVIEW' },
      orderBy: { startedAt: 'asc' },
      take: 50,
    }));
  });

  it('allows operators to confirm or dismiss a route incident with a recorded reason', async () => {
    const incident = {
      id: 'incident-1',
      serviceRequestId: 'ride-1',
      type: 'ROUTE_DEVIATION',
      status: 'NEEDS_REVIEW',
    };
    adminMock.rideIncident.findFirst.mockResolvedValueOnce(incident);
    adminMock.rideIncident.updateMany.mockResolvedValueOnce({ count: 1 });

    await withApi(async (url) => {
      const response = await fetch(`${url}/services/ride-1/incidents/incident-1`, {
        method: 'PATCH',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ status: 'CONFIRMED', note: 'Desvio confirmado pela operação' }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        id: 'incident-1',
        status: 'CONFIRMED',
        reviewedById: 'operator-1',
        reviewNote: 'Desvio confirmado pela operação',
      });
    });

    expect(adminMock.writeAuditLog).toHaveBeenCalledWith(expect.objectContaining({
      actorId: 'operator-1',
      action: 'RIDE_INCIDENT_REVIEWED',
      metadata: {
        incidentId: 'incident-1',
        status: 'CONFIRMED',
        note: 'Desvio confirmado pela operação',
      },
    }));
  });
});
