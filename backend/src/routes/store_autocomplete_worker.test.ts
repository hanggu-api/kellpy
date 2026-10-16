import { afterEach, expect, it, vi } from 'vitest';
import worker, { type WorkerEnvironment } from '../../../cloudflare/store-autocomplete/src/index';

const environment: WorkerEnvironment = {
  VPS_API_BASE_URL: 'https://api.example.test/api/v1',
  VPS_AUTOCOMPLETE_API_URL:
    'https://api.example.test/api/v1/geo/internal/places/autocomplete',
  VPS_AUTOCOMPLETE_SECRET: 'worker-secret',
  ALLOWED_ORIGINS: 'https://app.example.test',
};

afterEach(() => {
  vi.unstubAllGlobals();
});

it('encaminha somente a rota e os parâmetros permitidos para a API da VPS', async () => {
  let upstreamUrl: URL | undefined;
  let upstreamHeaders: Headers | undefined;
  const fetchMock = vi.fn(async (input: URL | Request, init?: RequestInit) => {
    upstreamUrl = new URL(input instanceof Request ? input.url : input);
    upstreamHeaders = new Headers(init?.headers);
    return new Response(JSON.stringify({ predictions: [] }), {
      status: 200,
      headers: { 'content-type': 'application/json' },
    });
  });
  vi.stubGlobal('fetch', fetchMock);

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/autocomplete?input=loja&lat=-5.52&lng=-47.47&placeOffset=10&admin=ignored',
      {
        headers: {
          Authorization: 'Bearer passenger-token',
          Origin: 'https://app.example.test',
          Cookie: 'must-not-forward',
        },
      },
    ),
    environment,
  );

  expect(response.status).toBe(200);
  expect(upstreamUrl?.pathname).toBe(
    '/api/v1/geo/internal/places/autocomplete',
  );
  expect(upstreamUrl?.searchParams.get('input')).toBe('loja');
  expect(upstreamUrl?.searchParams.get('placeOffset')).toBe('10');
  expect(upstreamUrl?.searchParams.has('admin')).toBe(false);
  expect(upstreamHeaders?.get('Authorization')).toBe('Bearer passenger-token');
  expect(upstreamHeaders?.get('X-Autocomplete-Worker-Secret')).toBe(
    'worker-secret',
  );
  expect(upstreamHeaders?.has('Cookie')).toBe(false);
  expect(response.headers.get('Cache-Control')).toBe('no-store');
  expect(response.headers.get('Access-Control-Allow-Origin')).toBe(
    'https://app.example.test',
  );
});

it('rejeita chamadas sem JWT antes de acessar a API da VPS', async () => {
  const fetchMock = vi.fn();
  vi.stubGlobal('fetch', fetchMock);

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/autocomplete?input=loja',
    ),
    environment,
  );

  expect(response.status).toBe(401);
  expect(fetchMock).not.toHaveBeenCalled();
});

it('rejeita origens Web que não estão permitidas', async () => {
  const fetchMock = vi.fn();
  vi.stubGlobal('fetch', fetchMock);

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/autocomplete?input=loja',
      { headers: { Origin: 'https://attacker.example' } },
    ),
    environment,
  );

  expect(response.status).toBe(403);
  expect(fetchMock).not.toHaveBeenCalled();
});

it('encaminha cardápio autenticado sem repassar headers privados nem cacheá-lo', async () => {
  let upstreamUrl: URL | undefined;
  let upstreamHeaders: Headers | undefined;
  const fetchMock = vi.fn(async (input: URL | Request, init?: RequestInit) => {
    upstreamUrl = new URL(input instanceof Request ? input.url : input);
    upstreamHeaders = new Headers(init?.headers);
    return new Response(JSON.stringify({ categories: [] }), {
      status: 200,
      headers: {
        'content-type': 'application/json',
        'cache-control': 'private, max-age=300',
      },
    });
  });
  vi.stubGlobal('fetch', fetchMock);

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/menu?placeId=store%3A1&name=Loja&lat=-5.52&lng=-47.47&admin=ignored',
      {
        headers: {
          Authorization: 'Bearer access-token',
          Cookie: 'must-not-forward',
        },
      },
    ),
    environment,
  );

  expect(response.status).toBe(200);
  expect(upstreamUrl?.pathname).toBe('/api/v1/geo/places/menu');
  expect(upstreamUrl?.searchParams.get('placeId')).toBe('store:1');
  expect(upstreamUrl?.searchParams.get('admin')).toBeNull();
  expect(upstreamHeaders?.get('Authorization')).toBe('Bearer access-token');
  expect(upstreamHeaders?.has('Cookie')).toBe(false);
  expect(response.headers.get('Cache-Control')).toBe('no-store');
});

