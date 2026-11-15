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

type ProviderProfileInput = {
  name: string;
  email: string | null;
  phone: string | null;
  bio?: string;
  serviceAreaRadiusKm: number;
  connectProfile: ProviderConnectRegistration;
  ip: string;
  userAgent?: string;
};

type ProviderCreationInput = ProviderProfileInput & { userId: string };

type ProviderRegistrationInput = Omit<ProviderCreationInput, 'userId'> & {
  passwordHash: string;
};

type BasicProviderRegistrationInput = {
  name: string;
  email: string;
  phone: string;
  passwordHash: string;
  serviceAreaRadiusKm: number;
  vehicleType?: 'carro' | 'moto';
  vehicleBrand?: string;
  vehicleModel?: string;
  vehicleColor?: string;
  vehicleYear?: string;
  vehiclePlate?: string;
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

function prepareConnectProfile(input: ProviderProfileInput) {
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
  return {
    profile,
    acceptedAt,
    encryptedProfile: encryptConnectProfile(profile),
  };
}

type CreatedProvider = Pick<
  Awaited<ReturnType<typeof prisma.provider.create>>,
  'id'
>;

async function finishConnectOnboarding(
  provider: CreatedProvider,
  input: ProviderCreationInput,
  profile: ReturnType<typeof prepareConnectProfile>['profile'],
  acceptedAt: Date,
) {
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

export async function createProviderWithConnectAccount(
  input: ProviderCreationInput,
) {
  const { profile, acceptedAt, encryptedProfile } =
    prepareConnectProfile(input);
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

  return finishConnectOnboarding(provider, input, profile, acceptedAt);
}

export async function createProviderUserWithConnectAccount(
  input: ProviderRegistrationInput,
) {
  const { profile, acceptedAt, encryptedProfile } =
    prepareConnectProfile(input);
  const { user, provider } = await prisma.$transaction(async (tx) => {
    const user = await tx.user.create({
      data: {
        name: input.name,
        email: input.email,
        phone: input.phone,
        passwordHash: input.passwordHash,
        role: 'PROVIDER',
      },
    });
    const provider = await tx.provider.create({
      data: {
        userId: user.id,
        bio: input.bio,
        serviceAreaRadiusKm: input.serviceAreaRadiusKm,
        stripeConnectProfileEncrypted: encryptedProfile,
        stripeConnectTermsAcceptedAt: acceptedAt,
      },
    });
    return { user, provider };
  });
  const onboarding = await finishConnectOnboarding(
    provider,
    { ...input, userId: user.id },
    profile,
    acceptedAt,
  );
  return { user, ...onboarding };
}

export async function createProviderUser(input: BasicProviderRegistrationInput) {
  const { user, provider } = await prisma.$transaction(async (tx) => {
    const user = await tx.user.create({
      data: {
        name: input.name,
        email: input.email,
        phone: input.phone,
        passwordHash: input.passwordHash,
        role: 'PROVIDER',
      },
    });
    const provider = await tx.provider.create({
      data: {
        userId: user.id,
        serviceAreaRadiusKm: input.serviceAreaRadiusKm,
        ...(input.vehicleType
          ? {
              vehicleType: input.vehicleType,
              vehicleBrand: input.vehicleBrand,
              vehicleModel: input.vehicleModel,
              vehicleColor: input.vehicleColor,
              vehicleYear: input.vehicleYear,
              vehiclePlate: input.vehiclePlate,
            }
          : {}),
      },
    });
    if (input.vehicleType) {
      await tx.providerService.create({
        data: {
          providerId: provider.id,
          category: input.vehicleType,
          title:
            input.vehicleType === 'moto'
              ? 'Viagem de moto'
              : 'Viagem de carro',
        },
      });
    }
    return { user, provider };
  });
  return { user, provider };
}

export async function createProviderProfile(input: {
  userId: string;
  bio?: string;
  serviceAreaRadiusKm: number;
}) {
  return prisma.$transaction(async (tx) => {
    const provider = await tx.provider.create({
      data: {
        userId: input.userId,
        bio: input.bio,
        serviceAreaRadiusKm: input.serviceAreaRadiusKm,
      },
    });
    await tx.user.update({
      where: { id: input.userId },
      data: { role: 'PROVIDER' },
    });
    return provider;
  });
}
