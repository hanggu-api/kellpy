import { haversineKm, LatLng } from './geo';

// Default launch tariff. Keep these values centralized so each city can tune
// the fare without changing the request flow.
export const FARE_CONFIG = {
  base: 5.5,
  perKm: 1.65,
  minimum: 8,
  platformFeeRate: 0.025, // 2.5% da plataforma
  categoryMultiplier: {
    carro: 1,
    moto: 0.85,
    transporte: 1,
    confort: 1.25,
    bag: 1.4,
  } as Record<string, number>,
};

export const WAITING_FARE_POLICY = {
  version: 'fixed-ride-fare-v1',
  freeMinutes: 2,
  ratePerMinute: 0,
} as const;

export function calculateWaitingCharge(startedAt: Date, now = new Date()) {
  const waitingSeconds = Math.max(0, Math.floor((now.getTime() - startedAt.getTime()) / 1000));
  const chargeableSeconds = Math.max(0, waitingSeconds - WAITING_FARE_POLICY.freeMinutes * 60);
  const fee = Math.round((chargeableSeconds / 60) * WAITING_FARE_POLICY.ratePerMinute * 100) / 100;
  return { waitingSeconds, chargeableSeconds, fee };
}

export function calculateFare(
  origin: LatLng,
  destination: LatLng,
  category = 'transporte',
): { distanceKm: number; fare: number } {
  const distanceKm = haversineKm(origin, destination);
  return calculateFareForDistance(distanceKm, category);
}

export function calculateFareForDistance(
  distanceKm: number,
  category = 'transporte',
): { distanceKm: number; fare: number } {
  const multiplier = FARE_CONFIG.categoryMultiplier[category] ?? 1;
  const rawFare = (FARE_CONFIG.base + distanceKm * FARE_CONFIG.perKm) * multiplier;
  const fare = Math.max(FARE_CONFIG.minimum, rawFare);
  return {
    distanceKm: Math.round(distanceKm * 100) / 100,
    fare: Math.round(fare * 100) / 100,
  };
}
