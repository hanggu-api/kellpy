const EARTH_RADIUS_M = 6_371_000;

type Coordinate = { lat: number; lng: number };

export function decodePolylineCoordinates(encoded: string): Coordinate[] | null {
  const coordinates: Coordinate[] = [];
  let index = 0;
  let latitude = 0;
  let longitude = 0;

  const readDelta = (): number | null => {
    let result = 0;
    let shift = 0;
    let byte: number;
    do {
      if (index >= encoded.length) return null;
      byte = encoded.charCodeAt(index++) - 63;
      if (byte < 0 || byte > 63 || shift > 30) return null;
      result |= (byte & 0x1f) << shift;
      shift += 5;
    } while (byte >= 0x20);
    return (result & 1) ? ~(result >> 1) : result >> 1;
  };

  while (index < encoded.length) {
    const latitudeDelta = readDelta();
    const longitudeDelta = readDelta();
    if (latitudeDelta == null || longitudeDelta == null) return null;
    latitude += latitudeDelta;
    longitude += longitudeDelta;
    coordinates.push({ lat: latitude / 1e5, lng: longitude / 1e5 });
  }

  return coordinates.length >= 2 ? coordinates : null;
}

export function distanceToPolylineMeters(point: Coordinate, encodedPolyline: string): number | null {
  const route = decodePolylineCoordinates(encodedPolyline);
  if (!route) return null;

  const referenceLatitude = point.lat * Math.PI / 180;
  const metersPerLongitude = EARTH_RADIUS_M * Math.cos(referenceLatitude) * Math.PI / 180;
  const metersPerLatitude = EARTH_RADIUS_M * Math.PI / 180;
  const px = point.lng * metersPerLongitude;
  const py = point.lat * metersPerLatitude;
  let minimumDistance = Number.POSITIVE_INFINITY;

  for (let index = 1; index < route.length; index += 1) {
    const previous = route[index - 1]!;
    const current = route[index]!;
    const ax = previous.lng * metersPerLongitude;
    const ay = previous.lat * metersPerLatitude;
    const bx = current.lng * metersPerLongitude;
    const by = current.lat * metersPerLatitude;
    const dx = bx - ax;
    const dy = by - ay;
    const lengthSquared = dx * dx + dy * dy;
    const projection = lengthSquared === 0
      ? 0
      : Math.max(0, Math.min(1, ((px - ax) * dx + (py - ay) * dy) / lengthSquared));
    minimumDistance = Math.min(minimumDistance, Math.hypot(px - (ax + projection * dx), py - (ay + projection * dy)));
  }

  return Number.isFinite(minimumDistance) ? minimumDistance : null;
}

export function distanceBetweenCoordinatesMeters(a: Coordinate, b: Coordinate): number {
  const lat1 = a.lat * Math.PI / 180;
  const lat2 = b.lat * Math.PI / 180;
  const deltaLat = lat2 - lat1;
  const deltaLng = (b.lng - a.lng) * Math.PI / 180;
  const h = Math.sin(deltaLat / 2) ** 2 +
    Math.cos(lat1) * Math.cos(lat2) * Math.sin(deltaLng / 2) ** 2;
  return 2 * EARTH_RADIUS_M * Math.asin(Math.sqrt(h));
}

export function secondsBetween(start: Date | string | null | undefined, end: Date | string | null | undefined): number | null {
  if (!start || !end) return null;
  const seconds = (new Date(end).getTime() - new Date(start).getTime()) / 1000;
  return Number.isFinite(seconds) && seconds >= 0 ? Math.round(seconds) : null;
}
