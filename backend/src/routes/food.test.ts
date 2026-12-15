import { afterEach, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
import router from './food';
import { prisma } from '../lib/prisma';

vi.mock('../lib/auth', () => ({ requireAuth: (_req: unknown, _res: unknown, next: () => void) => next() }));
vi.mock('../lib/prisma', () => ({ prisma: { importedPlace: {
  findMany: vi.fn(async () => [
    { id: 'far', name: 'Distante', lat: -5.6, lng: -47.47 },
    { id: 'near', name: 'Próximo', lat: -5.53, lng: -47.47 },
  ]),
  findFirst: vi.fn(async () => null),
} } }));
afterEach(() => vi.clearAllMocks());

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use('/food', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try { await run(`http://127.0.0.1:${(server.address() as AddressInfo).port}/food`); }
  finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close((e) => e ? reject(e) : resolve()));
  }
}

it('ordena por distância e filtra raio sem inventar cardápios', async () => {
  await withApi(async (url) => {
    const response = await fetch(`${url}/nearby?lat=-5.53&lng=-47.47`);
    expect(response.status).toBe(200);
    const data = await response.json() as Array<{ id: string; distanceKm: number }>;
    expect(data.map((p) => p.id)).toEqual(['near', 'far']);
    expect(data[0].distanceKm).toBe(0);
    expect(data[0]).not.toHaveProperty('price');
    const nearby = await (await fetch(`${url}/nearby?lat=-5.53&lng=-47.47&radiusKm=0.5`)).json();
    expect(nearby).toHaveLength(1);
  });
});
it('valida coordenadas e filtros e não consulta o banco para entrada inválida', async () => {
  await withApi(async (url) => {
    for (const query of ['', 'lat=&lng=0', 'lat=91&lng=0', 'lat=0&lng=NaN',
      'lat=0&lng=0&radiusKm=-1', 'lat=0&lng=0&category=invalid', 'lat=0&lat=1&lng=0']) {
      expect((await fetch(`${url}/nearby?${query}`)).status).toBe(400);
    }
    expect(prisma.importedPlace.findMany).not.toHaveBeenCalled();
  });
});
it('aplica categoria e busca somente aos cadastros ativos de Imperatriz', async () => {
  await withApi(async (url) => {
    await fetch(`${url}/nearby?lat=-5.53&lng=-47.47&category=burger&q=Brothers`);
    expect(prisma.importedPlace.findMany).toHaveBeenCalledWith(expect.objectContaining({
      where: expect.objectContaining({
        active: true,
        city: 'Imperatriz',
        category: 'burger',
        lat: {
          gte: expect.any(Number),
          lte: expect.any(Number),
        },
        lng: {
          gte: expect.any(Number),
          lte: expect.any(Number),
        },
        OR: [
          { name: { contains: 'Brothers', mode: 'insensitive' } },
          { neighborhood: { contains: 'Brothers', mode: 'insensitive' } },
        ],
      }),
      select: {
        id: true,
        name: true,
        category: true,
        lat: true,
        lng: true,
      },
    }));
    expect((await fetch(`${url}/missing`)).status).toBe(404);
    expect(prisma.importedPlace.findFirst).toHaveBeenCalledWith({ where: { id: 'missing', active: true } });
  });
});
it('termo de tipo aponta para as categorias correspondentes (pizza, espetinho, açaí...)', async () => {
  await withApi(async (url) => {
    await fetch(`${url}/nearby?lat=-5.53&lng=-47.47&q=pizza`);
    expect(prisma.importedPlace.findMany).toHaveBeenCalledWith(expect.objectContaining({
      where: expect.objectContaining({ OR: expect.arrayContaining([{ category: { in: ['pizza'] } }]) }),
    }));
    await fetch(`${url}/nearby?lat=-5.53&lng=-47.47&q=onde vende espetinho`);
    expect(prisma.importedPlace.findMany).toHaveBeenCalledWith(expect.objectContaining({
      where: expect.objectContaining({ OR: expect.arrayContaining([{ category: { in: ['espetinho'] } }]) }),
    }));
    await fetch(`${url}/nearby?lat=-5.53&lng=-47.47&q=hanburge`);
    expect(prisma.importedPlace.findMany).toHaveBeenCalledWith(expect.objectContaining({
      where: expect.objectContaining({ OR: expect.arrayContaining([{ category: { in: ['burger'] } }]) }),
    }));
    await fetch(`${url}/nearby?lat=-5.53&lng=-47.47&q=açaí`);
    expect(prisma.importedPlace.findMany).toHaveBeenCalledWith(expect.objectContaining({
      where: expect.objectContaining({ OR: expect.arrayContaining([{ category: { in: ['acai'] } }]) }),
    }));
    await fetch(`${url}/nearby?lat=-5.53&lng=-47.47&q=sorvete`);
    expect(prisma.importedPlace.findMany).toHaveBeenCalledWith(expect.objectContaining({
      where: expect.objectContaining({ OR: expect.arrayContaining([{ category: { in: ['ice_cream'] } }]) }),
    }));
  });
});
