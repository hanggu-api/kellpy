import { afterEach, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
import router from './geo';

vi.mock('../lib/auth', () => ({
  requireAuth: (_req: unknown, _res: unknown, next: () => void) => next(),
  optionalAuth: (_req: unknown, _res: unknown, next: () => void) => next(),
}));
vi.mock('../lib/prisma', () => ({ prisma: {} }));
vi.mock('../lib/nlp', () => ({ analyzeQuery: vi.fn(), learnFromQuery: vi.fn(), learnFromSelection: vi.fn() }));
vi.mock('../lib/cloudflare_ai', () => ({ CloudflareAiService: class { isEnabled = false; } }));
vi.mock('../lib/mapbox', () => ({
  mapboxConfigured: vi.fn(() => false),
  mapboxAutocomplete: vi.fn(async () => []),
  mapboxReverse: vi.fn(async () => null),
  mapboxRoute: vi.fn(async () => null),
}));
vi.mock('../lib/mapbox_searchbox', () => ({
  searchBoxSuggest: vi.fn(),
  searchBoxRetrieve: vi.fn(),
  validSearchSession: () => true,
}));
vi.mock('../lib/google_places', () => ({
  googleAutocomplete: vi.fn(async () => []),
  googleConfigured: vi.fn(() => false),
}));
vi.mock('../lib/logger', () => ({ default: { warn: vi.fn(), debug: vi.fn(), info: vi.fn() } }));

// Capturado no carregamento do módulo, antes de qualquer stub —
// chamar `fetch` dentro de um teste que fez stubGlobal('fetch') recursa.
const originalFetch = globalThis.fetch.bind(globalThis);

afterEach(() => { vi.restoreAllMocks(); vi.unstubAllEnvs(); vi.unstubAllGlobals(); });

async function startServer() {
  const app = express();
  app.use('/geo', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  return { server, port: (server.address() as AddressInfo).port };
}

async function stopServer(server: { closeAllConnections(): void; close(cb: (err?: Error) => void): void }) {
  server.closeAllConnections();
  await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
}

it('Street View metadata rejeita coordenadas inválidas', async () => {
  const { server, port } = await startServer();
  try {
    const response = await fetch(`http://127.0.0.1:${port}/geo/streetview/metadata?lat=999&lng=0`);
    expect(response.status).toBe(400);
  } finally {
    await stopServer(server);
  }
});

it('Street View metadata retorna 503 sem chave configurada', async () => {
  vi.stubEnv('GOOGLE_PLACES_API_KEY', '');
  vi.stubEnv('GOOGLE_MAPS_API_KEY', '');
  const { server, port } = await startServer();
  try {
    const response = await fetch(`http://127.0.0.1:${port}/geo/streetview/metadata?lat=-5.5&lng=-47.4`);
    expect(response.status).toBe(503);
    const data = (await response.json()) as { available: boolean };
    expect(data.available).toBe(false);
  } finally {
    await stopServer(server);
  }
});

it('Street View metadata indica disponibilidade via Google', async () => {
  vi.stubEnv('GOOGLE_MAPS_API_KEY', 'AIza-test-key');
  const realFetch = originalFetch;
  const fetchMock = vi.fn(async (url: unknown, init?: RequestInit) => {
    const urlString = String(url);
    if (urlString.startsWith('http://127.0.0.1')) return realFetch(urlString, init);
    return {
      ok: true,
      json: async () => ({ status: 'OK', date: '2024-06', location: { lat: -5.5, lng: -47.4 } }),
    };
  });
  vi.stubGlobal('fetch', fetchMock);
  const { server, port } = await startServer();
  try {
    const response = await fetch(`http://127.0.0.1:${port}/geo/streetview/metadata?lat=-5.5&lng=-47.4`);
    expect(response.status).toBe(200);
    const data = (await response.json()) as { available: boolean; date: string };
    expect(data.available).toBe(true);
    expect(data.date).toBe('2024-06');
    const googleCall = fetchMock.mock.calls.find((call) =>
      String(call[0]).includes('streetview/metadata'),
    );
    expect(googleCall).toBeDefined();
    expect(String(googleCall![0])).not.toContain('AIza-test-key');
  } finally {
    await stopServer(server);
  }
});

it('Street View photo valida coordenadas e exige chave', async () => {
  vi.stubEnv('GOOGLE_PLACES_API_KEY', '');
  vi.stubEnv('GOOGLE_MAPS_API_KEY', '');
  const { server, port } = await startServer();
  try {
    const bad = await fetch(`http://127.0.0.1:${port}/geo/streetview/photo?lat=abc&lng=0`);
    expect(bad.status).toBe(400);
    const noKey = await fetch(`http://127.0.0.1:${port}/geo/streetview/photo?lat=-5.5&lng=-47.4`);
    expect(noKey.status).toBe(503);
  } finally {
    await stopServer(server);
  }
});

it('Street View photo repassa bytes como image/jpeg', async () => {
  vi.stubEnv('GOOGLE_PLACES_API_KEY', 'AIza-test-key');
  const bytes = new Uint8Array([1, 2, 3]);
  const passthroughFetch = originalFetch;
  vi.stubGlobal('fetch', vi.fn(async (url: unknown, init?: RequestInit) => {
    const urlString = String(url);
    if (urlString.startsWith('http://127.0.0.1')) return passthroughFetch(urlString, init);
    return {
      ok: true,
      arrayBuffer: async () => bytes.buffer,
    };
  }));
  const { server, port } = await startServer();
  try {
    const response = await fetch(`http://127.0.0.1:${port}/geo/streetview/photo?lat=-5.5&lng=-47.4&width=320&height=280`);
    expect(response.status).toBe(200);
    expect(response.headers.get('content-type')).toContain('image/jpeg');
    expect((await response.arrayBuffer()).byteLength).toBe(3);
  } finally {
    await stopServer(server);
  }
});
