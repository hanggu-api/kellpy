import { afterEach, describe, expect, it, vi } from 'vitest';

const onboardingMock = vi.hoisted(() => ({
  config: { stripeConnectDataEncryptionKey: 'b'.repeat(64) },
  createStripeAccount: vi.fn(),
  createUser: vi.fn(),
  createProvider: vi.fn(),
  createProviderService: vi.fn(),
  updateProvider: vi.fn(),
  updateUser: vi.fn(),
}));

vi.mock('./config', () => ({ config: onboardingMock.config }));
vi.mock('./stripeConnectAccount', () => ({
  createMinimalStripeConnectAccount: onboardingMock.createStripeAccount,
  normalizeBrazilianPhone: (value: string) => {
    const digits = value.replace(/\D/g, '').replace(/^55(?=\d{10,11}$)/, '');
    return /^[1-9]\d{9,10}$/.test(digits) ? `+55${digits}` : null;
  },
  stripeConnectUserMessage: () => 'A Stripe recusou os dados enviados.',
  StripeConnectAccountError: class StripeConnectAccountError extends Error {
    constructor(
      readonly stripeCode?: string,
      readonly stripeType?: string,
      readonly stripeRawType?: string,
      readonly stripeParam?: string,
      readonly stripeStatusCode?: number,
      readonly requestId?: string,
    ) {
      super();
    }
  },
  StripeConnectConfigurationError: class StripeConnectConfigurationError extends Error {},
}));
vi.mock('./prisma', () => ({
  prisma: {
    $transaction: (callback: (tx: unknown) => Promise<unknown>) =>
      callback({
        provider: { create: onboardingMock.createProvider },
        providerService: { create: onboardingMock.createProviderService },
        user: {
          create: onboardingMock.createUser,
          update: onboardingMock.updateUser,
        },
      }),
    provider: { update: onboardingMock.updateProvider },
  },
}));

import {
  createProviderProfile,
  createProviderUser,
  createProviderUserWithConnectAccount,
  createProviderWithConnectAccount,
} from './providerOnboarding';
import { StripeConnectAccountError } from './stripeConnectAccount';
import { decryptConnectProfile } from './connectProfileEncryption';

afterEach(() => vi.clearAllMocks());

describe('Point-first provider registration', () => {
  it('creates driver accounts and profiles without starting Stripe onboarding', async () => {
    onboardingMock.createUser.mockResolvedValue({
      id: 'driver-3',
      name: 'Maria Silva',
      email: 'maria@example.test',
      phone: '+5598912345678',
      role: 'PROVIDER',
    });
    onboardingMock.createProvider.mockResolvedValue({
      id: 'provider-3',
      userId: 'driver-3',
      serviceAreaRadiusKm: 20,
    });

    const result = await createProviderUser({
      name: 'Maria Silva',
      email: 'maria@example.test',
      phone: '+5598912345678',
      passwordHash: 'hashed-password',
      serviceAreaRadiusKm: 20,
    });

    expect(result.provider).toMatchObject({ id: 'provider-3' });
    expect(onboardingMock.createProvider).toHaveBeenCalledWith({
      data: {
        userId: 'driver-3',
        serviceAreaRadiusKm: 20,
      },
    });
    expect(onboardingMock.createStripeAccount).not.toHaveBeenCalled();
  });

  it('saves the submitted vehicle details and creates its ride service in registration', async () => {
    onboardingMock.createUser.mockResolvedValue({
      id: 'driver-vehicle',
      name: 'Maria Silva',
      email: 'maria@example.test',
      phone: '+5598912345678',
      role: 'PROVIDER',
    });
    onboardingMock.createProvider.mockResolvedValue({
      id: 'provider-vehicle',
      userId: 'driver-vehicle',
      serviceAreaRadiusKm: 20,
    });
    onboardingMock.createProviderService.mockResolvedValue({
      id: 'service-vehicle',
    });

    await createProviderUser({
      name: 'Maria Silva',
      email: 'maria@example.test',
      phone: '+5598912345678',
      passwordHash: 'hashed-password',
      serviceAreaRadiusKm: 20,
      vehicleType: 'moto',
      vehicleBrand: 'Honda',
      vehicleModel: 'CG 160 Fan',
      vehicleColor: 'Preto',
      vehicleYear: '2022',
      vehiclePlate: 'ABC1D23',
    });

    expect(onboardingMock.createProvider).toHaveBeenCalledWith({
      data: {
        userId: 'driver-vehicle',
        serviceAreaRadiusKm: 20,
        vehicleType: 'moto',
        vehicleBrand: 'Honda',
        vehicleModel: 'CG 160 Fan',
        vehicleColor: 'Preto',
        vehicleYear: '2022',
        vehiclePlate: 'ABC1D23',
      },
    });
    expect(onboardingMock.createProviderService).toHaveBeenCalledWith({
      data: {
        providerId: 'provider-vehicle',
        category: 'moto',
        title: 'Viagem de moto',
      },
    });
  });

  it('promotes an existing user without requesting payment-provider data', async () => {
    onboardingMock.createProvider.mockResolvedValue({
      id: 'provider-4',
      userId: 'client-4',
      serviceAreaRadiusKm: 15,
    });

    const provider = await createProviderProfile({
      userId: 'client-4',
      bio: 'Motorista',
      serviceAreaRadiusKm: 15,
    });

    expect(provider).toMatchObject({ id: 'provider-4' });
    expect(onboardingMock.updateUser).toHaveBeenCalledWith({
      where: { id: 'client-4' },
      data: { role: 'PROVIDER' },
    });
    expect(onboardingMock.createStripeAccount).not.toHaveBeenCalled();
  });
});

