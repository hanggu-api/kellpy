import Stripe from 'stripe';
import { DriverPayoutStatus } from '@prisma/client';
import { prisma } from './prisma';
import { config } from './config';
import { getStripe } from './stripe';
import logger from './logger';

function localStatus(status: Stripe.Payout['status']): DriverPayoutStatus {
  switch (status) {
    case 'paid': return DriverPayoutStatus.PAID;
    case 'in_transit': return DriverPayoutStatus.IN_TRANSIT;
    case 'failed': return DriverPayoutStatus.FAILED;
    case 'canceled': return DriverPayoutStatus.CANCELED;
    default: return DriverPayoutStatus.PENDING;
  }
}

export async function enqueueDriverPayout(input: {
  paymentTransactionId: string;
  stripeAccountId: string;
  transfer?: Stripe.Transfer;
  paymentIntentId?: string;
  amountCents?: number;
  currency?: string;
}): Promise<void> {
  if (!config.stripePayoutsEnabled) return;
  const stripeTransferId = input.transfer?.id ?? null;
  const stripePaymentIntentId = input.paymentIntentId ?? null;
  const amountCents = input.amountCents ?? input.transfer?.amount;
  const currency = input.currency ?? input.transfer?.currency;
  if ((!stripeTransferId && !stripePaymentIntentId) || amountCents == null || !currency) {
    throw new Error('A origem Stripe e o valor do payout do motorista são obrigatórios');
  }

  await prisma.driverPayout.upsert({
    where: { paymentTransactionId: input.paymentTransactionId },
    update: {},
    create: {
      paymentTransactionId: input.paymentTransactionId,
      stripeAccountId: input.stripeAccountId,
      stripeTransferId,
      stripePaymentIntentId,
      amountCents,
      currency,
    },
  });

  await processWaitingDriverPayouts(input.stripeAccountId);
}

export async function enqueueDeferredDriverPayout(input: {
  paymentTransactionId: string;
  paymentIntentId: string;
  chargeId: string;
  amountCents: number;
  currency: string;
}): Promise<void> {
  if (!config.stripeTransfersEnabled || input.amountCents <= 0) return;

  await prisma.driverPayout.upsert({
    where: { paymentTransactionId: input.paymentTransactionId },
    update: {},
    create: {
      paymentTransactionId: input.paymentTransactionId,
      stripeAccountId: null,
      stripeChargeId: input.chargeId,
      stripePaymentIntentId: input.paymentIntentId,
      amountCents: input.amountCents,
      currency: input.currency,
      status: DriverPayoutStatus.WAITING_FOR_CONNECT,
    },
  });
}

export async function processWaitingConnectPayouts(
  stripeAccountId: string,
  transfersEnabled: boolean,
): Promise<number> {
  if (!config.stripeTransfersEnabled || !transfersEnabled) return 0;

  const payouts = await prisma.driverPayout.findMany({
    where: {
      stripeAccountId: null,
      status: DriverPayoutStatus.WAITING_FOR_CONNECT,
      paymentTransaction: {
        serviceRequest: {
          provider: { stripeAccountId },
        },
      },
    },
    include: {
      paymentTransaction: { select: { serviceRequestId: true } },
    },
    orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
  });

  let transferred = 0;
  for (const payout of payouts) {
    if (!payout.stripeChargeId) {
      throw new Error(`Repasse pendente ${payout.id} não possui cobrança Stripe de origem`);
    }
    const serviceId = payout.paymentTransaction.serviceRequestId;
    const transfer = await getStripe().transfers.create({
      amount: payout.amountCents,
      currency: payout.currency,
      destination: stripeAccountId,
      source_transaction: payout.stripeChargeId,
      transfer_group: `ride_${serviceId}`,
      metadata: {
        service_id: serviceId,
        ...(payout.stripePaymentIntentId
          ? { payment_intent_id: payout.stripePaymentIntentId }
          : {}),
        deferred_connect: 'true',
      },
    }, {
      idempotencyKey: `driver-transfer:${payout.paymentTransactionId}`,
    });
    const updated = await prisma.driverPayout.updateMany({
      where: {
        id: payout.id,
        stripeAccountId: null,
        status: DriverPayoutStatus.WAITING_FOR_CONNECT,
      },
      data: {
        stripeAccountId,
        stripeTransferId: transfer.id,
        status: DriverPayoutStatus.WAITING_FOR_BALANCE,
        lastError: null,
      },
    });
    if (updated.count === 1) transferred += 1;
  }

  if (transferred > 0) await processWaitingDriverPayouts(stripeAccountId);
  return transferred;
}

