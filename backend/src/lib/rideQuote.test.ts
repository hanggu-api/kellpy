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

    expect(quote).toMatchObject({
      distanceM: 4200,
      durationS: 720,
      routePolyline: 'route',
      source: 'mapbox',
    });
    expect(quote.baseFare).toBeGreaterThan(8);
  });

  it('falls back to OSRM when Mapbox is unavailable', async () => {
    vi.mocked(mapboxRoute).mockResolvedValueOnce(null);
    vi.mocked(osmRoute).mockResolvedValueOnce({ encoded: 'route', distanceM: 1000, durationS: 180 });

    await expect(quoteRide({
      originLat: -5.53, originLng: -47.47,
      destLat: -5.54, destLng: -47.46,
      category: 'moto',
    })).resolves.toMatchObject({
      distanceM: 1000,
      durationS: 180,
      routePolyline: 'route',
      source: 'osrm',
    });
  });

  it('falls back to OSRM when Mapbox returns an implausibly long route', async () => {
    vi.mocked(mapboxRoute).mockResolvedValueOnce({ encoded: 'bad-route', distanceM: 3_000_000, durationS: 720 });
    vi.mocked(osmRoute).mockResolvedValueOnce({ encoded: 'local-route', distanceM: 4200, durationS: 720 });

    await expect(quoteRide({
      originLat: -5.53, originLng: -47.47,
      destLat: -5.55, destLng: -47.45,
      category: 'carro',
    })).resolves.toMatchObject({ distanceM: 4200, durationS: 720, source: 'osrm' });
  });

  it('uses direct distance when both route providers return implausible distances', async () => {
    vi.mocked(mapboxRoute).mockResolvedValueOnce({ encoded: 'bad-route', distanceM: 3_000_000, durationS: 720 });
    vi.mocked(osmRoute).mockResolvedValueOnce({ encoded: 'bad-route', distanceM: 2_000_000, durationS: 720 });

    const quote = await quoteRide({
      originLat: -5.5266, originLng: -47.4777,
      destLat: -5.5296, destLng: -47.4757,
      category: 'carro',
    });

    expect(quote.source).toBe('straight_line');
    expect(quote.distanceM).toBeGreaterThan(300);
    expect(quote.distanceM).toBeLessThan(500);
    expect(quote.routePolyline).toBeNull();
  });
});