describe('createProviderWithConnectAccount', () => {
  it('creates the minimum Stripe account and stores the profile encrypted with consent', async () => {
    onboardingMock.createStripeAccount.mockResolvedValue('acct_minimal');
    onboardingMock.createProvider.mockResolvedValue({ id: 'provider-1' });
    onboardingMock.updateProvider.mockResolvedValue({
      id: 'provider-1',
      stripeAccountId: 'acct_minimal',
    });

    const result = await createProviderWithConnectAccount({
      userId: 'driver-1',
      name: 'Maria da Silva',
      email: 'maria@example.test',
      phone: '(98) 91234-5678',
      serviceAreaRadiusKm: 20,
      connectProfile: {
        cpf: '52998224725',
        address: {
          line1: 'Rua das Flores',
          number: '123',
          complement: '',
          city: 'São Paulo',
          state: 'SP',
          postalCode: '01001000',
        },
        consent: true,
      },
      ip: '203.0.113.10',
      userAgent: 'Kelpy/1.0',
    });

    expect(result.provider).toMatchObject({ id: 'provider-1' });
    expect(result.stripeConnected).toBe(true);
    expect(onboardingMock.createStripeAccount).toHaveBeenCalledWith(
      expect.objectContaining({
        userId: 'driver-1',
        email: 'maria@example.test',
        phone: '+5598912345678',
        profile: expect.objectContaining({
          givenName: 'Maria',
          surname: 'da Silva',
          cpf: '52998224725',
        }),
        ip: '203.0.113.10',
      }),
    );
    const createData = onboardingMock.createProvider.mock.calls[0]?.[0]?.data;
    expect(createData.stripeAccountId).toBeUndefined();
    expect(createData.stripeConnectProfileEncrypted).not.toContain(
      '52998224725',
    );
    expect(
      decryptConnectProfile(createData.stripeConnectProfileEncrypted),
    ).toMatchObject({
      cpf: '52998224725',
      givenName: 'Maria',
      surname: 'da Silva',
      consent: true,
    });
    expect(createData.stripeConnectTermsAcceptedAt).toBeInstanceOf(Date);
    expect(onboardingMock.updateProvider).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { id: 'provider-1' },
        data: expect.objectContaining({ stripeAccountId: 'acct_minimal' }),
      }),
    );
    expect(onboardingMock.updateUser).toHaveBeenCalledWith({
      where: { id: 'driver-1' },
      data: { role: 'PROVIDER' },
    });
  });

  it('creates a driver user and provider profile in the same transaction', async () => {
    onboardingMock.createUser.mockResolvedValue({
      id: 'driver-2',
      name: 'Maria Silva',
      email: 'maria@example.test',
      phone: '+5598912345678',
      role: 'PROVIDER',
      active: true,
      createdAt: new Date('2026-10-16T12:00:00.000Z'),
      sessionVersion: 0,
    });
    onboardingMock.createProvider.mockResolvedValue({ id: 'provider-2' });
    onboardingMock.updateProvider.mockResolvedValue({ id: 'provider-2' });

    const result = await createProviderUserWithConnectAccount({
      name: 'Maria Silva',
      email: 'maria@example.test',
      phone: '+5598912345678',
      passwordHash: 'hashed-password',
      serviceAreaRadiusKm: 20,
      connectProfile: {
        cpf: '52998224725',
        address: {
          line1: 'Rua das Flores',
          number: '123',
          complement: '',
          city: 'São Paulo',
          state: 'SP',
          postalCode: '01001000',
        },
        consent: true,
      },
      ip: '203.0.113.10',
    });

    expect(result.user).toMatchObject({
      id: 'driver-2',
      role: 'PROVIDER',
    });
    expect(onboardingMock.createUser).toHaveBeenCalledWith({
      data: {
        name: 'Maria Silva',
        email: 'maria@example.test',
        phone: '+5598912345678',
        passwordHash: 'hashed-password',
        role: 'PROVIDER',
      },
    });
    expect(onboardingMock.createProvider).toHaveBeenCalledWith({
      data: expect.objectContaining({ userId: 'driver-2' }),
    });
    expect(onboardingMock.createStripeAccount).toHaveBeenCalled();
  });

  it('retains the driver profile when a required contact email is missing', async () => {
    onboardingMock.createProvider.mockResolvedValue({ id: 'provider-1' });
    const result = await createProviderWithConnectAccount({
        userId: 'driver-1',
        name: 'Maria Silva',
        email: null,
        phone: '+5511999999999',
        serviceAreaRadiusKm: 20,
        connectProfile: {
          cpf: '52998224725',
          address: {
            line1: 'Rua das Flores',
            number: '123',
            complement: '',
            city: 'São Paulo',
            state: 'SP',
            postalCode: '01001000',
          },
          consent: true,
        },
        ip: '203.0.113.10',
      });
    expect(result.stripeConnected).toBe(false);
    expect(onboardingMock.createStripeAccount).not.toHaveBeenCalled();
    expect(onboardingMock.updateUser).toHaveBeenCalledWith({
      where: { id: 'driver-1' },
      data: { role: 'PROVIDER' },
    });
    expect(onboardingMock.updateProvider).toHaveBeenCalledWith(
      expect.objectContaining({
        where: { id: 'provider-1' },
        data: expect.objectContaining({ stripeConnectLastErrorCode: 'email_required' }),
      }),
    );
  });

  it('retains the driver profile when the phone has no Brazilian area code', async () => {
    onboardingMock.createProvider.mockResolvedValue({ id: 'provider-1' });
    const result = await createProviderWithConnectAccount({
        userId: 'driver-1',
        name: 'Maria Silva',
        email: 'maria@example.test',
        phone: '91234-5678',
        serviceAreaRadiusKm: 20,
        connectProfile: {
          cpf: '52998224725',
          address: {
            line1: 'Rua das Flores',
            number: '123',
            complement: '',
            city: 'São Paulo',
            state: 'SP',
            postalCode: '01001000',
          },
          consent: true,
        },
        ip: '203.0.113.10',
      });
    expect(result.stripeConnected).toBe(false);
    expect(onboardingMock.createStripeAccount).not.toHaveBeenCalled();
    expect(onboardingMock.updateProvider).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({
          stripeConnectLastErrorCode: 'invalid_phone',
          stripeConnectLastErrorParam: 'contact_phone',
        }),
      }),
    );
  });

  it('preserves an already international Brazilian phone number', async () => {
    onboardingMock.createStripeAccount.mockResolvedValue('acct_minimal');
    onboardingMock.createProvider.mockResolvedValue({ id: 'provider-1' });
    onboardingMock.updateProvider.mockResolvedValue({ id: 'provider-1' });

    await createProviderWithConnectAccount({
      userId: 'driver-1',
      name: 'Maria Silva',
      email: 'maria@example.test',
      phone: '+55 (98) 91234-5678',
      serviceAreaRadiusKm: 20,
      connectProfile: {
        cpf: '52998224725',
        address: {
          line1: 'Rua das Flores',
          number: '123',
          complement: '',
          city: 'São Paulo',
          state: 'SP',
          postalCode: '01001000',
        },
        consent: true,
      },
      ip: '203.0.113.10',
    });

    expect(onboardingMock.createStripeAccount).toHaveBeenCalledWith(
      expect.objectContaining({ phone: '+5598912345678' }),
    );
  });

  it('retains safe Stripe diagnostics without exposing the raw message', async () => {
    onboardingMock.createProvider.mockResolvedValue({ id: 'provider-1' });
    onboardingMock.createStripeAccount.mockRejectedValue(
      new StripeConnectAccountError(
        'parameter_invalid',
        'StripeInvalidRequestError',
        'invalid_request_error',
        'identity.individual.id_numbers[0].value',
        400,
        'req_connect_invalid',
      ),
    );

    const result = await createProviderWithConnectAccount({
        userId: 'driver-1',
        name: 'Maria Silva',
        email: 'maria@example.test',
        phone: '+5511999999999',
        serviceAreaRadiusKm: 20,
        connectProfile: {
          cpf: '52998224725',
          address: {
            line1: 'Rua das Flores',
            number: '123',
            complement: '',
            city: 'São Paulo',
            state: 'SP',
            postalCode: '01001000',
          },
          consent: true,
        },
        ip: '203.0.113.10',
      });
    expect(result.stripeConnected).toBe(false);
    expect(onboardingMock.updateProvider).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({
          stripeConnectLastErrorCode: 'parameter_invalid',
          stripeConnectLastErrorType: 'StripeInvalidRequestError',
          stripeConnectLastErrorParam: 'identity.individual.id_numbers[0].value',
          stripeConnectLastErrorStatus: 400,
          stripeConnectLastErrorRequestId: 'req_connect_invalid',
          stripeConnectLastErrorMessage: 'A Stripe recusou os dados enviados.',
        }),
      }),
    );
  });
});
