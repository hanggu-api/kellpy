import { afterEach, expect, it, vi } from 'vitest';
import worker, { type WorkerEnvironment } from '../../../cloudflare/store-autocomplete/src/index';

const environment: WorkerEnvironment = {
  DB: createMenuDatabase([], []),
  MENU_IMAGES: { get: async () => null } as unknown as R2Bucket,
  PRIMARY_API: { fetch: async () => new Response('{}') } as unknown as Fetcher,
  ALLOWED_ORIGINS: 'https://app.example.test',
};

function createMenuDatabase(
  catalogs: Record<string, unknown>[],
  chunks: Record<string, unknown>[],
  importedPlaces: Record<string, unknown>[] = [],
  menuImages: Record<string, unknown>[] = [],
): D1Database {
  return {
    prepare(sql: string) {
      const all = async () => ({
        results: sql.includes('ImportedPlace')
          ? importedPlaces
          : sql.includes('PlaceMenuCatalogImage')
            ? menuImages
          : sql.includes('PlaceMenuCatalogChunk')
            ? chunks
            : catalogs,
      });
      const first = async () =>
        sql.includes('ImportedPlace') ? importedPlaces[0] ?? null : null;
      return {
        all,
        first,
        bind() {
          return { all, first };
        },
      };
    },
  } as unknown as D1Database;
}

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

it('serve cardápio cadastrado no D1 sem encaminhar a chamada', async () => {
  const fetchMock = vi.fn();
  vi.stubGlobal('fetch', fetchMock);
  const imageVariants = {
    thumb: 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/vitta_creme_thumb.webp',
    small: 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/vitta_creme_small.webp',
    medium: 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/vitta_creme_medium.webp',
    large: 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/vitta_creme_large.webp',
    thumb_2x: 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/vitta_creme_thumb_2x.webp',
    small_2x: 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/vitta_creme_small_2x.webp',
    medium_2x: 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/vitta_creme_medium_2x.webp',
    large_2x: 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/vitta_creme_large_2x.webp',
  };
  const db = createMenuDatabase(
    [{
      placeKey: 'catalog:place:store-1',
      name: 'Vitta Farma Popular',
      lat: -5.5095,
      lng: -47.456,
      source: 'ifood',
      sourceLabel: 'Catálogo local',
    }],
    [{
      chunkIndex: 0,
      payload: JSON.stringify({
        categories: [{
          name: 'Cuidados',
          items: [{
            name: 'Creme',
            description: 'Hidratante',
            price: 'R$ 15,00',
            priceOriginal: null,
            imageFile: 'vitta_creme.jpg',
          }],
        }],
      }),
    }],
    [],
    [{
      imageFile: 'vitta_creme.jpg',
      imageUrl: imageVariants.medium,
      imageVariants: JSON.stringify(imageVariants),
    }],
  );
  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/menu?placeId=catalog%3Aplace%3Astore-1',
      { headers: { Authorization: 'Bearer test-token' } },
    ),
    { ...environment, DB: db },
  );

  expect(response.status).toBe(200);
  await expect(response.json()).resolves.toMatchObject({
    placeKey: 'catalog:place:store-1',
    name: 'Vitta Farma Popular',
    source: 'ifood',
    sourceLabel: 'Catálogo local',
    itemCount: 1,
    categories: [{
      name: 'Cuidados',
      items: [{
        productKey: '0:0',
        name: 'Creme',
        price: 'R$ 15,00',
        priceCents: 1500,
        imageUrl: imageVariants.medium,
        imageVariants,
        optionGroups: [],
      }],
    }],
  });
  expect(fetchMock).not.toHaveBeenCalled();
});

