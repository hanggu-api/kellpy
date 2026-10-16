import { afterEach, describe, expect, it, vi } from 'vitest';

const customerMock = vi.hoisted(() => ({
  findUser: vi.fn(),
  updateUser: vi.fn(),
  retrieve: vi.fn(),
  create: vi.fn(),
}));

vi.mock('./config', () => ({
  config: { stripeSecretKey: 'sk_test_customer_recovery' },
}));
vi.mock('./prisma', () => ({
  prisma: {
    user: {
      findUnique: customerMock.findUser,
      update: customerMock.updateUser,
    },
  },
}));
vi.mock('stripe', () => ({
  default: class {
    customers = {
      retrieve: customerMock.retrieve,
      create: customerMock.create,
    };
  },
}));

import { ensureStripeCustomer } from './stripe';

afterEach(() => {
  vi.clearAllMocks();
});

describe('Stripe customer recovery', () => {
  it('recreates a customer missing from the active Stripe environment', async () => {
    customerMock.findUser.mockResolvedValue({
      id: 'client-1',
      email: 'client@example.test',
      name: 'Client Test',
      stripeCustomerId: 'cus_from_previous_environment',
      stripeDefaultPaymentMethodId: 'pm_from_previous_environment',
    });
    customerMock.retrieve.mockRejectedValueOnce(
      Object.assign(new Error('No such customer'), {
        code: 'resource_missing',
        statusCode: 404,
      }),
    );
    customerMock.create.mockResolvedValueOnce({ id: 'cus_recreated' });
    customerMock.updateUser.mockResolvedValueOnce({});

    await expect(ensureStripeCustomer('client-1')).resolves.toBe(
      'cus_recreated',
    );

    expect(customerMock.create).toHaveBeenCalledWith(
      {
        email: 'client@example.test',
        name: 'Client Test',
        metadata: { user_id: 'client-1' },
      },
      {
        idempotencyKey:
          'user:client-1:stripe-customer:recovery:cus_from_previous_environment',
      },
    );
    expect(customerMock.updateUser).toHaveBeenCalledWith({
      where: { id: 'client-1' },
      data: {
        stripeCustomerId: 'cus_recreated',
        stripeDefaultPaymentMethodId: null,
      },
    });
  });

  it('does not replace a Stripe customer for unrelated retrieval errors', async () => {
    customerMock.findUser.mockResolvedValue({
      id: 'client-1',
      email: null,
      name: 'Client Test',
      stripeCustomerId: 'cus_existing',
      stripeDefaultPaymentMethodId: null,
    });
    customerMock.retrieve.mockRejectedValueOnce(
      Object.assign(new Error('Stripe unavailable'), {
        code: 'api_error',
        statusCode: 500,
      }),
    );

    await expect(ensureStripeCustomer('client-1')).rejects.toThrow(
      'Stripe unavailable',
    );
    expect(customerMock.create).not.toHaveBeenCalled();
    expect(customerMock.updateUser).not.toHaveBeenCalled();
  });
});
