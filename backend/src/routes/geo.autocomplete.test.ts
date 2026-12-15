import { afterEach, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
import router from './geo';

const prismaMock = vi.hoisted(() => ({
  provider: { findMany: vi.fn() },
  searchSelectionReceipt: {
    create: vi.fn(async () => ({ id: 'mock-receipt-id' })),
  },
}));

vi.mock('../lib/auth', () => ({
  requireAuth: (req: any, _res: unknown, next: () => void) => { req.auth = { userId: 'mock-user-id' }; next(); },
  optionalAuth: (req: any, _res: unknown, next: () => void) => { req.auth = { userId: 'mock-user-id' }; next(); },
}));
vi.mock('../lib/prisma', () => ({ prisma: prismaMock }));
vi.mock('../lib/nlp', () => ({ analyzeQuery: vi.fn(), learnFromQuery: vi.fn(), learnFromSelection: vi.fn() }));
vi.mock('../lib/cloudflare_ai', () => ({ CloudflareAiService: class { isEnabled = false; } }));
vi.mock('../lib/mapbox', () => ({
  mapboxConfigured: vi.fn(() => true),
  mapboxReverseDetails: vi.fn(async () => ({
    address: 'Avenida Bernardo Sayão, 245 - Centro, 65900-000',
    components: {
      street: 'Avenida Bernardo Sayão',
      number: '245',
      city: 'Imperatriz',
      state: 'MA',
      postalCode: '65900000',
    },
  })),
  mapboxAutocomplete: vi.fn(async () => [{
    placeId: 'mapbox:real-id',
    description: 'Avenida Bernardo Sayão, 245, Centro, Imperatriz',
    mainText: 'Avenida Bernardo Sayão, 245',
    secondaryText: 'Centro, Imperatriz, MA',
    distanceMeters: 0,
    types: ['address'],
    source: 'mapbox',
    lat: -5.53,
    lng: -47.47,
  }]),
}));
vi.mock('../lib/logger', () => ({ default: { warn: vi.fn() } }));
vi.mock('../lib/smart_search', () => ({
  smartSearch: vi.fn(async (input: string, _position: any, _userId: string, _session?: string) => {
    if (input === 'pagination test') {
      return {
        predictions: Array.from({ length: 25 }, (_, index) => ({
          place_id: `catalog:place:${index}`,
          description: `Lugar ${index}, Imperatriz`,
          structured_formatting: {
            main_text: `Lugar ${index}`,
            secondary_text: 'Imperatriz, MA',
          },
          distance_meters: index,
          types: ['restaurant'],
          source: 'catalog' as const,
          meta: {
            lat: -5.53,
            lng: -47.47,
            kind: 'place' as const,
            group: 'generic' as const,
            openNow: null,
          },
        })),
        provider: 'catalog' as const,
        searchId: 'test-search-id',
        nlp: { kind: 'place', category: '', correctedQuery: input },
        notice: null,
      };
    }
    return {
      predictions: [{
        place_id: 'mapbox:real-id',
        description: 'Avenida Bernardo Sayão, 245, Centro, Imperatriz',
        structured_formatting: { main_text: 'Avenida Bernardo Sayão, 245', secondary_text: 'Centro, Imperatriz, MA' },
        distance_meters: 0, types: ['address'], source: 'mapbox' as const,
        meta: { lat: -5.53, lng: -47.47, kind: 'address' as const, group: 'generic' as const, openNow: null },
      }],
      provider: 'catalog' as const,
      searchId: 'test-search-id',
      nlp: { kind: 'address', searchQuery: 'av bernado sayão 245', category: '', terms: [], openNow: false, confidence: 0, source: 'literal' as const, intent: null, originalQuery: 'av bernado sayão 245', correctedQuery: 'av bernado sayão 245' },
      notice: null,
    };
  }),
  confirmSearchSelection: vi.fn(async () => true),
  SearchUpstreamError: class extends Error {},
}));
afterEach(() => { vi.restoreAllMocks(); vi.unstubAllEnvs(); });

it('HTTP autocomplete preserva endereço numerado, coordenadas e consulta original', async () => {
  const app = express();
  app.use('/geo', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    const port = (server.address() as AddressInfo).port;
    const params = new URLSearchParams({ input: 'av bernado sayão 245', lat: '-5.53', lng: '-47.47' });
    const response = await fetch(`http://127.0.0.1:${port}/geo/places/autocomplete?${params}`);
    expect(response.status).toBe(200);
    const data = (await response.json()) as { predictions: Array<Record<string, unknown>>; nlp: { intent: string | null } };
    expect(data.predictions).toEqual([expect.objectContaining({
      place_id: 'mapbox:real-id', description: 'Avenida Bernardo Sayão, 245, Centro, Imperatriz',
      structured_formatting: { main_text: 'Avenida Bernardo Sayão, 245', secondary_text: 'Centro, Imperatriz, MA' },
      distance_meters: 0, types: ['address'], source: 'mapbox', meta: expect.objectContaining({ lat: -5.53, lng: -47.47 }),
    })]);
    expect(data.nlp.intent).toBeNull();
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
  }
});

it('selects only map fields when loading nearby providers', async () => {
  prismaMock.provider.findMany.mockResolvedValueOnce([
    {
      id: 'provider-1',
      displayName: 'Nome público',
      user: { name: 'Motorista' },
      locations: { lat: -5.53, lng: -47.47 },
      services: [{ category: 'moto' }],
    },
  ]);
  const app = express();
  app.use('/geo', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    const port = (server.address() as AddressInfo).port;
    const response = await fetch(
      `http://127.0.0.1:${port}/geo/providers/nearby?lat=-5.53&lng=-47.47`,
    );
    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual([
      {
        id: 'provider-1',
        name: 'Nome público',
        vehicle: 'moto',
        lat: -5.53,
        lng: -47.47,
        distanceKm: 0,
      },
    ]);
    expect(prismaMock.provider.findMany).toHaveBeenCalledWith(
      expect.objectContaining({
        select: {
          id: true,
          displayName: true,
          user: { select: { name: true } },
          locations: { select: { lat: true, lng: true } },
          services: {
            where: { active: true },
            select: { category: true },
          },
        },
      }),
    );
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) =>
      server.close((error) => (error ? reject(error) : resolve())),
    );
  }
});

