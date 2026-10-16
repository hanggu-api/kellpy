import { prisma } from './prisma';
import type { ProviderConnectRegistration } from './connectProfile';
import { encryptConnectProfile } from './connectProfileEncryption';
import {
  createMinimalStripeConnectAccount,
  normalizeBrazilianPhone,
  StripeConnectAccountError,
  StripeConnectConfigurationError,
  stripeConnectUserMessage,
} from './stripeConnectAccount';

type ProviderCreationInput = {
  userId: string;
  name: string;
  email: string | null;
  phone: string | null;
  bio?: string;
  serviceAreaRadiusKm: number;
  connectProfile: ProviderConnectRegistration;
  ip: string;
  userAgent?: string;
};

type OnboardingFailure = {
  code: string;
  type?: string;
  param?: string;
  status?: number;
  requestId?: string;
  message: string;
};

export class ProviderStripeOnboardingError extends Error {
  constructor(
    readonly stripeCode?: string,
    readonly stripeType?: string,
    readonly stripeRawType?: string,
    readonly stripeParam?: string,
    readonly stripeStatusCode?: number,
    readonly requestId?: string,
  ) {
    super('A Stripe não conseguiu criar a conta de recebimento.');
    this.name = 'ProviderStripeOnboardingError';
  }
}

function stripeFailure(error: StripeConnectAccountError): OnboardingFailure {
  return {
    code: error.stripeCode ?? 'stripe_connect_error',
    type: error.stripeType,
    param: error.stripeParam,
    status: error.stripeStatusCode,
    requestId: error.requestId,
    message: stripeConnectUserMessage(error.stripeParam),
  };
}

async function saveFailure(
  providerId: string,
  failure: OnboardingFailure,
): Promise<Awaited<ReturnType<typeof prisma.provider.update>>> {
  return prisma.provider.update({
    where: { id: providerId },
    data: {
      stripeConnectLastErrorCode: failure.code,
      stripeConnectLastErrorType: failure.type ?? null,
      stripeConnectLastErrorParam: failure.param ?? null,
      stripeConnectLastErrorStatus: failure.status ?? null,
      stripeConnectLastErrorRequestId: failure.requestId ?? null,
      stripeConnectLastErrorMessage: failure.message,
      stripeConnectLastErrorAt: new Date(),
    },
  });
}

export async function createProviderWithConnectAccount(
  input: ProviderCreationInput,
) {
  const nameParts = input.name.trim().split(/\s+/);
  if (nameParts.length < 2) {
    throw new Error('O cadastro validado deve incluir nome e sobrenome.');
  }

  const profile = {
    ...input.connectProfile,
    givenName: nameParts[0],
    surname: nameParts.slice(1).join(' '),
    consent: true as const,
  };
  const acceptedAt = new Date();
  const encryptedProfile = encryptConnectProfile(profile);
  const provider = await prisma.$transaction(async (tx) => {
    const created = await tx.provider.create({
      data: {
        userId: input.userId,
        bio: input.bio,
        serviceAreaRadiusKm: input.serviceAreaRadiusKm,
        stripeConnectProfileEncrypted: encryptedProfile,
        stripeConnectTermsAcceptedAt: acceptedAt,
      },
    });
    await tx.user.update({
      where: { id: input.userId },
      data: { role: 'PROVIDER' },
    });
    return created;
  });

  const phone = normalizeBrazilianPhone(input.phone ?? '');
  let failure: OnboardingFailure | null = null;
  if (!input.email) {
    failure = {
      code: 'email_required',
      param: 'contact_email',
      status: 400,
      message: 'Informe um e-mail válido para concluir a conta Stripe.',
    };
  } else if (!phone) {
    failure = {
      code: 'invalid_phone',
      param: 'contact_phone',
      status: 400,
      message: 'Confira o telefone completo com DDD para concluir a conta Stripe.',
    };
  } else if (!input.ip) {
    failure = {
      code: 'terms_acceptance_ip_required',
      param: 'tos_acceptance.ip',
      status: 400,
      message: 'Não foi possível registrar o aceite. Verifique sua conexão e tente novamente.',
    };
  } else {
    try {
      const stripeAccountId = await createMinimalStripeConnectAccount({
        userId: input.userId,
        email: input.email,
        phone,
        profile,
        acceptedAt,
        ip: input.ip,
        userAgent: input.userAgent,
      });
      const updatedProvider = await prisma.provider.update({
        where: { id: provider.id },
        data: {
          stripeAccountId,
          stripeConnectLastErrorCode: null,
          stripeConnectLastErrorType: null,
          stripeConnectLastErrorParam: null,
          stripeConnectLastErrorStatus: null,
          stripeConnectLastErrorRequestId: null,
          stripeConnectLastErrorMessage: null,
          stripeConnectLastErrorAt: null,
        },
      });
      return { provider: updatedProvider, stripeConnected: true };
    } catch (error) {
      if (error instanceof StripeConnectAccountError) {
        failure = stripeFailure(error);
      } else if (error instanceof StripeConnectConfigurationError) {
        failure = {
          code: 'stripe_configuration_error',
          message: 'O recebimento está temporariamente indisponível. Tente novamente mais tarde.',
        };
      } else {
        throw error;
      }
    }
  }

  const pendingProvider = await saveFailure(provider.id, failure);
  return { provider: pendingProvider, stripeConnected: false };
}
