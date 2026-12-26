export type RideCancellationPolicy = {
  version: number;
  movementThresholdM: number;
  movementFeeCents: number;
  movementFeePercent: number;
  passengerAbsenceRadiusM: number;
  stationaryWaitSeconds: number;
  movingWaitSeconds: number;
  passengerMovementThresholdM: number;
  driverArrivalRadiusM: number;
  gpsFreshnessSeconds: number;
  arrivalFeePercent: number;
  noShowFeePercent: number;
  platformFeeCents: number;
};

export type RideCancellationPolicyValues = Omit<RideCancellationPolicy, 'version'>;

export type RideCancellationPoint = { lat: number; lng: number };
type GeoJsonPosition = [number, number];
type GeoJsonPolygonCoordinates = GeoJsonPosition[][];

export type RideCancellationGeofence =
  | { type: 'Polygon'; coordinates: GeoJsonPolygonCoordinates }
  | { type: 'MultiPolygon'; coordinates: GeoJsonPolygonCoordinates[] };

export type RideCancellationPolicyScope = {
  id: string;
  priority: number;
  geofence: RideCancellationGeofence;
  policy: RideCancellationPolicy;
};

export const DEFAULT_RIDE_CANCELLATION_POLICY: RideCancellationPolicy = {
  version: 1,
  movementThresholdM: 500,
  movementFeeCents: 0,
  movementFeePercent: 50,
  passengerAbsenceRadiusM: 50,
  stationaryWaitSeconds: 180,
  movingWaitSeconds: 300,
  passengerMovementThresholdM: 10,
  driverArrivalRadiusM: 300,
  gpsFreshnessSeconds: 90,
  arrivalFeePercent: 0,
  noShowFeePercent: 100,
  platformFeeCents: 50,
};

const POLICY_LIMITS: Record<keyof RideCancellationPolicyValues, [number, number]> = {
  movementThresholdM: [50, 20_000],
  movementFeeCents: [0, 100_000],
  movementFeePercent: [0, 100],
  passengerAbsenceRadiusM: [10, 5_000],
  stationaryWaitSeconds: [60, 3_600],
  movingWaitSeconds: [60, 3_600],
  passengerMovementThresholdM: [1, 1_000],
  driverArrivalRadiusM: [50, 1_000],
  gpsFreshnessSeconds: [15, 300],
  arrivalFeePercent: [0, 100],
  noShowFeePercent: [0, 100],
  platformFeeCents: [0, 10_000],
};

export function parseRideCancellationPolicy(row: Record<string, unknown>): RideCancellationPolicy | null {
  const keys = Object.keys(POLICY_LIMITS) as Array<keyof RideCancellationPolicyValues>;
  const values = Object.fromEntries(
    keys.map((key) => [
      key,
      key === 'movementFeePercent' && row[key] == null ? 0 : Number(row[key]),
    ]),
  ) as RideCancellationPolicyValues;
  const version = Number(row.version);
  if (!Number.isSafeInteger(version) || version < 1) return null;
  for (const key of keys) {
    const value = values[key];
    const [minimum, maximum] = POLICY_LIMITS[key];
    if (!Number.isSafeInteger(value) || value < minimum || value > maximum) return null;
  }
  if (values.movingWaitSeconds < values.stationaryWaitSeconds) return null;
  if (values.movementFeePercent > 0 && values.movementFeeCents > 0) return null;
  return { version, ...values };
}

export function validateRideCancellationPolicyValues(
  input: Record<string, unknown>,
): RideCancellationPolicyValues | null {
  const values = {} as RideCancellationPolicyValues;
  for (const key of Object.keys(POLICY_LIMITS) as Array<keyof RideCancellationPolicyValues>) {
    const value = input[key];
    const [minimum, maximum] = POLICY_LIMITS[key];
    if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < minimum || value > maximum) return null;
    values[key] = value;
  }
  if (values.movingWaitSeconds < values.stationaryWaitSeconds) return null;
  if (values.movementFeePercent > 0 && values.movementFeeCents > 0) return null;
  return values;
}

export function passengerCancellationFeeCents(input: {
  policy: RideCancellationPolicy;
  rideStatus: string;
  driverDistanceM: number | null;
  fareCents: number;
}): number {
  if (input.rideStatus === 'IN_PROGRESS') {
    return Math.max(0, Math.round(input.fareCents));
  }
  if (input.rideStatus === 'ARRIVED') {
    return Math.max(0, Math.round(input.fareCents * input.policy.arrivalFeePercent / 100));
  }
  if (!['ACCEPTED', 'MISSED_PICKUP'].includes(input.rideStatus)) return 0;
  if (input.driverDistanceM == null || input.driverDistanceM < input.policy.movementThresholdM) return 0;
  return input.policy.movementFeePercent > 0
    ? Math.max(0, Math.round(input.fareCents * input.policy.movementFeePercent / 100))
    : input.policy.movementFeeCents;
}

export function noShowFeeCents(policy: RideCancellationPolicy, fareCents: number): number {
  return Math.max(0, Math.round(fareCents * policy.noShowFeePercent / 100));
}

