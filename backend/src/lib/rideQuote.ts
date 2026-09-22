import { calculateFare, calculateFareForDistance } from './fare';
import { mapboxRoute } from './mapbox';
import { osmRoute } from './osm';

export type RideQuote = {
  distanceM: number;
  durationS: number;
  baseFare: number;
  source: 'mapbox' | 'osrm' | 'straight_line';
};

export async function quoteRide(input: {
  originLat: number;
  originLng: number;
  destLat: number;
  destLng: number;
  category: string;
}): Promise<RideQuote> {
  const mapbox = await mapboxRoute(input.originLat, input.originLng, input.destLat, input.destLng);
  const route = mapbox ?? await osmRoute(input.originLat, input.originLng, input.destLat, input.destLng);
  if (route && route.distanceM > 0 && route.durationS > 0) {
    const fare = calculateFareForDistance(route.distanceM / 1000, input.category);
    return { distanceM: Math.round(route.distanceM), durationS: Math.round(route.durationS), baseFare: fare.fare, source: mapbox ? 'mapbox' : 'osrm' };
  }
  const fare = calculateFare(
    { lat: input.originLat, lng: input.originLng },
    { lat: input.destLat, lng: input.destLng },
    input.category,
  );
  return { distanceM: Math.round(fare.distanceKm * 1000), durationS: 0, baseFare: fare.fare, source: 'straight_line' };
}
