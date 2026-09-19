import { afterEach, describe, expect, it, vi } from 'vitest';
import { LocationClient } from '@aws-sdk/client-location';
import { amazonAutocomplete, amazonConfigured } from './amazon_location';

vi.mock('./geo', () => ({ haversineKm: () => 1 }));
vi.mock('./logger', () => ({ default: { warn: vi.fn() } }));
afterEach(() => { vi.restoreAllMocks(); vi.unstubAllEnvs(); });

describe('Amazon Location', () => {
  it('exige região e índice explícitos', () => {
    vi.stubEnv('AWS_REGION', 'us-east-1');
    vi.stubEnv('AMAZON_LOCATION_PLACE_INDEX', '');
    expect(amazonConfigured()).toBe(false);
  });

  it('preserva ID, número e coordenadas retornados pela Amazon', async () => {
    vi.stubEnv('AWS_REGION', 'us-east-1');
    vi.stubEnv('AMAZON_LOCATION_PLACE_INDEX', 'test-index');
    const send = vi.spyOn(LocationClient.prototype, 'send').mockResolvedValue({ Results: [{
      PlaceId: 'real-id', Distance: 0,
      Place: { Label: 'Avenida Bernardo Sayão, 245, Centro, Imperatriz',
        Street: 'Avenida Bernardo Sayão', AddressNumber: '245', Neighborhood: 'Centro',
        Municipality: 'Imperatriz', Region: 'MA', Geometry: { Point: [-47.47, -5.53] } },
    }] } as never);
    const results = await amazonAutocomplete('av bernado sayão 245', -5.53, -47.47);
    expect(results[0]).toMatchObject({ placeId: 'amazon:real-id', mainText: 'Avenida Bernardo Sayão, 245',
      distanceMeters: 0, lat: -5.53, lng: -47.47, types: ['street_address'] });
    expect((send.mock.calls[0][0] as { input: unknown }).input).toMatchObject({
      IndexName: 'test-index', Text: 'av bernado sayão 245', BiasPosition: [-47.47, -5.53],
    });
  });

  it('descarta lugares sem coordenadas e mantém fallback em falhas', async () => {
    vi.stubEnv('AWS_REGION', 'us-east-1');
    vi.stubEnv('AMAZON_LOCATION_PLACE_INDEX', 'test-index');
    const send = vi.spyOn(LocationClient.prototype, 'send').mockResolvedValue({ Results: [{ Place: { Label: 'Inválido' } }] } as never);
    expect(await amazonAutocomplete('teste')).toEqual([]);
    send.mockRejectedValueOnce(new Error('ExpiredToken'));
    expect(await amazonAutocomplete('teste')).toEqual([]);
  });
});
