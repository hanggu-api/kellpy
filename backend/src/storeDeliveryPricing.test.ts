import { describe, expect, it } from 'vitest';
import { calculateStoreDeliveryFee } from './storeDeliveryPricing';

describe('calculateStoreDeliveryFee', () => {
  it('charges the store-configured fee in fixed mode', () => {
    expect(
      calculateStoreDeliveryFee({
        mode: 'FIXED',
        fixedFeeCents: 750,
      }),
    ).toEqual({ feeCents: 750, billableDistanceMeters: null });
  });

  it('charges only route distance beyond the store-absorbed limit', () => {
    expect(
      calculateStoreDeliveryFee({
        mode: 'ABSORB_UP_TO_DISTANCE',
        fixedFeeCents: 0,
        freeDistanceMeters: 3000,
        routeDistanceMeters: 4250,
        platformPricePerKmCents: 200,
        platformMaxFeeCents: 1000,
      }),
    ).toEqual({ feeCents: 250, billableDistanceMeters: 1250 });
  });

  it('keeps the delivery free within the absorbed distance', () => {
    expect(
      calculateStoreDeliveryFee({
        mode: 'ABSORB_UP_TO_DISTANCE',
        fixedFeeCents: 0,
        freeDistanceMeters: 3000,
        routeDistanceMeters: 3000,
        platformPricePerKmCents: 200,
        platformMaxFeeCents: 1000,
      }),
    ).toEqual({ feeCents: 0, billableDistanceMeters: 0 });
  });

  it('caps the R$2/km excess distance fee at R$10', () => {
    expect(
      calculateStoreDeliveryFee({
        mode: 'ABSORB_UP_TO_DISTANCE',
        fixedFeeCents: 0,
        freeDistanceMeters: 1000,
        routeDistanceMeters: 20_000,
        platformPricePerKmCents: 200,
        platformMaxFeeCents: 1000,
      }),
    ).toEqual({ feeCents: 1000, billableDistanceMeters: 19_000 });
  });

  it('rejects absorbed-distance pricing until the platform fee is configured', () => {
    expect(() =>
      calculateStoreDeliveryFee({
        mode: 'ABSORB_UP_TO_DISTANCE',
        fixedFeeCents: 0,
        freeDistanceMeters: 3000,
        routeDistanceMeters: 4000,
        platformPricePerKmCents: null,
        platformMaxFeeCents: null,
      }),
    ).toThrow('A tarifa por distância ainda não está configurada.');
  });
});
