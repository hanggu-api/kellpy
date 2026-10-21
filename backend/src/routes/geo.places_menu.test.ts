import { afterEach, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
import { prisma } from '../lib/prisma';
import router from './geo';

vi.mock('../lib/auth', () => ({
  requireAuth: (req: any, _res: unknown, next: () => void) => { req.auth = { userId: 'mock-user-id' }; next(); },
  optionalAuth: (req: any, _res: unknown, next: () => void) => { req.auth = { userId: 'mock-user-id' }; next(); },
}));

const MENU = {
  placeKey: 'catalog:place:3bbfe186-65f1-4a6a-bd2a-a0498825171a',
  name: 'Restaurante Smille Foods',
  lat: -5.5102284,
  lng: -47.4563793,
  active: true,
  payload: {
    source: 'ifood',
    sourceLabel: 'iFood (cardápio salvo em 10/10/2026)',
    categories: [
      {
        name: 'Destaques',
        items: [{
          name: 'Combo: Pastel + Guaraná Antarctica 350ml',
          description: 'Clássico que nunca falha!',
          price: 'R$ 26,90',
          priceOriginal: 'R$ 59,90',
          imageFile: 'smille_foods_202509212122_5786_i.jpg',
          optionGroups: [
            {
              name: 'Bebida',
              required: true,
              maxSelections: 1,
              options: [{ name: 'Guaraná 350ml', price: 'R$ 2,00' }],
            },
          ],
        }],
      },
    ],
  },
};

const PUBLIC_LINK = {
  id: 'public-link-id',
  slug: 'smille-foods',
  placeId: MENU.placeKey,
  name: 'Restaurante Smille Foods',
  address: 'Imperatriz, MA',
  group: 'food',
  category: 'Restaurante',
  types: ['restaurant'],
  lat: MENU.lat,
  lng: MENU.lng,
  createdAt: new Date(),
  updatedAt: new Date(),
};

vi.mock('../lib/prisma', () => ({ prisma: {
  placeMenu: { findMany: vi.fn(async () => [MENU]) },
  publicPlaceLink: {
    findUnique: vi.fn(async () => null),
    create: vi.fn(),
    update: vi.fn(),
  },
  searchSelectionReceipt: { create: vi.fn(async () => ({ id: 'mock-receipt-id' })) },
} }));
vi.mock('../lib/nlp', () => ({ analyzeQuery: vi.fn(), learnFromQuery: vi.fn(), learnFromSelection: vi.fn() }));
vi.mock('../lib/cloudflare_ai', () => ({ CloudflareAiService: class { isEnabled = false; } }));
vi.mock('../lib/mapbox', () => ({
  mapboxConfigured: vi.fn(() => true),
  mapboxReverseDetails: vi.fn(async () => null),
  mapboxAutocomplete: vi.fn(async () => []),
  mapboxRoute: vi.fn(async () => null),
}));
vi.mock('../lib/logger', () => ({ default: { warn: vi.fn(), info: vi.fn(), error: vi.fn() } }));
vi.mock('../lib/smart_search', () => ({
  smartSearch: vi.fn(async () => ({
    predictions: [], provider: 'catalog' as const, searchId: 'test-search-id',
    nlp: null, notice: null,
  })),
  confirmSearchSelection: vi.fn(async () => true),
  SearchUpstreamError: class extends Error {},
}));

afterEach(() => vi.clearAllMocks());

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json());
  app.use('/geo', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try { await run(`http://127.0.0.1:${(server.address() as AddressInfo).port}/geo`); }
  finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close((e) => e ? reject(e) : resolve()));
  }
}

it('resolve o cardápio pela placeKey exata e monta imageUrl relativa', async () => {
  await withApi(async (url) => {
    const params = new URLSearchParams({ placeId: MENU.placeKey });
    const response = await fetch(`${url}/places/menu?${params}`);
    expect(response.status).toBe(200);
    const data = await response.json() as {
      placeKey: string; itemCount: number;
      categories: Array<{ name: string; items: Array<Record<string, unknown>> }>;
    };
    expect(data.placeKey).toBe(MENU.placeKey);
    expect(data.itemCount).toBe(1);
    expect(data.categories[0].name).toBe('Destaques');
    expect(data.categories[0].items[0]).toEqual(expect.objectContaining({
      name: 'Combo: Pastel + Guaraná Antarctica 350ml',
      price: 'R$ 26,90',
      priceCents: 2690,
      priceOriginal: 'R$ 59,90',
      productKey: '0:0',
      imageUrl: '/geo/places/menu/photo/smille_foods_202509212122_5786_i.jpg',
      optionGroups: [
        {
          id: '0:0:0',
          name: 'Bebida',
          required: true,
          maxSelections: 1,
          options: [
            { id: '0:0:0:0', name: 'Guaraná 350ml', priceCents: 200 },
          ],
        },
      ],
    }));
  });
});

