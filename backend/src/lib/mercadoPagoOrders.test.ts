import { describe, expect, it } from 'vitest';
import { checkoutResultFromOrder, createOrderPayload, paymentStatusFromOrder } from './mercadoPagoOrders';

describe('Mercado Pago Orders payload', () => {
  it('creates a fixed-value Pix order with a one-day expiration', () => {
    expect(createOrderPayload({ amount: 19.9, serviceId: 'ride-1', payerEmail: 'client@test.com' })).toMatchObject({
      type: 'online', processing_mode: 'automatic', total_amount: '19.90', external_reference: 'ride-1',
      transactions: { payments: [{ amount: '19.90', payment_method: { id: 'pix', type: 'bank_transfer' }, expiration_time: 'P1D' }] },
    });
  });

  it('keeps card data tokenized and extracts Pix instructions', () => {
    const payload = createOrderPayload({ amount: 30, serviceId: 'ride-2', payerEmail: 'client@test.com', card: {
      cardToken: 'tokenized-card', paymentMethodId: 'master', paymentMethodType: 'credit_card', installments: 2,
    } });
    expect(payload).toMatchObject({ transactions: { payments: [{ payment_method: { token: 'tokenized-card', id: 'master', installments: 2 } }] } });
    const result = checkoutResultFromOrder({ id: 'order-1', transactions: { payments: [{ status: 'pending', payment_method: { qr_code: 'copy-paste', ticket_url: 'https://ticket' } }] } });
    expect(result.pix?.qrCode).toBe('copy-paste');
    expect(paymentStatusFromOrder({ transactions: { payments: [{ status: 'approved' }] } })).toBe('PAID');
  });
});
