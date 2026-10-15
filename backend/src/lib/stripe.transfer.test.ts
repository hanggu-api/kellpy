import { afterEach, describe, expect, it, vi } from 'vitest';

const transferMock = vi.hoisted(() => ({
  transfersEnabled: false,
  payoutsEnabled: false,
  applicationFeeCents: 1,
  findUnique: vi.fn(),
  transfersCreate: vi.fn(),
}));

vi.mock('./config', () => ({
  config: {
    get stripeTransfersEnabled() {
      return transferMock.transfersEnabled;
    },
    get stripePayoutsEnabled() {
      return transferMock.payoutsEnabled;
    },
    stripeApplicationFeeCents: transferMock.applicationFeeCents,
    stripeSecretKey: 'sk_test_transfer_guard',
  },
}));
vi.mock('./prisma', () => ({
  prisma: {
    serviceRequest: { findUnique: transferMock.findUnique },
  },
}));
vi.mock('stripe', () => ({
  default: class {
    transfers = { create: transferMock.transfersCreate };
  },
}));

import { createRideTransfer } from './stripe';

afterEach(() => {
  vi.clearAllMocks();
  transferMock.transfersEnabled = false;
  transferMock.payoutsEnabled = false;
  transferMock.applicationFeeCents = 1;
});

describe('Stripe ride transfers', () => {
  it('does not create a driver transfer while Connect transfers are disabled', async () => {
    const transfer = await createRideTransfer({
      serviceId: 'ride-1',
      paymentIntentId: 'pi_1',
      chargeId: 'ch_1',
      grossAmountCents: 10_000,
    });

    expect(transfer).toBeNull();
    expect(transferMock.findUnique).not.toHaveBeenCalled();
    expect(transferMock.transfersCreate).not.toHaveBeenCalled();
  });

  it('creates the split transfer independently while bank payouts remain disabled', async () => {
    transferMock.transfersEnabled = true;
    transferMock.payoutsEnabled = false;
    transferMock.findUnique.mockResolvedValueOnce({
      id: 'ride-1',
      provider: { stripeAccountId: 'acct_driver_test' },
    });
    transferMock.transfersCreate.mockResolvedValueOnce({ id: 'tr_test' });

    const transfer = await createRideTransfer({
      serviceId: 'ride-1',
      paymentIntentId: 'pi_1',
      chargeId: 'ch_1',
      grossAmountCents: 50,
    });

    expect(transfer).toEqual({ id: 'tr_test' });
    expect(transferMock.transfersCreate).toHaveBeenCalledWith(
      expect.objectContaining({
        amount: 49,
        destination: 'acct_driver_test',
      }),
      expect.anything(),
    );
  });
});
