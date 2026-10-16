import Stripe from 'stripe';
import { afterEach, describe, expect, it, vi } from 'vitest';

const stripeAccountMock = vi.hoisted(() => ({
  config: {
    stripeSecretKey: 'sk_test_connect',
    stripeSandboxConnectBusinessUrl: 'https://example.test',
    stripeSandboxConnectMcc: '4121',
    stripeSandboxConnectMonthlyEstimatedRevenueAmount: 500000,
    stripeSandboxConnectMonthlyEstimatedRevenueCurrency: 'brl',
  },
  stripe: {
    accounts: { create: vi.fn(), retrieve: vi.fn() },
    v2: { core: { accounts: { create: vi.fn(), retrieve: vi.fn() } } },
  },
}));

vi.mock('./config', () => ({ config: stripeAccountMock.config }));
vi.mock('./stripe', () => ({ getStripe: () => stripeAccountMock.stripe }));

import {
  createMinimalStripeConnectAccount,
  getStripeConnectAccountStatus,
  normalizeBrazilianPhone,
  StripeConnectAccountError,
  stripeAccountTransfersEnabled,
} from './stripeConnectAccount';

const input = {
  userId: 'driver-1',
  email: 'driver@example.test',
  phone: '+5511999999999',
  profile: {
    givenName: 'Maria',
    surname: 'Silva',
    cpf: '52998224725',
    address: {
      line1: 'Rua das Flores',
      number: '123',
      complement: '',
      city: 'São Paulo',
      state: 'SP',
      postalCode: '01001000',
    },
    consent: true as const,
  },
  acceptedAt: new Date('2026-10-08T12:00:00.000Z'),
  ip: '203.0.113.10',
  userAgent: 'VeloDireto/1.0',
};

afterEach(() => {
  vi.clearAllMocks();
  stripeAccountMock.config.stripeSecretKey = 'sk_test_connect';
});

describe('minimal Stripe Connect account', () => {
  it('normalizes Brazilian contact numbers and rejects incomplete or foreign numbers', () => {
    expect(normalizeBrazilianPhone('(98) 91234-5678')).toBe('+5598912345678');
    expect(normalizeBrazilianPhone('+55 11 99999-9999')).toBe('+5511999999999');
    expect(normalizeBrazilianPhone('91234-5678')).toBeNull();
    expect(normalizeBrazilianPhone('+1 415 555 2671')).toBeNull();
  });

  it('creates a sandbox recipient with encrypted-profile identity data and no bank account', async () => {
    stripeAccountMock.stripe.v2.core.accounts.create.mockResolvedValue({
      id: 'acct_minimal_test',
    });

    await expect(createMinimalStripeConnectAccount(input)).resolves.toBe(
      'acct_minimal_test',
    );

    const [params, options] =
      stripeAccountMock.stripe.v2.core.accounts.create.mock.calls[0] ?? [];
    expect(params).toMatchObject({
      contact_email: input.email,
      contact_phone: input.phone,
      identity: {
        individual: {
          given_name: 'Maria',
          surname: 'Silva',
          phone: input.phone,
          id_numbers: [{ type: 'br_cpf', value: '52998224725' }],
          address: {
            country: 'BR',
            line1: 'Rua das Flores, 123',
            city: 'São Paulo',
            state: 'SP',
            postal_code: '01001000',
          },
        },
        attestations: {
          terms_of_service: {
            account: {
              date: input.acceptedAt.toISOString(),
              ip: input.ip,
              user_agent: input.userAgent,
            },
          },
        },
        business_details: {
          monthly_estimated_revenue: {
            amount: { value: 500000, currency: 'brl' },
          },
        },
      },
      configuration: {
        recipient: {
          capabilities: {
            stripe_balance: { stripe_transfers: { requested: true } },
          },
        },
        merchant: { mcc: '4121', support: { phone: input.phone } },
      },
    });
    expect(params).not.toHaveProperty('external_account');
    expect(params.identity.individual).not.toHaveProperty('date_of_birth');
    expect(params.configuration.merchant).not.toHaveProperty('capabilities');
    expect(options).toMatchObject({
      idempotencyKey: 'provider-user:driver-1:stripe-connect-account',
    });
  });

  it('checks transfer readiness for sandbox and live accounts', async () => {
    stripeAccountMock.stripe.v2.core.accounts.retrieve.mockResolvedValue({
      configuration: {
        recipient: {
          capabilities: {
            stripe_balance: { stripe_transfers: { status: 'active' } },
          },
        },
      },
    });
    await expect(stripeAccountTransfersEnabled('acct_test')).resolves.toBe(true);

    stripeAccountMock.config.stripeSecretKey = 'sk_live_connect';
    stripeAccountMock.stripe.accounts.retrieve.mockResolvedValue({
      capabilities: { transfers: 'pending' },
    });
    await expect(stripeAccountTransfersEnabled('acct_live')).resolves.toBe(
      false,
    );
  });

  it('returns detailed sandbox requirements without exposing identity data', async () => {
    stripeAccountMock.stripe.v2.core.accounts.retrieve.mockResolvedValue({
      configuration: {
        recipient: {
          capabilities: {
            stripe_balance: { stripe_transfers: { status: 'pending' } },
          },
        },
      },
      requirements: {
        entries: [
          { awaiting_action_from: 'user', description: 'Confirme seu documento' },
          { awaiting_action_from: 'stripe', description: 'Análise de identidade' },
        ],
      },
    });

    await expect(getStripeConnectAccountStatus('acct_test')).resolves.toMatchObject({
      connected: true,
      detailsSubmitted: false,
      transfersEnabled: false,
      requirementsDue: ['Confirme seu documento'],
      requirementsPendingVerification: ['Análise de identidade'],
      requirementsPastDue: [],
      requirementErrors: [],
    });
  });

  it('preserves safe Stripe request metadata when account creation is rejected', async () => {
    const stripeError = Object.assign(
      new Stripe.errors.StripeInvalidRequestError({
        type: 'invalid_request_error',
        message: 'Invalid Connect account parameter',
        code: 'parameter_invalid',
        param: 'identity.individual.id_numbers[0].value',
      }),
      { requestId: 'req_connect_invalid', statusCode: 400 },
    );
    stripeAccountMock.stripe.v2.core.accounts.create.mockRejectedValue(
      stripeError,
    );

    await expect(createMinimalStripeConnectAccount(input)).rejects.toMatchObject<
      Partial<StripeConnectAccountError>
    >({
      stripeCode: 'parameter_invalid',
      stripeType: 'StripeInvalidRequestError',
      stripeRawType: 'invalid_request_error',
      stripeParam: 'identity.individual.id_numbers[0].value',
      stripeStatusCode: 400,
      requestId: 'req_connect_invalid',
    });
  });
});