export function pathDistanceMeters(points: readonly RideCancellationPoint[]): number | null {
  if (points.length < 2 || points.some(({ lat, lng }) =>
    !Number.isFinite(lat) || Math.abs(lat) > 90 || !Number.isFinite(lng) || Math.abs(lng) > 180,
  )) {
    return null;
  }
  const radiusM = 6_371_000;
  let distanceM = 0;
  for (let index = 1; index < points.length; index += 1) {
    const previous = points[index - 1]!;
    const current = points[index]!;
    const latitudeDelta = ((current.lat - previous.lat) * Math.PI) / 180;
    const longitudeDelta = ((current.lng - previous.lng) * Math.PI) / 180;
    const haversine =
      Math.sin(latitudeDelta / 2) ** 2 +
      Math.cos((previous.lat * Math.PI) / 180) *
        Math.cos((current.lat * Math.PI) / 180) *
        Math.sin(longitudeDelta / 2) ** 2;
    distanceM += 2 * radiusM * Math.asin(Math.sqrt(Math.min(1, haversine)));
  }
  return distanceM;
}

export function parseRideCancellationGeofence(value: unknown): RideCancellationGeofence | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  const candidate = value as Record<string, unknown>;
  if (candidate.type !== 'Polygon' && candidate.type !== 'MultiPolygon') return null;

  const parsePolygon = (input: unknown): GeoJsonPolygonCoordinates | null => {
    if (!Array.isArray(input) || input.length === 0) return null;
    const rings: GeoJsonPolygonCoordinates = [];
    for (const rawRing of input) {
      if (!Array.isArray(rawRing) || rawRing.length < 4 || rawRing.length > 10_000) return null;
      const ring: GeoJsonPosition[] = [];
      for (const rawPosition of rawRing) {
        if (
          !Array.isArray(rawPosition) ||
          rawPosition.length < 2 ||
          typeof rawPosition[0] !== 'number' ||
          typeof rawPosition[1] !== 'number' ||
          !Number.isFinite(rawPosition[0]) ||
          !Number.isFinite(rawPosition[1]) ||
          Math.abs(rawPosition[0]) > 180 ||
          Math.abs(rawPosition[1]) > 90
        ) {
          return null;
        }
        ring.push([rawPosition[0], rawPosition[1]]);
      }
      const first = ring[0]!;
      const last = ring[ring.length - 1]!;
      if (first[0] !== last[0] || first[1] !== last[1]) return null;
      rings.push(ring);
    }
    return rings;
  };

  if (candidate.type === 'Polygon') {
    const coordinates = parsePolygon(candidate.coordinates);
    return coordinates ? { type: 'Polygon', coordinates } : null;
  }
  if (!Array.isArray(candidate.coordinates) || candidate.coordinates.length === 0) return null;
  const polygons: GeoJsonPolygonCoordinates[] = [];
  for (const rawPolygon of candidate.coordinates) {
    const polygon = parsePolygon(rawPolygon);
    if (!polygon) return null;
    polygons.push(polygon);
  }
  return { type: 'MultiPolygon', coordinates: polygons };
}

function pointOnSegment(
  point: RideCancellationPoint,
  start: GeoJsonPosition,
  end: GeoJsonPosition,
): boolean {
  const cross =
    (point.lng - start[0]) * (end[1] - start[1]) -
    (point.lat - start[1]) * (end[0] - start[0]);
  if (Math.abs(cross) > 1e-10) return false;
  return (
    point.lng >= Math.min(start[0], end[0]) - 1e-10 &&
    point.lng <= Math.max(start[0], end[0]) + 1e-10 &&
    point.lat >= Math.min(start[1], end[1]) - 1e-10 &&
    point.lat <= Math.max(start[1], end[1]) + 1e-10
  );
}

function pointInRing(point: RideCancellationPoint, ring: GeoJsonPosition[]): boolean {
  let inside = false;
  for (let index = 0, previousIndex = ring.length - 1; index < ring.length; previousIndex = index, index += 1) {
    const current = ring[index]!;
    const previous = ring[previousIndex]!;
    if (pointOnSegment(point, current, previous)) return true;
    const crossesLatitude = (current[1] > point.lat) !== (previous[1] > point.lat);
    if (
      crossesLatitude &&
      point.lng <
        ((previous[0] - current[0]) * (point.lat - current[1])) /
          (previous[1] - current[1]) +
          current[0]
    ) {
      inside = !inside;
    }
  }
  return inside;
}

function pointInPolygon(
  point: RideCancellationPoint,
  polygon: GeoJsonPolygonCoordinates,
): boolean {
  const [outerRing, ...holes] = polygon;
  if (!outerRing || !pointInRing(point, outerRing)) return false;
  return !holes.some((hole) => pointInRing(point, hole));
}

function geofenceContains(
  point: RideCancellationPoint,
  geofence: RideCancellationGeofence,
): boolean {
  const polygons = geofence.type === 'Polygon'
    ? [geofence.coordinates]
    : geofence.coordinates;
  return polygons.some((polygon) => pointInPolygon(point, polygon));
}

export function resolveRideCancellationPolicyForLocation(
  globalPolicy: RideCancellationPolicy,
  scopes: readonly RideCancellationPolicyScope[],
  point: RideCancellationPoint,
): { scopeId: string | null; policy: RideCancellationPolicy } {
  const matchingScope = scopes
    .filter((scope) => geofenceContains(point, scope.geofence))
    .sort((left, right) => right.priority - left.priority || left.id.localeCompare(right.id))[0];
  return matchingScope
    ? { scopeId: matchingScope.id, policy: matchingScope.policy }
    : { scopeId: null, policy: globalPolicy };
}
