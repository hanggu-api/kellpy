import { beforeEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';

const prismaMock = vi.hoisted(() => ({
  prisma: {
    provider: { findUnique: vi.fn(), updateMany: vi.fn() },
    verificationCase: { findUnique: vi.fn() },
    providerLocation: { findFirst: vi.fn(), update: vi.fn(), create: vi.fn() },
    rideLocation: {
      findFirst: vi.fn(async () => null),
      create: vi.fn(async () => ({})),
      update: vi.fn(async () => ({})),
    },
    serviceRequest: {
      findMany: vi.fn(),
      findUnique: vi.fn(),
      findFirst: vi.fn(async () => null),
      update: vi.fn(),
      updateMany: vi.fn(),
    },
    user: { findUnique: vi.fn() },
  },
}));
const pointReadinessMock = vi.hoisted(() => ({
  pointProviderDeviceMode: vi.fn(async () => ({
    found: true,
    operatingMode: 'PDV',
  })),
}));

vi.mock('../lib/prisma', () => ({ prisma: prismaMock.prisma }));
vi.mock('../lib/config', () => ({
  config: {
    ridePointOnly: true,
    mercadoPagoPointClientId: 'point-client',
    mercadoPagoPointClientSecret: 'point-secret',
    mercadoPagoPointRedirectUri: 'https://example.com/callback',
    mercadoPagoPointWebhookUrl: 'https://example.com/webhook',
    mercadoPagoPointWebhookSecret: 'point-webhook-secret',
    mercadoPagoEncryptionKey: 'a'.repeat(64),
  },
}));
vi.mock('./pointPayments', () => pointReadinessMock);
vi.mock('../lib/stripeConnectAccount', () => ({
  stripeAccountTransfersEnabled: vi.fn(async () => true),
}));
vi.mock('../lib/auth', () => ({
  requireAuth: (req: { auth?: unknown }, _res: unknown, next: () => void) => {
    req.auth = { userId: 'provider-user-1', role: 'PROVIDER' };
    next();
  },
  requireRole: (..._roles: unknown[]) =>
    (_req: unknown, _res: unknown, next: () => void) => next(),
}));
vi.mock('../lib/rateLimit', () => ({
  userRateLimit: (_req: unknown, _res: unknown, next: () => void) => next(),
  providerRateLimit: (_req: unknown, _res: unknown, next: () => void) => next(),
}));
vi.mock('../lib/fcm', () => ({ sendPushToUser: vi.fn(async () => undefined) }));
vi.mock('../lib/ws', () => ({
  liveHub: { sendToService: vi.fn(), sendToUser: vi.fn(), broadcastToProviders: vi.fn() },
}));
vi.mock('../lib/logger', () => ({ default: { info: vi.fn(), warn: vi.fn(), error: vi.fn() } }));

import router from './providers';

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json());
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

beforeEach(() => {
  vi.clearAllMocks();
  pointReadinessMock.pointProviderDeviceMode.mockResolvedValue({
    found: true,
    operatingMode: 'PDV',
  });
});

