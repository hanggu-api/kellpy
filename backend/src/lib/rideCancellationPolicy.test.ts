import { describe, expect, it } from 'vitest';
import {
  DEFAULT_RIDE_CANCELLATION_POLICY,
  noShowFeeCents,
  pathDistanceMeters,
  parseRideCancellationPolicy,
  passengerCancellationFeeCents,
  validateRideCancellationPolicyValues,
} from './rideCancellationPolicy';

describe('ride cancellation policy', () => {
  it('uses the fixed movement fee only after the configured distance threshold', () => {
    const common = {
      policy: DEFAULT_RIDE_CANCELLATION_POLICY,
      rideStatus: 'ACCEPTED',
      fareCents: 4200,
    };

    expect(passengerCancellationFeeCents({ ...common, driverDistanceM: 999 })).toBe(0);
    expect(passengerCancellationFeeCents({ ...common, driverDistanceM: 1000 })).toBe(700);
  });

  it('uses the configured full-fare percentage after driver arrival', () => {
    expect(passengerCancellationFeeCents({
      policy: DEFAULT_RIDE_CANCELLATION_POLICY,
      rideStatus: 'ARRIVED',
      driverDistanceM: null,
      fareCents: 4250,
    })).toBe(4250);
  });

  it('charges the configured full fare when a passenger cancels during the ride', () => {
    expect(passengerCancellationFeeCents({
      policy: DEFAULT_RIDE_CANCELLATION_POLICY,
      rideStatus: 'IN_PROGRESS',
      driverDistanceM: null,
      fareCents: 4250,
    })).toBe(4250);
  });

  it('rejects invalid policy edits and wait times that contradict the stationary rule', () => {
    const values = { ...DEFAULT_RIDE_CANCELLATION_POLICY };
    delete (values as Partial<typeof values>).version;

    expect(validateRideCancellationPolicyValues({ ...values, movementFeeCents: -1 })).toBeNull();
    expect(validateRideCancellationPolicyValues({
      ...values,
      stationaryWaitSeconds: 300,
      movingWaitSeconds: 180,
    })).toBeNull();
  });

  it('rejects corrupted persisted policy rows instead of silently defaulting', () => {
    expect(parseRideCancellationPolicy({ ...DEFAULT_RIDE_CANCELLATION_POLICY, version: 0 })).toBeNull();
  });

  it('computes a no-show debt in integer cents', () => {
    expect(noShowFeeCents(DEFAULT_RIDE_CANCELLATION_POLICY, 4250)).toBe(4250);
  });

  it('sums the GPS path instead of using only straight-line displacement', () => {
    const distance = pathDistanceMeters([
      { lat: -5.53, lng: -47.45 },
      { lat: -5.535, lng: -47.45 },
      { lat: -5.53, lng: -47.45 },
    ]);

    expect(distance).toBeGreaterThan(1_000);
    expect(pathDistanceMeters([{ lat: 0, lng: 0 }])).toBeNull();
    expect(pathDistanceMeters([{ lat: 0, lng: 0 }, { lat: 91, lng: 0 }])).toBeNull();
  });
});
