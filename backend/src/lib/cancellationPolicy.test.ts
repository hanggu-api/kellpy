import { describe, expect, it } from 'vitest';
import { cancellationFee, driverCompensation } from './cancellationPolicy';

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

  it('charges a cancellation fee after the driver has arrived even without a 50m movement marker', () => {
    expect(cancellationFee({
      current: 'ARRIVED', actor: 'CLIENT', fare: 20,
      driverAcceptedAt: new Date('2026-09-30T10:00:00Z'),
      now: new Date('2026-09-30T10:05:00Z'),
    })).toBe(2);
  });

  it('does not charge the driver or admin', () => {
    expect(cancellationFee({ current: 'ACCEPTED', actor: 'PROVIDER', driverMovedAt: new Date() })).toBe(0);
    expect(cancellationFee({ current: 'ACCEPTED', actor: 'ADMIN', driverMovedAt: new Date() })).toBe(0);
  });

  it('compensates the driver only when the passenger cancels after five minutes at pickup', () => {
    const waitingStartedAt = new Date('2026-09-30T10:00:00Z');
    const context = {
      current: 'ARRIVED' as const,
      actor: 'CLIENT' as const,
      waitingStartedAt,
      suggestedPrice: 20,
      now: new Date('2026-09-30T10:05:00Z'),
    };

    expect(driverCompensation(context)).toBe(20);
    expect(driverCompensation({ ...context, now: new Date('2026-09-30T10:04:59Z') })).toBe(0);
    expect(driverCompensation({ ...context, current: 'ACCEPTED' })).toBe(0);
    expect(driverCompensation({ ...context, actor: 'PROVIDER' })).toBe(0);
  });

  it('charges the full ride total when the passenger already boarded', () => {
    // Embarque confirmado: taxa igual ao total, mesmo sem dados de deslocamento.
    expect(cancellationFee({ current: 'IN_PROGRESS', actor: 'CLIENT', total: 8 })).toBe(8);
    // Arredondamento em centavos.
    expect(cancellationFee({ current: 'IN_PROGRESS', actor: 'CLIENT', total: 8.337 })).toBe(8.34);
    // Sem total explícito, usa o valor sugerido da corrida.
    expect(cancellationFee({ current: 'IN_PROGRESS', actor: 'CLIENT', fare: 12.5 })).toBe(12.5);
    // Motorista e admin não pagam taxa.
    expect(cancellationFee({ current: 'IN_PROGRESS', actor: 'PROVIDER', total: 8 })).toBe(0);
    expect(cancellationFee({ current: 'IN_PROGRESS', actor: 'ADMIN', total: 8 })).toBe(0);
  });
});
