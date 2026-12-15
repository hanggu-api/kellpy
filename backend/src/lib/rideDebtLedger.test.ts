import { describe, expect, it } from 'vitest';
import { allocateRideDebtPayment } from './rideDebtLedger';

describe('ride debt payment allocation', () => {
  it('allocates a partial payment to oldest debt entries first', () => {
    expect(
      allocateRideDebtPayment(900, [
        { id: 'oldest', amountCents: 500, paidCents: 0 },
        { id: 'newer', amountCents: 700, paidCents: 200 },
      ]),
    ).toEqual({
      allocations: [
        { ledgerEntryId: 'oldest', amountCents: 500 },
        { ledgerEntryId: 'newer', amountCents: 400 },
      ],
      creditCents: 0,
    });
  });

  it('keeps driver prepayment above current debt as available credit', () => {
    expect(
      allocateRideDebtPayment(
        1500,
        [{ id: 'fee', amountCents: 500, paidCents: 0 }],
        true,
      ),
    ).toEqual({
      allocations: [{ ledgerEntryId: 'fee', amountCents: 500 }],
      creditCents: 1000,
    });
  });

  it('rejects overpayment unless the caller explicitly allows credit', () => {
    expect(() =>
      allocateRideDebtPayment(501, [
        { id: 'fee', amountCents: 500, paidCents: 0 },
      ]),
    ).toThrow('excede a dívida');
  });
});
