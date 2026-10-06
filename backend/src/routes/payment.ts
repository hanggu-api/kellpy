import { randomUUID } from 'node:crypto';
import { Router } from 'express';
import { Prisma } from '@prisma/client';
import Stripe from 'stripe';
import { requireAuth, requireRole } from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';
import { config } from '../lib/config';
import { prisma } from '../lib/prisma';
import {
  createRideFareBalanceIntent,
  createRideTransfer,
  ensureStripeCustomer,
  getStripe,
  setDefaultStripeCard,
  toStripeCents,
} from '../lib/stripe';
import { liveHub } from '../lib/ws';
import { checkoutSchema, parseBody } from '../lib/validation';
import logger from '../lib/logger';

const router = Router();

router.get('/public-config', (_req, res) => {
  res.json({
    provider: 'stripe',
    publishableKey: config.stripePublishableKey ?? null,
    pixEnabled: config.stripePixEnabled,
  });
});

router.post('/connect/onboarding-link', requireAuth, requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  if (!config.stripeConnectReturnUrl || !config.stripeConnectRefreshUrl) {
    res.status(503).json({ error: 'URLs de retorno do Stripe Connect não estão configuradas' });
    return;
  }
  const provider = await prisma.provider.findUnique({
    where: { userId: req.auth!.userId },
    include: { user: { select: { email: true } } },
  });
  if (!provider) {
    res.status(404).json({ error: 'Perfil de motorista não encontrado' });
    return;
  }

  const stripe = getStripe();
  const account = provider.stripeAccountId
    ? await stripe.accounts.retrieve(provider.stripeAccountId)
    : await stripe.accounts.create({
        type: 'express',
        country: 'BR',
        email: provider.user.email ?? undefined,
        capabilities: { transfers: { requested: true } },
        business_type: 'individual',
        metadata: { provider_id: provider.id, user_id: provider.userId },
      }, { idempotencyKey: `provider:${provider.id}:stripe-connect-account` });

  if (!provider.stripeAccountId) {
    await prisma.provider.update({
      where: { id: provider.id },
      data: { stripeAccountId: account.id },
    });
  }
  const link = await stripe.accountLinks.create({
    account: account.id,
    refresh_url: config.stripeConnectRefreshUrl,
    return_url: config.stripeConnectReturnUrl,
    type: 'account_onboarding',
  });
  res.json({ url: link.url, expiresAt: link.expires_at });
}));

router.get('/connect/status', requireAuth, requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findUnique({
    where: { userId: req.auth!.userId },
    select: { stripeAccountId: true },
  });
  if (!provider?.stripeAccountId) {
    res.json({ connected: false, detailsSubmitted: false, transfersEnabled: false });
    return;
  }
  const account = await getStripe().accounts.retrieve(provider.stripeAccountId);
  res.json({
    connected: true,
    detailsSubmitted: account.details_submitted,
    transfersEnabled: account.capabilities?.transfers === 'active',
    payoutsEnabled: account.payouts_enabled,
    requirementsDue: account.requirements?.currently_due ?? [],
  });
}));

function stripeCardSummary(card: Stripe.PaymentMethod, isDefault: boolean) {
  return {
    id: card.id,
    brand: card.card?.display_brand ?? card.card?.brand ?? 'Cartão',
    last4: card.card?.last4 ?? '',
    expMonth: card.card?.exp_month ?? null,
    expYear: card.card?.exp_year ?? null,
    isDefault,
  };
}

function toAmount(value: unknown): number {
  const amount = typeof value === 'number' ? value : Number(String(value ?? 0));
  return Number.isFinite(amount) ? amount : 0;
}

async function postDeferredCardFareBalance(
  tx: Prisma.TransactionClient,
  serviceId: string,
  clientId: string,
  amount: number,
): Promise<void> {
  const deferredAmount = Math.max(0, amount);
  const posted = await tx.serviceRequest.updateMany({
    where: { id: serviceId, deferredCardFareBalancePostedAt: null },
    data: {
      deferredCardFareBalance: deferredAmount,
      deferredCardFareBalancePostedAt: new Date(),
    },
  });
  if (posted.count === 1 && deferredAmount > 0) {
    await tx.user.update({
      where: { id: clientId },
      data: { pendingCardFareBalance: { increment: deferredAmount } },
    });
  }
}

