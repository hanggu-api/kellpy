import { afterEach, expect, it, vi } from 'vitest';

afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});

it('returns normalized address and editable components from Mapbox reverse geocoding', async () => {
  vi.stubEnv('MAPBOX_ACCESS_TOKEN', 'pk.test-mapbox');
  vi.resetModules();
  const { mapboxConfigured, mapboxReverseDetails } = await import('./mapbox');
  expect(mapboxConfigured()).toBe(true);
  const fetchMock = vi.fn(async () =>
    new Response(
      JSON.stringify({
        features: [
          {
            place_name:
              'Avenida Bernardo Sayão, 245, Centro, Imperatriz, Maranhão 65900-000, Brasil',
            text: 'Avenida Bernardo Sayão',
            address: '245',
            place_type: ['address'],
            context: [
              { id: 'neighborhood.1', text: 'Centro' },
              { id: 'place.1', text: 'Imperatriz' },
              {
                id: 'region.1',
                text: 'Maranhão',
                short_code: 'BR-MA',
              },
              { id: 'postcode.1', text: '65900-000' },
              { id: 'country.1', text: 'Brasil', short_code: 'br' },
            ],
          },
        ],
      }),
      { status: 200 },
    ),
  );
  vi.stubGlobal(
    'fetch',
    fetchMock,
  );

  const result = await mapboxReverseDetails(-5.53, -47.47);
  expect(fetchMock).toHaveBeenCalledOnce();
  expect(result).toEqual({
    address: 'Avenida Bernardo Sayão, 245',
    components: {
      street: 'Avenida Bernardo Sayão',
      number: '245',
      city: 'Imperatriz',
      state: 'MA',
      postalCode: '65900000',
    },
  });
});

it('leaves house number and postcode empty when Mapbox cannot identify them', async () => {
  vi.stubEnv('MAPBOX_ACCESS_TOKEN', 'pk.test-mapbox');
  vi.resetModules();
  const { mapboxConfigured, mapboxReverseDetails } = await import('./mapbox');
  expect(mapboxConfigured()).toBe(true);
  vi.stubGlobal(
    'fetch',
    vi.fn(async () =>
      new Response(
        JSON.stringify({
          features: [
            {
              place_name: 'Rua de Teste, Imperatriz - MA, Brasil',
              text: 'Rua de Teste',
              place_type: ['address'],
              context: [
                { id: 'place.1', text: 'Imperatriz' },
                { id: 'region.1', text: 'Maranhão', short_code: 'BR-MA' },
              ],
            },
          ],
        }),
        { status: 200 },
      ),
    ),
  );

  await expect(mapboxReverseDetails(-5.53, -47.47)).resolves.toMatchObject({
    components: {
      street: 'Rua de Teste',
      number: null,
      city: 'Imperatriz',
      state: 'MA',
      postalCode: null,
    },
  });
});
