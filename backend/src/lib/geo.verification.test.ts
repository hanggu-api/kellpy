import { afterEach, expect, it, vi } from 'vitest';

const prismaMock = vi.hoisted(() => ({
  provider: { findMany: vi.fn(async () => []) },
}));

vi.mock('./prisma', () => ({ prisma: prismaMock }));

import { findNearbyProviders } from './geo';

afterEach(() => vi.clearAllMocks());

it('dispatches only providers whose verification case is approved', async () => {
  await findNearbyProviders(-5.5266, -47.4777, 20, 'carro');

  expect(prismaMock.provider.findMany).toHaveBeenCalledWith(
    expect.objectContaining({
      where: expect.objectContaining({
        available: true,
        active: true,
        vehicleVerificationStatus: 'APPROVED',
        user: expect.objectContaining({
          verification: { is: { status: 'APPROVED' } },
        }),
      }),
    }),
  );
});

it('requires Point-specific credentials and a terminal for Point dispatch', async () => {
  await findNearbyProviders(-5.5266, -47.4777, 20, 'carro', true);

  expect(prismaMock.provider.findMany).toHaveBeenCalledWith(
    expect.objectContaining({
      where: expect.objectContaining({
        mercadoPagoPointAccountId: { not: null },
        mercadoPagoPointCredentialsEncrypted: { not: null },
        mercadoPagoPointDeviceId: { not: null },
      }),
    }),
  );
});

it('requires online credentials for non-Point Mercado Pago dispatch', async () => {
  await findNearbyProviders(-5.5266, -47.4777, 20, 'carro', false, true);

  expect(prismaMock.provider.findMany).toHaveBeenCalledWith(
    expect.objectContaining({
      where: expect.objectContaining({
        mercadoPagoAccountId: { not: null },
        mercadoPagoCredentialsEncrypted: { not: null },
      }),
    }),
  );
});

it('filters dispatch candidates to recent locations inside the H3 search area', async () => {
  await findNearbyProviders(-5.5266, -47.4777, 20, 'carro');

  const query = prismaMock.provider.findMany.mock.calls.at(-1)?.[0] as {
    where: {
      locations: {
        is: {
          updatedAt: { gte: Date };
          OR: [{ h3Cell: { in: string[] } }, { h3Cell: null }];
        };
      };
    };
  };
  expect(query.where.locations.is.updatedAt.gte.getTime()).toBeGreaterThan(
    Date.now() - 2 * 60_000 - 1_000,
  );
  expect(query.where.locations.is.OR[0].h3Cell.in.length).toBeGreaterThan(0);
});

it('does not dispatch to a provider whose location is stale', async () => {
  prismaMock.provider.findMany.mockResolvedValueOnce([{
    id: 'provider-1',
    userId: 'driver-1',
    user: { id: 'driver-1', name: 'Motorista' },
    vehicleType: 'carro',
    services: [],
    locations: {
      lat: -5.5266,
      lng: -47.4777,
      updatedAt: new Date(Date.now() - 3 * 60_000),
    },
    serviceAreaRadiusKm: 20,
    ratingAvg: 5,
  }] as never);

  const candidates = await findNearbyProviders(-5.5266, -47.4777, 20, 'carro');

  expect(candidates).toEqual([]);
});