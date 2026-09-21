import { describe, expect, it } from 'vitest';
import { cancellationFee } from './cancellationPolicy';

describe('cancellation policy', () => {
  it('does not charge before a driver moves', () => {
    expect(cancellationFee({ current: 'PENDING', actor: 'CLIENT' })).toBe(0);
    expect(cancellationFee({ current: 'ACCEPTED', actor: 'CLIENT' })).toBe(0);
  });

  it('calculates a proportional fee after the driver moves', () => {
    const acceptedAt = new Date('2026-09-21T10:00:00Z');
    expect(cancellationFee({
      current: 'ACCEPTED', actor: 'CLIENT', driverMovedAt: acceptedAt,
      driverAcceptedAt: acceptedAt, distanceKm: 2, fare: 20,
      now: new Date('2026-09-21T10:10:00Z'),
    })).toBe(3.7);
  });

  it('does not charge the driver or admin', () => {
    expect(cancellationFee({ current: 'ACCEPTED', actor: 'PROVIDER', driverMovedAt: new Date() })).toBe(0);
    expect(cancellationFee({ current: 'ACCEPTED', actor: 'ADMIN', driverMovedAt: new Date() })).toBe(0);
  });
});
