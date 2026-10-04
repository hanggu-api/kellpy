import { calculateFare, calculateFareForDistance } from './fare';
import { haversineKm } from './geo';
import { mapboxRoute } from './mapbox';
import { osmRoute } from './osm';

export type RideQuote = {
  distanceM: number;
  durationS: number;
  routePolyline: string | null;
  baseFare: number;
  source: 'mapbox' | 'osrm' | 'straight_line';
};

function isPlausibleRoute(
  route: { distanceM: number; durationS: number } | null,
  maxDistanceKm: number,
): route is { distanceM: number; durationS: number } {
  return route != null &&
    Number.isFinite(route.distanceM) &&
    Number.isFinite(route.durationS) &&
    route.distanceM > 0 &&
    route.durationS > 0 &&
    route.distanceM / 1000 <= maxDistanceKm;
}

export async function quoteRide(input: {
  originLat: number;
  originLng: number;
  destLat: number;
  destLng: number;
  category: string;
}): Promise<RideQuote> {
  const directDistanceKm = haversineKm(
    { lat: input.originLat, lng: input.originLng },
    { lat: input.destLat, lng: input.destLng },
  );
  const maxPlausibleDistanceKm = Math.max(directDistanceKm * 8, directDistanceKm + 5);
  const mapbox = await mapboxRoute(input.originLat, input.originLng, input.destLat, input.destLng);
  let route = mapbox;
  let source: 'mapbox' | 'osrm' = 'mapbox';
  if (!isPlausibleRoute(route, maxPlausibleDistanceKm)) {
    route = await osmRoute(input.originLat, input.originLng, input.destLat, input.destLng);
    source = 'osrm';
  }
  if (isPlausibleRoute(route, maxPlausibleDistanceKm)) {
    const fare = calculateFareForDistance(route.distanceM / 1000, input.category);
    return {
      distanceM: Math.round(route.distanceM),
      durationS: Math.round(route.durationS),
      routePolyline: route.encoded,
      baseFare: fare.fare,
      source,
    };
  }
  const fare = calculateFare(
    { lat: input.originLat, lng: input.originLng },
    { lat: input.destLat, lng: input.destLng },
    input.category,
  );
  return {
    distanceM: Math.round(fare.distanceKm * 1000),
    durationS: 0,
    routePolyline: null,
    baseFare: fare.fare,
    source: 'straight_line',
  };
}