router.get('/cards', requireAuth, requireRole('CLIENT'), asyncHandler(async (req, res) => {
  if (!config.stripeSecretKey) {
    res.status(503).json({ error: 'Stripe não está configurado' });
    return;
  }
  const user = await prisma.user.findUnique({
    where: { id: req.auth!.userId },
    select: { stripeCustomerId: true, stripeDefaultPaymentMethodId: true, stripeOffSessionConsentAt: true },
  });
  if (!user?.stripeCustomerId || !user.stripeOffSessionConsentAt) {
    res.json({ cards: [], defaultPaymentMethodId: null });
    return;
  }

  const stripe = getStripe();
  const customerId = user.stripeCustomerId;
  const [customer, cards] = await Promise.all([
    stripe.customers.retrieve(customerId),
    stripe.paymentMethods.list({ customer: customerId, type: 'card', limit: 100 }),
  ]);
  if (customer.deleted) {
    res.json({ cards: [], defaultPaymentMethodId: null });
    return;
  }
  const customerDefault = customer.invoice_settings.default_payment_method;
  let defaultPaymentMethodId = user.stripeDefaultPaymentMethodId ??
    (typeof customerDefault === 'string' ? customerDefault : customerDefault?.id) ?? null;
  if (!cards.data.some((card) => card.id === defaultPaymentMethodId)) {
    defaultPaymentMethodId = cards.data[0]?.id ?? null;
    if (defaultPaymentMethodId) await setDefaultStripeCard(req.auth!.userId, defaultPaymentMethodId);
  }
  res.json({
    cards: cards.data.filter((card) => card.type === 'card' && card.card)
      .map((card) => stripeCardSummary(card, card.id === defaultPaymentMethodId)),
    defaultPaymentMethodId,
  });
}));

router.post('/cards/setup-intent', requireAuth, requireRole('CLIENT'), asyncHandler(async (req, res) => {
  if (!config.stripeSecretKey) {
    res.status(503).json({ error: 'Stripe não está configurado' });
    return;
  }
  if (req.body?.consent !== true) {
    res.status(400).json({ error: 'Confirme a autorização para armazenar o cartão e realizar cobranças de corridas.' });
    return;
  }

  const userId = req.auth!.userId;
  const customerId = await ensureStripeCustomer(userId);
  const requestKey = req.header('Idempotency-Key')?.trim() || randomUUID();
  if (requestKey.length < 8 || requestKey.length > 100) {
    res.status(400).json({ error: 'Idempotency-Key inválida' });
    return;
  }
  const consentVersion = 'ride-auto-charge-v1';
  const setupIntent = await getStripe().setupIntents.create({
    customer: customerId,
    usage: 'off_session',
    allowed_payment_method_types: ['card'],
    metadata: {
      user_id: userId,
      purpose: 'saved_ride_card',
      off_session_consent_version: consentVersion,
    },
  }, { idempotencyKey: `card-setup:${userId}:${requestKey}` });
  if (!setupIntent.client_secret) {
    throw new Error('Stripe não retornou a sessão segura para cadastrar o cartão');
  }
  await prisma.user.update({
    where: { id: userId },
    data: {
      stripeOffSessionConsentAt: new Date(),
      stripeOffSessionConsentVersion: consentVersion,
    },
  });
  res.json({ setupIntentClientSecret: setupIntent.client_secret });
}));

router.post('/cards/:cardId/default', requireAuth, requireRole('CLIENT'), asyncHandler(async (req, res) => {
  if (!config.stripeSecretKey) {
    res.status(503).json({ error: 'Stripe não está configurado' });
    return;
  }
  await setDefaultStripeCard(req.auth!.userId, req.params.cardId);
  res.sendStatus(204);
}));

