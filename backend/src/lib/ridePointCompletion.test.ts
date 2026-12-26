import { afterEach, describe, expect, it, vi } from 'vitest';
import { resolveRidePointCompletion } from './ridePointCompletion';

afterEach(() => {
  vi.unstubAllGlobals();
});

describe('resolveRidePointCompletion', () => {
  const transaction = {
    id: 'point-transaction-1',
    status: 'PENDING',
    amount: 20,
    externalId: 'point-order-1',
    providerPayload: null,
  };
  const order = (status: string, paymentStatus = 'pending') => ({
    id: 'point-order-1',
    status,
    external_reference: 'ride-1',
    currency_id: 'BRL',
    transactions: { payments: [{ amount: '20.00', status: paymentStatus }] },
  });

  it('settles as cash only after the pending Point order is confirmed canceled', async () => {
    const fetchMock = vi.fn()
      .mockResolvedValueOnce(Response.json(order('created')))
      .mockResolvedValueOnce(new Response(null, { status: 200 }))
      .mockResolvedValueOnce(Response.json(order('cancelled')));
    vi.stubGlobal('fetch', fetchMock);

    const result = await resolveRidePointCompletion({
      serviceId: 'ride-1',
      finalAmount: 20,
      transaction,
      accessToken: 'seller-access-token',
    });

    expect(result).toMatchObject({
      settlement: {
        kind: 'CASH',
        pointTransactionId: 'point-transaction-1',
        pointTransactionStatus: 'FAILED',
        pointExternalId: 'point-order-1',
      },
    });
    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(new Headers(fetchMock.mock.calls[1]?.[1]?.headers).get('X-Idempotency-Key')).toBeTruthy();
  });

  it('preserves a Point payment that was approved before cancellation', async () => {
    const fetchMock = vi.fn().mockResolvedValueOnce(
      Response.json(order('approved', 'approved')),
    );
    vi.stubGlobal('fetch', fetchMock);

    const result = await resolveRidePointCompletion({
      serviceId: 'ride-1',
      finalAmount: 20,
      transaction,
      accessToken: 'seller-access-token',
    });

    expect(result).toMatchObject({
      settlement: {
        kind: 'MERCADOPAGO_POINT',
        pointTransactionStatus: 'PAID',
        pointExternalId: 'point-order-1',
      },
    });
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it('does not settle as cash when cancellation cannot be verified', async () => {
    const fetchMock = vi.fn()
      .mockResolvedValueOnce(Response.json(order('created')))
      .mockResolvedValueOnce(new Response(null, { status: 200 }))
      .mockResolvedValueOnce(Response.json(order('created')));
    vi.stubGlobal('fetch', fetchMock);

    const result = await resolveRidePointCompletion({
      serviceId: 'ride-1',
      finalAmount: 20,
      transaction,
      accessToken: 'seller-access-token',
    });

    expect(result).toMatchObject({
      code: 'POINT_ORDER_CANCELLATION_UNCONFIRMED',
      status: 409,
    });
  });

  it('does not claim direct payment while an order creation result is uncertain', async () => {
    const result = await resolveRidePointCompletion({
      serviceId: 'ride-1',
      finalAmount: 20,
      transaction: { ...transaction, externalId: null },
    });

    expect(result).toMatchObject({
      code: 'POINT_ORDER_RESULT_UNCERTAIN',
      status: 409,
    });
  });

  it('records direct payment when no Point order was created', async () => {
    const result = await resolveRidePointCompletion({
      serviceId: 'ride-1',
      finalAmount: 20,
      transaction: null,
    });

    expect(result).toMatchObject({
      settlement: {
        kind: 'CASH',
        pointTransactionId: null,
      },
    });
  });

  it('rejects a Point transaction whose local amount differs from the ride fare', async () => {
    const fetchMock = vi.fn();
    vi.stubGlobal('fetch', fetchMock);
    const result = await resolveRidePointCompletion({
      serviceId: 'ride-1',
      finalAmount: 25,
      transaction,
      accessToken: 'seller-access-token',
    });

    expect(result).toMatchObject({
      code: 'POINT_ORDER_INTEGRITY_FAILED',
    });
    expect(fetchMock).not.toHaveBeenCalled();
  });
});