it('retorna placeholder para imagem sem mapeamento R2 no D1', async () => {
  const warning = vi.spyOn(console, 'warn').mockImplementation(() => {});
  const db = createMenuDatabase(
    [{
      placeKey: 'catalog:place:store-1',
      name: 'Vitta Farma Popular',
      lat: -5.5095,
      lng: -47.456,
      source: 'ifood',
      sourceLabel: 'Catálogo local',
    }],
    [{
      chunkIndex: 0,
      payload: JSON.stringify({
        categories: [{
          name: 'Cuidados',
          items: [{
            name: 'Creme',
            price: 'R$ 15,00',
            imageFile: 'sem-imagem.jpg',
          }],
        }],
      }),
    }],
  );
  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/menu?placeId=catalog%3Aplace%3Astore-1',
      { headers: { Authorization: 'Bearer test-token' } },
    ),
    { ...environment, DB: db },
  );

  expect(response.status).toBe(200);
  await expect(response.json()).resolves.toMatchObject({
    categories: [{
      items: [{
        imageUrl: null,
        imageVariants: null,
      }],
    }],
  });
  expect(warning).toHaveBeenCalledWith(
    'Imagens do catálogo sem URLs R2 no D1',
    expect.objectContaining({ count: 1, imageFiles: ['sem-imagem.jpg'] }),
  );
});

it('encaminha perfil autenticado para a Worker principal do Cloudflare', async () => {
  let upstreamUrl: URL | undefined;
  let upstreamAuthorization: string | null = null;
  const fetchMock = vi.fn(async (input: URL | Request, init?: RequestInit) => {
    upstreamUrl = new URL(input instanceof Request ? input.url : input);
    upstreamAuthorization = new Headers(init?.headers).get('Authorization');
    return new Response(JSON.stringify({
      placeId: 'store-1',
      name: 'Vitta Farma Popular',
      source: 'local',
    }), { status: 200, headers: { 'content-type': 'application/json' } });
  });
  vi.stubGlobal('fetch', fetchMock);

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/profile?placeId=catalog%3Aplace%3Astore-1&name=Vitta%20Farma%20Popular&lat=-5.5095&lng=-47.456',
      { headers: { Authorization: 'Bearer valid-token' } },
    ),
    {
      ...environment,
      PRIMARY_API: { fetch: fetchMock } as unknown as Fetcher,
    },
  );

  expect(response.status).toBe(200);
  await expect(response.json()).resolves.toMatchObject({
    placeId: 'store-1',
    name: 'Vitta Farma Popular',
    source: 'local',
  });
  expect(upstreamUrl?.origin).toBe('https://primary-api.internal');
  expect(upstreamUrl?.pathname).toBe('/api/v1/geo/places/profile');
  expect(upstreamUrl?.searchParams.get('placeId')).toBe('catalog:place:store-1');
  expect(upstreamAuthorization).toBe('Bearer valid-token');
  expect(fetchMock).toHaveBeenCalledTimes(1);
});

it('encaminha detalhes de lugar para a Worker principal do Cloudflare', async () => {
  let upstreamUrl: URL | undefined;
  const fetchMock = vi.fn(async (input: URL | Request) => {
    upstreamUrl = new URL(input instanceof Request ? input.url : input);
    return new Response('{"placeId":"place-1"}', {
      status: 200,
      headers: { 'content-type': 'application/json' },
    });
  });

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/details?placeId=place-1&sessionToken=session-1',
      { headers: { Authorization: 'Bearer test-token' } },
    ),
    {
      ...environment,
      PRIMARY_API: { fetch: fetchMock } as unknown as Fetcher,
    },
  );

  expect(response.status).toBe(200);
  expect(upstreamUrl?.origin).toBe('https://primary-api.internal');
  expect(upstreamUrl?.pathname).toBe('/api/v1/geo/places/details');
  expect(upstreamUrl?.searchParams.get('placeId')).toBe('place-1');
  expect(upstreamUrl?.searchParams.get('sessionToken')).toBe('session-1');
  expect(fetchMock).toHaveBeenCalledTimes(1);
});

