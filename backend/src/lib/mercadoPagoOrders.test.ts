import { describe, expect, it } from 'vitest';
import {
  checkoutResultFromOrder,
  createOrderPayload,
  mercadoPagoOrderForStorage,
  paymentStatusFromOrder,
} from './mercadoPagoOrders';

describe('Mercado Pago Orders payload', () => {
  it('removes the payer CPF before an Order is persisted', () => {
    const order = {
      id: 'order-1',
      payer: {
        email: 'client@test.com',
        identification: { type: 'CPF', number: '12345678909' },
      },
    };

    expect(mercadoPagoOrderForStorage(order)).toEqual({
      id: 'order-1',
      payer: { email: 'client@test.com' },
    });
    expect(order.payer.identification.number).toBe('12345678909');
  });

  it('creates a fixed-value Pix order with a one-day expiration', () => {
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
      type: 'online', processing_mode: 'automatic', total_amount: '19.90', external_reference: 'ride-1',
      description: 'Corrida carro: Origem → Destino',
      items: [{
        title: 'Corrida carro: Origem → Destino',
        description: 'Viagem | Origem: Origem | Destino: Destino',
        external_code: 'ride-1',
        quantity: 1,
        unit_price: '19.90',
      }],
      payer: {
        email: 'client@test.com',
        first_name: 'Maria',
        last_name: 'Silva',
      },
      transactions: { payments: [{ amount: '19.90', payment_method: { id: 'pix', type: 'bank_transfer' }, expiration_time: 'P1D' }] },
    });
  });

  it('keeps card data tokenized and extracts Pix instructions', () => {
    const payload = createOrderPayload({
      amount: 30,
      serviceId: 'ride-2',
      payerEmail: 'client@test.com',
      card: {
        cardToken: 'tokenized-card', paymentMethodId: 'master', paymentMethodType: 'credit_card', installments: 2,
      },
      ride: {
        title: 'Viagem',
        category: 'moto',
        originAddress: 'Origem',
        destinationAddress: 'Destino',
        passengerName: 'Maria Silva',
        identificationNumber: '12345678909',
      },
    });
    expect(payload).toMatchObject({
      payer: { identification: { type: 'CPF', number: '12345678909' } },
      items: [{ unit_price: '30.00', external_code: 'ride-2' }],
      transactions: { payments: [{ payment_method: { token: 'tokenized-card', id: 'master', installments: 2 } }] },
    });
    const result = checkoutResultFromOrder({ id: 'order-1', transactions: { payments: [{ status: 'pending', payment_method: { qr_code: 'copy-paste', ticket_url: 'https://ticket' } }] } });
    expect(result.pix?.qrCode).toBe('copy-paste');
    expect(paymentStatusFromOrder({ transactions: { payments: [{ status: 'approved' }] } })).toBe('PAID');
    expect(paymentStatusFromOrder({
      status: 'processed',
      status_detail: 'accredited',
      transactions: { payments: [{ status: 'processed', status_detail: 'accredited' }] },
    })).toBe('PAID');
    expect(paymentStatusFromOrder({ status: 'failed' })).toBe('FAILED');
    expect(paymentStatusFromOrder({ status: 'expired' })).toBe('FAILED');
    expect(paymentStatusFromOrder({ status: 'action_required', status_detail: 'pending_challenge' })).toBe('PENDING');
  });

  it('creates a manual-capture authorization for credit-card rides', () => {
    const payload = createOrderPayload({
      amount: 10,
      serviceId: 'ride-3',
      payerEmail: 'client@test.com',
      card: {
        cardToken: 'tokenized-card',
        paymentMethodId: 'visa',
        paymentMethodType: 'credit_card',
      },
      captureMode: 'manual',
      ride: {
        title: 'Viagem',
        category: 'carro',
        originAddress: 'Origem',
        destinationAddress: 'Destino',
        passengerName: 'Maria Silva',
        identificationNumber: '12345678909',
      },
    });

    expect(payload).toMatchObject({
      processing_mode: 'automatic',
      capture_mode: 'manual',
      total_amount: '10.00',
      transactions: {
        payments: [{
          amount: '10.00',
          payment_method: { id: 'visa', type: 'credit_card', token: 'tokenized-card' },
        }],
      },
    });
  });

  it('maps chargebacks according to the transaction outcome', () => {
    expect(paymentStatusFromOrder({
      status: 'charged_back',
      status_detail: 'in_process',
      transactions: { payments: [{ status: 'charged_back', status_detail: 'in_process' }] },
    })).toBe('PENDING');
    expect(paymentStatusFromOrder({
      status: 'charged_back',
      status_detail: 'settled',
      transactions: { payments: [{ status: 'charged_back', status_detail: 'settled' }] },
    })).toBe('REFUNDED');
    expect(paymentStatusFromOrder({
      status: 'charged_back',
      status_detail: 'reimbursed',
      transactions: { payments: [{ status: 'charged_back', status_detail: 'reimbursed' }] },
    })).toBe('PAID');
    expect(paymentStatusFromOrder({ status: 'charged_back', status_detail: 'settled' })).toBe('PENDING');
  });

  it('recognizes an authorized order awaiting capture', () => {
    expect(paymentStatusFromOrder({
      status: 'action_required',
      status_detail: 'waiting_capture',
      transactions: {
        payments: [{
          status: 'action_required',
          status_detail: 'waiting_capture',
        }],
      },
    })).toBe('AUTHORIZED');
  });
});
