import { describe, expect, it } from 'vitest';
import { calculateWaitingCharge } from './fare';

describe('calculateWaitingCharge', () => {
  const now = new Date('2026-09-30T12:00:00.000Z');

  it('keeps the wait free immediately before and at the two-minute boundary', () => {
    expect(calculateWaitingCharge(new Date(now.getTime() - 119_000), now)).toEqual({
      waitingSeconds: 119,
      chargeableSeconds: 0,
      fee: 0,
    });
    expect(calculateWaitingCharge(new Date(now.getTime() - 120_000), now)).toEqual({
      waitingSeconds: 120,
      chargeableSeconds: 0,
      fee: 0,
    });
  });

  it('continues recording wait time without adding a charge', () => {
    expect(calculateWaitingCharge(new Date(now.getTime() - 180_000), now)).toEqual({
      waitingSeconds: 180,
      chargeableSeconds: 60,
      fee: 0,
    });
  });
});