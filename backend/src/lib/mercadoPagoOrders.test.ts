import { describe, expect, it } from 'vitest';
import {
  checkoutResultFromOrder,
  createOrderPayload,
  mercadoPagoOrderForStorage,
  paymentStatusFromOrder,
} from './mercadoPagoOrders';

describe('Cloudflare Mercado Pago order helpers', () => {
  it('removes the payer identification before storing an order', () => {
    const order = {
      id: 'order-1',
      payer: { email: 'client@test.com', identification: { type: 'CPF', number: '12345678909' } },
    };

    expect(mercadoPagoOrderForStorage(order)).toEqual({
      id: 'order-1',
      payer: { email: 'client@test.com' },
    });
    expect(order.payer.identification.number).toBe('12345678909');
  });

  it('builds a Pix order and extracts its payment instructions', () => {
    expect(createOrderPayload({
      amount: 19.9,
      serviceId: 'ride-1',
      payerEmail: 'client@test.com',
      ride: {
        title: 'Viagem',
        category: 'carro',
        originAddress: 'Origem',
        destinationAddress: 'Destino',
        passengerName: 'Maria Silva',
      },
    })).toMatchObject({
      total_amount: '19.90',
      external_reference: 'ride-1',
      payer: { first_name: 'Maria', last_name: 'Silva' },
      transactions: {
        payments: [{
          amount: '19.90',
          payment_method: { id: 'pix', type: 'bank_transfer' },
          expiration_time: 'P1D',
        }],
      },
    });

    const result = checkoutResultFromOrder({
      id: 'order-1',
      transactions: {
        payments: [{
          id: 42,
          status: 'pending',
          payment_method: { qr_code: 'copy-paste', ticket_url: 'https://ticket' },
        }],
      },
    });
    expect(result).toMatchObject({
      orderId: 'order-1',
      paymentId: '42',
      paymentStatus: 'PENDING',
      pix: { qrCode: 'copy-paste', ticketUrl: 'https://ticket' },
    });
  });

  it('builds a manual-capture card order and maps payment statuses', () => {
    expect(createOrderPayload({
      amount: 30,
      serviceId: 'ride-2',
      payerEmail: 'client@test.com',
      captureMode: 'manual',
      card: {
        cardToken: 'tokenized-card',
        paymentMethodId: 'master',
        paymentMethodType: 'credit_card',
        installments: 2,
      },
      ride: {
        title: 'Viagem',
        category: 'moto',
        originAddress: 'Origem',
        destinationAddress: 'Destino',
        passengerName: 'Maria Silva',
        identificationNumber: '12345678909',
      },
    })).toMatchObject({
      capture_mode: 'manual',
      payer: { identification: { type: 'CPF', number: '12345678909' } },
      transactions: {
        payments: [{
          payment_method: { token: 'tokenized-card', id: 'master', installments: 2 },
        }],
      },
    });

    expect(paymentStatusFromOrder({
      transactions: { payments: [{ status: 'action_required', status_detail: 'waiting_capture' }] },
    })).toBe('AUTHORIZED');
    expect(paymentStatusFromOrder({
      transactions: { payments: [{ status: 'approved' }] },
    })).toBe('PAID');
    expect(paymentStatusFromOrder({ status: 'expired' })).toBe('FAILED');
    expect(paymentStatusFromOrder({ status: 'refunded' })).toBe('REFUNDED');
  });
});
