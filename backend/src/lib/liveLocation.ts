export type LiveLocationScopeType = 'RIDE' | 'STORE_DELIVERY';
export type LiveLocationRole = 'CLIENT' | 'PROVIDER' | 'DELIVERY_DRIVER';

export type LiveLocationPoint = {
  scopeType: LiveLocationScopeType;
  trackingId: string;
  role: LiveLocationRole;
  streamId: string;
  sequence: number;
  capturedAt: string;
  lat: number;
  lng: number;
  accuracyM: number;
  speedMps?: number;
  headingDeg?: number;
};

export type LiveLocationSocketMembership = {
  serviceId: string | null;
  scopeType: LiveLocationScopeType;
  userId: string;
  role: string;
  channel: 'service' | 'dispatch';
};

const MAX_LIVE_AGE_MS = 30_000;
const MAX_FUTURE_SKEW_MS = 120_000;
const MAX_CALLBACK_AGE_MS = 30_000;

export function liveLocationRoomName(
  scopeType: LiveLocationScopeType,
  trackingId: string,
): string {
  const id = trackingId.trim();
  if (!id) throw new RangeError('trackingId is required');
  return scopeType === 'RIDE' ? id : `store-delivery:${id}`;
}

export function parseLiveLocationPoint(
  value: unknown,
  now = Date.now(),
): LiveLocationPoint | null {
  if (!value || typeof value !== 'object') return null;
  const input = value as Record<string, unknown>;
  const scopeType = input.scopeType;
  const role = input.role;
  if (scopeType !== 'RIDE' && scopeType !== 'STORE_DELIVERY') return null;
  if (scopeType === 'RIDE') {
    if (role !== 'CLIENT' && role !== 'PROVIDER') return null;
  } else if (role !== 'DELIVERY_DRIVER') {
    return null;
  }

  const trackingId =
    typeof input.trackingId === 'string' ? input.trackingId.trim() : '';
  const streamId = typeof input.streamId === 'string' ? input.streamId : '';
  const sequence = input.sequence;
  const capturedAt =
    typeof input.capturedAt === 'string' ? input.capturedAt : '';
  const capturedAtMs = Date.parse(capturedAt);
  const lat = input.lat;
  const lng = input.lng;
  const accuracyM = input.accuracyM;
  const ageMs = now - capturedAtMs;

  if (
    !trackingId ||
    trackingId.length > 128 ||
    !streamId ||
    streamId.length > 128 ||
    !Number.isSafeInteger(sequence) ||
    (sequence as number) < 1 ||
    !Number.isFinite(capturedAtMs) ||
    ageMs > MAX_LIVE_AGE_MS ||
    ageMs < -MAX_FUTURE_SKEW_MS ||
    typeof lat !== 'number' ||
    !Number.isFinite(lat) ||
    Math.abs(lat) > 90 ||
    typeof lng !== 'number' ||
    !Number.isFinite(lng) ||
    Math.abs(lng) > 180 ||
    typeof accuracyM !== 'number' ||
    !Number.isFinite(accuracyM) ||
    accuracyM < 0 ||
    accuracyM > 10_000
  ) {
    return null;
  }

  const speedMps = input.speedMps;
  const headingDeg = input.headingDeg;
  if (
    (speedMps !== undefined &&
      (typeof speedMps !== 'number' ||
        !Number.isFinite(speedMps) ||
        speedMps < 0)) ||
    (headingDeg !== undefined &&
      (typeof headingDeg !== 'number' ||
        !Number.isFinite(headingDeg) ||
        headingDeg < 0 ||
        headingDeg >= 360))
  ) {
    return null;
  }

  return {
    scopeType,
    trackingId,
    role,
    streamId,
    sequence: sequence as number,
    capturedAt: new Date(capturedAtMs).toISOString(),
    lat,
    lng,
    accuracyM,
    ...(speedMps === undefined ? {} : { speedMps }),
    ...(headingDeg === undefined ? {} : { headingDeg }),
  };
}