it('rota de autocomplete do Worker exige segredo de serviço', async () => {
  vi.stubEnv('AUTOCOMPLETE_WORKER_SECRET', 'test-worker-secret');
  const app = express();
  app.use('/geo', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    const port = (server.address() as AddressInfo).port;
    const url = `http://127.0.0.1:${port}/geo/internal/places/autocomplete?input=rua%20teste`;
    const rejected = await fetch(url, {
      headers: { 'x-autocomplete-worker-secret': 'wrong-secret' },
    });
    expect(rejected.status).toBe(403);

    const accepted = await fetch(url, {
      headers: {
        Authorization: 'Bearer test-user-token',
        'x-autocomplete-worker-secret': 'test-worker-secret',
      },
    });
    expect(accepted.status).toBe(200);
    expect((await accepted.json()).predictions).toHaveLength(1);
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) =>
      server.close((error) => error ? reject(error) : resolve()),
    );
  }
});

it('rota de autocomplete do Worker falha fechada sem segredo configurado', async () => {
  vi.stubEnv('AUTOCOMPLETE_WORKER_SECRET', '');
  const app = express();
  app.use('/geo', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    const port = (server.address() as AddressInfo).port;
    const response = await fetch(
      `http://127.0.0.1:${port}/geo/internal/places/autocomplete?input=rua%20teste`,
      { headers: { 'x-autocomplete-worker-secret': 'test-worker-secret' } },
    );
    expect(response.status).toBe(503);
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) =>
      server.close((error) => error ? reject(error) : resolve()),
    );
  }
});

it('rota interna retorna páginas de estabelecimentos com 20 itens', async () => {
  vi.stubEnv('AUTOCOMPLETE_WORKER_SECRET', 'test-worker-secret');
  const app = express();
  app.use('/geo', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    const port = (server.address() as AddressInfo).port;
    const fetchPage = async (placeOffset: number) => {
      const params = new URLSearchParams({
        input: 'pagination test',
        placeOffset: String(placeOffset),
      });
      const response = await fetch(
        `http://127.0.0.1:${port}/geo/internal/places/autocomplete?${params}`,
        { headers: { 'x-autocomplete-worker-secret': 'test-worker-secret' } },
      );
      expect(response.status).toBe(200);
      return response.json();
    };

    const firstPage = await fetchPage(0);
    expect(firstPage.predictions).toHaveLength(20);
    expect(firstPage.pagination).toEqual({
      placeOffset: 0,
      placeLimit: 20,
      hasMorePlaces: true,
    });

    const secondPage = await fetchPage(20);
    expect(secondPage.predictions).toHaveLength(5);
    expect(secondPage.pagination).toEqual({
      placeOffset: 20,
      placeLimit: 20,
      hasMorePlaces: false,
    });
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) =>
      server.close((error) => error ? reject(error) : resolve()),
    );
  }
});

it('HTTP reverse geocoding returns editable address components', async () => {
  const app = express();
  app.use('/geo', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    const port = (server.address() as AddressInfo).port;
    const response = await fetch(
      `http://127.0.0.1:${port}/geo/reverse?lat=-5.53&lng=-47.47`,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({
      address: 'Avenida Bernardo Sayão, 245 - Centro, 65900-000',
      components: {
        street: 'Avenida Bernardo Sayão',
        number: '245',
        city: 'Imperatriz',
        state: 'MA',
        postalCode: '65900000',
      },
      provider: 'mapbox',
    });
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) =>
      server.close((error) => error ? reject(error) : resolve()),
    );
  }
});
