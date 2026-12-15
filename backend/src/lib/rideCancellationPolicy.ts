export type RideCancellationPolicy = {
  version: number;
  movementThresholdM: number;
  movementFeeCents: number;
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

export const DEFAULT_RIDE_CANCELLATION_POLICY: RideCancellationPolicy = {
  version: 1,
  movementThresholdM: 1000,
  movementFeeCents: 700,
  passengerAbsenceRadiusM: 50,
  stationaryWaitSeconds: 180,
  movingWaitSeconds: 300,
  passengerMovementThresholdM: 10,
  driverArrivalRadiusM: 300,
  gpsFreshnessSeconds: 90,
  arrivalFeePercent: 100,
  noShowFeePercent: 100,
  platformFeeCents: 50,
};

const POLICY_LIMITS: Record<keyof RideCancellationPolicyValues, [number, number]> = {
  movementThresholdM: [50, 20_000],
  movementFeeCents: [0, 100_000],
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
  const values = Object.fromEntries(keys.map((key) => [key, Number(row[key])])) as RideCancellationPolicyValues;
  const version = Number(row.version);
  if (!Number.isSafeInteger(version) || version < 1) return null;
  for (const key of keys) {
    const value = values[key];
    const [minimum, maximum] = POLICY_LIMITS[key];
    if (!Number.isSafeInteger(value) || value < minimum || value > maximum) return null;
  }
  if (values.movingWaitSeconds < values.stationaryWaitSeconds) return null;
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
  return values;
}

export function passengerCancellationFeeCents(input: {
  policy: RideCancellationPolicy;
  rideStatus: string;
  driverDistanceM: number | null;
  fareCents: number;
}): number {
  if (input.rideStatus === 'ARRIVED' || input.rideStatus === 'IN_PROGRESS') {
    return Math.max(0, Math.round(input.fareCents * input.policy.arrivalFeePercent / 100));
  }
  if (!['ACCEPTED', 'MISSED_PICKUP'].includes(input.rideStatus)) return 0;
  if (input.driverDistanceM == null || input.driverDistanceM < input.policy.movementThresholdM) return 0;
  return input.policy.movementFeeCents;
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