export function parseLiveLocationSnapshot(
  value: unknown,
  scopeType: LiveLocationScopeType,
  trackingId: string,
  arrivedAt: string | null,
): LiveLocationPoint | null {
  if (!value || typeof value !== 'object') return null;
  const input = value as Record<string, unknown>;
  if (input.scopeType !== scopeType || input.trackingId !== trackingId) {
    return null;
  }
  const capturedAtMs =
    typeof input.capturedAt === 'string'
      ? Date.parse(input.capturedAt)
      : Number.NaN;
  const arrivedAtMs = arrivedAt == null ? Number.NaN : Date.parse(arrivedAt);
  const livePoint = parseLiveLocationPoint(value);
  if (livePoint) {
    if (
      scopeType === 'RIDE' &&
      livePoint.role === 'PROVIDER' &&
      Number.isFinite(arrivedAtMs) &&
      capturedAtMs > arrivedAtMs
    ) {
      return null;
    }
    return livePoint;
  }
  return scopeType === 'RIDE' &&
    input.role === 'PROVIDER' &&
    Number.isFinite(arrivedAtMs) &&
    Number.isFinite(capturedAtMs) &&
    capturedAtMs <= arrivedAtMs
    ? parseLiveLocationPoint(value, capturedAtMs)
    : null;
}

export function parseLiveLocationSocketEvent(
  value: unknown,
  membership: LiveLocationSocketMembership,
  now = Date.now(),
): { point: LiveLocationPoint; userId: string } | null {
  if (
    membership.channel !== 'service' ||
    !membership.serviceId ||
    !membership.userId ||
    !value ||
    typeof value !== 'object'
  ) {
    return null;
  }

  const event = value as Record<string, unknown>;
  if (event.event !== 'location:update' || !event.data || typeof event.data !== 'object') {
    return null;
  }

  const point = parseLiveLocationPoint(
    {
      ...(event.data as Record<string, unknown>),
      trackingId: membership.serviceId,
      scopeType: membership.scopeType,
      role: membership.role,
    },
    now,
  );
  return point ? { point, userId: membership.userId } : null;
}

export async function signLiveLocationEffectsCallback(
  secret: string,
  timestamp: string,
  body: string,
): Promise<string> {
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign(
    'HMAC',
    key,
    new TextEncoder().encode(`${timestamp}.${body}`),
  );
  let binary = '';
  for (const byte of new Uint8Array(signature)) {
    binary += String.fromCharCode(byte);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

export async function verifyLiveLocationEffectsCallback(
  secret: string,
  timestamp: string,
  body: string,
  signature: string,
  now = Date.now(),
): Promise<boolean> {
  const timestampMs = Number(timestamp);
  if (
    !Number.isSafeInteger(timestampMs) ||
    Math.abs(now - timestampMs) > MAX_CALLBACK_AGE_MS
  ) {
    return false;
  }

  try {
    const key = await crypto.subtle.importKey(
      'raw',
      new TextEncoder().encode(secret),
      { name: 'HMAC', hash: 'SHA-256' },
      false,
      ['verify'],
    );
    const normalized = signature.replace(/-/g, '+').replace(/_/g, '/');
    const binary = atob(normalized + '='.repeat((4 - normalized.length % 4) % 4));
    const bytes = Uint8Array.from(binary, (character) => character.charCodeAt(0));
    return await crypto.subtle.verify(
      'HMAC',
      key,
      bytes,
      new TextEncoder().encode(`${timestamp}.${body}`),
    );
  } catch {
    return false;
  }
}

export function isNewerLiveLocation(
  candidate: Pick<LiveLocationPoint, 'streamId' | 'sequence' | 'capturedAt'>,
  previous:
    | Pick<LiveLocationPoint, 'streamId' | 'sequence' | 'capturedAt'>
    | null,
): boolean {
  if (!previous) return true;
  const candidateTime = Date.parse(candidate.capturedAt);
  const previousTime = Date.parse(previous.capturedAt);
  if (!Number.isFinite(candidateTime) || !Number.isFinite(previousTime)) {
    return false;
  }
  if (candidate.streamId === previous.streamId) {
    return candidate.sequence > previous.sequence &&
      candidateTime >= previousTime;
  }
  return candidateTime > previousTime;
}