describe('driver location updates', () => {
  it('keeps an unverified provider unavailable', async () => {
    prismaMock.prisma.provider.findUnique.mockResolvedValue({
      id: 'provider-1',
      userId: 'provider-user-1',
      active: true,
      available: true,
    } as never);
    prismaMock.prisma.verificationCase.findUnique.mockResolvedValue(null as never);
    prismaMock.prisma.provider.updateMany.mockResolvedValue({ count: 1 } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/availability`, {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ available: true }),
      });

      expect(response.status).toBe(403);
      expect(await response.json()).toMatchObject({
        error: 'Verificação de identidade precisa estar aprovada',
      });
    });

    expect(prismaMock.prisma.provider.updateMany).toHaveBeenCalledWith({
      where: { id: 'provider-1', available: true },
      data: { available: false },
    });
  });

  it('keeps inactive providers unavailable and rejects enabling them', async () => {
    prismaMock.prisma.provider.findUnique.mockResolvedValue({
      id: 'provider-1',
      userId: 'provider-user-1',
      active: false,
      available: true,
    } as never);
    prismaMock.prisma.provider.updateMany.mockResolvedValue({ count: 1 } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/availability`, {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ available: true }),
      });

      expect(response.status).toBe(403);
      expect(await response.json()).toMatchObject({ error: 'Perfil de prestador inativo' });
    });

    expect(prismaMock.prisma.provider.updateMany).toHaveBeenCalledWith({
      where: { id: 'provider-1', active: false },
      data: { available: false },
    });
  });

  it('rejects availability changes while the provider is on an active trip', async () => {
    prismaMock.prisma.provider.findUnique.mockResolvedValue({
      id: 'provider-1',
      userId: 'provider-user-1',
      active: true,
      available: true,
    } as never);
    prismaMock.prisma.serviceRequest.findFirst.mockResolvedValue({
      id: 'ride-1',
      status: 'IN_PROGRESS',
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/availability`, {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ available: false }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        error: 'Você está em viagem. Finalize o atendimento antes de mudar sua disponibilidade.',
      });
    });

    // Nenhuma alteração de disponibilidade pode vazar para o banco.
    expect(prismaMock.prisma.provider.updateMany).not.toHaveBeenCalled();
  });

  it('allows availability changes when no trip is active', async () => {
    prismaMock.prisma.provider.findUnique.mockResolvedValue({
      id: 'provider-1',
      userId: 'provider-user-1',
      active: true,
      available: false,
      vehicleType: 'carro',
      stripeAccountId: null,
      mercadoPagoPointAccountId: 'seller-1',
      mercadoPagoPointCredentialsEncrypted: 'encrypted',
      mercadoPagoPointDeviceId: 'point-1',
    } as never);
    prismaMock.prisma.verificationCase.findUnique.mockResolvedValue({
      status: 'APPROVED',
    } as never);
    prismaMock.prisma.providerLocation.findFirst.mockResolvedValue({
      updatedAt: new Date(),
    } as never);
    prismaMock.prisma.serviceRequest.findFirst.mockResolvedValue(null as never);
    prismaMock.prisma.provider.updateMany.mockResolvedValue({ count: 1 } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/availability`, {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ available: true }),
      });

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({ available: true });
    });
    expect(pointReadinessMock.pointProviderDeviceMode).toHaveBeenCalledWith(
      'provider-1',
      'point-1',
    );
  });

  it('returns the complete driver readiness checklist', async () => {
    prismaMock.prisma.provider.findUnique.mockResolvedValue({
      id: 'provider-1',
      userId: 'provider-user-1',
      active: true,
      vehicleType: 'carro',
      mercadoPagoPointAccountId: 'seller-1',
      mercadoPagoPointCredentialsEncrypted: 'encrypted',
      mercadoPagoPointDeviceId: 'point-1',
    } as never);
    prismaMock.prisma.verificationCase.findUnique.mockResolvedValue({
      status: 'APPROVED',
    } as never);
    prismaMock.prisma.providerLocation.findFirst.mockResolvedValue({
      updatedAt: new Date(),
    } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/readiness`);

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        ready: true,
        checks: expect.arrayContaining([
          expect.objectContaining({ key: 'profile', ready: true, required: true }),
          expect.objectContaining({ key: 'identity', ready: true, required: true }),
          expect.objectContaining({ key: 'vehicle', ready: true, required: true }),
          expect.objectContaining({ key: 'location', ready: true, required: true }),
          expect.objectContaining({ key: 'point_account', ready: true, required: true }),
          expect.objectContaining({ key: 'point_terminal', ready: true, required: true }),
          expect.objectContaining({ key: 'point_pdv', ready: true, required: true }),
        ]),
      });
    });
  });

  it('blocks availability until the selected Point terminal is in PDV mode', async () => {
    prismaMock.prisma.provider.findUnique.mockResolvedValue({
      id: 'provider-1',
      userId: 'provider-user-1',
      active: true,
      available: false,
      vehicleType: 'carro',
      mercadoPagoPointAccountId: 'seller-1',
      mercadoPagoPointCredentialsEncrypted: 'encrypted',
      mercadoPagoPointDeviceId: 'point-1',
    } as never);
    prismaMock.prisma.verificationCase.findUnique.mockResolvedValue({
      status: 'APPROVED',
    } as never);
    prismaMock.prisma.providerLocation.findFirst.mockResolvedValue({
      updatedAt: new Date(),
    } as never);
    prismaMock.prisma.serviceRequest.findFirst.mockResolvedValue(null as never);
    prismaMock.prisma.provider.updateMany.mockResolvedValue({ count: 1 } as never);
    pointReadinessMock.pointProviderDeviceMode.mockResolvedValue({
      found: true,
      operatingMode: 'NORMAL',
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/availability`, {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ available: true }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: 'PROVIDER_NOT_READY',
        error: 'Ative o terminal em modo PDV no perfil.',
        readiness: {
          ready: false,
          checks: expect.arrayContaining([
            expect.objectContaining({
              key: 'point_pdv',
              ready: false,
              required: true,
            }),
          ]),
        },
      });
    });
  });

  it('blocks availability when the provider has no fresh GPS location', async () => {
    prismaMock.prisma.provider.findUnique.mockResolvedValue({
      id: 'provider-1',
      userId: 'provider-user-1',
      active: true,
      available: false,
      vehicleType: 'carro',
      mercadoPagoPointAccountId: 'seller-1',
      mercadoPagoPointCredentialsEncrypted: 'encrypted',
      mercadoPagoPointDeviceId: 'point-1',
    } as never);
    prismaMock.prisma.verificationCase.findUnique.mockResolvedValue({
      status: 'APPROVED',
    } as never);
    prismaMock.prisma.providerLocation.findFirst.mockResolvedValue({
      updatedAt: new Date(Date.now() - 3 * 60 * 1000),
    } as never);
    prismaMock.prisma.serviceRequest.findFirst.mockResolvedValue(null as never);
    prismaMock.prisma.provider.updateMany.mockResolvedValue({ count: 1 } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/availability`, {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ available: true }),
      });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({
        code: 'PROVIDER_NOT_READY',
        error: 'Ative o GPS e atualize sua localização.',
        readiness: {
          ready: false,
          checks: expect.arrayContaining([
            expect.objectContaining({
              key: 'location',
              ready: false,
              required: true,
            }),
          ]),
        },
      });
    });
    expect(pointReadinessMock.pointProviderDeviceMode).toHaveBeenCalledWith(
      'provider-1',
      'point-1',
    );
  });

  it('does not promote the ride to ARRIVED just because the driver is near the pickup', async () => {
    prismaMock.prisma.user.findUnique.mockResolvedValue({ role: 'PROVIDER' } as never);
    prismaMock.prisma.provider.findUnique.mockResolvedValue({
      id: 'provider-1',
      userId: 'provider-user-1',
      serviceAreaRadiusKm: 20,
    } as never);
    prismaMock.prisma.providerLocation.findFirst.mockResolvedValue({ id: 'loc-1' } as never);
    prismaMock.prisma.providerLocation.update.mockResolvedValue({
      updatedAt: new Date('2026-09-29T12:00:00.000Z'),
    } as never);
    // Motorista parado exatamente sobre o ponto de embarque, corrida em ACCEPTED.
    prismaMock.prisma.serviceRequest.findMany.mockResolvedValue([
      { id: 'ride-1', clientId: 'client-1', status: 'ACCEPTED' },
    ] as never);
    prismaMock.prisma.serviceRequest.findUnique.mockResolvedValue({
      clientId: 'client-1',
      originLat: -23.5505,
      originLng: -46.6333,
      driverStartLat: -23.6505,
      driverStartLng: -46.7333,
      driverMovedAt: null,
      passenger500mNotifiedAt: null,
      driverArrivalNotifiedAt: null,
    } as never);
    prismaMock.prisma.serviceRequest.update.mockResolvedValue({} as never);
    prismaMock.prisma.serviceRequest.updateMany.mockResolvedValue({ count: 0 } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/location`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ lat: -23.5505, lng: -46.6333 }),
      });
      expect(response.status).toBe(201);
    });

    // Nenhuma escrita pode promover a corrida; apenas marcar avisos de proximidade.
    const statusWrites = prismaMock.prisma.serviceRequest.updateMany.mock.calls.filter(
      ([where]) => (where as { status?: unknown } | undefined)?.status !== undefined,
    );
    expect(statusWrites).toHaveLength(0);
  });
});
