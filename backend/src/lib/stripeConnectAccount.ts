import Stripe from 'stripe';
import type { StoredConnectProfile } from './connectProfile';
import { config } from './config';
import { getStripe } from './stripe';

const stripeV2ApiOptions = { apiVersion: '2026-09-30.preview' as const };

type MinimalConnectAccountInput = {
  userId: string;
  email: string;
  phone: string;
  profile: StoredConnectProfile;
  acceptedAt: Date;
  ip: string;
  userAgent?: string;
};

export type StripeConnectAccountStatus = {
  connected: boolean;
  detailsSubmitted: boolean;
  transfersEnabled: boolean;
  payoutsEnabled: boolean;
  requirementsDue: string[];
  requirementsPastDue: string[];
  requirementsPendingVerification: string[];
  requirementsEventuallyDue: string[];
  requirementErrors: { requirement: string; reason: string; code: string }[];
  disabledReason: string | null;
};

export function normalizeBrazilianPhone(value: string): string | null {
  const trimmed = value.trim();
  let digits = trimmed.replace(/\D/g, '');
  const international = trimmed.startsWith('+') || digits.startsWith('00');

  if (digits.startsWith('00')) digits = digits.slice(2);

  if (international) {
    if (!digits.startsWith('55')) return null;
    digits = digits.slice(2);
  } else if (digits.startsWith('55') && (digits.length === 12 || digits.length === 13)) {
    digits = digits.slice(2);
  }

  if (!/^[1-9]\d{9,10}$/.test(digits)) return null;
  const areaCode = Number(digits.slice(0, 2));
  if (areaCode < 11 || areaCode > 99) return null;
  return `+55${digits}`;
}

export function stripeConnectUserMessage(param?: string): string {
  if (param?.includes('phone')) {
    return 'A Stripe não aceitou o telefone. Confira o número completo com DDD e tente novamente.';
  }
  if (param?.includes('id_number') || param?.includes('cpf')) {
    return 'A Stripe não aceitou o CPF. Confira o documento informado e tente novamente.';
  }
  if (param?.includes('address')) {
    return 'A Stripe não aceitou o endereço. Confira os campos e tente novamente.';
  }
  return 'A Stripe recusou os dados enviados. Confira seu cadastro e tente novamente.';
}

export class StripeConnectAccountError extends Error {
  constructor(
    readonly stripeCode?: string,
    readonly stripeType?: string,
    readonly stripeRawType?: string,
    readonly stripeParam?: string,
    readonly stripeStatusCode?: number,
    readonly requestId?: string,
  ) {
    super('A Stripe não conseguiu criar a conta de recebimento.');
    this.name = 'StripeConnectAccountError';
  }
}

export class StripeConnectConfigurationError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'StripeConnectConfigurationError';
  }
}

function sandboxDefaults() {
  const businessUrl = config.stripeSandboxConnectBusinessUrl;
  const mcc = config.stripeSandboxConnectMcc;
  const monthlyEstimatedRevenueAmount =
    config.stripeSandboxConnectMonthlyEstimatedRevenueAmount;
  const monthlyEstimatedRevenueCurrency =
    config.stripeSandboxConnectMonthlyEstimatedRevenueCurrency;
  if (
    !businessUrl ||
    !URL.canParse(businessUrl) ||
    new URL(businessUrl).protocol !== 'https:' ||
    new URL(businessUrl).username ||
    new URL(businessUrl).password ||
    !mcc ||
    !/^\d{4}$/.test(mcc) ||
    !Number.isSafeInteger(monthlyEstimatedRevenueAmount) ||
    monthlyEstimatedRevenueAmount < 0 ||
    !monthlyEstimatedRevenueCurrency ||
    !/^[a-z]{3}$/.test(monthlyEstimatedRevenueCurrency)
  ) {
    throw new StripeConnectConfigurationError(
      'A configuração de onboarding Connect sandbox está incompleta na VPS.',
    );
  }
  return {
    businessUrl,
    mcc,
    monthlyEstimatedRevenueAmount,
    monthlyEstimatedRevenueCurrency,
  };
}

function addressForStripe(profile: StoredConnectProfile) {
  return {
    country: 'BR',
    line1: `${profile.address.line1}, ${profile.address.number}`,
    line2: profile.address.complement || undefined,
    city: profile.address.city,
    state: profile.address.state,
    postal_code: profile.address.postalCode,
  };
}

