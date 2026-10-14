import { afterEach, describe, expect, it, vi } from 'vitest';

const transferMock = vi.hoisted(() => ({
  payoutsEnabled: false,
  findUnique: vi.fn(),
  transfersCreate: vi.fn(),
}));

vi.mock('./config', () => ({
  config: {
    get stripePayoutsEnabled() {
      return transferMock.payoutsEnabled;
    },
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
  transferMock.payoutsEnabled = false;
});

describe('Stripe ride transfers', () => {
  it('does not create or look up a driver transfer while payouts are disabled', async () => {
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
});