router.delete('/cards/:cardId', requireAuth, requireRole('CLIENT'), asyncHandler(async (req, res) => {
  if (!config.stripeSecretKey) {
    res.status(503).json({ error: 'Stripe não está configurado' });
    return;
  }
  const user = await prisma.user.findUnique({
    where: { id: req.auth!.userId },
    select: { stripeCustomerId: true, stripeDefaultPaymentMethodId: true },
  });
  if (!user?.stripeCustomerId) {
    res.status(404).json({ error: 'Cartão não encontrado' });
    return;
  }
  const customerId = user.stripeCustomerId;
  const stripe = getStripe();
  const card = await stripe.paymentMethods.retrieve(req.params.cardId);
  const attachedCustomer = typeof card.customer === 'string' ? card.customer : card.customer?.id;
  if (!card.card || attachedCustomer !== customerId) {
    res.status(404).json({ error: 'Cartão não encontrado' });
    return;
  }
  const remaining = await stripe.paymentMethods.list({ customer: customerId, type: 'card', limit: 100 });
  const nextDefault = remaining.data.find((item) => item.id !== card.id)?.id ?? null;
  if (user.stripeDefaultPaymentMethodId === card.id) {
    await stripe.customers.update(customerId, {
      invoice_settings: { default_payment_method: nextDefault ?? '' },
    });
    await prisma.user.update({
      where: { id: req.auth!.userId },
      data: { stripeDefaultPaymentMethodId: nextDefault },
    });
  }
  await stripe.paymentMethods.detach(card.id);
  res.sendStatus(204);
}));

router.post('/checkout/:serviceId', requireAuth, requireRole('CLIENT'), asyncHandler(async (req, res) => {
  if (!config.stripeSecretKey) {
    res.status(503).json({ error: 'Stripe não está configurado' });
    return;
  }
  const parsed = parseBody(checkoutSchema, req.body ?? {});
  if (parsed.error || !parsed.data) {
    res.status(400).json({ error: parsed.error ?? 'Dados inválidos' });
    return;
  }
  const service = await prisma.serviceRequest.findUnique({
    where: { id: req.params.serviceId },
    include: { client: { select: { email: true, name: true, stripeCustomerId: true } } },
  });
  if (!service || service.clientId !== req.auth!.userId) {
    res.status(404).json({ error: 'Corrida não encontrada' });
    return;
  }
  if (service.status !== 'COMPLETED' || !['PIX', 'CARD'].includes(service.paymentMethod)) {
    res.status(409).json({ error: 'Esta corrida não está disponível para pagamento' });
    return;
  }
  if (service.paymentMethod === 'PIX' && !config.stripePixEnabled) {
    res.status(503).json({ error: 'Pix ainda não está habilitado na conta Stripe' });
    return;
  }
  if (service.paymentStatus === 'PAID') {
    res.status(409).json({ error: 'A corrida já foi paga' });
    return;
  }

  const authorization = service.paymentMethod === 'CARD'
    ? await prisma.paymentTransaction.findUnique({
        where: { idempotencyKey: `ride:${service.id}:authorization` },
      })
    : null;
  const outstandingBalance = authorization?.status === 'PAID'
    ? toAmount(service.deferredCardFareBalance)
    : 0;
  if (service.paymentMethod === 'CARD' && outstandingBalance <= 0) {
    if (authorization?.status === 'AUTHORIZED' || authorization?.status === 'PENDING') {
      res.json({
        serviceId: service.id,
        amount: toAmount(authorization.amount),
        paymentStatus: authorization.status,
      });
      return;
    }
  }

  const amount = outstandingBalance > 0 ? outstandingBalance : toAmount(service.finalAmount);
  const amountCents = toStripeCents(amount);
  if (amountCents < 50) {
    res.status(409).json({ error: 'Valor final indisponível para pagamento Stripe' });
    return;
  }
  const providedKey = req.header('Idempotency-Key')?.trim() || `ride:${service.id}:checkout`;
  if (providedKey.length < 8 || providedKey.length > 100) {
    res.status(400).json({ error: 'Idempotency-Key inválida' });
    return;
  }
  const idempotencyKey = `ride:${service.id}:payment:${providedKey}`;
  let transaction = await prisma.paymentTransaction.findUnique({ where: { idempotencyKey } });
  if (transaction && (
    transaction.serviceRequestId !== service.id ||
    transaction.method !== service.paymentMethod ||
    Math.abs(toAmount(transaction.amount) - amount) > 0.01
  )) {
    res.status(409).json({ error: 'Idempotency-Key já utilizada em outro pagamento' });
    return;
  }

  let intent: Stripe.PaymentIntent;
  if (transaction?.externalId) {
    intent = await getStripe().paymentIntents.retrieve(transaction.externalId);
  } else {
    transaction = await prisma.paymentTransaction.upsert({
      where: { idempotencyKey },
      update: { amount, method: service.paymentMethod },
      create: {
        serviceRequestId: service.id,
        method: service.paymentMethod,
        amount,
        idempotencyKey,
        status: 'PENDING',
      },
    });
    const common = {
      amount: amountCents,
      currency: 'brl' as const,
      metadata: {
        service_id: service.id,
        client_id: service.clientId,
        purpose: outstandingBalance > 0 ? 'ride_balance_settlement' : 'ride_checkout',
      },
      transfer_group: `ride_${service.id}`,
      description: `Pagamento da corrida ${service.id}`,
    };
    intent = service.paymentMethod === 'PIX'
      ? await getStripe().paymentIntents.create({
          ...common,
          allowed_payment_method_types: ['pix'],
          payment_method_data: {
            type: 'pix',
            billing_details: {
              ...(service.client.name ? { name: service.client.name } : {}),
              ...(service.client.email ? { email: service.client.email } : {}),
            },
          },
          confirm: true,
        }, { idempotencyKey })
      : await createRideFareBalanceIntent({
          serviceId: service.id,
          clientId: service.clientId,
          amountCents,
          idempotencyKey,
        }) as Stripe.PaymentIntent;
    if (!intent) {
      res.status(409).json({ error: 'Cadastre um cartão válido antes de quitar o saldo pendente' });
      return;
    }
  }

  const pixDetails = intent.next_action?.pix_display_qr_code;
  const checkoutStatus = intent.status === 'succeeded' ? 'PAID'
    : intent.status === 'requires_payment_method' ? 'FAILED'
      : 'PENDING';
  await prisma.paymentTransaction.update({
    where: { id: transaction.id },
    data: {
      externalId: intent.id,
      amount,
      status: checkoutStatus,
      checkoutUrl: pixDetails?.hosted_instructions_url ?? undefined,
      providerPayload: {
        provider: 'stripe',
        paymentIntentId: intent.id,
        paymentIntentStatus: intent.status,
      } as Prisma.InputJsonValue,
    },
  });
  await prisma.serviceRequest.updateMany({
    where: { id: service.id, paymentStatus: { not: 'PAID' } },
    data: {
      paymentStatus: checkoutStatus,
      paymentExternalId: intent.id,
      ...(checkoutStatus === 'PAID' ? { paidAt: new Date() } : {}),
    },
  });
  res.json({
    serviceId: service.id,
    amount,
    paymentIntentClientSecret: service.paymentMethod === 'CARD' ? intent.client_secret : undefined,
    paymentStatus: checkoutStatus,
    ...(pixDetails ? {
      pix: {
        qrCode: pixDetails.data,
        qrCodeImageUrl: pixDetails.image_url_png,
        ticketUrl: pixDetails.hosted_instructions_url,
        expiresAt: pixDetails.expires_at,
      },
    } : {}),
  });
}));

