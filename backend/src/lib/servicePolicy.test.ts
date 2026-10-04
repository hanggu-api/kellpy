import { describe, expect, it } from 'vitest';
import { canChangeServiceStatus } from './servicePolicy';

const client = { userId: 'client-1', role: 'CLIENT' as const };
const provider = { userId: 'provider-1', role: 'PROVIDER' as const };

describe('service authorization policy', () => {
  it('allows only the owner to cancel as client', () => {
    expect(canChangeServiceStatus({ actor: client, isClient: true, isAssignedProvider: false, current: 'PENDING', next: 'CANCELLED' })).toBe(true);
    expect(canChangeServiceStatus({ actor: client, isClient: false, isAssignedProvider: false, current: 'PENDING', next: 'CANCELLED' })).toBe(false);
    expect(canChangeServiceStatus({ actor: client, isClient: true, isAssignedProvider: false, current: 'PENDING', next: 'COMPLETED' })).toBe(false);
  });

  it('allows operational transitions only to the assigned provider', () => {
    expect(canChangeServiceStatus({ actor: provider, isClient: false, isAssignedProvider: false, current: 'ACCEPTED', next: 'ARRIVED' })).toBe(false);
    expect(canChangeServiceStatus({ actor: provider, isClient: false, isAssignedProvider: true, current: 'ACCEPTED', next: 'ARRIVED' })).toBe(true);
    expect(canChangeServiceStatus({ actor: provider, isClient: false, isAssignedProvider: true, current: 'ARRIVED', next: 'COMPLETED' })).toBe(false);
  });

  it('allows the assigned provider to return to the pickup after a missed pickup', () => {
    expect(canChangeServiceStatus({ actor: provider, isClient: false, isAssignedProvider: true, current: 'MISSED_PICKUP', next: 'ACCEPTED' })).toBe(true);
    // O passageiro nunca volta a corrida, e nem um motorista-designado fora do ponto.
    expect(canChangeServiceStatus({ actor: client, isClient: true, isAssignedProvider: false, current: 'MISSED_PICKUP', next: 'ACCEPTED' })).toBe(false);
    expect(canChangeServiceStatus({ actor: provider, isClient: false, isAssignedProvider: false, current: 'MISSED_PICKUP', next: 'ACCEPTED' })).toBe(false);
    // Voltar so faz sentido a partir de MISSED_PICKUP.
    expect(canChangeServiceStatus({ actor: provider, isClient: false, isAssignedProvider: true, current: 'ARRIVED', next: 'ACCEPTED' })).toBe(false);
  });

  it('allows admin intervention while preserving the state machine', () => {
    expect(canChangeServiceStatus({ actor: { userId: 'admin-1', role: 'ADMIN' }, isClient: false, isAssignedProvider: false, current: 'IN_PROGRESS', next: 'CANCELLED' })).toBe(true);
  });
});