it('encaminha fotos públicas do cardápio sem autenticação e mantém cache seguro', async () => {
  let upstreamUrl: URL | undefined;
  const fetchMock = vi.fn(async (input: URL | Request) => {
    upstreamUrl = new URL(input instanceof Request ? input.url : input);
    return new Response('image-bytes', {
      status: 200,
      headers: {
        'content-type': 'image/jpeg',
        'cache-control': 'public, max-age=604800',
        etag: '"menu-image-v1"',
      },
    });
  });
  vi.stubGlobal('fetch', fetchMock);

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/menu/photo/menu-photo.jpg',
    ),
    environment,
  );

  expect(response.status).toBe(200);
  expect(upstreamUrl?.pathname).toBe(
    '/api/v1/geo/places/menu/photo/menu-photo.jpg',
  );
  expect(response.headers.get('Cache-Control')).toBe(
    'public, max-age=604800',
  );
  expect(response.headers.get('ETag')).toBe('"menu-image-v1"');
});

it('valida parâmetros de conteúdo e bloqueia traversal em fotos', async () => {
  const fetchMock = vi.fn();
  vi.stubGlobal('fetch', fetchMock);

  const invalidMenu = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/menu?placeId=store%3A1&lat=91&lng=0',
      { headers: { Authorization: 'Bearer access-token' } },
    ),
    environment,
  );
  const unsafePhoto = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/menu/photo/..%2F..%2Fsecret',
    ),
    environment,
  );

  expect(invalidMenu.status).toBe(400);
  expect(unsafePhoto.status).toBe(404);
  expect(fetchMock).not.toHaveBeenCalled();
});

it('encaminha consultas de catálogo de farmácia com filtros permitidos', async () => {
  let upstreamUrl: URL | undefined;
  let upstreamHeaders: Headers | undefined;
  const fetchMock = vi.fn(async (input: URL | Request, init?: RequestInit) => {
    upstreamUrl = new URL(input instanceof Request ? input.url : input);
    upstreamHeaders = new Headers(init?.headers);
    return new Response('{"pharmacies":[]}', {
      status: 200,
      headers: { 'content-type': 'application/json' },
    });
  });
  vi.stubGlobal('fetch', fetchMock);

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/pharmacies/medicines/med-1/nearby?lat=-5.52&lng=-47.47&radiusKm=30&admin=ignored',
      { headers: { Authorization: 'Bearer access-token' } },
    ),
    environment,
  );

  expect(response.status).toBe(200);
  expect(upstreamUrl?.pathname).toBe(
    '/api/v1/pharmacies/medicines/med-1/nearby',
  );
  expect(upstreamUrl?.searchParams.get('radiusKm')).toBe('30');
  expect(upstreamUrl?.searchParams.has('admin')).toBe(false);
  expect(upstreamHeaders?.get('Authorization')).toBe('Bearer access-token');
  expect(response.headers.get('Cache-Control')).toBe('no-store');
});

it('responde preflight para origem autorizada sem acessar a API', async () => {
  const fetchMock = vi.fn();
  vi.stubGlobal('fetch', fetchMock);

  const response = await worker.fetch(
    new Request('https://autocomplete.example/api/v1/geo/places/menu', {
      method: 'OPTIONS',
      headers: { Origin: 'https://app.example.test' },
    }),
    environment,
  );

  expect(response.status).toBe(204);
  expect(response.headers.get('Access-Control-Allow-Origin')).toBe(
    'https://app.example.test',
  );
  expect(response.headers.get('Access-Control-Allow-Methods')).toBe(
    'GET, OPTIONS',
  );
  expect(fetchMock).not.toHaveBeenCalled();
});
