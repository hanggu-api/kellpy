import { describe, expect, it } from 'vitest';
import {
  buildPagarmePreAuthorizationPayload,
  buildPagarmeRecipientPayload,
  buildPagarmeSplit,
  isPagarmeRecipientTransactable,
  pagarmePaymentStatus,
} from './pagarme';

describe('Pagar.me ride payments', () => {
  it('creates a pre-authorization from a saved card without card data', () => {
    const payload = buildPagarmePreAuthorizationPayload({
      amountCents: 2_500,
      serviceId: 'ride-123',
      customerId: 'cus_123',
      cardId: 'card_123',
    });

    expect(payload).toMatchObject({
      code: 'ride-123',
      customer_id: 'cus_123',
      items: [{ amount: 2_500, quantity: 1, code: 'ride-123' }],
      payments: [
        {
          payment_method: 'credit_card',
          credit_card: {
            card_id: 'card_123',
            installments: 1,
            operation_type: 'pre_auth',
          },
        },
      ],
    });
    expect(JSON.stringify(payload)).not.toContain('4111111111111111');
  });

  it('splits the captured amount using the existing 2.5% platform fee', () => {
    expect(buildPagarmeSplit(10_000, 'rp_driver', 'rp_platform')).toEqual([
      {
        amount: 9_750,
        recipient_id: 'rp_driver',
        type: 'flat',
        options: {
          charge_processing_fee: false,
          charge_remainder_fee: false,
          liable: false,
        },
      },
      {
        amount: 250,
        recipient_id: 'rp_platform',
        type: 'flat',
        options: {
          charge_processing_fee: true,
          charge_remainder_fee: true,
          liable: true,
        },
      },
    ]);
  });

  it('recognizes authorized, paid and failed Pagar.me charges', () => {
    expect(
      pagarmePaymentStatus({
        charges: [{ status: 'pending', last_transaction: { status: 'authorized_pending_capture' } }],
      }),
    ).toBe('AUTHORIZED');
    expect(pagarmePaymentStatus({ charges: [{ status: 'paid' }] })).toBe('PAID');
    expect(pagarmePaymentStatus({ charges: [{ status: 'failed' }] })).toBe('FAILED');
  });

  it('allows only recipient states that can transact', () => {
    expect(isPagarmeRecipientTransactable('registration')).toBe(true);
    expect(isPagarmeRecipientTransactable('affiliation')).toBe(true);
    expect(isPagarmeRecipientTransactable('active')).toBe(true);
    expect(isPagarmeRecipientTransactable('refused')).toBe(false);
    expect(isPagarmeRecipientTransactable(null)).toBe(false);
  });

  it('creates an individual recipient without storing its personal or bank details', () => {
    const payload = buildPagarmeRecipientPayload({
      providerId: 'provider-123',
      name: 'Motorista',
      email: 'driver@example.com',
      cpf: '12345678901',
      birthdate: '1990-01-02',
      monthlyIncomeCents: 250_000,
      occupation: 'Motorista',
      phoneDdd: '99',
      phoneNumber: '999999999',
      address: {
        street: 'Rua Central',
        number: '10',
        neighborhood: 'Centro',
        city: 'Imperatriz',
        state: 'MA',
        zipCode: '65900000',
        complement: '',
      },
      bankAccount: {
        holderName: 'Motorista',
        bankCode: '001',
        branchNumber: '1234',
        branchCheckDigit: '0',
        accountNumber: '12345',
        accountCheckDigit: '1',
        type: 'checking',
      },
    });

    expect(payload).toMatchObject({
      code: 'provider:provider-123',
      register_information: {
        type: 'individual',
        document: '12345678901',
        monthly_income: 250_000,
      },
      default_bank_account: {
        holder_type: 'individual',
        holder_document: '12345678901',
        bank: '001',
      },
    });
    expect(JSON.stringify(payload)).not.toContain('4111111111111111');
  });
});
