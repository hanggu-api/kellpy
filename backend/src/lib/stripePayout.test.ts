import { afterEach, describe, expect, it, vi } from 'vitest';
import Stripe from 'stripe';

const payoutMock = vi.hoisted(() => ({
  enabled: false,
  upsert: vi.fn(),
  findMany: vi.fn(),
  update: vi.fn(),
  updateMany: vi.fn(),
  retrieveBalance: vi.fn(),
  create: vi.fn(),
  loggerInfo: vi.fn(),
}));

vi.mock('@prisma/client', () => ({
  DriverPayoutStatus: {
    WAITING_FOR_BALANCE: 'WAITING_FOR_BALANCE',
    PENDING: 'PENDING',
    IN_TRANSIT: 'IN_TRANSIT',
    PAID: 'PAID',
    FAILED: 'FAILED',
    CANCELED: 'CANCELED',
  },
}));
vi.mock('./prisma', () => ({
  prisma: {
    driverPayout: {
      upsert: payoutMock.upsert,
      findMany: payoutMock.findMany,
      update: payoutMock.update,
      updateMany: payoutMock.updateMany,
    },
  },
}));
vi.mock('./config', () => ({
  config: { get stripePayoutsEnabled() { return payoutMock.enabled; } },
}));
vi.mock('./stripe', () => ({
  getStripe: () => ({
    balance: { retrieve: payoutMock.retrieveBalance },
    payouts: { create: payoutMock.create },
  }),
}));
vi.mock('./logger', () => ({ default: { info: payoutMock.loggerInfo } }));

import {
  enqueueDriverPayout,
  processWaitingDriverPayouts,
  updateDriverPayoutFromStripe,
} from './stripePayout';

afterEach(() => {
  vi.clearAllMocks();
  payoutMock.enabled = false;
});

describe('Stripe driver payouts', () => {
  it('does not write payout state or call Stripe while the feature is disabled', async () => {
    await enqueueDriverPayout({
      paymentTransactionId: 'transaction-1',
      stripeAccountId: 'acct_driver_1',
      transfer: { id: 'tr_1', amount: 9_500, currency: 'brl' } as Stripe.Transfer,
    });

    expect(payoutMock.upsert).not.toHaveBeenCalled();
    expect(payoutMock.create).not.toHaveBeenCalled();
  });

  it('creates an idempotent standard payout once the connected balance is available', async () => {
    payoutMock.enabled = true;
    payoutMock.retrieveBalance.mockResolvedValue({
      available: [{ currency: 'brl', amount: 10_000 }],
    });
    payoutMock.findMany.mockResolvedValue([{
      id: 'payout-row-1',
      paymentTransactionId: 'transaction-1',
      stripeTransferId: 'tr_1',
      amountCents: 9_500,
      currency: 'brl',
    }]);
    payoutMock.create.mockResolvedValue({ id: 'po_1', status: 'pending' });

    await processWaitingDriverPayouts('acct_driver_1');

    expect(payoutMock.create).toHaveBeenCalledWith({
      amount: 9_500,
      currency: 'brl',
      metadata: {
        payment_transaction_id: 'transaction-1',
        transfer_id: 'tr_1',
      },
    }, {
      stripeAccount: 'acct_driver_1',
      idempotencyKey: 'driver-payout:transaction-1',
    });
    expect(payoutMock.update).toHaveBeenCalledWith({
      where: { id: 'payout-row-1' },
      data: { stripePayoutId: 'po_1', status: 'PENDING', lastError: null },
    });
  });

  it('keeps a payout waiting without calling Stripe before its funds are available', async () => {
    payoutMock.enabled = true;
    payoutMock.retrieveBalance.mockResolvedValue({ available: [] });
    payoutMock.findMany.mockResolvedValue([{
      id: 'payout-row-1',
      paymentTransactionId: 'transaction-1',
      stripeTransferId: 'tr_1',
      amountCents: 9_500,
      currency: 'brl',
    }]);

    await processWaitingDriverPayouts('acct_driver_1');

    expect(payoutMock.create).not.toHaveBeenCalled();
    expect(payoutMock.update).toHaveBeenCalledWith({
      where: { id: 'payout-row-1' },
      data: { lastError: 'Saldo conectado ainda não está disponível para payout' },
    });
  });

  it('updates payout state from Stripe completion events', async () => {
    payoutMock.updateMany.mockResolvedValue({ count: 1 });

    const updated = await updateDriverPayoutFromStripe({
      id: 'po_1',
      status: 'paid',
    } as Stripe.Payout);

    expect(updated).toBe(true);
    expect(payoutMock.updateMany).toHaveBeenCalledWith({
      where: { stripePayoutId: 'po_1' },
      data: { status: 'PAID', lastError: null },
    });
  });

  it('reports when a Stripe payout event has no matching local record', async () => {
    payoutMock.updateMany.mockResolvedValue({ count: 0 });

    await expect(updateDriverPayoutFromStripe({
      id: 'po_unknown',
      status: 'paid',
    } as Stripe.Payout)).resolves.toBe(false);
  });
});