router.post('/webhooks/stripe', asyncHandler(async (req, res) => {
  const rawBody = (req as typeof req & { rawBody?: Buffer }).rawBody;
  const signature = req.header('stripe-signature');
  if (!config.stripeWebhookSecret || !rawBody || !signature) {
    res.status(401).json({ error: 'Assinatura Stripe ausente ou inválida' });
    return;
  }

  let event: Stripe.Event;
  try {
    event = getStripe().webhooks.constructEvent(rawBody, signature, config.stripeWebhookSecret);
  } catch (error) {
    logger.warn('Webhook Stripe rejeitado por assinatura inválida', {
      error: error instanceof Error ? error.message : String(error),
    });
    res.status(401).json({ error: 'Assinatura inválida' });
    return;
  }

  if (event.type === 'setup_intent.succeeded') {
    const setupIntent = event.data.object as Stripe.SetupIntent;
    const userId = setupIntent.metadata?.user_id;
    const customerId = typeof setupIntent.customer === 'string'
      ? setupIntent.customer
      : setupIntent.customer?.id;
    const paymentMethodId = typeof setupIntent.payment_method === 'string'
      ? setupIntent.payment_method
      : setupIntent.payment_method?.id;
    if (!userId || !customerId || !paymentMethodId) {
      res.sendStatus(204);
      return;
    }
    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: { stripeCustomerId: true, stripeDefaultPaymentMethodId: true },
    });
    if (!user || user.stripeCustomerId !== customerId) {
      res.sendStatus(204);
      return;
    }
    await prisma.user.update({
      where: { id: userId },
      data: {
        stripeOffSessionConsentAt: new Date(),
        stripeOffSessionConsentVersion: setupIntent.metadata?.off_session_consent_version ?? 'ride-auto-charge-v1',
      },
    });
    if (!user.stripeDefaultPaymentMethodId) await setDefaultStripeCard(userId, paymentMethodId);
    res.sendStatus(200);
    return;
  }

  if (!event.type.startsWith('payment_intent.')) {
    res.sendStatus(204);
    return;
  }
  const intent = event.data.object as Stripe.PaymentIntent;
  const transaction = await prisma.paymentTransaction.findUnique({
    where: { externalId: intent.id },
    include: { serviceRequest: true },
  });
  if (!transaction?.serviceRequest) {
    if (intent.metadata?.service_id) {
      res.status(503).json({ error: 'Transação Stripe ainda não foi registrada' });
      return;
    }
    res.sendStatus(204);
    return;
  }
  const service = transaction.serviceRequest;
  const purpose = intent.metadata?.purpose;

  if (event.type === 'payment_intent.amount_capturable_updated') {
    if (intent.status !== 'requires_capture' || transaction.idempotencyKey !== `ride:${service.id}:authorization`) {
      res.sendStatus(204);
      return;
    }
    const changed = await prisma.$transaction(async (tx) => {
      await tx.paymentTransaction.update({
        where: { id: transaction.id },
        data: {
          status: 'AUTHORIZED',
          providerPayload: {
            provider: 'stripe',
            paymentIntentId: intent.id,
            paymentIntentStatus: intent.status,
            captureMethod: 'manual',
          } as Prisma.InputJsonValue,
        },
      });
      const result = await tx.serviceRequest.updateMany({
        where: { id: service.id, status: 'PAYMENT_AUTHORIZING' },
        data: { status: 'PENDING', paymentStatus: 'AUTHORIZED', paymentExternalId: intent.id },
      });
      if (result.count === 1) {
        await tx.serviceOutboxEvent.createMany({
          data: [
            {
              serviceRequestId: service.id,
              type: 'RIDE_DISPATCH',
              eventKey: `RIDE_DISPATCH:${service.id}:CREATED`,
              availableAt: new Date(),
            },
            {
              serviceRequestId: service.id,
              type: 'RIDE_CREATED_NOTIFICATION',
              eventKey: `RIDE_CREATED_NOTIFICATION:${service.id}`,
              availableAt: new Date(),
            },
          ],
          skipDuplicates: true,
        });
      }
      return result.count === 1;
    }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
    if (changed) {
      liveHub.sendToUser(service.clientId, 'service:payment', { serviceId: service.id, paymentStatus: 'AUTHORIZED' });
    }
    res.sendStatus(200);
    return;
  }

  if (event.type === 'payment_intent.payment_failed' || event.type === 'payment_intent.canceled') {
    await prisma.$transaction(async (tx) => {
      await tx.paymentTransaction.updateMany({
        where: { id: transaction.id, status: { not: 'PAID' } },
        data: {
          status: 'FAILED',
          providerPayload: {
            provider: 'stripe',
            paymentIntentId: intent.id,
            paymentIntentStatus: intent.status,
            errorCode: intent.last_payment_error?.code ?? null,
          } as Prisma.InputJsonValue,
        },
      });
      await tx.serviceRequest.updateMany({
        where: { id: service.id },
        data: {
          ...(purpose === 'ride_fare_balance' || purpose === 'ride_balance_settlement'
            ? { paymentStatus: 'FAILED' }
            : service.status === 'PAYMENT_AUTHORIZING' && service.paymentStatus !== 'PAID'
              ? { paymentStatus: 'FAILED' }
              : {}),
        },
      });
      if (purpose === 'ride_fare_balance') {
        await postDeferredCardFareBalance(tx, service.id, service.clientId, toAmount(transaction.amount));
      }
    }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
    liveHub.sendToUser(service.clientId, 'service:payment', { serviceId: service.id, paymentStatus: 'FAILED' });
    res.sendStatus(200);
    return;
  }

  if (event.type === 'payment_intent.succeeded') {
    const isBalanceSettlement = purpose === 'ride_balance_settlement';
    const isAutomaticBalanceCharge = purpose === 'ride_fare_balance';
    const settlementAmount = isBalanceSettlement
      ? Math.min(toAmount(service.deferredCardFareBalance), intent.amount_received / 100)
      : 0;
    const remainingDue = Math.max(0, toAmount(service.deferredCardFareBalance) - settlementAmount);
    const ridePaymentStatus = isBalanceSettlement
      ? remainingDue > 0 ? 'FAILED' : 'PAID'
      : purpose === 'ride_authorization' && toAmount(service.deferredCardFareBalance) > 0
        ? service.deferredCardFareBalancePostedAt ? 'FAILED' : 'PENDING'
        : 'PAID';
    let transfer: Stripe.Transfer | null = null;
    if (service.status === 'COMPLETED' && intent.latest_charge) {
      const chargeId = typeof intent.latest_charge === 'string'
        ? intent.latest_charge
        : intent.latest_charge.id;
      transfer = await createRideTransfer({
        serviceId: service.id,
        paymentIntentId: intent.id,
        chargeId,
        grossAmountCents: intent.amount_received,
      });
    }
    await prisma.$transaction(async (tx) => {
      const currentPayload = transaction.providerPayload && typeof transaction.providerPayload === 'object'
        ? transaction.providerPayload as Record<string, unknown>
        : {};
      await tx.paymentTransaction.update({
        where: { id: transaction.id },
        data: {
          status: 'PAID',
          providerPayload: {
            ...currentPayload,
            provider: 'stripe',
            paymentIntentId: intent.id,
            paymentIntentStatus: intent.status,
            transferId: transfer?.id ?? currentPayload.transferId ?? null,
          } as Prisma.InputJsonValue,
        },
      });
      if (isAutomaticBalanceCharge && !service.deferredCardFareBalancePostedAt) {
        await tx.serviceRequest.updateMany({
          where: { id: service.id, deferredCardFareBalancePostedAt: null },
          data: { deferredCardFareBalance: 0, deferredCardFareBalancePostedAt: new Date() },
        });
      }
      if (isBalanceSettlement && settlementAmount > 0) {
        const settled = await tx.serviceRequest.updateMany({
          where: { id: service.id, deferredCardFareBalance: { gte: settlementAmount } },
          data: { deferredCardFareBalance: { decrement: settlementAmount } },
        });
        if (settled.count === 1) {
          await tx.user.updateMany({
            where: { id: service.clientId, pendingCardFareBalance: { gte: settlementAmount } },
            data: { pendingCardFareBalance: { decrement: settlementAmount } },
          });
        }
      }
      await tx.serviceRequest.updateMany({
        where: { id: service.id },
        data: {
          paymentStatus: ridePaymentStatus,
          ...(ridePaymentStatus === 'PAID' ? { paidAt: new Date() } : { paidAt: null }),
          paymentExternalId: intent.id,
        },
      });
    }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
    liveHub.sendToService(service.id, 'service:payment', { serviceId: service.id, paymentStatus: ridePaymentStatus });
    liveHub.sendToUser(service.clientId, 'service:payment', { serviceId: service.id, paymentStatus: ridePaymentStatus });
    res.sendStatus(200);
    return;
  }
  res.sendStatus(204);
}));

router.post('/pix/verify', requireAuth, asyncHandler(async (req, res) => {
  const serviceRequestId = typeof req.body?.serviceRequestId === 'string' ? req.body.serviceRequestId : '';
  if (!serviceRequestId) {
    res.status(400).json({ error: 'serviceRequestId é obrigatório' });
    return;
  }
  const serviceRequest = await prisma.serviceRequest.findUnique({ where: { id: serviceRequestId } });
  if (!serviceRequest || serviceRequest.clientId !== req.auth!.userId) {
    res.status(404).json({ error: 'Corrida não encontrada' });
    return;
  }
  res.json({
    serviceRequestId,
    paymentStatus: serviceRequest.paymentStatus,
    paidAt: serviceRequest.paidAt,
  });
}));

export default router;