it('encontra cardápio por nome e proximidade quando a chave não é do catálogo', async () => {
  const db = createMenuDatabase(
    [{
      placeKey: 'catalog:place:store-1',
      name: 'VITTA FARMA POPULAR - FARMÁCIA 24HS',
      lat: -5.5095,
      lng: -47.456,
      source: 'ifood',
      sourceLabel: 'Catálogo local',
    }],
    [{
      chunkIndex: 0,
      payload: JSON.stringify({
        categories: [{
          name: 'Medicamentos',
          items: [{ name: 'Produto teste', price: 'R$ 10,00' }],
        }],
      }),
    }],
  );
  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/menu?placeId=google-store&name=Vitta%20Farma%20Popular&lat=-5.5094&lng=-47.456',
      { headers: { Authorization: 'Bearer test-token' } },
    ),
    { ...environment, DB: db },
  );

  expect(response.status).toBe(200);
  await expect(response.json()).resolves.toMatchObject({
    placeKey: 'catalog:place:store-1',
    itemCount: 1,
  });
});

it('retorna o lugar local do D1 quando a Worker principal falha', async () => {
  const fetchMock = vi.fn(async () => new Response('upstream unavailable', {
    status: 502,
  }));
  const db = createMenuDatabase([], [], [{
    id: 'smille-foods',
    name: 'Restaurante Smille Foods',
    address: 'Av. Pedro Neiva de Santana, Imperatriz - MA',
    category: 'restaurant',
    lat: -5.5102284,
    lng: -47.4563793,
    phone: null,
    website: null,
    openNow: 1,
  }]);

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/autocomplete?input=smille&lat=-5.5102284&lng=-47.4563793',
      { headers: { Authorization: 'Bearer test-token' } },
    ),
    {
      ...environment,
      DB: db,
      PRIMARY_API: { fetch: fetchMock } as unknown as Fetcher,
    },
  );

  expect(response.status).toBe(200);
  await expect(response.json()).resolves.toMatchObject({
    predictions: [expect.objectContaining({
      place_id: 'catalog:place:smille-foods',
      structured_formatting: expect.objectContaining({
        main_text: 'Restaurante Smille Foods',
      }),
    })],
    provider: 'catalog',
    nlp: { source: 'catalog' },
  });
  expect(fetchMock).toHaveBeenCalledTimes(1);
});

it('encaminha autocomplete para a Worker principal com parâmetros permitidos', async () => {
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
  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/autocomplete?input=loja&lat=-5.52&lng=-47.47&placeOffset=10&kind=address&admin=ignored',
      {
        headers: {
          Authorization: 'Bearer passenger-token',
          Origin: 'https://app.example.test',
          Cookie: 'must-not-forward',
        },
      },
    ),
    {
      ...environment,
      PRIMARY_API: { fetch: fetchMock } as unknown as Fetcher,
    },
  );

  expect(response.status).toBe(200);
  expect(upstreamUrl?.origin).toBe('https://primary-api.internal');
  expect(upstreamUrl?.pathname).toBe('/api/v1/geo/places/autocomplete');
  expect(upstreamUrl?.searchParams.get('input')).toBe('loja');
  expect(upstreamUrl?.searchParams.get('placeOffset')).toBe('10');
  expect(upstreamUrl?.searchParams.get('kind')).toBe('address');
  expect(upstreamUrl?.searchParams.has('admin')).toBe(false);
  expect(upstreamHeaders?.get('Authorization')).toBe('Bearer passenger-token');
  expect(upstreamHeaders?.has('X-Autocomplete-Worker-Secret')).toBe(false);
  expect(response.headers.get('Cache-Control')).toBe('no-store');
  expect(response.headers.get('Access-Control-Allow-Origin')).toBe(
    'https://app.example.test',
  );
  expect(fetchMock).toHaveBeenCalledTimes(1);
});

it('rejeita tipos de autocomplete não permitidos', async () => {
  const fetchMock = vi.fn();
  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/autocomplete?input=Rua&kind=place',
      { headers: { Authorization: 'Bearer test-token' } },
    ),
    {
      ...environment,
      PRIMARY_API: { fetch: fetchMock } as unknown as Fetcher,
    },
  );

  expect(response.status).toBe(400);
  expect(fetchMock).not.toHaveBeenCalled();
});

