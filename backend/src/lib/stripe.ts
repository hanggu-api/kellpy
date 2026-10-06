import Stripe from 'stripe';
import { config } from './config';
import { prisma } from './prisma';

let client: Stripe | null = null;

export function getStripe(): Stripe {
  if (!config.stripeSecretKey) {
    throw new Error('Stripe não está configurado');
  }
  client ??= new Stripe(config.stripeSecretKey);
  return client;
}

export function toStripeCents(amount: unknown): number {
  const value = typeof amount === 'number' ? amount : Number(String(amount ?? 0));
  if (!Number.isFinite(value) || value <= 0) return 0;
  return Math.round(value * 100);
}

export async function ensureStripeCustomer(userId: string): Promise<string> {
  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: { id: true, email: true, name: true, stripeCustomerId: true },
  });
  if (!user) throw new Error('Passageiro não encontrado para configurar o cartão');
  if (user.stripeCustomerId) return user.stripeCustomerId;

  const customer = await getStripe().customers.create({
    ...(user.email ? { email: user.email } : {}),
    name: user.name,
    metadata: { user_id: user.id },
  }, { idempotencyKey: `user:${user.id}:stripe-customer` });
  await prisma.user.update({
    where: { id: user.id },
    data: { stripeCustomerId: customer.id },
  });
  return customer.id;
}

export async function getDefaultStripeCard(userId: string): Promise<{
  customerId: string;
  paymentMethodId: string;
  last4: string;
} | null> {
  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: {
      stripeCustomerId: true,
      stripeDefaultPaymentMethodId: true,
      stripeOffSessionConsentAt: true,
    },
  });
  if (!user?.stripeCustomerId || !user.stripeOffSessionConsentAt || !config.stripeSecretKey) return null;

  const stripe = getStripe();
  const [customer, cards] = await Promise.all([
    stripe.customers.retrieve(user.stripeCustomerId),
    stripe.paymentMethods.list({ customer: user.stripeCustomerId, type: 'card', limit: 100 }),
  ]);
  if (customer.deleted) return null;

  const customerDefault = customer.invoice_settings.default_payment_method;
  const preferredId = user.stripeDefaultPaymentMethodId ??
    (typeof customerDefault === 'string' ? customerDefault : customerDefault?.id);
  const card = cards.data.find((item) => item.id === preferredId) ?? cards.data[0];
  if (!card?.card) return null;

  if (card.id !== preferredId) {
    await stripe.customers.update(user.stripeCustomerId, {
      invoice_settings: { default_payment_method: card.id },
    });
    await prisma.user.update({
      where: { id: userId },
      data: { stripeDefaultPaymentMethodId: card.id },
    });
  } else if (user.stripeDefaultPaymentMethodId !== card.id) {
    await prisma.user.update({
      where: { id: userId },
      data: { stripeDefaultPaymentMethodId: card.id },
    });
  }

  return { customerId: user.stripeCustomerId, paymentMethodId: card.id, last4: card.card.last4 };
}

export async function setDefaultStripeCard(userId: string, paymentMethodId: string): Promise<void> {
  const customerId = await ensureStripeCustomer(userId);
  const stripe = getStripe();
  const paymentMethod = await stripe.paymentMethods.retrieve(paymentMethodId);
  const attachedCustomer = typeof paymentMethod.customer === 'string'
    ? paymentMethod.customer
    : paymentMethod.customer?.id;
  if (!paymentMethod.card || attachedCustomer !== customerId) {
    throw new Error('O cartão não pertence a este passageiro');
  }

  await stripe.customers.update(customerId, {
    invoice_settings: { default_payment_method: paymentMethod.id },
  });
  await prisma.user.update({
    where: { id: userId },
    data: { stripeDefaultPaymentMethodId: paymentMethod.id },
  });
}

export async function createRideAuthorizationIntent(input: {
  serviceId: string;
  clientId: string;
  customerId: string;
  paymentMethodId: string;
  amount: unknown;
  idempotencyKey: string;
}): Promise<Stripe.PaymentIntent> {
  const amount = toStripeCents(input.amount);
  if (amount < 50) throw new Error('O valor da pré-autorização deve ser de pelo menos R$ 0,50');

  return getStripe().paymentIntents.create({
    amount,
    currency: 'brl',
    capture_method: 'manual',
    customer: input.customerId,
    payment_method: input.paymentMethodId,
    confirm: true,
    off_session: true,
    allowed_payment_method_types: ['card'],
    transfer_group: `ride_${input.serviceId}`,
    metadata: {
      service_id: input.serviceId,
      client_id: input.clientId,
      purpose: 'ride_authorization',
    },
    description: `Pré-autorização da corrida ${input.serviceId}`,
  }, { idempotencyKey: input.idempotencyKey });
}

export async function createRideFareBalanceIntent(input: {
  serviceId: string;
  clientId: string;
  amountCents: number;
  idempotencyKey: string;
}): Promise<Stripe.PaymentIntent | null> {
  if (input.amountCents < 50) return null;
  const savedCard = await getDefaultStripeCard(input.clientId);
  if (!savedCard) return null;

  return getStripe().paymentIntents.create({
    amount: input.amountCents,
    currency: 'brl',
    customer: savedCard.customerId,
    payment_method: savedCard.paymentMethodId,
    confirm: true,
    off_session: true,
    allowed_payment_method_types: ['card'],
    transfer_group: `ride_${input.serviceId}`,
    metadata: {
      service_id: input.serviceId,
      client_id: input.clientId,
      purpose: 'ride_fare_balance',
    },
    description: `Adicional da corrida ${input.serviceId}`,
  }, { idempotencyKey: input.idempotencyKey });
}

export async function createRideTransfer(input: {
  serviceId: string;
  paymentIntentId: string;
  chargeId: string;
  grossAmountCents: number;
}): Promise<Stripe.Transfer | null> {
  const service = await prisma.serviceRequest.findUnique({
    where: { id: input.serviceId },
    select: { id: true, provider: { select: { stripeAccountId: true } } },
  });
  const destination = service?.provider?.stripeAccountId;
  if (!destination) {
    throw new Error(`Motorista da corrida ${input.serviceId} não tem conta Stripe Connect vinculada`);
  }

  const feeCents = Math.min(input.grossAmountCents, config.stripeApplicationFeeCents);
  const transferAmount = input.grossAmountCents - feeCents;
  if (transferAmount <= 0) return null;

  return getStripe().transfers.create({
    amount: transferAmount,
    currency: 'brl',
    destination,
    source_transaction: input.chargeId,
    transfer_group: `ride_${input.serviceId}`,
    metadata: {
      service_id: input.serviceId,
      payment_intent_id: input.paymentIntentId,
      platform_fee_cents: String(feeCents),
    },
  }, { idempotencyKey: `ride:${input.serviceId}:stripe-transfer:${input.paymentIntentId}` });
}
