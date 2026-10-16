import { afterEach, describe, expect, it, vi } from 'vitest';
import Stripe from 'stripe';

const payoutMock = vi.hoisted(() => ({
  enabled: false,
  upsert: vi.fn(),
  aggregate: vi.fn(),
  findMany: vi.fn(),
  update: vi.fn(),
  updateMany: vi.fn(),
  retrieveBalance: vi.fn(),
  create: vi.fn(),
  createTransfer: vi.fn(),
  loggerInfo: vi.fn(),
}));

vi.mock('@prisma/client', () => ({
  DriverPayoutStatus: {
    WAITING_FOR_BALANCE: 'WAITING_FOR_BALANCE',
    WAITING_FOR_CONNECT: 'WAITING_FOR_CONNECT',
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
      aggregate: payoutMock.aggregate,
      findMany: payoutMock.findMany,
      update: payoutMock.update,
      updateMany: payoutMock.updateMany,
    },
  },
}));
vi.mock('./config', () => ({
  config: {
    get stripePayoutsEnabled() { return payoutMock.enabled; },
    get stripeTransfersEnabled() { return payoutMock.enabled; },
  },
}));
vi.mock('./stripe', () => ({
  getStripe: () => ({
    balance: { retrieve: payoutMock.retrieveBalance },
    payouts: { create: payoutMock.create },
    transfers: { create: payoutMock.createTransfer },
  }),
}));
vi.mock('./logger', () => ({ default: { info: payoutMock.loggerInfo } }));

import {
  enqueueDeferredDriverPayout,
  enqueueDriverPayout,
  getWaitingConnectPayoutSummary,
  processWaitingConnectPayouts,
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

  it('records a paid ride for later transfer when the provider has no Connect account yet', async () => {
    payoutMock.enabled = true;
    payoutMock.upsert.mockResolvedValue({});

    await enqueueDeferredDriverPayout({
      paymentTransactionId: 'transaction-deferred',
      paymentIntentId: 'pi_deferred',
      chargeId: 'ch_deferred',
      amountCents: 9_500,
      currency: 'brl',
    });

    expect(payoutMock.upsert).toHaveBeenCalledWith({
      where: { paymentTransactionId: 'transaction-deferred' },
      update: {},
      create: {
        paymentTransactionId: 'transaction-deferred',
        stripeAccountId: null,
        stripeChargeId: 'ch_deferred',
        stripePaymentIntentId: 'pi_deferred',
        amountCents: 9_500,
        currency: 'brl',
        status: 'WAITING_FOR_CONNECT',
      },
    });
  });

  it('transfers deferred ride funds only after Connect transfers are enabled', async () => {
    payoutMock.enabled = true;
    payoutMock.findMany.mockResolvedValueOnce([{
      id: 'payout-deferred',
      paymentTransactionId: 'transaction-deferred',
      stripeChargeId: 'ch_deferred',
      stripePaymentIntentId: 'pi_deferred',
      amountCents: 9_500,
      currency: 'brl',
      paymentTransaction: { serviceRequestId: 'ride-deferred' },
    }]).mockResolvedValueOnce([]);
    payoutMock.updateMany.mockResolvedValue({ count: 1 });
    payoutMock.createTransfer.mockResolvedValue({ id: 'tr_deferred' } as Stripe.Transfer);

    const transferred = await processWaitingConnectPayouts('acct_driver_1', true);

    expect(transferred).toBe(1);
    expect(payoutMock.createTransfer).toHaveBeenCalledWith({
      amount: 9_500,
      currency: 'brl',
      destination: 'acct_driver_1',
      source_transaction: 'ch_deferred',
      transfer_group: 'ride_ride-deferred',
      metadata: {
        service_id: 'ride-deferred',
        payment_intent_id: 'pi_deferred',
        deferred_connect: 'true',
      },
    }, { idempotencyKey: 'driver-transfer:transaction-deferred' });
    expect(payoutMock.updateMany).toHaveBeenCalledWith({
      where: {
        id: 'payout-deferred',
        stripeAccountId: null,
        status: 'WAITING_FOR_CONNECT',
      },
      data: {
        stripeAccountId: 'acct_driver_1',
        stripeTransferId: 'tr_deferred',
        status: 'WAITING_FOR_BALANCE',
        lastError: null,
      },
    });
  });

  it('summarizes only the driver earnings waiting for Connect', async () => {
    payoutMock.aggregate.mockResolvedValue({
      _sum: { amountCents: 12_000 },
      _count: { _all: 2 },
    });

    await expect(getWaitingConnectPayoutSummary('provider-1')).resolves.toEqual({
      amountCents: 12_000,
      count: 2,
    });
    expect(payoutMock.aggregate).toHaveBeenCalledWith({
      where: {
        status: 'WAITING_FOR_CONNECT',
        paymentTransaction: { serviceRequest: { providerId: 'provider-1' } },
      },
      _sum: { amountCents: true },
      _count: { _all: true },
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