it('não consulta uma API externa quando a Worker principal retorna 404', async () => {
  const requests: Array<{ url: URL; headers: Headers }> = [];
  const fetchMock = vi.fn(async (input: URL | Request, init?: RequestInit) => {
    requests.push({
      url: new URL(input instanceof Request ? input.url : input),
      headers: new Headers(init?.headers),
    });
    return new Response('{"error":"Rota não encontrada"}', { status: 404 });
  });

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/autocomplete?input=farmacia&lat=-4.95&lng=-47.48&placeOffset=10',
      { headers: { Authorization: 'Bearer test-jwt' } },
    ),
    {
      ...environment,
      PRIMARY_API: { fetch: fetchMock } as unknown as Fetcher,
    },
  );

  expect(response.status).toBe(404);
  expect(requests).toHaveLength(1);
  expect(requests[0].url.origin).toBe('https://primary-api.internal');
  expect(requests[0].url.pathname).toBe('/api/v1/geo/places/autocomplete');
  expect(requests[0].url.searchParams.get('input')).toBe('farmacia');
  expect(requests[0].url.searchParams.get('placeOffset')).toBe('10');
  expect(requests[0].headers.get('Authorization')).toBe('Bearer test-jwt');
  expect(requests[0].headers.has('X-Autocomplete-Worker-Secret')).toBe(false);
});

it('rejeita chamadas sem JWT antes de acessar a Worker principal', async () => {
  const fetchMock = vi.fn();

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/autocomplete?input=loja',
    ),
    {
      ...environment,
      PRIMARY_API: { fetch: fetchMock } as unknown as Fetcher,
    },
  );

  expect(response.status).toBe(401);
  expect(fetchMock).not.toHaveBeenCalled();
});

it('rejeita origens Web que não estão permitidas antes de acessar a Worker principal', async () => {
  const fetchMock = vi.fn();

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/autocomplete?input=loja',
      { headers: { Origin: 'https://attacker.example' } },
    ),
    {
      ...environment,
      PRIMARY_API: { fetch: fetchMock } as unknown as Fetcher,
    },
  );

  expect(response.status).toBe(403);
  expect(fetchMock).not.toHaveBeenCalled();
});

it('responde catálogo vazio sem encaminhar a chamada ao Worker primário', async () => {
  const fetchMock = vi.fn();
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
  await expect(response.json()).resolves.toMatchObject({
    placeKey: null,
    categories: [],
    itemCount: 0,
  });
  expect(fetchMock).not.toHaveBeenCalled();
  expect(response.headers.get('Cache-Control')).toBe('no-store');
});

it('serve fotos públicas do cardápio sem autenticação pelo binding estático', async () => {
  let assetKey: string | undefined;
  const assetGet = vi.fn(async (key: string) => {
    assetKey = key;
    return {
      body: new Response('image-bytes').body,
      httpMetadata: { contentType: 'image/jpeg' },
      httpEtag: '"menu-image-v1"',
      size: 11,
    } as R2ObjectBody;
  });

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/geo/places/menu/photo/menu-photo.jpg',
    ),
    {
      ...environment,
      MENU_IMAGES: {
        get: assetGet,
      } as unknown as R2Bucket,
    },
  );

  expect(response.status).toBe(200);
  expect(assetKey).toBe('menu-images/menu-photo.jpg');
  expect(response.headers.get('Cache-Control')).toBe(
    'public, max-age=604800',
  );
  expect(response.headers.get('ETag')).toBe('"menu-image-v1"');
  expect(assetGet).toHaveBeenCalledTimes(1);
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
  const primaryApiFetch = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
    upstreamUrl = new URL(input instanceof Request ? input.url : input.toString());
    upstreamHeaders = new Headers(init?.headers);
    return new Response('{"pharmacies":[]}', {
      status: 200,
      headers: { 'content-type': 'application/json' },
    });
  });
  const testEnvironment = {
    ...environment,
    PRIMARY_API: { fetch: primaryApiFetch } as unknown as Fetcher,
  };

  const response = await worker.fetch(
    new Request(
      'https://autocomplete.example/api/v1/pharmacies/medicines/med-1/nearby?lat=-5.52&lng=-47.47&radiusKm=30&admin=ignored',
      { headers: { Authorization: 'Bearer access-token' } },
    ),
    testEnvironment,
  );

  expect(response.status).toBe(200);
  expect(primaryApiFetch).toHaveBeenCalledOnce();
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
