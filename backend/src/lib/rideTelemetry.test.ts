import { describe, expect, it } from 'vitest';
import {
  decodePolylineCoordinates,
  distanceBetweenCoordinatesMeters,
  distanceToPolylineMeters,
  secondsBetween,
} from './rideTelemetry';

const knownRoute = '_p~iF~ps|U_ulLnnqC_mqNvxq`@';

describe('ride telemetry helpers', () => {
  it('decodes a route polyline into coordinates and rejects malformed input', () => {
    expect(decodePolylineCoordinates(knownRoute)).toEqual([
      { lat: 38.5, lng: -120.2 },
      { lat: 40.7, lng: -120.95 },
      { lat: 43.252, lng: -126.453 },
    ]);
    expect(decodePolylineCoordinates('!')).toBeNull();
  });

  it('measures GPS distance to an encoded route', () => {
    expect(distanceToPolylineMeters({ lat: 38.5, lng: -120.2 }, knownRoute)).toBeLessThan(1);
    expect(distanceToPolylineMeters({ lat: 38.5, lng: -120.19 }, knownRoute)).toBeGreaterThan(100);
    expect(distanceToPolylineMeters({ lat: 0, lng: 0 }, '?')).toBeNull();
  });

  it('calculates distance between consecutive GPS samples', () => {
    expect(distanceBetweenCoordinatesMeters({ lat: 0, lng: 0 }, { lat: 0, lng: 0 })).toBe(0);
    expect(distanceBetweenCoordinatesMeters({ lat: 0, lng: 0 }, { lat: 0, lng: 0.001 })).toBeGreaterThan(100);
  });

  it('returns elapsed seconds only for valid chronological timestamps', () => {
    expect(secondsBetween('2026-10-03T12:00:00Z', '2026-10-03T12:01:15Z')).toBe(75);
    expect(secondsBetween('2026-10-03T12:01:15Z', '2026-10-03T12:00:00Z')).toBeNull();
  });
});
