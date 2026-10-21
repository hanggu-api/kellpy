import { createHmac, timingSafeEqual } from 'node:crypto';

export const RIDE_FARE_QUOTE_TTL_MS = 5 * 60_000;

export type RideFareQuoteClaims = {
  version: 1;
  clientId: string;
  category: 'carro' | 'moto';
  originAddress: string;
  originLat: number;
  originLng: number;
  destAddress: string;
  destLat: number;
  destLng: number;
  paymentMethod: 'CASH' | 'CARD' | 'MERCADOPAGO_POINT' | 'MERCADOPAGO_CARD';
  baseFare: number;
  pendingCancellationFee: number;
  pendingCardFareBalance: number;
  amount: number;
  distanceM: number;
  durationS: number;
  routePolyline: string | null;
  issuedAt: number;
  expiresAt: number;
};

export function createRideFareQuoteToken(
  claims: RideFareQuoteClaims,
  secret: string,
): string {
  const payload = Buffer.from(JSON.stringify(claims)).toString('base64url');
  const signature = createHmac('sha256', secret).update(payload).digest('base64url');
  return `${payload}.${signature}`;
}

export function verifyRideFareQuoteToken(
  token: string,
  secret: string,
  now = Date.now(),
): RideFareQuoteClaims | null {
  const [payload, signature, extra] = token.split('.');
  if (!payload || !signature || extra != null) return null;

  const expected = createHmac('sha256', secret).update(payload).digest();
  const actual = Buffer.from(signature, 'base64url');
  if (actual.length !== expected.length || !timingSafeEqual(actual, expected)) {
    return null;
  }

  try {
    const claims = JSON.parse(
      Buffer.from(payload, 'base64url').toString('utf8'),
    ) as Partial<RideFareQuoteClaims>;
    const numericValues = [
      claims.originLat,
      claims.originLng,
      claims.destLat,
      claims.destLng,
      claims.baseFare,
      claims.pendingCancellationFee,
      claims.pendingCardFareBalance,
      claims.amount,
      claims.distanceM,
      claims.durationS,
      claims.issuedAt,
      claims.expiresAt,
    ];
    if (
      claims.version !== 1 ||
      typeof claims.clientId !== 'string' ||
      (claims.category !== 'carro' && claims.category !== 'moto') ||
      !['CASH', 'CARD', 'MERCADOPAGO_POINT', 'MERCADOPAGO_CARD'].includes(
        claims.paymentMethod ?? '',
      ) ||
      typeof claims.originAddress !== 'string' ||
      typeof claims.destAddress !== 'string' ||
      !(claims.routePolyline === null || typeof claims.routePolyline === 'string') ||
      numericValues.some((value) => typeof value !== 'number' || !Number.isFinite(value)) ||
      (claims.baseFare ?? -1) < 0 ||
      (claims.pendingCancellationFee ?? -1) < 0 ||
      (claims.pendingCardFareBalance ?? -1) < 0 ||
      (claims.amount ?? -1) < 0 ||
      (claims.distanceM ?? -1) < 0 ||
      (claims.durationS ?? -1) < 0 ||
      (claims.issuedAt ?? Number.POSITIVE_INFINITY) > now + 30_000 ||
      (claims.expiresAt ?? 0) <= now ||
      (claims.expiresAt ?? 0) - (claims.issuedAt ?? 0) > RIDE_FARE_QUOTE_TTL_MS
    ) {
      return null;
    }
    return claims as RideFareQuoteClaims;
  } catch {
    return null;
  }
}
