import { describe, expect, it, vi } from 'vitest';

vi.mock('./mapbox', () => ({ mapboxRoute: vi.fn() }));
vi.mock('./osm', () => ({ osmRoute: vi.fn() }));

import { mapboxRoute } from './mapbox';
import { osmRoute } from './osm';
import { quoteRide } from './rideQuote';

describe('quoteRide', () => {
  it('uses route distance and duration when Mapbox returns a route', async () => {
    vi.mocked(mapboxRoute).mockResolvedValueOnce({ encoded: 'route', distanceM: 4200, durationS: 720 });

    const quote = await quoteRide({
      originLat: -5.53, originLng: -47.47,
      destLat: -5.55, destLng: -47.45,
      category: 'carro',
    });

    expect(quote).toMatchObject({ distanceM: 4200, durationS: 720, source: 'mapbox' });
    expect(quote.baseFare).toBeGreaterThan(8);
  });

  it('falls back to OSRM when Mapbox is unavailable', async () => {
    vi.mocked(mapboxRoute).mockResolvedValueOnce(null);
    vi.mocked(osmRoute).mockResolvedValueOnce({ encoded: 'route', distanceM: 1000, durationS: 180 });

    await expect(quoteRide({
      originLat: -5.53, originLng: -47.47,
      destLat: -5.54, destLng: -47.46,
      category: 'moto',
    })).resolves.toMatchObject({ distanceM: 1000, durationS: 180, source: 'osrm' });
  });
});
