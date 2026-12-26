import { describe, expect, it } from 'vitest';
import {
  DEFAULT_RIDE_CANCELLATION_POLICY,
  noShowFeeCents,
  parseRideCancellationGeofence,
  pathDistanceMeters,
  parseRideCancellationPolicy,
  passengerCancellationFeeCents,
  resolveRideCancellationPolicyForLocation,
  validateRideCancellationPolicyValues,
} from './rideCancellationPolicy';

describe('ride cancellation policy', () => {
  it('uses 50 percent of the fare at 500 meters and not before', () => {
    const common = {
      policy: DEFAULT_RIDE_CANCELLATION_POLICY,
      rideStatus: 'ACCEPTED',
      fareCents: 4200,
    };

    expect(passengerCancellationFeeCents({ ...common, driverDistanceM: 499.99 })).toBe(0);
    expect(passengerCancellationFeeCents({ ...common, driverDistanceM: 500 })).toBe(2100);
  });

  it('does not charge while the passenger is within the five-minute arrival wait', () => {
    expect(passengerCancellationFeeCents({
      policy: DEFAULT_RIDE_CANCELLATION_POLICY,
      rideStatus: 'ARRIVED',
      driverDistanceM: null,
      fareCents: 4250,
    })).toBe(0);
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

  it('defaults to a three-minute no-signal wait and extends to five minutes after movement', () => {
    expect(DEFAULT_RIDE_CANCELLATION_POLICY).toMatchObject({
      movementThresholdM: 500,
      movementFeePercent: 50,
      movementFeeCents: 0,
      stationaryWaitSeconds: 180,
      movingWaitSeconds: 300,
      arrivalFeePercent: 0,
      noShowFeePercent: 100,
    });
  });

  it('uses the highest-priority matching geofence and falls back to the global policy', () => {
    const policy = { ...DEFAULT_RIDE_CANCELLATION_POLICY, movementFeePercent: 25 };
    const geofence = {
      type: 'Polygon',
      coordinates: [[
        [-47.6, -5.6],
        [-47.4, -5.6],
        [-47.4, -5.4],
        [-47.6, -5.4],
        [-47.6, -5.6],
      ]],
    };
    const scopes = [
      { id: 'city', priority: 1, geofence, policy },
      { id: 'district', priority: 5, geofence, policy: DEFAULT_RIDE_CANCELLATION_POLICY },
    ];

    expect(resolveRideCancellationPolicyForLocation(
      DEFAULT_RIDE_CANCELLATION_POLICY,
      scopes,
      { lat: -5.53, lng: -47.45 },
    )).toMatchObject({ scopeId: 'district' });
    expect(resolveRideCancellationPolicyForLocation(
      DEFAULT_RIDE_CANCELLATION_POLICY,
      scopes,
      { lat: -6, lng: -47.45 },
    )).toMatchObject({ scopeId: null, policy: DEFAULT_RIDE_CANCELLATION_POLICY });
  });

  it('validates geofence rings and excludes points inside polygon holes', () => {
    const geofence = parseRideCancellationGeofence({
      type: 'Polygon',
      coordinates: [
        [
          [-47.6, -5.6],
          [-47.4, -5.6],
          [-47.4, -5.4],
          [-47.6, -5.4],
          [-47.6, -5.6],
        ],
        [
          [-47.5, -5.55],
          [-47.46, -5.55],
          [-47.46, -5.51],
          [-47.5, -5.51],
          [-47.5, -5.55],
        ],
      ],
    });

    expect(geofence).not.toBeNull();
    expect(resolveRideCancellationPolicyForLocation(
      DEFAULT_RIDE_CANCELLATION_POLICY,
      [{ id: 'scope', priority: 1, geofence: geofence!, policy: DEFAULT_RIDE_CANCELLATION_POLICY }],
      { lat: -5.53, lng: -47.48 },
    )?.scopeId).toBeNull();
    expect(parseRideCancellationGeofence({
      type: 'Polygon',
      coordinates: [[[-47.6, -5.6], [-47.4, -5.4]]],
    })).toBeNull();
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
