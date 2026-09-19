import { afterEach, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
import router from './pharmacies';

vi.mock('../lib/auth', () => ({ requireAuth: (_req: unknown, _res: unknown, next: () => void) => next() }));
vi.mock('../lib/prisma', () => ({ prisma: {
  medicine: { findUnique: vi.fn(async () => ({ id: 'med', name: 'Teste', active: true })) },
  pharmacyStock: { findMany: vi.fn(async () => []) },
  pharmacy: { findMany: vi.fn(async () => [
    { id: 'far', name: 'Distante', lat: -5.6, lng: -47.47 },
    { id: 'near', name: 'Próxima', lat: -5.53, lng: -47.47 },
  ]) },
} }));
afterEach(() => vi.clearAllMocks());

it('lista por distância sem inventar preço ou disponibilidade quando não há estoque', async () => {
  const app = express();
  app.use('/pharmacies', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    const port = (server.address() as AddressInfo).port;
    const url = `http://127.0.0.1:${port}/pharmacies/medicines/med/nearby`;
    const response = await fetch(`${url}?lat=-5.53&lng=-47.47`);
    expect(response.status).toBe(200);
    const data = await response.json() as { pharmacies: Array<{ pharmacy: { id: string; distanceKm: number }; distanceKm: number; price: number | null; availability: string }> };
    expect(data.pharmacies.map((p) => p.pharmacy.id)).toEqual(['near', 'far']);
    for (const p of data.pharmacies) {
      expect(p.price).toBeNull();
      expect(p.availability).toBe('unconfirmed');
      expect(p.pharmacy.distanceKm).toBe(p.distanceKm);
    }
    expect((await fetch(`${url}?lat=invalid&lng=-47.47`)).status).toBe(400);
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close((e) => e ? reject(e) : resolve()));
  }
});
