import { afterEach, expect, it, vi } from 'vitest';
import { searchBoxSuggest, searchBoxRetrieve, validSearchSession } from './mapbox_searchbox';

const session = '11111111-1111-4111-8111-111111111111';
afterEach(() => { vi.unstubAllGlobals(); vi.unstubAllEnvs(); });

it('suggest e retrieve usam a mesma sessão e resolvem longitude/latitude', async () => {
  vi.stubEnv('MAPBOX_ACCESS_TOKEN', 'pk.test');
  const request = vi.fn()
    .mockResolvedValueOnce(new Response(JSON.stringify({ suggestions: [{
      mapbox_id: 'test-id', name: 'Rua Teste', place_formatted: 'Imperatriz',
    }] })))
    .mockResolvedValueOnce(new Response(JSON.stringify({ features: [{
      geometry: { coordinates: [-47.47, -5.53] }, properties: { full_address: 'Rua Teste, Imperatriz' },
    }] })));
  vi.stubGlobal('fetch', request);
  const results = await searchBoxSuggest('Rua Teste', session, -5.53, -47.47);
  expect(results.predictions[0].meta).toEqual({ sessionToken: session });
  expect(results.predictions[0].source).toBe('mapbox_searchbox');
  const detail = await searchBoxRetrieve(results.predictions[0].place_id, session);
  // O endereco ja sai no padrao do projeto: via + numero, bairro e CEP —
  // cidade e estado sao omitidos por poluirem a leitura.
  expect(detail).toEqual({ lat: -5.53, lng: -47.47, address: 'Rua Teste', provider: 'mapbox_searchbox' });
  const urls = request.mock.calls.map((call) => call[0] as URL);
  expect(urls[0].pathname).toBe('/search/searchbox/v1/suggest');
  expect(urls[0].searchParams.get('limit')).toBe('10');
  expect(urls[0].searchParams.get('types')).toContain('poi');
  expect(results.predictions[0].place_id).toBe('mapbox:test-id');
  expect(urls[1].pathname).toBe('/search/searchbox/v1/retrieve/test-id');
  expect(urls.every(url => url.searchParams.get('session_token') === session)).toBe(true);
  expect(urls[0].searchParams.get('proximity')).toBe('-47.47,-5.53');
});

it('rejeita sessões inválidas e não inventa coordenadas ausentes', async () => {
  expect(validSearchSession(session)).toBe(true);
  expect(validSearchSession('invalid')).toBe(false);
  vi.stubEnv('MAPBOX_ACCESS_TOKEN', 'pk.test');
  vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response('{"features":[]}')));
  expect(await searchBoxRetrieve('test-id', session)).toBeNull();
});

it('propaga indisponibilidade sem expor token', async () => {
  vi.stubEnv('MAPBOX_ACCESS_TOKEN', 'pk.test');
  vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response('', { status: 429 })));
  await expect(searchBoxSuggest('Teste', session, -5.53, -47.47)).rejects.toThrow('Search Box HTTP 429');
});
