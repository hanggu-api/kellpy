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