export async function getWaitingConnectPayoutSummary(providerId: string): Promise<{
  amountCents: number;
  count: number;
}> {
  const summary = await prisma.driverPayout.aggregate({
    where: {
      status: DriverPayoutStatus.WAITING_FOR_CONNECT,
      paymentTransaction: {
        serviceRequest: { providerId },
      },
    },
    _sum: { amountCents: true },
    _count: { _all: true },
  });
  return {
    amountCents: summary._sum.amountCents ?? 0,
    count: summary._count._all,
  };
}

export async function processWaitingDriverPayouts(stripeAccountId: string): Promise<void> {
  if (!config.stripePayoutsEnabled) return;

  let cursor: { id: string } | undefined;
  while (true) {
    const payouts = await prisma.driverPayout.findMany({
      where: {
        stripeAccountId,
        status: DriverPayoutStatus.WAITING_FOR_BALANCE,
      },
      orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
      take: 100,
      ...(cursor ? { cursor, skip: 1 } : {}),
    });
    if (payouts.length === 0) return;

    for (const payout of payouts) {
      const balance = await getStripe().balance.retrieve({}, { stripeAccount: stripeAccountId });
      const available = balance.available.find((entry) => entry.currency === payout.currency);
      if (!available || available.amount < payout.amountCents) {
        await prisma.driverPayout.update({
          where: { id: payout.id },
          data: { lastError: 'Saldo conectado ainda não está disponível para payout' },
        });
        continue;
      }

      let stripePayout: Stripe.Payout;
      try {
        stripePayout = await getStripe().payouts.create({
          amount: payout.amountCents,
          currency: payout.currency,
          metadata: {
            payment_transaction_id: payout.paymentTransactionId,
            ...(payout.stripeTransferId ? { transfer_id: payout.stripeTransferId } : {}),
            ...(payout.stripePaymentIntentId ? { payment_intent_id: payout.stripePaymentIntentId } : {}),
          },
        }, {
          stripeAccount: stripeAccountId,
          idempotencyKey: `driver-payout:${payout.paymentTransactionId}`,
        });
      } catch (error) {
        if (error instanceof Stripe.errors.StripeError && error.code === 'balance_insufficient') {
          await prisma.driverPayout.update({
            where: { id: payout.id },
            data: { lastError: error.message },
          });
          logger.info('Payout do motorista aguardando saldo disponível', {
            driverPayoutId: payout.id,
            stripeAccountId,
          });
          continue;
        }
        throw error;
      }

      await prisma.driverPayout.update({
        where: { id: payout.id },
        data: {
          stripePayoutId: stripePayout.id,
          status: localStatus(stripePayout.status),
          lastError: null,
        },
      });
    }
    if (payouts.length < 100) return;
    cursor = { id: payouts[payouts.length - 1].id };
  }
}

export async function updateDriverPayoutFromStripe(payout: Stripe.Payout): Promise<boolean> {
  const status = localStatus(payout.status);
  const updated = await prisma.driverPayout.updateMany({
    where: { stripePayoutId: payout.id },
    data: {
      status,
      lastError: status === DriverPayoutStatus.FAILED
        ? payout.failure_message ?? payout.failure_code ?? 'Stripe payout failed'
        : null,
    },
  });
  if (updated.count === 1 && status === DriverPayoutStatus.FAILED) {
    logger.error('Payout do motorista falhou na Stripe', {
      stripePayoutId: payout.id,
      failureCode: payout.failure_code,
      failureMessage: payout.failure_message,
    });
  }
  return updated.count === 1;
}
