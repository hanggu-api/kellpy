import { afterEach, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
import router from './geo';

vi.mock('../lib/auth', () => ({
  requireAuth: (req: any, _res: unknown, next: () => void) => { req.auth = { userId: 'mock-user-id' }; next(); },
  optionalAuth: (req: any, _res: unknown, next: () => void) => { req.auth = { userId: 'mock-user-id' }; next(); },
}));
vi.mock('../lib/prisma', () => ({ prisma: { searchSelectionReceipt: { create: vi.fn(async () => ({ id: 'mock-receipt-id' })) } } }));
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
  smartSearch: vi.fn(async (_input: string, _position: any, _userId: string, _session?: string) => {
    console.log('MOCK smartSearch CALLED with:', _input);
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