export async function createMinimalStripeConnectAccount(
  input: MinimalConnectAccountInput,
): Promise<string> {
  if (!config.stripeSecretKey) {
    throw new StripeConnectConfigurationError('Stripe não está configurado.');
  }
  const stripe = getStripe();

  try {
    if (config.stripeSecretKey.startsWith('sk_test_')) {
      const defaults = sandboxDefaults();
      const identity = {
        country: 'BR',
        entity_type: 'individual' as const,
        individual: {
          given_name: input.profile.givenName,
          surname: input.profile.surname,
          email: input.email,
          phone: input.phone,
          id_numbers: [{ type: 'br_cpf' as const, value: input.profile.cpf }],
          address: addressForStripe(input.profile),
        },
        attestations: {
          terms_of_service: {
            account: {
              date: input.acceptedAt.toISOString(),
              ip: input.ip,
              ...(input.userAgent ? { user_agent: input.userAgent } : {}),
            },
          },
        },
        business_details: {
          monthly_estimated_revenue: {
            amount: {
              value: defaults.monthlyEstimatedRevenueAmount,
              currency: defaults.monthlyEstimatedRevenueCurrency,
            },
          },
        },
      };
      const params: Stripe.V2.Core.AccountCreateParams = {
        contact_email: input.email,
        contact_phone: input.phone,
        identity,
        configuration: {
          recipient: {
            capabilities: {
              stripe_balance: { stripe_transfers: { requested: true } },
            },
          },
          merchant: { mcc: defaults.mcc, support: { phone: input.phone } },
        },
        defaults: {
          responsibilities: {
            fees_collector: 'application',
            losses_collector: 'stripe',
          },
          profile: {
            business_url: defaults.businessUrl,
            product_description:
              'Serviços de transporte de passageiros prestados por motorista parceiro da plataforma VeloDireto.',
          },
        },
        dashboard: 'express',
        metadata: { user_id: input.userId },
        include: ['configuration.recipient', 'identity', 'requirements'],
      };
      const account = await stripe.v2.core.accounts.create(params, {
        ...stripeV2ApiOptions,
        idempotencyKey: `provider-user:${input.userId}:stripe-connect-account`,
      });
      return account.id;
    }

    const account = await stripe.accounts.create(
      {
        country: 'BR',
        email: input.email,
        business_type: 'individual',
        individual: {
          first_name: input.profile.givenName,
          last_name: input.profile.surname,
          email: input.email,
          phone: input.phone,
          id_number: input.profile.cpf,
          address: addressForStripe(input.profile),
        },
        controller: {
          fees: { payer: 'application' },
          losses: { payments: 'application' },
          requirement_collection: 'application',
          stripe_dashboard: { type: 'none' },
        },
        capabilities: { transfers: { requested: true } },
        tos_acceptance: {
          date: Math.floor(input.acceptedAt.getTime() / 1000),
          ip: input.ip,
          ...(input.userAgent ? { user_agent: input.userAgent } : {}),
        },
        metadata: { user_id: input.userId },
      },
      { idempotencyKey: `provider-user:${input.userId}:stripe-connect-account` },
    );
    return account.id;
  } catch (error) {
    if (error instanceof Stripe.errors.StripeError) {
      throw new StripeConnectAccountError(
        error.code,
        error.type,
        error.rawType,
        error.param,
        error.statusCode,
        error.requestId,
      );
    }
    throw error;
  }
}

export async function stripeAccountTransfersEnabled(
  accountId: string,
): Promise<boolean> {
  const stripe = getStripe();
  if (config.stripeSecretKey?.startsWith('sk_test_')) {
    const account = await stripe.v2.core.accounts.retrieve(
      accountId,
      { include: ['configuration.recipient'] },
      stripeV2ApiOptions,
    );
    return (
      account.configuration?.recipient?.capabilities?.stripe_balance
        ?.stripe_transfers?.status === 'active'
    );
  }
  const account = await stripe.accounts.retrieve(accountId);
  return account.capabilities?.transfers === 'active';
}

export async function getStripeConnectAccountStatus(
  accountId: string,
): Promise<StripeConnectAccountStatus> {
  const stripe = getStripe();
  if (config.stripeSecretKey?.startsWith('sk_test_')) {
    const account = await stripe.v2.core.accounts.retrieve(
      accountId,
      { include: ['configuration.recipient', 'requirements'] },
      stripeV2ApiOptions,
    );
    const entries = account.requirements?.entries ?? [];
    const requirementsDue = entries
      .filter((entry) => entry.awaiting_action_from === 'user')
      .map((entry) => entry.description);
    const requirementsPendingVerification = entries
      .filter((entry) => entry.awaiting_action_from === 'stripe')
      .map((entry) => entry.description);
    const transfersEnabled =
      account.configuration?.recipient?.capabilities?.stripe_balance
        ?.stripe_transfers?.status === 'active';
    return {
      connected: true,
      detailsSubmitted: requirementsDue.length === 0,
      transfersEnabled,
      payoutsEnabled: transfersEnabled,
      requirementsDue,
      requirementsPastDue: [],
      requirementsPendingVerification,
      requirementsEventuallyDue: [],
      requirementErrors: [],
      disabledReason: null,
    };
  }

  const account = await stripe.accounts.retrieve(accountId);
  const requirements = account.requirements;
  return {
    connected: true,
    detailsSubmitted: account.details_submitted,
    transfersEnabled: account.capabilities?.transfers === 'active',
    payoutsEnabled: account.payouts_enabled,
    requirementsDue: requirements?.currently_due ?? [],
    requirementsPastDue: requirements?.past_due ?? [],
    requirementsPendingVerification: requirements?.pending_verification ?? [],
    requirementsEventuallyDue: requirements?.eventually_due ?? [],
    requirementErrors: (requirements?.errors ?? []).map((error) => ({
      requirement: error.requirement,
      reason: error.reason,
      code: error.code,
    })),
    disabledReason: requirements?.disabled_reason ?? null,
  };
}
