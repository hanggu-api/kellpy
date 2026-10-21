import { describe, expect, it } from 'vitest';
import {
  createRideFareQuoteToken,
  RIDE_FARE_QUOTE_TTL_MS,
  verifyRideFareQuoteToken,
  type RideFareQuoteClaims,
} from './rideFareQuoteToken';

const now = 1_800_000_000_000;
const claims: RideFareQuoteClaims = {
  version: 1,
  clientId: 'client-1',
  category: 'carro',
  originAddress: 'Origem',
  originLat: -7.1,
  originLng: -48.2,
  destAddress: 'Destino',
  destLat: -7.2,
  destLng: -48.3,
  paymentMethod: 'CASH',
  baseFare: 10,
  pendingCancellationFee: 2,
  pendingCardFareBalance: 3.25,
  amount: 15.25,
  distanceM: 1000,
  durationS: 180,
  routePolyline: 'encoded-route',
  issuedAt: now,
  expiresAt: now + RIDE_FARE_QUOTE_TTL_MS,
};

describe('ride fare quote token', () => {
  it('verifies a signed quote before its expiry', () => {
    const token = createRideFareQuoteToken(claims, 'test-secret');

    expect(verifyRideFareQuoteToken(token, 'test-secret', now + 1000)).toEqual(
      claims,
    );
  });

  it('rejects a tampered signature and an expired quote', () => {
    const token = createRideFareQuoteToken(claims, 'test-secret');
    const [payload, signature] = token.split('.');
    const tamperedToken = `${payload}.${signature.slice(0, -1)}x`;
    const expiredToken = createRideFareQuoteToken(
      { ...claims, expiresAt: now },
      'test-secret',
    );

    expect(verifyRideFareQuoteToken(tamperedToken, 'test-secret', now)).toBeNull();
    expect(verifyRideFareQuoteToken(expiredToken, 'test-secret', now)).toBeNull();
  });

  it('accepts a Point payment method in signed ride quotes', () => {
    const token = createRideFareQuoteToken(
      { ...claims, paymentMethod: 'MERCADOPAGO_POINT' },
      'test-secret',
    );

    expect(verifyRideFareQuoteToken(token, 'test-secret', now)).toMatchObject({
      paymentMethod: 'MERCADOPAGO_POINT',
    });
  });
});