it('fallback por nome + proximidade cobre placeId do Google sem chave cadastro', async () => {
  await withApi(async (url) => {
    const params = new URLSearchParams({
      placeId: 'ChIJnao-desconhecido',
      name: 'Restaurante Smille Foods',
      lat: '-5.5103', lng: '-47.4564',
    });
    const response = await fetch(`${url}/places/menu?${params}`);
    expect(response.status).toBe(200);
    const data = await response.json() as { placeKey: string | null };
    expect(data.placeKey).toBe(MENU.placeKey);
  });
});

it('não gruda cardápio de vizinho quando o nome não bate', async () => {
  await withApi(async (url) => {
    const params = new URLSearchParams({
      placeId: 'ChIJnao-desconhecido',
      name: 'Padaria Da Esquina',
      lat: '-5.5103', lng: '-47.4564',
    });
    const response = await fetch(`${url}/places/menu?${params}`);
    expect(response.status).toBe(200);
    const data = await response.json() as { placeKey: string | null; categories: unknown[] };
    expect(data.placeKey).toBeNull();
    expect(data.categories).toEqual([]);
  });
});

it('retorna erro explícito quando a consulta do cardápio falha', async () => {
  vi.mocked(prisma.placeMenu.findMany).mockRejectedValueOnce(
    new Error('database unavailable'),
  );

  await withApi(async (url) => {
    const response = await fetch(
      `${url}/places/menu?placeId=${encodeURIComponent(MENU.placeKey)}`,
    );
    expect(response.status).toBe(503);
    expect(await response.json()).toEqual({
      error: 'Não foi possível carregar o cardápio agora',
    });
  });
});

it('valida placeId e coordenadas sem montar o cardápio', async () => {
  await withApi(async (url) => {
    expect((await fetch(`${url}/places/menu`)).status).toBe(400);
    expect((await fetch(`${url}/places/menu?placeId=x&lat=91&lng=0`)).status).toBe(400);
    expect((await fetch(`${url}/places/menu?placeId=x&lat=abc&lng=0`)).status).toBe(400);
  });
});

it('carrega cardápio público apenas por slug registrado', async () => {
  vi.mocked(prisma.publicPlaceLink.findUnique).mockResolvedValue(PUBLIC_LINK);

  await withApi(async (url) => {
    const response = await fetch(`${url}/places/public-links/smille-foods/menu`);
    expect(response.status).toBe(200);
    expect(response.headers.get('cache-control')).toBe('public, max-age=300');
    const data = await response.json() as { placeKey: string; itemCount: number };
    expect(data.placeKey).toBe(MENU.placeKey);
    expect(data.itemCount).toBe(1);
  });
});

it('não expõe cardápio quando o slug não está registrado', async () => {
  vi.mocked(prisma.publicPlaceLink.findUnique).mockResolvedValue(null);

  await withApi(async (url) => {
    const response = await fetch(`${url}/places/public-links/nao-cadastrada/menu`);
    expect(response.status).toBe(404);
  });
});

it('permite registrar página pública genérica sem categoria textual', async () => {
  vi.mocked(prisma.publicPlaceLink.findUnique).mockResolvedValue(null);
  vi.mocked(prisma.publicPlaceLink.create).mockImplementation(async ({ data }) => ({
    id: 'public-link-id',
    ...data,
    createdAt: new Date(),
    updatedAt: new Date(),
  }));

  await withApi(async (url) => {
    const response = await fetch(`${url}/places/public-links`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        placeId: 'generic-place',
        name: 'Loja genérica',
        address: 'Centro',
        group: 'generic',
        category: '',
        types: [],
        lat: MENU.lat,
        lng: MENU.lng,
      }),
    });
    expect(response.status).toBe(200);
    const link = await response.json() as { slug: string; category: string | null };
    expect(link.slug).toBe('loja-generica');
    expect(link.category).toBeNull();
  });
});

it('serve fotos do cardápio e bloqueia arquivo inválido ou inexistente', async () => {
  await withApi(async (url) => {
    const ok = await fetch(`${url}/places/menu/photo/smille_foods_202509212122_5786_i.jpg`);
    expect(ok.status).toBe(200);
    expect(ok.headers.get('content-type')).toContain('image/');
    const profilePhoto = await fetch(`${url}/places/menu/photo/smille_foods_profile.png`);
    expect(profilePhoto.status).toBe(200);
    expect(profilePhoto.headers.get('content-type')).toContain('image/png');
    expect((await fetch(`${url}/places/menu/photo/..%2F..%2Fpackage.json`)).status).toBe(400);
    expect((await fetch(`${url}/places/menu/photo/nao_existe.jpg`)).status).toBe(404);
  });
});
