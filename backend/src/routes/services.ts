import { Router, type Response } from 'express';
import { randomInt, randomUUID } from 'node:crypto';
import Stripe from 'stripe';
import { Prisma } from '@prisma/client';
import { prisma } from '../lib/prisma';
import { config } from '../lib/config';
import { isValidPointChargeAmount } from '../lib/mercadoPagoPointOrder';
import { requireAuth, requireRole } from '../lib/auth';
import { userRateLimit } from '../lib/rateLimit';
import { asyncHandler } from '../lib/asyncHandler';
import {
  serviceRequestSchema,
  offerSchema,
  negotiationSchema,
  statusSchema,
  reviewSchema,
  paymentSchema,
  paymentMethodChangeSchema,
  rideQuoteSchema,
  routeChangeSchema,
  rideStopSchema,
  parseBody,
} from '../lib/validation';
import { findNearbyProviders, haversineKm, h3CellFor, normalizeVehicleCategory } from '../lib/geo';
import { connectedDriverUserIds } from '../lib/driverNetwork';
import { liveHub } from '../lib/ws';
import { quoteRide } from '../lib/rideQuote';
import { calculateWaitingCharge, WAITING_FARE_POLICY } from '../lib/fare';
import {
  createRideFareQuoteToken,
  RIDE_FARE_QUOTE_TTL_MS,
  verifyRideFareQuoteToken,
} from '../lib/rideFareQuoteToken';
import { canTransitionServiceStatus, serviceStatusError } from '../lib/serviceStatus';
import { canChangeServiceStatus } from '../lib/servicePolicy';
import { cancellationFee, driverCompensation } from '../lib/cancellationPolicy';
import { writeAuditLog } from '../lib/audit';
import { sendPushToUser } from '../lib/fcm';
import { createRideNotification } from '../lib/notifications';
import {
  createRideAuthorizationIntent,
  createRideFareBalanceIntent,
  createRideOnSessionAuthorizationIntent,
  createRideTransfer,
  ensureStripeCustomer,
  getDefaultStripeCard,
  getStripe,
  toStripeCents,
} from '../lib/stripe';
import { enqueueDeferredDriverPayout } from '../lib/stripePayout';
import { distanceToPolylineMeters } from '../lib/rideTelemetry';
import { createRideShareToken, rideShareUrl, sendRideSafetySms } from '../lib/ride_safety';
import logger from '../lib/logger';

const router = Router();
router.use(requireAuth, userRateLimit);
const OFFER_TTL_MS = 45_000;
const PRIORITY_DISPATCH_WINDOW_MS = 10_000;
const REQUEST_TTL_MS = 5 * 60_000;
const DISPATCH_MAX_PROVIDERS = Math.max(1, Number(process.env.DISPATCH_MAX_PROVIDERS ?? 50));
const MAX_NEARBY_DISPATCH_PROVIDERS = 200;
const NOTIFIED_DRIVER_LOCATION_MAX_AGE_MS = 2 * 60_000;
const ARRIVAL_RADIUS_KM = 0.08;
const LOCATION_FRESHNESS_MS = 90_000;
const ROUTE_DEVIATION_THRESHOLD_M = 150;
const ROUTE_DEVIATION_DURATION_MS = 2 * 60_000;
const ROUTE_SAMPLE_GAP_MS = 60_000;
const SHAREABLE_RIDE_STATUSES = [
  'PENDING', 'OFFERED', 'ACCEPTED', 'MISSED_PICKUP', 'ARRIVED', 'IN_PROGRESS',
];

async function createRideShareAccess(serviceRequestId: string): Promise<string> {
  const { token, tokenHash, expiresAt } = createRideShareToken();
  await prisma.rideShareAccess.create({
    data: { serviceRequestId, tokenHash, expiresAt },
  });
  return rideShareUrl(token);
}

function ridePaymentMultiplier(paymentMethod: string): number {
  void paymentMethod;
  return 1;
}

function dec(v: unknown): number | null {
  if (v == null) return null;
  if (typeof v === 'number') return v;
  if (typeof v === 'string') return Number(v);
  // Prisma retorna Decimal (objeto) para colunas @db.Decimal
  if (typeof v === 'object') {
    const d = v as { toNumber?: () => number; toString?: () => string };
    if (typeof d.toNumber === 'function') return d.toNumber();
    if (typeof d.toString === 'function') {
      const n = Number(d.toString());
      return Number.isFinite(n) ? n : null;
    }
  }
  return null;
}

async function restoreCarriedRideBalances(tx: any, service: {
  id: string;
  clientId: string;
  carriedCardFareBalance?: unknown;
  carriedCancellationFee?: unknown;
}): Promise<void> {
  const cardBalance = dec(service.carriedCardFareBalance) ?? 0;
  const cancellationFee = dec(service.carriedCancellationFee) ?? 0;
  if (cardBalance === 0 && cancellationFee === 0) return;
  const released = await tx.serviceRequest.updateMany({
    where: { id: service.id, carriedFareBalanceReleasedAt: null },
    data: { carriedFareBalanceReleasedAt: new Date() },
  });
  if (released.count !== 1) return;
  await tx.user.update({
    where: { id: service.clientId },
    data: {
      ...(cardBalance > 0 ? { pendingCardFareBalance: { increment: cardBalance } } : {}),
      ...(cancellationFee > 0 ? { pendingCancellationFee: { increment: cancellationFee } } : {}),
    },
  });
}

async function enqueueRideCardEvent(
  tx: Prisma.TransactionClient,
  serviceRequestId: string,
  type: 'RIDE_CARD_CAPTURE' | 'RIDE_CARD_RELEASE',
  availableAt: Date,
): Promise<void> {
  const eventKey = `${type}:${serviceRequestId}`;
  await tx.serviceOutboxEvent.upsert({
    where: { eventKey },
    create: { serviceRequestId, type, eventKey, availableAt },
    update: {},
  });
}

async function activateCardRide(serviceId: string, paymentIntent: Stripe.PaymentIntent): Promise<boolean> {
  return prisma.$transaction(async (tx) => {
    const changed = await tx.serviceRequest.updateMany({
      where: {
        id: serviceId,
        status: 'PAYMENT_AUTHORIZING',
        paymentMethod: 'CARD',
      },
      data: {
        status: 'PENDING',
        paymentStatus: 'AUTHORIZED',
        paymentExternalId: paymentIntent.id,
      },
    });
    if (changed.count !== 1) return false;

    await tx.paymentTransaction.update({
      where: { idempotencyKey: `ride:${serviceId}:authorization` },
      data: {
        status: 'AUTHORIZED',
        providerPayload: {
          provider: 'stripe',
          paymentIntentId: paymentIntent.id,
          paymentIntentStatus: paymentIntent.status,
          captureMethod: 'manual',
        } as Prisma.InputJsonValue,
      },
    });
    await tx.serviceOutboxEvent.createMany({
      data: [
        {
          serviceRequestId: serviceId,
          type: 'RIDE_DISPATCH',
          eventKey: `RIDE_DISPATCH:${serviceId}:CREATED`,
          availableAt: new Date(),
        },
        {
          serviceRequestId: serviceId,
          type: 'RIDE_CREATED_NOTIFICATION',
          eventKey: `RIDE_CREATED_NOTIFICATION:${serviceId}`,
          availableAt: new Date(),
        },
      ],
      skipDuplicates: true,
    });
    return true;
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
}

async function failCardRideAuthorization(service: {
  id: string;
  clientId: string;
  carriedCardFareBalance?: unknown;
  carriedCancellationFee?: unknown;
}, errorCode: string): Promise<void> {
  await prisma.$transaction(async (tx) => {
    await tx.serviceRequest.updateMany({
      where: { id: service.id, status: 'PAYMENT_AUTHORIZING' },
      data: {
        status: 'CANCELLED',
        paymentStatus: 'FAILED',
        cancellationReason: 'CARD_AUTHORIZATION_FAILED',
      },
    });
    await tx.paymentTransaction.updateMany({
      where: {
        idempotencyKey: `ride:${service.id}:authorization`,
        status: { not: 'PAID' },
      },
      data: {
        status: 'FAILED',
        providerPayload: {
          provider: 'stripe',
          errorCode,
        } as Prisma.InputJsonValue,
      },
    });
    await restoreCarriedRideBalances(tx, service);
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
}

function notifyAuthorizedRide(serviceId: string, clientId: string): void {
  processDispatchOutbox().catch((error) => logger.warn('Card ride dispatch failed:', error));
  liveHub.sendToService(serviceId, 'service:payment', {
    serviceId,
    paymentStatus: 'AUTHORIZED',
  });
  liveHub.sendToUser(clientId, 'service:payment', {
    serviceId,
    paymentStatus: 'AUTHORIZED',
  });
}

async function rideAuthorizationSecret(serviceId: string): Promise<string | null> {
  const transaction = await prisma.paymentTransaction.findUnique({
    where: { idempotencyKey: `ride:${serviceId}:authorization` },
    select: { externalId: true },
  });
  if (!transaction?.externalId) return null;
  const intent = await getStripe().paymentIntents.retrieve(transaction.externalId);
  if (intent.status === 'requires_capture') {
    const activated = await activateCardRide(serviceId, intent);
    if (activated) {
      const service = await prisma.serviceRequest.findUnique({
        where: { id: serviceId },
        select: { clientId: true },
      });
      if (service) notifyAuthorizedRide(serviceId, service.clientId);
    }
    return null;
  }
  return intent.client_secret;
}

async function recordPinAttempt(input: {
  serviceId: string;
  actorId: string;
  ip: string | undefined;
  valid: boolean;
}): Promise<number> {
  return prisma.$transaction(async (tx) => {
    const attemptNumber = await tx.auditLog.count({
      where: {
        entityType: 'ServiceRequest',
        entityId: input.serviceId,
        action: 'RIDE_PIN_ATTEMPT',
      },
    }) + 1;
    await tx.auditLog.create({
      data: {
        id: randomUUID(),
        actorId: input.actorId,
        action: 'RIDE_PIN_ATTEMPT',
        entityType: 'ServiceRequest',
        entityId: input.serviceId,
        metadata: { attemptNumber, valid: input.valid },
        ip: input.ip,
      },
    });
    return attemptNumber;
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
}

async function closeOpenRouteIncident(tx: any, serviceId: string, endedAt: Date): Promise<void> {
  await tx.rideIncident.updateMany({
    where: {
      serviceRequestId: serviceId,
      type: 'ROUTE_DEVIATION',
      endedAt: null,
      status: 'OBSERVING',
    },
    data: {
      endedAt,
      status: 'CLEARED',
    },
  });
  await tx.rideIncident.updateMany({
    where: {
      serviceRequestId: serviceId,
      type: 'ROUTE_DEVIATION',
      endedAt: null,
      status: 'NEEDS_REVIEW',
    },
    data: { endedAt },
  });
}

async function recordRouteDeviationPoints(
  serviceId: string,
  routePolyline: string,
  points: Array<{ id: string; lat: number; lng: number; capturedAt: Date }>,
): Promise<void> {
  const orderedPoints = [...points].sort((a, b) => a.capturedAt.getTime() - b.capturedAt.getTime());
  await prisma.$transaction(async (tx) => {
    let incident = await tx.rideIncident.findFirst({
      where: {
        serviceRequestId: serviceId,
        type: 'ROUTE_DEVIATION',
        endedAt: null,
      },
      orderBy: { startedAt: 'desc' },
    });

    for (const point of orderedPoints) {
      const distanceM = distanceToPolylineMeters(point, routePolyline);
      if (distanceM == null) continue;

      if (distanceM <= ROUTE_DEVIATION_THRESHOLD_M) {
        if (incident) {
          const status = incident.status === 'OBSERVING' ? 'CLEARED' : incident.status;
          await tx.rideIncident.update({
            where: { id: incident.id },
            data: { status, endedAt: point.capturedAt },
          });
          incident = null;
        }
        continue;
      }

      if (
        incident?.lastObservedAt != null &&
        point.capturedAt.getTime() - incident.lastObservedAt.getTime() > ROUTE_SAMPLE_GAP_MS
      ) {
        await tx.rideIncident.update({
          where: { id: incident.id },
          data: {
            status: incident.status === 'OBSERVING' ? 'CLEARED' : incident.status,
            endedAt: incident.lastObservedAt,
          },
        });
        incident = null;
      }

      if (!incident) {
        incident = await tx.rideIncident.create({
          data: {
            serviceRequestId: serviceId,
            eventKey: `ride:${serviceId}:route-deviation:${point.id}`,
            type: 'ROUTE_DEVIATION',
            status: 'OBSERVING',
            startedAt: point.capturedAt,
            lastObservedAt: point.capturedAt,
            maxDistanceM: distanceM,
            metadata: {
              thresholdMeters: ROUTE_DEVIATION_THRESHOLD_M,
              sustainedSeconds: ROUTE_DEVIATION_DURATION_MS / 1000,
            },
          },
        });
        continue;
      }

      const needsReview = incident.status === 'OBSERVING' &&
        point.capturedAt.getTime() - incident.startedAt.getTime() >= ROUTE_DEVIATION_DURATION_MS;
      incident = await tx.rideIncident.update({
        where: { id: incident.id },
        data: {
          ...(needsReview ? { status: 'NEEDS_REVIEW', detectedAt: point.capturedAt } : {}),
          lastObservedAt: point.capturedAt,
          maxDistanceM: Math.max(incident.maxDistanceM ?? 0, distanceM),
        },
      });
    }
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
}

async function postDeferredCardFareBalance(
  tx: any,
  service: { id: string; clientId: string },
  amount: unknown,
): Promise<void> {
  const deferredAmount = Math.max(0, dec(amount) ?? 0);
  const posted = await tx.serviceRequest.updateMany({
    where: { id: service.id, deferredCardFareBalancePostedAt: null },
    data: { deferredCardFareBalance: deferredAmount, deferredCardFareBalancePostedAt: new Date() },
  });
  if (posted.count === 1 && deferredAmount > 0) {
    await tx.user.update({
      where: { id: service.clientId },
      data: { pendingCardFareBalance: { increment: deferredAmount } },
    });
  }
}

async function processRideCardPaymentEvent(
  service: {
    id: string;
    clientId: string;
    status: string;
    paymentMethod: string;
    paymentStatus: string;
    finalAmount: unknown;
    provider?: { stripeAccountId: string | null } | null;
  },
  eventType: string,
): Promise<void> {
  if (service.paymentMethod !== 'CARD') return;
  const authorization = await (prisma as any).paymentTransaction.findUnique({
    where: { idempotencyKey: `ride:${service.id}:authorization` },
  });
  if (!authorization?.externalId) return;
  if (eventType === 'RIDE_CARD_CAPTURE') {
    if (!['IN_PROGRESS', 'COMPLETED'].includes(service.status) || authorization.status === 'PAID') return;
    if (!['AUTHORIZED', 'PENDING'].includes(authorization.status)) {
      throw new Error(`Não é possível capturar autorização no estado ${authorization.status}`);
    }
  } else if (eventType === 'RIDE_CARD_RELEASE') {
    if (service.status !== 'CANCELLED' || authorization.status === 'PAID') return;
  } else {
    throw new Error(`Evento de pagamento de corrida desconhecido: ${eventType}`);
  }

  const isCapture = eventType === 'RIDE_CARD_CAPTURE';
  const stripe = getStripe();
  const paymentIntent = isCapture
    ? await stripe.paymentIntents.capture(authorization.externalId, {
        amount_to_capture: Math.min(
          toStripeCents(service.finalAmount),
          toStripeCents(authorization.amount),
        ),
      }, { idempotencyKey: `ride:${service.id}:capture` })
    : await stripe.paymentIntents.cancel(authorization.externalId, {
        cancellation_reason: 'requested_by_customer',
      }, { idempotencyKey: `ride:${service.id}:authorization-cancel` });
  const nextStatus = isCapture && paymentIntent.status === 'succeeded' ? 'PAID' : 'FAILED';
  let transfer: Stripe.Transfer | null = null;
  let deferredPayout: {
    paymentTransactionId: string;
    paymentIntentId: string;
    chargeId: string;
    amountCents: number;
    currency: string;
  } | null = null;
  const chargeId = typeof paymentIntent.latest_charge === 'string'
    ? paymentIntent.latest_charge
    : paymentIntent.latest_charge?.id;
  if (nextStatus === 'PAID' && chargeId) {
    if (
      config.stripeTransfersEnabled &&
      service.provider &&
      !service.provider.stripeAccountId
    ) {
      deferredPayout = {
        paymentTransactionId: authorization.id,
        paymentIntentId: paymentIntent.id,
        chargeId,
        amountCents: Math.max(
          0,
          paymentIntent.amount_received -
            Math.min(
              paymentIntent.amount_received,
              config.stripeApplicationFeeCents,
            ),
        ),
        currency: paymentIntent.currency,
      };
    } else {
      transfer = await createRideTransfer({
        serviceId: service.id,
        paymentIntentId: paymentIntent.id,
        chargeId,
        grossAmountCents: paymentIntent.amount_received,
      });
    }
  }
  let balanceIntent: Stripe.PaymentIntent | null = null;
  let balanceErrorCode: string | null = null;
  const remainingCents = nextStatus === 'PAID'
    ? Math.max(0, toStripeCents(service.finalAmount) - paymentIntent.amount_received)
    : 0;
  const balanceKey = `ride:${service.id}:fare-balance`;
  let balanceTransaction: any = null;
  if (isCapture && remainingCents > 0) {
    balanceTransaction = await (prisma as any).paymentTransaction.upsert({
      where: { idempotencyKey: balanceKey },
      update: { amount: remainingCents / 100, method: 'CARD' },
      create: {
        serviceRequestId: service.id,
        method: 'CARD',
        amount: remainingCents / 100,
        idempotencyKey: balanceKey,
        status: 'PENDING',
      },
    });
    try {
      balanceIntent = balanceTransaction.externalId
        ? await stripe.paymentIntents.retrieve(balanceTransaction.externalId)
        : await createRideFareBalanceIntent({
            serviceId: service.id,
            clientId: service.clientId,
            amountCents: remainingCents,
            idempotencyKey: balanceKey,
          });
    } catch (error) {
      if (error instanceof Stripe.errors.StripeError) {
        balanceIntent = error.payment_intent ?? null;
        balanceErrorCode = error.code ?? error.decline_code ?? 'card_error';
        if (!balanceIntent && !(error instanceof Stripe.errors.StripeCardError)) throw error;
      } else {
        throw error;
      }
    }
    const balancePaid = balanceIntent?.status === 'succeeded';
    let balanceChargeId: string | null = null;
    if (balanceIntent) {
      balanceChargeId = typeof balanceIntent.latest_charge === 'string'
        ? balanceIntent.latest_charge
        : balanceIntent.latest_charge?.id ?? null;
    }
    let balanceTransfer: Stripe.Transfer | null = null;
    let deferredBalancePayout: {
      paymentTransactionId: string;
      paymentIntentId: string;
      chargeId: string;
      amountCents: number;
      currency: string;
    } | null = null;
    if (balancePaid && balanceIntent && balanceChargeId) {
      if (
        config.stripeTransfersEnabled &&
        service.provider &&
        !service.provider.stripeAccountId
      ) {
        deferredBalancePayout = {
          paymentTransactionId: balanceTransaction.id,
          paymentIntentId: balanceIntent.id,
          chargeId: balanceChargeId,
          amountCents: Math.max(
            0,
            balanceIntent.amount_received -
              Math.min(
                balanceIntent.amount_received,
                config.stripeApplicationFeeCents,
              ),
          ),
          currency: balanceIntent.currency,
        };
      } else {
        balanceTransfer = await createRideTransfer({
          serviceId: service.id,
          paymentIntentId: balanceIntent.id,
          chargeId: balanceChargeId,
          grossAmountCents: balanceIntent.amount_received,
        });
      }
    }
    await (prisma as any).paymentTransaction.update({
      where: { idempotencyKey: balanceKey },
      data: {
        ...(balanceIntent ? { externalId: balanceIntent.id } : {}),
        status: balancePaid ? 'PAID' : balanceIntent?.status === 'processing' ? 'PENDING' : 'FAILED',
        providerPayload: {
          provider: 'stripe',
          paymentIntentId: balanceIntent?.id ?? null,
          paymentIntentStatus: balanceIntent?.status ?? null,
          chargeId: balanceChargeId ?? null,
          transferId: balanceTransfer?.id ?? null,
          ...(balanceErrorCode ? { errorCode: balanceErrorCode } : {}),
        } as Prisma.InputJsonValue,
      },
    });
    if (deferredBalancePayout) {
      await enqueueDeferredDriverPayout(deferredBalancePayout);
    }
    if (balanceIntent?.status === 'processing') {
      balanceErrorCode = null;
    } else if (!balancePaid) {
      balanceErrorCode ??= 'off_session_charge_unavailable';
    }
  }
  const unpaidBalanceCents = Math.max(
    0,
    remainingCents - (balanceIntent?.status === 'succeeded' ? balanceIntent.amount_received : 0),
  );
  const ridePaymentStatus = nextStatus !== 'PAID'
    ? nextStatus
    : balanceIntent?.status === 'processing'
      ? 'PENDING'
      : unpaidBalanceCents > 0 ? 'FAILED' : 'PAID';
  let rideCompleted = false;
  await prisma.$transaction(async (tx) => {
    const current = await (tx as any).paymentTransaction.findUnique({
      where: { idempotencyKey: `ride:${service.id}:authorization` },
    });
    const finalStatus = current?.status === 'PAID'
      ? 'PAID'
      : nextStatus;
    await (tx as any).paymentTransaction.update({
      where: { idempotencyKey: `ride:${service.id}:authorization` },
      data: {
        status: finalStatus,
        providerPayload: {
          provider: 'stripe',
          paymentIntentId: paymentIntent.id,
          paymentIntentStatus: paymentIntent.status,
          chargeId: chargeId ?? null,
          transferId: transfer?.id ?? null,
        } as Prisma.InputJsonValue,
      },
    });
    await tx.serviceRequest.updateMany({
      where: { id: service.id, paymentStatus: { not: 'PAID' } },
      data: {
        paymentStatus: ridePaymentStatus,
        ...(ridePaymentStatus === 'PAID' ? { paidAt: new Date() } : {}),
      } as any,
    });
    if (isCapture && ridePaymentStatus === 'PAID' && service.status === 'IN_PROGRESS') {
      const completed = await tx.serviceRequest.updateMany({
        where: { id: service.id, status: 'IN_PROGRESS', paymentStatus: 'PAID' },
        data: { status: 'COMPLETED' },
      });
      if (completed.count === 1) {
        rideCompleted = true;
        await closeOpenRouteIncident(tx, service.id, new Date());
        await tx.auditLog.create({
          data: {
            id: randomUUID(),
            action: 'RIDE_STATUS_COMPLETED',
            entityType: 'ServiceRequest',
            entityId: service.id,
            metadata: {
              from: 'IN_PROGRESS',
              to: 'COMPLETED',
              paymentConfirmed: true,
            },
          },
        });
      }
    }
    if (isCapture && finalStatus === 'PAID') {
      if (balanceIntent?.status === 'processing') {
        await tx.serviceRequest.updateMany({
          where: { id: service.id, deferredCardFareBalancePostedAt: null },
          data: { deferredCardFareBalance: remainingCents / 100 },
        });
      } else {
        await postDeferredCardFareBalance(tx, service, unpaidBalanceCents / 100);
      }
    } else if (isCapture && finalStatus === 'FAILED') {
      await restoreCarriedRideBalances(tx, service);
    }
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  if (deferredPayout) {
    await enqueueDeferredDriverPayout(deferredPayout);
  }
  if (isCapture) {
    liveHub.sendToService(service.id, 'service:payment', { serviceId: service.id, paymentStatus: ridePaymentStatus });
    liveHub.sendToUser(service.clientId, 'service:payment', { serviceId: service.id, paymentStatus: ridePaymentStatus });
  }
  if (rideCompleted) {
    liveHub.sendToService(service.id, 'service:status', { serviceId: service.id, status: 'COMPLETED' });
    liveHub.sendToUser(service.clientId, 'service:status', { serviceId: service.id, status: 'COMPLETED' });
  }
  if (
    isCapture &&
    ridePaymentStatus === 'PAID' &&
    (rideCompleted || service.status === 'COMPLETED')
  ) {
    const finalFare = dec(service.finalAmount) ?? 0;
    const amountText = finalFare.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
    sendPushToUser(service.clientId, {
      title: 'Corrida finalizada',
      body: `Valor final ${amountText} cobrado automaticamente no cartão salvo.`,
      data: { serviceId: service.id, status: 'COMPLETED', type: 'RIDE_CARD_PAYMENT' },
    }).catch((error) => logger.warn('Falha ao enviar confirmação de cobrança da corrida:', error));
  }
}

/// Prestadores notificados no despacho (ainda sem aceite).
///
/// Enquanto a corrida está em `PENDING`/`OFFERED` o passageiro não tem
/// `assignedDriver`; este resumo permite mostrar "quem foi notificado"
/// sem expor telefone, avaliações ou dados sensíveis do prestador.
async function notifiedDriversFor(s: any): Promise<any[]> {
  const now = Date.now();
  const offers = Array.isArray(s?.offers)
    ? s.offers.filter((offer: any) =>
        offer.status === 'PENDING' &&
        (offer.expiresAt == null || offer.expiresAt.getTime() > now),
      )
    : [];
  if (offers.length === 0) return [];
  const userIds = [...new Set(offers.map((o: any) => o.providerId).filter((id: any) => typeof id === 'string' && id.length > 0))] as string[];
  if (userIds.length === 0) return [];
  const providers = await prisma.provider.findMany({
    where: { userId: { in: userIds } },
    include: {
      user: { select: { id: true, name: true, avatarUrl: true } },
      locations: true,
      services: { where: { active: true }, select: { category: true } },
    },
  });
  return providers.map((p: any) => {
    const vehicleService = p.services?.find((service: any) =>
      service.category === 'carro' || service.category === 'moto',
    );
    return {
      id: p.id,
      name: p.user?.name ?? 'Motorista',
      avatarUrl: p.user?.avatarUrl ?? null,
      vehicleType: normalizeVehicleCategory(p.vehicleType)
        ?? normalizeVehicleCategory(vehicleService?.category)
        ?? 'carro',
      vehicleBrand: p.vehicleBrand,
      vehicleModel: p.vehicleModel,
      vehicleColor: p.vehicleColor,
      vehicleYear: p.vehicleYear,
      vehiclePlate: p.vehiclePlate,
      lat: p.locations?.updatedAt &&
          now - p.locations.updatedAt.getTime() <= NOTIFIED_DRIVER_LOCATION_MAX_AGE_MS
        ? p.locations.lat
        : null,
      lng: p.locations?.updatedAt &&
          now - p.locations.updatedAt.getTime() <= NOTIFIED_DRIVER_LOCATION_MAX_AGE_MS
        ? p.locations.lng
        : null,
    };
  });
}

function serializeOffer(o: any): any {
  return { ...o, price: dec(o.price) };
}

function serializeNegotiation(n: any): any {
  return { ...n, price: dec(n.price) };
}

function serializeRequest(s: any, includeSensitive = false, offerProviderId?: string): any {
  const provider = s.provider;
  const rideLocations = Array.isArray(s.rideLocations) ? s.rideLocations : [];
  const { rideLocations: _rideLocationHistory, ...requestFields } = s;
  const canViewParticipantLocations = includeSensitive || (
    offerProviderId != null && provider?.user?.id === offerProviderId
  );
  const canViewStartPin = includeSensitive && Boolean(s.startPin) &&
    s.status === 'ARRIVED' && (
      s.paymentStatus === 'PAID' ||
      (s.paymentMethod === 'CARD' && s.paymentStatus === 'AUTHORIZED') ||
      (
        ['CASH', 'MERCADOPAGO_POINT', 'MERCADOPAGO_CARD'].includes(s.paymentMethod) &&
        s.providerId != null
      )
    );
  const driverLocation = rideLocations.find((location: any) => location.role === 'PROVIDER');
  const passengerLocation = rideLocations.find((location: any) => location.role === 'CLIENT');
  const vehicleService = provider?.services?.find((service: any) =>
    service.category === 'carro' || service.category === 'moto',
  );
  return {
    ...requestFields,
    // O cartão Mercado Pago é confirmado pelo passageiro depois que o PIN inicia a corrida.
    startPin: canViewStartPin ? String(s.startPin) : undefined,
    waitingFee: dec(s.waitingFee),
    baseFare: dec(s.baseFare) ?? dec(s.suggestedPrice),
    finalAmount: dec(s.finalAmount) ?? (dec(s.baseFare) ?? dec(s.suggestedPrice) ?? 0) + (dec(s.waitingFee) ?? 0),
    totalAmount: dec(s.finalAmount) ?? (dec(s.baseFare) ?? dec(s.suggestedPrice) ?? 0) + (dec(s.waitingFee) ?? 0),
    assignedDriver: provider
      ? {
          id: provider.id,
          name: provider.user?.name ?? 'Motorista',
          avatarUrl: provider.user?.avatarUrl ?? null,
          ratingAvg: provider.ratingAvg ?? 0,
          ratingCount: provider.ratingCount ?? 0,
          completedTrips: Array.isArray(provider.requests)
            ? provider.requests.filter((request: any) => request.status === 'COMPLETED').length
            : 0,
          vehicleType: normalizeVehicleCategory(provider.vehicleType) ??
            normalizeVehicleCategory(vehicleService?.category) ??
            normalizeVehicleCategory(s.category) ?? 'carro',
          vehicleBrand: provider.vehicleBrand,
          vehicleModel: provider.vehicleModel,
          vehicleColor: provider.vehicleColor,
          vehicleYear: provider.vehicleYear,
          vehiclePlate: provider.vehiclePlate,
          // Enquanto a primeira atualização GPS ainda não chegou, use a
          // posição registrada no aceite para que o passageiro não perca o
          // motorista, a rota e a estimativa de chegada.
          lat: canViewParticipantLocations
            ? driverLocation?.lat ?? provider.locations?.lat ?? s.driverStartLat ?? null
            : null,
          lng: canViewParticipantLocations
            ? driverLocation?.lng ?? provider.locations?.lng ?? s.driverStartLng ?? null
            : null,
          speedKmh: canViewParticipantLocations ? provider.locations?.speedKmh ?? null : null,
          locationUpdatedAt: canViewParticipantLocations
            ? driverLocation?.capturedAt ?? provider.locations?.updatedAt ?? null
            : null,
        }
      : null,
    ...(canViewParticipantLocations && Array.isArray(s.rideLocations) ? {
      passengerLocation: passengerLocation ? {
        lat: passengerLocation.lat,
        lng: passengerLocation.lng,
        updatedAt: passengerLocation.capturedAt,
      } : null,
    } : {}),
    suggestedPrice: dec(s.suggestedPrice),
    fareAdjustments: (s.fareAdjustments ?? []).map((adjustment: any) => ({ ...adjustment, amount: dec(adjustment.amount) })),
    offers: offerProviderId
      ? (s.offers ?? [])
        .filter((o: any) => o.providerId === offerProviderId)
        .map((o: any) => serializeOffer(o))
      : [],
    negotiations: (s.negotiations ?? []).map((n: any) => serializeNegotiation(n)),
  };
}

async function dispatch(
  req: any,
  excludedProviderUserIds: ReadonlySet<string> = new Set(),
  options: {
    allowedProviderUserIds?: ReadonlySet<string>;
    skipPreferredProvider?: boolean;
    broadcastNearby?: boolean;
  } = {},
): Promise<string[]> {
  const authorizedCard = req.paymentMethod === 'CARD' && req.paymentStatus === 'AUTHORIZED';
  const pointPayment =
    req.paymentMethod === 'MERCADOPAGO_POINT' &&
    req.paymentStatus === 'PENDING';
  const mercadoPagoCardPayment =
    req.paymentMethod === 'MERCADOPAGO_CARD' &&
    req.paymentStatus === 'PENDING';
  if (req.paymentMethod !== 'CASH' && !authorizedCard && !pointPayment && !mercadoPagoCardPayment) {
    logger.info('Ride dispatch skipped for unsupported payment method', {
      serviceId: req.id,
      paymentMethod: req.paymentMethod,
      paymentStatus: req.paymentStatus,
    });
    return [];
  }
  const nearby = await findNearbyProviders(
    req.originLat,
    req.originLng,
    50,
    req.category,
    pointPayment,
    mercadoPagoCardPayment,
  );
  logger.info('Dispatch candidates resolved', {
    category: req.category,
    candidateCount: nearby.length,
  });
  if (nearby.length === 0) {
    logger.info('Dispatch found no eligible providers', {
      category: req.category,
      reason: 'no active nearby provider with matching vehicle category',
    });
  }
  const previousOffers = await prisma.serviceOffer.findMany({
    where: { serviceRequestId: req.id },
    select: {
      id: true,
      providerId: true,
      status: true,
      createdAt: true,
      expiresAt: true,
      isFavoriteDriver: true,
    },
  });
  const alreadyContacted = new Set(previousOffers.map((offer) => offer.providerId));
  if (!options.skipPreferredProvider && typeof req.preferredProviderId === 'string') {
    const favorite = await prisma.provider.findUnique({
      where: { id: req.preferredProviderId },
      select: { userId: true },
    });
    const favoriteUserId = favorite?.userId;
    const pendingFavoriteOffer = previousOffers.find((offer) =>
      offer.providerId === favoriteUserId &&
      offer.isFavoriteDriver &&
      offer.status === 'PENDING',
    );
    if (favoriteUserId && pendingFavoriteOffer) {
      const requestExpiry = req.expiresAt?.getTime?.() ?? Number.POSITIVE_INFINITY;
      const fallbackAt = new Date(Math.min(
        pendingFavoriteOffer.createdAt.getTime() + PRIORITY_DISPATCH_WINDOW_MS,
        requestExpiry,
      ));
      await ensureFavoriteFallbackEvent(
        req,
        req.preferredProviderId,
        favoriteUserId,
        fallbackAt,
      );
      scheduleFavoriteFallbackProcessing(req.id, fallbackAt);
      return [pendingFavoriteOffer.id];
    }

    if (favoriteUserId) {
      const pendingFallbackOffer = previousOffers.find((offer) =>
        offer.status === 'PENDING' && offer.providerId !== favoriteUserId,
      );
      if (pendingFallbackOffer) {
        const requestExpiry = req.expiresAt?.getTime?.() ?? Number.POSITIVE_INFINITY;
        const fallbackAt = new Date(Math.min(
          pendingFallbackOffer.createdAt.getTime() + PRIORITY_DISPATCH_WINDOW_MS,
          requestExpiry,
        ));
        await ensureFavoriteFallbackEvent(
          req,
          req.preferredProviderId,
          favoriteUserId,
          fallbackAt,
        );
        scheduleFavoriteFallbackProcessing(req.id, fallbackAt);
        return [pendingFallbackOffer.id];
      }

      const favoriteEligible = nearby.find((provider) => provider.userId === favoriteUserId);
      if (
        favoriteEligible &&
        !alreadyContacted.has(favoriteUserId) &&
        !excludedProviderUserIds.has(favoriteUserId)
      ) {
        const requestCreatedAt = req.createdAt?.getTime?.() ?? Date.now();
        const requestExpiry = req.expiresAt?.getTime?.() ?? Number.POSITIVE_INFINITY;
        const fallbackAt = new Date(Math.min(
          requestCreatedAt + PRIORITY_DISPATCH_WINDOW_MS,
          requestExpiry,
        ));
        const offer = await createDispatchOffer(req, favoriteEligible, true, req.expiresAt);
        await ensureFavoriteFallbackEvent(req, req.preferredProviderId, favoriteUserId, fallbackAt);
        scheduleFavoriteFallbackProcessing(req.id, fallbackAt);
        await prisma.serviceRequest.updateMany({
          where: { id: req.id, status: 'PENDING' },
          data: { status: 'OFFERED' },
        });
        return [offer.id];
      }

      if (!favoriteEligible) {
        await prisma.serviceOutboxEvent.createMany({
          data: [{
            serviceRequestId: req.id,
            type: 'FAVORITE_DRIVER_INFO_NOTIFICATION',
            eventKey: `FAVORITE_DRIVER_INFO_NOTIFICATION:${req.id}`,
            payload: {
              providerId: favoriteUserId,
              originAddress: req.originAddress,
              destination: typeof req.destAddress === 'string'
                ? req.destAddress
                : 'destino não informado',
            } as Prisma.InputJsonValue,
          }],
          skipDuplicates: true,
        });
      }

      const connectedUserIds = new Set(await connectedDriverUserIds(req.preferredProviderId));
      connectedUserIds.delete(favoriteUserId);
      const excluded = new Set([...excludedProviderUserIds, favoriteUserId]);
      const firstEligible = nearby.find((provider) =>
        connectedUserIds.has(provider.userId) &&
        !alreadyContacted.has(provider.userId) &&
        !excluded.has(provider.userId),
      );
      const requestCreatedAt = req.createdAt?.getTime?.() ?? Date.now();
      const requestExpiry = req.expiresAt?.getTime?.() ?? Number.POSITIVE_INFINITY;
      const fallbackAt = new Date(Math.min(
        requestCreatedAt + PRIORITY_DISPATCH_WINDOW_MS,
        requestExpiry,
      ));
      const offer = firstEligible
        ? await createDispatchOffer(req, firstEligible, false, req.expiresAt)
        : null;
      await ensureFavoriteFallbackEvent(req, req.preferredProviderId, favoriteUserId, fallbackAt);
      scheduleFavoriteFallbackProcessing(req.id, fallbackAt);
      if (!offer) return [];
      await prisma.serviceRequest.updateMany({
        where: { id: req.id, status: 'PENDING' },
        data: { status: 'OFFERED' },
      });
      return [offer.id];
    }
  }

  const created: string[] = [];
  const maxProviders = options.broadcastNearby
    ? MAX_NEARBY_DISPATCH_PROVIDERS
    : DISPATCH_MAX_PROVIDERS;
  for (const p of nearby
    .filter((provider) =>
      !alreadyContacted.has(provider.userId) &&
      !excludedProviderUserIds.has(provider.userId) &&
      (!options.allowedProviderUserIds || options.allowedProviderUserIds.has(provider.userId)),
    )
    .slice(0, maxProviders)) {
    let offer: { id: string };
    try {
      offer = await createDispatchOffer(req, p, false);
    } catch (error) {
      if (error instanceof Prisma.PrismaClientKnownRequestError && error.code === 'P2002') continue;
      throw error;
    }
    created.push(offer.id);
  }
  if (created.length > 0) {
    await prisma.serviceRequest.updateMany({
      where: { id: req.id, status: 'PENDING' },
      data: { status: 'OFFERED' },
    });
  }
  return created;
}

async function ensureFavoriteFallbackEvent(
  req: any,
  favoriteProviderId: string,
  favoriteUserId: string,
  availableAt: Date,
): Promise<void> {
  await prisma.serviceOutboxEvent.createMany({
    data: [{
      serviceRequestId: req.id,
      type: 'RIDE_DISPATCH_FAVORITE_FALLBACK',
      eventKey: `RIDE_DISPATCH_FAVORITE_FALLBACK:${req.id}`,
      payload: { favoriteProviderId, favoriteUserId } as Prisma.InputJsonValue,
      availableAt,
    }],
    skipDuplicates: true,
  });
}

function scheduleFavoriteFallbackProcessing(serviceRequestId: string, fallbackAt: Date): void {
  const timer = setTimeout(() => {
    processDispatchOutbox(serviceRequestId).catch((error) =>
      logger.warn('Favorite driver fallback failed:', error),
    );
  }, Math.max(0, fallbackAt.getTime() - Date.now() + 100));
  timer.unref();
}

async function createDispatchOffer(
  req: any,
  provider: { userId: string },
  isFavoriteDriver: boolean,
  expiresAt?: Date,
): Promise<{ id: string }> {
  return prisma.$transaction(async (tx) => {
    const defaultExpiry = new Date(Date.now() + OFFER_TTL_MS);
    const requestExpiry = req.expiresAt?.getTime?.() ?? defaultExpiry.getTime();
    const createdOffer = await tx.serviceOffer.create({
      data: {
        serviceRequestId: req.id,
        providerId: provider.userId,
        price: req.suggestedPrice ?? req.baseFare ?? 5.5,
        message: 'Despacho automático',
        expiresAt: new Date(Math.min(expiresAt?.getTime() ?? defaultExpiry.getTime(), requestExpiry)),
        isFavoriteDriver,
      },
    });
    const destination = typeof req.destAddress === 'string' && req.destAddress.trim()
      ? req.destAddress.trim()
      : 'o destino informado';
    await tx.serviceOutboxEvent.create({
      data: {
        serviceRequestId: req.id,
        type: 'DISPATCH_NOTIFICATION',
        eventKey: `DISPATCH_NOTIFICATION:${createdOffer.id}`,
        payload: {
          providerId: provider.userId,
          offerId: createdOffer.id,
          destination,
          amount: dec(req.finalAmount) ?? dec(req.suggestedPrice),
          isFavoriteDriver,
        } as Prisma.InputJsonValue,
      },
    });
    return createdOffer;
  });
}

export async function renewExpiredOffers(): Promise<void> {
  const now = new Date();
  const expiredRequests = await prisma.serviceRequest.findMany({
    where: { status: { in: ['PAYMENT_AUTHORIZING', 'PENDING', 'OFFERED'] }, expiresAt: { lte: now } },
    select: {
      id: true,
      clientId: true,
      status: true,
      carriedCardFareBalance: true,
      carriedCancellationFee: true,
      paymentMethod: true,
    },
    take: 200,
  } as any) as Array<{
    id: string;
    clientId: string;
    status: string;
    carriedCardFareBalance: unknown;
    carriedCancellationFee: unknown;
    paymentMethod: string;
  }>;
  for (const request of expiredRequests) {
    const closed = await prisma.$transaction(async (tx) => {
      const result = await tx.serviceRequest.updateMany({
        where: {
          id: request.id,
          status: { in: ['PAYMENT_AUTHORIZING', 'PENDING', 'OFFERED'] },
          expiresAt: { lte: now },
        },
        data: {
          status: 'CANCELLED',
          cancellationReason: 'NO_DRIVER_FOUND',
          ...(request.status === 'PAYMENT_AUTHORIZING' ? { paymentStatus: 'FAILED' } : {}),
        },
      } as any);
      if (result.count === 1) {
        await restoreCarriedRideBalances(tx, request);
        if (request.paymentMethod === 'CARD') {
          await enqueueRideCardEvent(tx, request.id, 'RIDE_CARD_RELEASE', now);
        }
        await tx.serviceOffer.updateMany({
          where: { serviceRequestId: request.id, status: 'PENDING' },
          data: { status: 'DECLINED', respondedAt: now },
        });
        await tx.auditLog.create({
          data: {
            id: randomUUID(),
            action: 'RIDE_EXPIRED_NO_DRIVER',
            entityType: 'ServiceRequest',
            entityId: request.id,
            metadata: { reason: 'NO_DRIVER_FOUND' },
          },
        });
        await tx.serviceOutboxEvent.create({
          data: {
            serviceRequestId: request.id,
            type: 'RIDE_EXPIRED_NOTIFICATION',
            eventKey: `RIDE_EXPIRED_NOTIFICATION:${request.id}`,
            availableAt: new Date(),
          },
        });
      }
      return result.count === 1;
    }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
    if (closed) processDispatchOutbox().catch((error) => logger.warn('Expiry outbox failed:', error));
  }
  const expired = await prisma.serviceOffer.findMany({
    where: {
      status: 'PENDING',
      isFavoriteDriver: false,
      expiresAt: { lte: now },
      serviceRequest: { expiresAt: { gt: now } },
    },
    select: { id: true, serviceRequestId: true, providerId: true, attempts: true, serviceRequest: { select: { expiresAt: true } } },
    take: 200,
  } as any) as unknown as Array<{ id: string; serviceRequestId: string; providerId: string; attempts: number; serviceRequest: { expiresAt: Date | null } }>;
  for (const offer of expired) {
    await prisma.$transaction(async (tx) => {
      const attempt = offer.attempts + 1;
      const renewed = await tx.serviceOffer.updateMany({
        where: { id: offer.id, status: 'PENDING', expiresAt: { lte: now } },
        data: {
          attempts: { increment: 1 },
          expiresAt: new Date(Math.min(now.getTime() + OFFER_TTL_MS, offer.serviceRequest.expiresAt!.getTime())),
          respondedAt: null,
        },
      });
      if (renewed.count !== 1) return;
      await tx.auditLog.create({
        data: {
          id: randomUUID(),
          action: 'OFFER_RENEWED',
          entityType: 'ServiceOffer',
          entityId: offer.id,
          metadata: { serviceRequestId: offer.serviceRequestId, attempts: attempt },
        },
      });
      await tx.serviceOutboxEvent.create({
        data: {
          serviceRequestId: offer.serviceRequestId,
          type: 'OFFER_RENEWED_NOTIFICATION',
          eventKey: `OFFER_RENEWED:${offer.id}:${attempt}`,
          payload: { offerId: offer.id, providerId: offer.providerId, attempt } as Prisma.InputJsonValue,
        },
      });
    }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  }
}

const offerExpiryTimer = setInterval(() => {
  renewExpiredOffers().catch((error) => logger.warn('Offer renewal failed:', error));
}, 10_000);
offerExpiryTimer.unref();

export async function processDispatchOutbox(serviceRequestId?: string): Promise<void> {
  const now = new Date();
  const pending = await prisma.serviceOutboxEvent.findMany({
    where: {
      ...(serviceRequestId ? { serviceRequestId } : {}),
      type: { in: ['RIDE_DISPATCH', 'RIDE_DISPATCH_FAVORITE_FALLBACK', 'FAVORITE_DRIVER_INFO_NOTIFICATION', 'RIDE_CREATED_NOTIFICATION', 'DISPATCH_NOTIFICATION', 'DISPATCH_CANCELLED_NOTIFICATION', 'RIDE_EXPIRED_NOTIFICATION', 'OFFER_RENEWED_NOTIFICATION', 'RIDE_CARD_CAPTURE', 'RIDE_CARD_RELEASE'] },
      processedAt: null,
      OR: [
        { lockedUntil: null },
        { lockedUntil: { lte: now } },
      ],
      availableAt: { lte: now },
    },
    orderBy: { availableAt: 'asc' },
    take: 20,
  });

  const hasBatchDispatchEvent = pending.some((event) =>
    [
      'RIDE_DISPATCH',
      'RIDE_DISPATCH_FAVORITE_FALLBACK',
      'DISPATCH_NOTIFICATION',
      'DISPATCH_CANCELLED_NOTIFICATION',
    ].includes(event.type),
  );
  const handledDispatchEventIds = new Set<string>();
  for (const event of pending) {
    if (handledDispatchEventIds.has(event.id)) continue;

    if (event.type === 'DISPATCH_NOTIFICATION' || event.type === 'DISPATCH_CANCELLED_NOTIFICATION') {
      const cancellation = event.type === 'DISPATCH_CANCELLED_NOTIFICATION';
      const dispatchEvents = await prisma.serviceOutboxEvent.findMany({
        where: {
          serviceRequestId: event.serviceRequestId,
          type: event.type,
          processedAt: null,
          OR: [
            { lockedUntil: null },
            { lockedUntil: { lte: now } },
          ],
          availableAt: { lte: now },
        },
        orderBy: { availableAt: 'asc' },
        take: DISPATCH_MAX_PROVIDERS,
      });
      for (const dispatchEvent of dispatchEvents) {
        handledDispatchEventIds.add(dispatchEvent.id);
      }
      if (dispatchEvents.length === 0) {
        handledDispatchEventIds.add(event.id);
        continue;
      }

      const lockedEvents = (await Promise.all(dispatchEvents.map(async (dispatchEvent) => {
        const locked = await prisma.serviceOutboxEvent.updateMany({
          where: {
            id: dispatchEvent.id,
            processedAt: null,
            OR: [
              { lockedUntil: null },
              { lockedUntil: { lte: now } },
            ],
          },
          data: {
            attempts: { increment: 1 },
            lockedUntil: new Date(Date.now() + 30_000),
          },
        });
        return locked.count === 1 ? dispatchEvent : null;
      }))).filter((dispatchEvent): dispatchEvent is (typeof dispatchEvents)[number] => dispatchEvent !== null);
      if (lockedEvents.length === 0) continue;

      const request = await prisma.serviceRequest.findUnique({
        where: { id: event.serviceRequestId },
        include: {
          offers: true,
          negotiations: true,
          fareAdjustments: true,
          client: { select: { name: true } },
          provider: { select: { stripeAccountId: true } },
        } as any,
      });
      if (!request || (!cancellation && !['PENDING', 'OFFERED'].includes(request.status))) {
        await prisma.serviceOutboxEvent.updateMany({
          where: { id: { in: lockedEvents.map((dispatchEvent) => dispatchEvent.id) } },
          data: {
            processedAt: new Date(),
            lockedUntil: null,
            lastError: 'request no longer eligible for dispatch notification',
          },
        });
        continue;
      }

      const eligibleEvents = lockedEvents.filter((dispatchEvent) => {
        const payload = dispatchEvent.payload && typeof dispatchEvent.payload === 'object'
          ? dispatchEvent.payload as Record<string, unknown>
          : {};
        const offer = (request.offers as Array<{ id: string; status: string; providerId: string }> | undefined)
          ?.find((candidate) =>
            candidate.id === payload.offerId &&
            candidate.providerId === payload.providerId &&
            candidate.status === (cancellation ? 'DECLINED' : 'PENDING'),
          );
        return offer != null && (cancellation || (
          request.providerId == null &&
          ['PENDING', 'OFFERED'].includes(request.status)
        ));
      });
      const staleEvents = lockedEvents.filter((dispatchEvent) => !eligibleEvents.includes(dispatchEvent));
      if (staleEvents.length > 0) {
        await prisma.serviceOutboxEvent.updateMany({
          where: { id: { in: staleEvents.map((dispatchEvent) => dispatchEvent.id) } },
          data: {
            processedAt: new Date(),
            lockedUntil: null,
            lastError: 'offer is no longer eligible for dispatch notification',
          },
        });
      }
      const messages = eligibleEvents.flatMap((dispatchEvent) => {
        const payload = dispatchEvent.payload && typeof dispatchEvent.payload === 'object'
          ? dispatchEvent.payload as Record<string, unknown>
          : {};
        if (typeof payload.providerId !== 'string') return [];
        return [{
          userId: payload.providerId,
          event: 'service:dispatch',
          data: {
            serviceId: request.id,
            offerId: payload.offerId,
            ...(payload.isFavoriteDriver === true ? { isFavoriteDriver: true } : {}),
            ...(cancellation ? { cancelled: true } : {}),
          },
        }];
      });
      if (messages.length > 0) liveHub.sendToUsers(messages);

      await Promise.all(eligibleEvents.map(async (dispatchEvent) => {
        const payload = dispatchEvent.payload && typeof dispatchEvent.payload === 'object'
          ? dispatchEvent.payload as Record<string, unknown>
          : {};
        const amount = typeof payload.amount === 'number'
          ? payload.amount
          : dec(request.finalAmount) ?? dec(request.suggestedPrice);
        const destination = typeof payload.destination === 'string'
          ? payload.destination
          : 'o destino informado';
        try {
          await createRideNotification({
            dedupeKey: dispatchEvent.eventKey,
            userId: typeof payload.providerId === 'string' ? payload.providerId : request.clientId,
            type: 'DISPATCH',
            title: cancellation ? 'Oferta cancelada' : 'Nova corrida disponivel!',
            body: cancellation
              ? 'Esta oferta não está mais disponível.'
              : `Corrida para ${destination}. Toque para ver e aceitar.`,
            serviceId: request.id,
            amount,
            metadata: cancellation
              ? { offerId: payload.offerId, cancelled: true }
              : {
                  offerId: payload.offerId,
                  destination,
                  ...(payload.isFavoriteDriver === true ? { isFavoriteDriver: true } : {}),
                },
          });
          await prisma.serviceOutboxEvent.update({
            where: { id: dispatchEvent.id },
            data: { processedAt: new Date(), lockedUntil: null, lastError: null },
          });
        } catch (error) {
          await prisma.serviceOutboxEvent.update({
            where: { id: dispatchEvent.id },
            data: {
              lockedUntil: null,
              availableAt: new Date(Date.now() + 15_000),
              lastError: String(error),
            },
          });
        }
      }));
      continue;
    }

    const locked = await prisma.serviceOutboxEvent.updateMany({
      where: {
        id: event.id,
        processedAt: null,
        OR: [
          { lockedUntil: null },
          { lockedUntil: { lte: now } },
        ],
      },
      data: {
        attempts: { increment: 1 },
        lockedUntil: new Date(Date.now() + 30_000),
      },
    });
    if (locked.count !== 1) continue;

    try {
      const request = await prisma.serviceRequest.findUnique({
        where: { id: event.serviceRequestId },
        include: {
          offers: true,
          negotiations: true,
          fareAdjustments: true,
          client: { select: { name: true } },
          provider: { select: { stripeAccountId: true } },
        } as any,
      });
      const payload = event.payload && typeof event.payload === 'object'
        ? event.payload as Record<string, unknown>
        : {};
      const requestClientName = (request as { client?: { name?: string } } | null)
        ?.client?.name;
      if (event.type === 'RIDE_DISPATCH_FAVORITE_FALLBACK') {
        if (
          request &&
          request.providerId == null &&
          ['PENDING', 'OFFERED'].includes(request.status) &&
          typeof request.preferredProviderId === 'string'
        ) {
          const favoriteUser = await prisma.provider.findUnique({
            where: { id: request.preferredProviderId },
            select: { userId: true },
          });
          if (favoriteUser) {
            const favoriteOffer = (request.offers as Array<{
              id: string;
              providerId: string;
              status: string;
              expiresAt: Date | null;
            }>).find((offer) =>
              offer.providerId === favoriteUser.userId &&
              offer.status === 'PENDING',
            );
            if (favoriteOffer?.expiresAt && favoriteOffer.expiresAt <= now) {
              await prisma.serviceOffer.updateMany({
                where: {
                  id: favoriteOffer.id,
                  status: 'PENDING',
                  expiresAt: { lte: now },
                },
                data: { expiresAt: request.expiresAt, respondedAt: null },
              });
            }
            await dispatch(request, new Set(), {
              skipPreferredProvider: true,
              broadcastNearby: true,
            });
          }
        }
        await prisma.serviceOutboxEvent.update({
          where: { id: event.id },
          data: { processedAt: new Date(), lockedUntil: null, lastError: null },
        });
        continue;
      }
      if (event.type === 'FAVORITE_DRIVER_INFO_NOTIFICATION') {
        if (
          request &&
          ['PENDING', 'OFFERED'].includes(request.status) &&
          typeof payload.providerId === 'string'
        ) {
          await createRideNotification({
            dedupeKey: event.eventKey,
            userId: payload.providerId,
            type: 'FAVORITE_RIDE_INFO',
            title: 'Seu passageiro pediu uma corrida',
            body: 'Seu passageiro favorito solicitou uma corrida, que foi encaminhada aos motoristas elegíveis da sua rede.',
            serviceId: request.id,
            metadata: {
              originAddress: payload.originAddress,
              destination: payload.destination,
              clientName: requestClientName,
            },
            pushData: {
              originAddress: String(payload.originAddress ?? ''),
              destination: String(payload.destination ?? ''),
              clientName: requestClientName ?? '',
            },
          });
          liveHub.sendToUser(payload.providerId, 'service:favorite-info', {
            serviceId: request.id,
            clientName: requestClientName,
            originAddress: payload.originAddress,
            destination: payload.destination,
          });
        }
        await prisma.serviceOutboxEvent.update({
          where: { id: event.id },
          data: { processedAt: new Date(), lockedUntil: null, lastError: null },
        });
        continue;
      }
      if (request && ['RIDE_CARD_CAPTURE', 'RIDE_CARD_RELEASE'].includes(event.type)) {
        await processRideCardPaymentEvent(request, event.type);
        await prisma.serviceOutboxEvent.update({
          where: { id: event.id },
          data: { processedAt: new Date(), lockedUntil: null, lastError: null },
        });
        continue;
      }
      if (request && event.type === 'OFFER_RENEWED_NOTIFICATION') {
        const renewedOffer = (request.offers as Array<{ id: string; status: string; providerId: string }>)
          .find((offer) => offer.id === payload.offerId);
        if (['PENDING', 'OFFERED'].includes(request.status) && renewedOffer?.status === 'PENDING') {
          liveHub.sendToUser(renewedOffer.providerId, 'service:dispatch', {
            serviceId: request.id,
            offerId: renewedOffer.id,
            retry: true,
          });
        }
        await prisma.serviceOutboxEvent.update({
          where: { id: event.id },
          data: {
            processedAt: new Date(),
            lockedUntil: null,
            lastError: renewedOffer?.status === 'PENDING' ? null : 'offer no longer eligible for renewal notification',
          },
        });
        continue;
      }
      if (request && ['RIDE_CREATED_NOTIFICATION', 'DISPATCH_NOTIFICATION', 'RIDE_EXPIRED_NOTIFICATION'].includes(event.type)) {
        if (event.type === 'DISPATCH_NOTIFICATION' && !['PENDING', 'OFFERED'].includes(request.status)) {
          await prisma.serviceOutboxEvent.update({
            where: { id: event.id },
            data: { processedAt: new Date(), lockedUntil: null, lastError: 'request no longer eligible for dispatch notification' },
          });
          continue;
        }
        const expired = event.type === 'RIDE_EXPIRED_NOTIFICATION';
        const dispatched = event.type === 'DISPATCH_NOTIFICATION';
        const amount = dispatched && typeof payload.amount === 'number'
          ? payload.amount
          : dec(request.finalAmount) ?? dec(request.suggestedPrice);
        const destination = typeof payload.destination === 'string' ? payload.destination : 'o destino informado';
        await createRideNotification({
          dedupeKey: event.eventKey,
          userId: dispatched && typeof payload.providerId === 'string' ? payload.providerId : request.clientId,
          type: expired ? 'RIDE_EXPIRED' : dispatched ? 'DISPATCH' : 'RIDE_REQUESTED',
          title: expired ? 'Nenhum motorista encontrado' : dispatched ? 'Nova corrida disponivel!' : 'Corrida solicitada',
          body: expired
            ? 'Não encontramos um motorista disponível em cinco minutos.'
            : dispatched
              ? `Corrida para ${destination}. Toque para ver e aceitar.`
              : `Sua corrida foi solicitada por R$ ${(amount ?? 0).toFixed(2)}.`,
          serviceId: request.id,
          amount,
          metadata: expired
            ? { reason: 'NO_DRIVER_FOUND' }
            : dispatched
              ? { offerId: payload.offerId, destination }
              : { category: request.category, originAddress: request.originAddress, destAddress: request.destAddress },
        });
        if (expired) {
          liveHub.sendToUser(request.clientId, 'service:expired', { serviceId: request.id, reason: 'NO_DRIVER_FOUND' });
        } else if (dispatched && typeof payload.providerId === 'string') {
          liveHub.sendToUser(payload.providerId, 'service:dispatch', {
            serviceId: request.id,
            offerId: payload.offerId,
          });
        }
        await prisma.serviceOutboxEvent.update({
          where: { id: event.id },
          data: { processedAt: new Date(), lockedUntil: null, lastError: null },
        });
        continue;
      }
      if (!request || !['PENDING', 'OFFERED'].includes(request.status)) {
        await prisma.serviceOutboxEvent.update({
          where: { id: event.id },
          data: { processedAt: new Date(), lockedUntil: null, lastError: 'request not eligible for dispatch' },
        });
        continue;
      }
      const excludedProviderUserId = typeof payload.excludeProviderUserId === 'string'
        ? payload.excludeProviderUserId
        : null;
      await dispatch(
        request as any,
        excludedProviderUserId ? new Set([excludedProviderUserId]) : undefined,
      );
      await prisma.serviceOutboxEvent.update({
        where: { id: event.id },
        data: { processedAt: new Date(), lockedUntil: null, lastError: null },
      });
    } catch (error) {
      await prisma.serviceOutboxEvent.update({
        where: { id: event.id },
        data: {
          lockedUntil: null,
          availableAt: new Date(Date.now() + 15_000),
          lastError: String(error),
        },
      });
    }
  }
  if (hasBatchDispatchEvent) await processDispatchOutbox(serviceRequestId);
}

setInterval(() => {
  processDispatchOutbox().catch((error) => logger.warn('Dispatch outbox failed:', error));
}, 15_000).unref();

async function canAccess(me: any, svc: any): Promise<boolean> {
  if (me.role === 'ADMIN') return true;
  if (me.userId === svc.clientId) return true;
  if (me.role === 'PROVIDER') {
    // svc.providerId guarda o ID da tabela Provider (não do usuário).
    // Resolve o dono do perfil de prestador para comparar com o userId do token.
    if (svc.providerId) {
      const provider = await prisma.provider.findUnique({ where: { id: svc.providerId } });
      if (provider && provider.userId === me.userId) return true;
    }
    // Prestadores podem ver solicitações abertas para ofertar.
    if (svc.status === 'PENDING' || svc.status === 'OFFERED') return true;
  }
  return false;
}

router.get('/pricing-config', asyncHandler(async (_req, res) => {
  res.json({
    rideFarePocCents: config.rideFarePocCents,
    availablePaymentMethods: [
      'MERCADOPAGO_POINT',
      ...(isRidePaymentMethodEnabled('CASH') ? ['CASH'] : []),
    ],
  });
}));

function isRidePaymentMethodEnabled(method: string): boolean {
  if (method === 'MERCADOPAGO_POINT') return true;
  if (method === 'CASH') return !config.ridePointOnly || config.rideCashEnabled;
  if (method === 'MERCADOPAGO_CARD') return config.rideInAppCardEnabled;
  return !config.ridePointOnly;
}

function sendRidePaymentMethodUnavailable(res: Response): void {
  res.status(409).json({
    code: 'RIDE_PAYMENT_METHOD_DISABLED',
    error: 'Esta forma de pagamento não está disponível para novas corridas.',
  });
}

router.post('/quote', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const parsed = parseBody(rideQuoteSchema, req.body);
  if (parsed.error || !parsed.data) {
    res.status(400).json({ error: parsed.error ?? 'Dados inválidos' });
    return;
  }
  if (!isRidePaymentMethodEnabled(parsed.data.paymentMethod)) {
    sendRidePaymentMethodUnavailable(res);
    return;
  }
  const client = await prisma.user.findUnique({
    where: { id: req.auth!.userId },
    select: { pendingCancellationFee: true, pendingCardFareBalance: true },
  });
  if (parsed.data.paymentMethod === 'MERCADOPAGO_CARD') {
    if (!config.mercadoPagoCardPaymentsAvailable) {
      res.status(503).json({
        code: 'MERCADOPAGO_CARD_NOT_CONFIGURED',
        error: 'O pagamento por cartão Mercado Pago não está disponível no momento.',
      });
      return;
    }
    const savedCard = await prisma.mercadoPagoCustomer.findUnique({
      where: { userId: req.auth!.userId },
      select: { card: { select: { id: true } } },
    });
    if (!savedCard?.card) {
      res.status(409).json({
        code: 'MERCADOPAGO_CARD_REQUIRED',
        error: 'Salve um cartão Mercado Pago antes de solicitar esta corrida.',
      });
      return;
    }
  }
  const pendingCancellationFee = dec(client?.pendingCancellationFee) ?? 0;
  const pendingCardFareBalance = dec(client?.pendingCardFareBalance) ?? 0;
  const quote = await quoteRide(parsed.data);
  const baseFare = config.rideFarePocCents > 0
    ? config.rideFarePocCents / 100
    : Math.round(quote.baseFare * ridePaymentMultiplier(parsed.data.paymentMethod) * 100) / 100;
  const amount = config.rideFarePocCents > 0
    ? baseFare
    : baseFare + pendingCancellationFee + pendingCardFareBalance;
  const issuedAt = Date.now();
  const fareQuoteToken = createRideFareQuoteToken({
    version: 1,
    clientId: req.auth!.userId,
    ...parsed.data,
    baseFare,
    pendingCancellationFee,
    pendingCardFareBalance,
    amount,
    distanceM: quote.distanceM,
    durationS: quote.durationS,
    routePolyline: quote.routePolyline ?? null,
    issuedAt,
    expiresAt: issuedAt + RIDE_FARE_QUOTE_TTL_MS,
  }, config.jwtSecret);
  res.json({
    baseFare,
    pendingCancellationFee,
    pendingCardFareBalance,
    amount,
    distanceM: quote.distanceM,
    durationS: quote.durationS,
    fareQuoteToken,
  });
}));

// Criar solicitação + despacho inteligente
router.post('/', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const parsed = parseBody(serviceRequestSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const { data } = parsed;
  const requestedSchedule = data.scheduledFor ? new Date(data.scheduledFor) : null;
  if (requestedSchedule) {
    const scheduleDeltaMs = requestedSchedule.getTime() - Date.now();
    if (scheduleDeltaMs <= 0 || scheduleDeltaMs > 60 * 60_000) {
      res.status(400).json({
        code: 'RIDE_SCHEDULE_OUT_OF_RANGE',
        error: 'Agende a corrida para um horário futuro de até 1 hora.',
      });
      return;
    }
  }
  if (!isRidePaymentMethodEnabled(data.paymentMethod)) {
    sendRidePaymentMethodUnavailable(res);
    return;
  }
  if (data.paymentMethod === 'MERCADOPAGO_CARD') {
    if (!config.mercadoPagoCardPaymentsAvailable) {
      res.status(503).json({
        code: 'MERCADOPAGO_CARD_NOT_CONFIGURED',
        error: 'O pagamento por cartão Mercado Pago não está disponível no momento.',
      });
      return;
    }
    const savedCard = await prisma.mercadoPagoCustomer.findUnique({
      where: { userId: req.auth!.userId },
      select: { card: { select: { id: true } } },
    });
    if (!savedCard?.card) {
      res.status(409).json({
        code: 'MERCADOPAGO_CARD_REQUIRED',
        error: 'Salve um cartão Mercado Pago antes de solicitar esta corrida.',
      });
      return;
    }
  }
  const idempotencyKey = req.header('Idempotency-Key')?.trim() || null;
  if (idempotencyKey && (idempotencyKey.length < 8 || idempotencyKey.length > 100)) {
    res.status(400).json({ error: 'Idempotency-Key inválida' });
    return;
  }
  if (data.paymentMethod === 'CARD' && !config.stripeSecretKey) {
    res.status(503).json({
      code: 'STRIPE_NOT_CONFIGURED',
      error: 'O pagamento com cartão não está configurado no momento.',
    });
    return;
  }

  const respondToExistingRequest = async (existingRequest: any) => {
    let previous = existingRequest;
    let paymentIntentClientSecret: string | null = null;
    const payloadMatches = previous.title === data.title &&
      (previous.description ?? null) === (data.description ?? null) &&
      previous.category === data.category &&
      previous.originAddress === data.originAddress &&
      previous.originLat === data.originLat &&
      previous.originLng === data.originLng &&
      previous.destAddress === data.destAddress &&
      previous.destLat === data.destLat &&
      previous.destLng === data.destLng &&
      previous.paymentMethod === data.paymentMethod;
    const payloadAlsoMatches = payloadMatches &&
      (previous.scheduledFor?.toISOString() ?? null) === (requestedSchedule?.toISOString() ?? null) &&
      (previous.quietRide ?? false) === data.quietRide &&
      (previous.extraLuggage ?? false) === data.extraLuggage;
    if (!payloadAlsoMatches) {
      res.status(409).json({
        error: 'Idempotency-Key já usada para outra solicitação',
        code: 'IDEMPOTENCY_KEY_REUSED',
      });
      return;
    }

    if (previous.paymentMethod === 'CARD' && previous.status === 'PAYMENT_AUTHORIZING') {
      paymentIntentClientSecret = await rideAuthorizationSecret(previous.id);
      const latest = await prisma.serviceRequest.findUnique({
        where: { id: previous.id },
        include: { offers: true, negotiations: true, fareAdjustments: true } as any,
      });
      if (latest) previous = latest;
    }
    const dispatchReady = !previous.scheduledFor ||
      previous.scheduledFor.getTime() - 10 * 60_000 <= Date.now();
    const stillDispatchable = dispatchReady && ['PENDING', 'OFFERED'].includes(previous.status) &&
      (previous.expiresAt == null || previous.expiresAt > new Date());
    if (stillDispatchable) await dispatch(previous);
    const current = stillDispatchable
      ? await prisma.serviceRequest.findUnique({
          where: { id: previous.id },
          include: { offers: true, negotiations: true, fareAdjustments: true } as any,
        })
      : previous;
    const request = current ?? previous;
    res.status(200).json({
      ...serializeRequest(request, true),
      ...(paymentIntentClientSecret ? { paymentIntentClientSecret } : {}),
      notifiedDrivers: await notifiedDriversFor(request),
    });
  };

  if (idempotencyKey) {
    const previous = await prisma.serviceRequest.findUnique({
      where: { clientId_idempotencyKey: { clientId: req.auth!.userId, idempotencyKey } },
      include: { offers: true, negotiations: true },
    });
    if (previous) {
      await respondToExistingRequest(previous);
      return;
    }
  }

  const fareQuote = verifyRideFareQuoteToken(data.fareQuoteToken, config.jwtSecret);
  const quoteMatchesRequest = fareQuote != null &&
    fareQuote.clientId === req.auth!.userId &&
    fareQuote.category === data.category &&
    fareQuote.originAddress === data.originAddress &&
    fareQuote.originLat === data.originLat &&
    fareQuote.originLng === data.originLng &&
    fareQuote.destAddress === data.destAddress &&
    fareQuote.destLat === data.destLat &&
    fareQuote.destLng === data.destLng &&
    fareQuote.paymentMethod === data.paymentMethod;
  if (!quoteMatchesRequest || !fareQuote) {
    res.status(409).json({
      code: 'RIDE_QUOTE_EXPIRED_OR_INVALID',
      error: 'A cotação expirou ou não corresponde à corrida. Atualize o valor antes de solicitar.',
    });
    return;
  }

  const client = await prisma.user.findUnique({
    where: { id: req.auth!.userId },
    select: {
      pendingCancellationFee: true,
      pendingCardFareBalance: true,
      favoriteProviderId: true,
      email: true,
      name: true,
      stripeCustomerId: true,
      stripeDefaultPaymentMethodId: true,
      stripeOffSessionConsentAt: true,
    },
  });
  const pendingCancellationFee = dec(client?.pendingCancellationFee) ?? 0;
  const pendingCardFareBalance = dec(client?.pendingCardFareBalance) ?? 0;
  const sameMoney = (left: number, right: number) => Math.round(left * 100) === Math.round(right * 100);
  if (
    !sameMoney(pendingCancellationFee, fareQuote.pendingCancellationFee) ||
    !sameMoney(pendingCardFareBalance, fareQuote.pendingCardFareBalance)
  ) {
    res.status(409).json({
      code: 'PENDING_RIDE_BALANCE_CHANGED',
      error: 'O saldo pendente foi atualizado. Atualize o valor e tente novamente.',
    });
    return;
  }
  const farePocEnabled = config.rideFarePocCents > 0;
  const adjustedFare = fareQuote.baseFare;
  const totalSuggestedPrice = farePocEnabled
    ? adjustedFare
    : adjustedFare + fareQuote.pendingCancellationFee;
  const totalFinalAmount = fareQuote.amount;
  if (data.paymentMethod === 'CARD' && toStripeCents(totalFinalAmount) < 50) {
    res.status(409).json({
      code: 'RIDE_FARE_TOO_LOW_FOR_CARD',
      error: 'O valor estimado não atende ao mínimo para autorização no cartão.',
    });
    return;
  }
  if (
    data.paymentMethod === 'MERCADOPAGO_POINT' &&
    !isValidPointChargeAmount(toStripeCents(totalFinalAmount))
  ) {
    res.status(409).json({
      code: 'POINT_MARKETPLACE_FEE_EXCEEDS_AMOUNT',
      error: 'O valor estimado deve ser maior que a comissão de R$ 0,50 da plataforma.',
    });
    return;
  }
  if (
    data.paymentMethod === 'MERCADOPAGO_CARD' &&
    !isValidPointChargeAmount(toStripeCents(totalFinalAmount))
  ) {
    res.status(409).json({
      code: 'MERCADOPAGO_CARD_FEE_EXCEEDS_AMOUNT',
      error: 'O valor estimado deve ser maior que a comissão de R$ 0,50 da plataforma.',
    });
    return;
  }
  let service;
  try {
    service = await prisma.$transaction(async (tx) => {
      if (!farePocEnabled && (pendingCancellationFee > 0 || pendingCardFareBalance > 0)) {
        const claimed = await tx.user.updateMany({
          where: {
            id: req.auth!.userId,
            pendingCancellationFee,
            pendingCardFareBalance,
          },
          data: {
            ...(pendingCancellationFee > 0 ? { pendingCancellationFee: 0 } : {}),
            ...(pendingCardFareBalance > 0 ? { pendingCardFareBalance: 0 } : {}),
          },
        });
        if (claimed.count !== 1) return null;
      }
      const created = await tx.serviceRequest.create({
        data: {
          clientId: req.auth!.userId,
          preferredProviderId: client?.favoriteProviderId ?? null,
          idempotencyKey,
          title: data.title,
          description: data.description,
          category: data.category,
          originAddress: data.originAddress,
          originLat: data.originLat,
          originLng: data.originLng,
          destAddress: data.destAddress,
          destLat: data.destLat,
          destLng: data.destLng,
          suggestedPrice: totalSuggestedPrice,
          baseFare: adjustedFare,
          finalAmount: totalFinalAmount,
          plannedRoutePolyline: fareQuote.routePolyline,
          carriedCardFareBalance: farePocEnabled ? 0 : pendingCardFareBalance,
          carriedCancellationFee: farePocEnabled ? 0 : pendingCancellationFee,
          routeDistanceM: fareQuote.distanceM,
          routeDurationS: fareQuote.durationS,
          scheduledFor: requestedSchedule,
          quietRide: data.quietRide,
          extraLuggage: data.extraLuggage,
          expiresAt: new Date(
            Math.max(Date.now(), (requestedSchedule?.getTime() ?? Date.now()) - 10 * 60_000) +
              REQUEST_TTL_MS,
          ),
          paymentMethod: data.paymentMethod,
          paymentGateway:
            data.paymentMethod === 'CARD'
              ? 'STRIPE'
              : data.paymentMethod === 'MERCADOPAGO_CARD'
                ? 'MERCADOPAGO'
                : null,
          paymentStatus: 'PENDING',
          startPin: String(randomInt(1000, 10000)),
          status: data.paymentMethod === 'CARD' ? 'PAYMENT_AUTHORIZING' : 'PENDING',
        } as any,
      });
      if (data.paymentMethod === 'CARD') {
        await tx.paymentTransaction.create({
          data: {
            serviceRequestId: created.id,
            method: 'CARD',
            status: 'PENDING',
            amount: totalFinalAmount,
            idempotencyKey: `ride:${created.id}:authorization`,
          },
        });
      }
      if (!farePocEnabled && pendingCancellationFee > 0) {
        await tx.auditLog.create({
          data: {
            id: randomUUID(),
            actorId: req.auth!.userId,
            action: 'CANCELLATION_FEE_APPLIED_TO_NEXT_RIDE',
            entityType: 'ServiceRequest',
            entityId: created.id,
            metadata: { pendingCancellationFee, quotedFare: fareQuote.baseFare, totalSuggestedPrice } as Prisma.InputJsonValue,
            ip: req.ip,
          },
        });
      }
      await tx.auditLog.create({
        data: {
          id: randomUUID(),
          actorId: req.auth!.userId,
          action: 'RIDE_CREATED',
          entityType: 'ServiceRequest',
          entityId: created.id,
          metadata: { category: data.category, baseFare: fareQuote.baseFare } as Prisma.InputJsonValue,
          ip: req.ip,
        },
      });
      if (
        data.paymentMethod === 'CASH' ||
        data.paymentMethod === 'MERCADOPAGO_POINT' ||
        data.paymentMethod === 'MERCADOPAGO_CARD'
      ) {
        await tx.serviceOutboxEvent.create({
          data: {
            serviceRequestId: created.id,
            type: 'RIDE_DISPATCH',
            eventKey: `RIDE_DISPATCH:${created.id}:CREATED`,
            availableAt: new Date(
              Math.max(Date.now(), (requestedSchedule?.getTime() ?? Date.now()) - 10 * 60_000),
            ),
          },
        });
        await tx.serviceOutboxEvent.create({
          data: {
            serviceRequestId: created.id,
            type: 'RIDE_CREATED_NOTIFICATION',
            eventKey: `RIDE_CREATED_NOTIFICATION:${created.id}`,
            availableAt: new Date(),
          },
        });
      }
      return created;
    }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  } catch (error) {
    if (idempotencyKey && error instanceof Prisma.PrismaClientKnownRequestError && error.code === 'P2002') {
      const previous = await prisma.serviceRequest.findUnique({
        where: { clientId_idempotencyKey: { clientId: req.auth!.userId, idempotencyKey } },
        include: { offers: true, negotiations: true },
      });
      if (previous) {
        await respondToExistingRequest(previous);
        return;
      }
    }
    throw error;
  }
  if (!service) {
    res.status(409).json({
      code: 'PENDING_RIDE_BALANCE_CHANGED',
      error: 'O saldo pendente foi atualizado. Atualize o valor e tente novamente.',
    });
    return;
  }
  if (data.paymentMethod === 'CARD') {
    const authorizationKey = `ride:${service.id}:authorization`;
    let intent: Stripe.PaymentIntent | null = null;
    let stripeError: unknown;
    try {
      const savedCard = client?.stripeOffSessionConsentAt
        ? await getDefaultStripeCard(req.auth!.userId)
        : null;
      intent = savedCard
        ? await createRideAuthorizationIntent({
            serviceId: service.id,
            clientId: req.auth!.userId,
            customerId: savedCard.customerId,
            paymentMethodId: savedCard.paymentMethodId,
            amount: totalFinalAmount,
            idempotencyKey: authorizationKey,
          })
        : await createRideOnSessionAuthorizationIntent({
            serviceId: service.id,
            clientId: req.auth!.userId,
            customerId: await ensureStripeCustomer(req.auth!.userId),
            amount: totalFinalAmount,
            idempotencyKey: authorizationKey,
          });
    } catch (error) {
      stripeError = error;
      if (error instanceof Stripe.errors.StripeCardError) {
        intent = error.payment_intent ?? null;
      }
    }

    if (!intent) {
      const errorCode = stripeError instanceof Stripe.errors.StripeError
        ? stripeError.code ?? stripeError.type
        : 'authorization_error';
      await failCardRideAuthorization(service, errorCode);
      logger.error('Stripe ride authorization could not be created', {
        serviceId: service.id,
        errorCode,
      });
      res.status(stripeError instanceof Stripe.errors.StripeCardError ? 402 : 502).json({
        code: 'CARD_AUTHORIZATION_FAILED',
        error: 'Não foi possível preparar a autorização do cartão. Confira a carteira e tente novamente.',
      });
      return;
    }

    await prisma.paymentTransaction.update({
      where: { idempotencyKey: authorizationKey },
      data: {
        externalId: intent.id,
        providerPayload: {
          provider: 'stripe',
          paymentIntentId: intent.id,
          paymentIntentStatus: intent.status,
          captureMethod: 'manual',
        } as Prisma.InputJsonValue,
      },
    });
    await prisma.serviceRequest.updateMany({
      where: { id: service.id, status: 'PAYMENT_AUTHORIZING' },
      data: { paymentExternalId: intent.id },
    });

    if (intent.status === 'requires_capture') {
      const activated = await activateCardRide(service.id, intent);
      if (activated) notifyAuthorizedRide(service.id, req.auth!.userId);
      const full = activated
        ? await prisma.serviceRequest.findUnique({
            where: { id: service.id },
            include: { offers: true, negotiations: true, fareAdjustments: true } as any,
          })
        : null;
      res.status(201).json({
        ...serializeRequest(
          full ?? {
            ...service,
            status: 'PENDING',
            paymentStatus: 'AUTHORIZED',
            paymentExternalId: intent.id,
          },
          true,
        ),
        notifiedDrivers: full ? await notifiedDriversFor(full) : [],
      });
      return;
    }

    if (!intent.client_secret || ['canceled', 'succeeded', 'processing'].includes(intent.status)) {
      await failCardRideAuthorization(service, intent.status);
      res.status(402).json({
        code: 'CARD_AUTHORIZATION_FAILED',
        error: 'A Stripe não conseguiu preparar a autorização desta corrida.',
      });
      return;
    }
    res.status(201).json({
      ...serializeRequest(service, true),
      paymentIntentClientSecret: intent.client_secret,
      notifiedDrivers: [],
    });
    return;
  }
  const dispatchReady = !requestedSchedule ||
    requestedSchedule.getTime() - 10 * 60_000 <= Date.now();
  if (dispatchReady) await dispatch(service as any);
  processDispatchOutbox().catch((error) => logger.warn('Dispatch outbox failed:', error));
  liveHub.sendToService(service.id, 'service:created', { id: service.id, status: service.status });
  const full = await prisma.serviceRequest.findUnique({
    where: { id: service.id },
    include: { offers: true, negotiations: true, fareAdjustments: true } as any,
  });
  res.status(201).json({
    ...serializeRequest(full as any, true),
    notifiedDrivers: await notifiedDriversFor(full),
  });
}));

// Listar conforme o papel
router.get('/', asyncHandler(async (req, res) => {
  const me = req.auth!;
  let where: any = {};
  if (me.role === 'CLIENT') { where = { clientId: me.userId }; }
  if (me.role === 'PROVIDER') { where = { status: { in: ['PENDING', 'OFFERED'] } }; }

  const list = await prisma.serviceRequest.findMany({
    where: where as any,
    orderBy: { createdAt: 'desc' },
    take: 50,
    include: {
      client: { select: { id: true, name: true } },
      provider: { select: { id: true, user: { select: { name: true } } } },
      offers: me.role === 'PROVIDER' ? { where: { providerId: me.userId } } : true,
      negotiations: true,
      stops: { orderBy: { sequence: 'asc' } },
    },
  });

  // `notifiedDriversFor` é assíncrono; o map precisa ser materializado com
  // Promise.all para não serializar uma lista de Promises.
  res.json(await Promise.all(list.map(async (s: any) => ({
    ...serializeRequest(
      s,
      me.role === 'CLIENT' && s.clientId === me.userId,
      me.role === 'PROVIDER' ? me.userId : undefined,
    ),
    notifiedDrivers: me.role === 'CLIENT' && s.clientId === me.userId
      ? await notifiedDriversFor(s)
      : [],
  }))));
}));

router.post('/:id/locations', asyncHandler(async (req, res) => {
  const service = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
    select: {
      id: true,
      clientId: true,
      status: true,
      updatedAt: true,
      plannedRoutePolyline: true,
      provider: { select: { userId: true } },
    },
  });
  if (!service) { res.status(404).json({ error: 'Corrida não encontrada' }); return; }

  const user = req.auth!;
  const role = user.role === 'CLIENT' && service.clientId === user.userId
    ? 'CLIENT'
    : user.role === 'PROVIDER' && service.provider?.userId === user.userId
      ? 'PROVIDER'
      : null;
  if (!role) { res.status(403).json({ error: 'Acesso negado' }); return; }

  const activeStatuses = ['ACCEPTED', 'MISSED_PICKUP', 'ARRIVED', 'IN_PROGRESS'];
  const terminalStatuses = ['COMPLETED', 'CANCELLED', 'EXPIRED'];
  const isActive = activeStatuses.includes(service.status);
  const isTerminal = terminalStatuses.includes(service.status);
  if (!isActive && !isTerminal) {
    res.status(409).json({ error: 'A corrida ainda não está em acompanhamento de localização' });
    return;
  }
  if (role === 'CLIENT' && !service.provider) {
    res.status(409).json({ error: 'A corrida ainda não possui motorista atribuído' });
    return;
  }

  const points = req.body?.points;
  if (!Array.isArray(points) || points.length === 0 || points.length > 100) {
    res.status(400).json({ error: 'Envie de 1 a 100 pontos de localização' });
    return;
  }

  const oldestAllowed = Date.now() - 30 * 24 * 60 * 60 * 1000;
  const newestAllowed = Date.now() + 2 * 60 * 1000;
  const data = [] as Array<{
    id: string;
    serviceRequestId: string;
    userId: string;
    role: string;
    lat: number;
    lng: number;
    capturedAt: Date;
  }>;
  for (const point of points) {
    const lat = Number(point?.lat);
    const lng = Number(point?.lng);
    const capturedAt = typeof point?.capturedAt === 'string'
      ? new Date(point.capturedAt)
      : new Date(Number.NaN);
    if (
      typeof point?.id !== 'string' || point.id.length < 1 || point.id.length > 64 ||
      !Number.isFinite(lat) || Math.abs(lat) > 90 ||
      !Number.isFinite(lng) || Math.abs(lng) > 180 ||
      !Number.isFinite(capturedAt.getTime()) ||
      capturedAt.getTime() < oldestAllowed || capturedAt.getTime() > newestAllowed
    ) {
      res.status(400).json({ error: 'Ponto de localização inválido ou fora da janela permitida' });
      return;
    }
    data.push({
      id: point.id,
      serviceRequestId: service.id,
      userId: user.userId,
      role,
      lat,
      lng,
      capturedAt,
    });
  }

  const pointsAllowedByRideState = isTerminal
    ? data.filter((point) => point.capturedAt <= service.updatedAt)
    : data;
  if (pointsAllowedByRideState.length === 0) {
    res.status(409).json({ error: 'A corrida foi encerrada antes desta posição ser capturada' });
    return;
  }

  const latestPersisted = await prisma.rideLocation.findFirst({
    where: { serviceRequestId: service.id, userId: user.userId, role },
    orderBy: { capturedAt: 'desc' },
    select: { capturedAt: true },
  });
  const acceptedPoints = pointsAllowedByRideState.filter((point) =>
    latestPersisted == null || point.capturedAt > latestPersisted.capturedAt,
  );
  if (acceptedPoints.length === 0) {
    res.json({ stored: 0 });
    return;
  }
  const stored = await prisma.rideLocation.createMany({ data: acceptedPoints, skipDuplicates: true });
  if (
    role === 'PROVIDER' &&
    service.status === 'IN_PROGRESS' &&
    service.plannedRoutePolyline &&
    stored.count > 0
  ) {
    await recordRouteDeviationPoints(
      service.id,
      service.plannedRoutePolyline,
      acceptedPoints.filter((point) => point.role === 'PROVIDER'),
    );
  }
  await prisma.rideLocation.deleteMany({
    where: { capturedAt: { lt: new Date(oldestAllowed) } },
  });
  const latest = acceptedPoints.reduce((newest, point) =>
    point.capturedAt > newest.capturedAt ? point : newest,
  );
  const advancesLocation = latestPersisted == null || latest.capturedAt > latestPersisted.capturedAt;
  if (isActive && stored.count > 0 && advancesLocation) {
    liveHub.sendToService(service.id, 'location:update', {
      serviceId: service.id,
      userId: user.userId,
      role,
      lat: latest.lat,
      lng: latest.lng,
      updatedAt: latest.capturedAt.toISOString(),
    });
  }
  res.json({ stored: stored.count });
}));

router.get('/:id', asyncHandler(async (req, res) => {
  const svc = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
    include: {
      client: { select: { id: true, name: true, phone: true } },
      provider: {
        include: {
          user: { select: { id: true, name: true, phone: true, avatarUrl: true } },
          services: { where: { active: true }, select: { category: true } },
          locations: true,
          requests: { select: { status: true } },
        },
      },
      offers: true,
      negotiations: true,
      reviews: true,
      stops: { orderBy: { sequence: 'asc' } },
      rideLocations: {
        where: { role: { in: ['CLIENT', 'PROVIDER'] } },
        orderBy: [{ role: 'asc' }, { capturedAt: 'desc' }],
        distinct: ['role'],
        take: 2,
      },
    },
  });
  if (!svc) { res.status(404).json({ error: 'Solicitação não encontrada' }); return; }
  if (!(await canAccess(req.auth!, svc))) { res.status(403).json({ error: 'Acesso negado' }); return; }
  const now = new Date();
  if (svc.status === 'ARRIVED' && svc.waitingStartedAt) {
    const { waitingSeconds } = calculateWaitingCharge(svc.waitingStartedAt, now);
    const waitingFee = 0;
    if (waitingSeconds !== svc.waitingSeconds || waitingFee !== dec(svc.waitingFee)) {
      const updated = await prisma.serviceRequest.updateMany({
        where: { id: svc.id, status: 'ARRIVED', waitingStartedAt: svc.waitingStartedAt },
        data: {
          waitingSeconds,
          waitingFee,
          ...(waitingFee > 0 && !svc.waitingChargedAt ? { waitingChargedAt: now } : {}),
        },
      });
      if (updated.count === 1) {
        Object.assign(svc, { waitingSeconds, waitingFee });
      } else {
        const latest = await prisma.serviceRequest.findUnique({ where: { id: svc.id } });
        if (latest) Object.assign(svc, latest);
      }
    }
  }
  const isOwnerClient = req.auth!.role === 'CLIENT' && svc.clientId === req.auth!.userId;
  res.json({
    ...serializeRequest(
      svc as any,
      isOwnerClient,
      req.auth!.role === 'PROVIDER' ? req.auth!.userId : undefined,
    ),
    notifiedDrivers: isOwnerClient ? await notifiedDriversFor(svc) : [],
  });
}));

router.post('/:id/payment-authorization', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const service = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
    include: { offers: true, negotiations: true, fareAdjustments: true } as any,
  });
  if (!service || service.clientId !== req.auth!.userId) {
    res.status(404).json({ error: 'Corrida não encontrada' });
    return;
  }
  if (
    service.paymentMethod !== 'CARD' ||
    service.paymentGateway !== 'STRIPE' ||
    service.status !== 'PAYMENT_AUTHORIZING'
  ) {
    if (service.status === 'PENDING' && service.paymentStatus === 'AUTHORIZED') {
      res.json(serializeRequest(service, true));
      return;
    }
    res.status(409).json({
      code: 'RIDE_NOT_AWAITING_AUTHORIZATION',
      error: 'Esta corrida não está aguardando autorização do cartão.',
    });
    return;
  }

  const transaction = await prisma.paymentTransaction.findUnique({
    where: { idempotencyKey: `ride:${service.id}:authorization` },
  });
  if (!transaction?.externalId) {
    res.status(409).json({
      code: 'RIDE_PAYMENT_INTENT_MISSING',
      error: 'A autorização do cartão ainda não foi preparada.',
    });
    return;
  }
  const intent = await getStripe().paymentIntents.retrieve(transaction.externalId);
  if (
    intent.metadata.service_id !== service.id ||
    intent.metadata.client_id !== service.clientId ||
    intent.metadata.purpose !== 'ride_authorization' ||
    intent.amount !== toStripeCents(transaction.amount)
  ) {
    logger.error('Stripe PaymentIntent does not match ride authorization', {
      serviceId: service.id,
      paymentIntentId: intent.id,
    });
    res.status(409).json({
      code: 'RIDE_PAYMENT_INTENT_MISMATCH',
      error: 'A autorização recebida não corresponde a esta corrida.',
    });
    return;
  }
  if (intent.status !== 'requires_capture') {
    res.status(402).json({
      code: 'CARD_AUTHORIZATION_NOT_CONFIRMED',
      error: 'A Stripe ainda não confirmou a autorização do cartão.',
    });
    return;
  }

  const activated = await activateCardRide(service.id, intent);
  if (activated) notifyAuthorizedRide(service.id, service.clientId);
  const current = await prisma.serviceRequest.findUnique({
    where: { id: service.id },
    include: { offers: true, negotiations: true, fareAdjustments: true } as any,
  });
  if (!activated && (!current || current.status !== 'PENDING' || current.paymentStatus !== 'AUTHORIZED')) {
    res.status(409).json({
      code: 'RIDE_AUTHORIZATION_STATE_CHANGED',
      error: 'O estado da corrida mudou durante a autorização.',
    });
    return;
  }
  res.json(serializeRequest(
    current ?? {
      ...service,
      status: 'PENDING',
      paymentStatus: 'AUTHORIZED',
      paymentExternalId: intent.id,
    },
    true,
  ));
}));

router.post('/:id/payment-method', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const parsed = parseBody(paymentMethodChangeSchema, req.body);
  if (parsed.error || !parsed.data) {
    res.status(400).json({ error: parsed.error ?? 'Forma de pagamento inválida' });
    return;
  }
  const selectedMethod = parsed.data.method;
  if (!isRidePaymentMethodEnabled(selectedMethod)) {
    sendRidePaymentMethodUnavailable(res);
    return;
  }

  const service = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
  });
  if (!service || service.clientId !== req.auth!.userId) {
    res.status(404).json({ error: 'Corrida não encontrada' });
    return;
  }
  if (service.paymentStatus === 'PAID') {
    res.status(409).json({
      code: 'PAYMENT_METHOD_CHANGE_UNAVAILABLE',
      error: 'A forma de pagamento não pode ser alterada após a confirmação do pagamento.',
    });
    return;
  }
  if (service.status === 'CANCELLED') {
    res.status(409).json({
      code: 'PAYMENT_METHOD_CHANGE_UNAVAILABLE',
      error: 'Não é possível alterar o pagamento de uma corrida cancelada.',
    });
    return;
  }
  if (service.paymentMethod === selectedMethod) {
    res.json(serializeRequest(service, true));
    return;
  }
  const legacyDeclinedCardAtPickup =
    service.providerId != null &&
    service.status === 'ARRIVED' &&
    service.paymentMethod === 'CARD' &&
    service.paymentStatus === 'FAILED' &&
    selectedMethod === 'CASH';
  if (service.providerId != null && !legacyDeclinedCardAtPickup) {
    res.status(409).json({
      code: 'PAYMENT_METHOD_CHANGE_UNAVAILABLE',
      error: 'Após a atribuição da corrida, a forma de pagamento só pode ser alterada mediante solicitação do motorista e aprovação do passageiro.',
    });
    return;
  }
  const requeueBeforeAssignment =
    service.providerId == null &&
    ['PAYMENT_AUTHORIZING', 'PENDING', 'OFFERED'].includes(service.status);

  const pendingPaymentAttempts = await prisma.paymentTransaction.findMany({
    where: {
      serviceRequestId: service.id,
      status: { in: ['PENDING', 'AUTHORIZED'] },
      externalId: { not: null },
    },
    select: {
      id: true,
      method: true,
      status: true,
      externalId: true,
      providerPayload: true,
    },
  });
  try {
    for (const attempt of pendingPaymentAttempts) {
      if (!attempt.externalId) continue;
      const payload =
        attempt.providerPayload && typeof attempt.providerPayload === 'object'
          ? attempt.providerPayload as Record<string, unknown>
          : {};
      if (payload.provider === 'stripe' || attempt.method === 'CARD') {
        const stripe = getStripe();
        const intent = await stripe.paymentIntents.retrieve(attempt.externalId);
        if (intent.status === 'succeeded') {
          res.status(409).json({
            code: 'PAYMENT_METHOD_CHANGE_UNAVAILABLE',
            error: 'O pagamento já foi concluído. Atualize a corrida.',
          });
          return;
        }
        if (intent.status !== 'canceled') {
          await stripe.paymentIntents.cancel(
            attempt.externalId,
            { cancellation_reason: 'requested_by_customer' },
            { idempotencyKey: `ride:${service.id}:method-change:${attempt.id}` },
          );
        }
      } else {
        throw new Error(
          `Tipo de tentativa pendente não suportado: ${attempt.method}`,
        );
      }
    }
  } catch (error) {
    logger.warn('Falha ao cancelar tentativa antes de trocar pagamento:', {
      serviceId: service.id,
      error,
    });
    res.status(409).json({
      code: 'PAYMENT_ATTEMPT_CANCELLATION_FAILED',
      error: 'Não foi possível cancelar a tentativa anterior. O pagamento não foi alterado.',
    });
    return;
  }

  const now = new Date();
  const changed = await prisma.$transaction(async (tx) => {
    const updated = await tx.serviceRequest.updateMany({
      where: {
        id: service.id,
        clientId: req.auth!.userId,
        status: service.status,
        providerId: service.providerId,
        paymentMethod: service.paymentMethod,
        paymentStatus: { not: 'PAID' },
      },
      data: {
        ...(requeueBeforeAssignment ? { status: 'PENDING' } : {}),
        paymentMethod: selectedMethod,
        paymentGateway: null,
        paymentStatus: 'PENDING',
        paymentExternalId: null,
        ...(requeueBeforeAssignment
          ? { expiresAt: new Date(now.getTime() + REQUEST_TTL_MS) }
          : {}),
      },
    });
    if (updated.count !== 1) return false;

    if (requeueBeforeAssignment) {
      await tx.serviceOffer.updateMany({
        where: {
          serviceRequestId: service.id,
          status: 'PENDING',
        },
        data: { status: 'DECLINED', respondedAt: now },
      });
      await tx.serviceOutboxEvent.createMany({
        data: [
          {
            serviceRequestId: service.id,
            type: 'RIDE_DISPATCH',
            eventKey: `RIDE_DISPATCH:${service.id}:PAYMENT_METHOD_CHANGED:${now.getTime()}`,
            availableAt: now,
          },
          {
            serviceRequestId: service.id,
            type: 'RIDE_CREATED_NOTIFICATION',
            eventKey: `RIDE_CREATED_NOTIFICATION:${service.id}:PAYMENT_METHOD_CHANGED:${now.getTime()}`,
            availableAt: now,
          },
        ],
        skipDuplicates: true,
      });
    }
    if (pendingPaymentAttempts.length > 0) {
      await tx.paymentTransaction.updateMany({
        where: {
          id: { in: pendingPaymentAttempts.map((attempt) => attempt.id) },
          status: { in: ['PENDING', 'AUTHORIZED'] },
        },
        data: { status: 'FAILED' },
      });
    }
    await tx.auditLog.create({
      data: {
        id: randomUUID(),
        actorId: req.auth!.userId,
        action: 'RIDE_PAYMENT_METHOD_CHANGED',
        entityType: 'ServiceRequest',
        entityId: service.id,
        metadata: {
          method: selectedMethod,
          rideStatus: requeueBeforeAssignment ? 'PENDING' : service.status,
        },
        ip: req.ip,
      },
    });
    return true;
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });

  if (!changed) {
    res.status(409).json({
      code: 'PAYMENT_METHOD_CHANGE_UNAVAILABLE',
      error: 'A forma de pagamento desta corrida foi alterada ou não está mais disponível.',
    });
    return;
  }

  const updatedService = await prisma.serviceRequest.findUnique({
    where: { id: service.id },
    include: { offers: true, negotiations: true, fareAdjustments: true } as any,
  });
  if (!updatedService) throw new Error('Corrida atualizada não foi encontrada');

  if (requeueBeforeAssignment) {
    await dispatch(updatedService as any);
    processDispatchOutbox().catch((error) => logger.warn('Dispatch outbox failed:', error));
  }
  liveHub.sendToService(service.id, 'service:payment-method', {
    serviceId: service.id,
    paymentMethod: selectedMethod,
    paymentStatus: 'PENDING',
    rideStatus: requeueBeforeAssignment ? 'PENDING' : service.status,
  });
  liveHub.sendToUser(service.clientId, 'service:payment-method', {
    serviceId: service.id,
    paymentMethod: selectedMethod,
    paymentStatus: 'PENDING',
    rideStatus: requeueBeforeAssignment ? 'PENDING' : service.status,
  });

  const current = await prisma.serviceRequest.findUnique({
    where: { id: service.id },
    include: { offers: true, negotiations: true, fareAdjustments: true } as any,
  });
  res.json(serializeRequest((current ?? updatedService) as any, true));
}));

// Prestador faz oferta
router.post('/:id/offers', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const parsed = parseBody(offerSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const { data } = parsed;

  const svc = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
  });
  if (!svc) { res.status(404).json({ error: 'Solicitação não encontrada' }); return; }
  if (!['PENDING', 'OFFERED'].includes(svc.status)) {
    res.status(409).json({ error: 'Solicitação fechada para ofertas' });
    return;
  }
  if (svc.clientId === req.auth!.userId) {
    res.status(400).json({ error: 'Não pode ofertar o próprio serviço' });
    return;
  }

  const provider = await prisma.provider.findUnique({
    where: { userId: req.auth!.userId },
    select: { vehicleVerificationStatus: true },
  });
  if (!provider) {
    res.status(404).json({ error: 'Perfil de prestador não encontrado' });
    return;
  }
  if (provider.vehicleVerificationStatus !== 'APPROVED') {
    res.status(403).json({
      code: 'VEHICLE_APPROVAL_REQUIRED',
      error: 'A aprovação do veículo é necessária para enviar ofertas.',
    });
    return;
  }

  const existing = await prisma.serviceOffer.findUnique({
    where: {
      serviceRequestId_providerId: {
        serviceRequestId: svc.id,
        providerId: req.auth!.userId,
      },
    },
  });
  if (existing) { res.status(409).json({ error: 'Você já fez uma oferta' }); return; }

  const offer = await prisma.serviceOffer.create({
    data: {
      serviceRequestId: svc.id,
      providerId: req.auth!.userId,
      price: data.price,
      message: data.message,
    },
  });
  await prisma.serviceRequest.update({
    where: { id: svc.id },
    data: { status: 'OFFERED' },
  });
  liveHub.sendToService(svc.id, 'service:offer', { offerId: offer.id, price: dec(offer.price) });
  liveHub.sendToUser(svc.clientId, 'service:offer', { serviceId: svc.id, offerId: offer.id, price: dec(offer.price) });
  // Cliente precisa de push na nova oferta (antes: só WS).
  sendPushToUser(svc.clientId, {
    title: 'Nova oferta recebida!',
    body: `Motorista ofereceu R$ ${Number(data.price).toFixed(2)}. Toque para avaliar.`,
    data: { serviceId: svc.id, offerId: offer.id, type: 'NEW_OFFER' },
  }).catch((err) => logger.warn('Falha push nova oferta:', err));
  res.status(201).json({ ...serializeOffer(offer), userId: req.auth!.userId });
}));

// Motorista aceita diretamente uma oferta recebida no radar.
router.post('/offers/:offerId/accept-provider', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const offer = await prisma.serviceOffer.findUnique({
    where: { id: req.params.offerId },
    include: { serviceRequest: true },
  });
  if (!offer) { res.status(404).json({ error: 'Oferta não encontrada' }); return; }
  if (offer.providerId !== req.auth!.userId) {
    res.status(403).json({ error: 'Esta oferta não pertence ao prestador' });
    return;
  }
  const hasAvailablePaymentMethod =
    offer.serviceRequest.paymentMethod === 'CASH' ||
    (offer.serviceRequest.paymentMethod === 'MERCADOPAGO_POINT' &&
      offer.serviceRequest.paymentStatus === 'PENDING') ||
    (offer.serviceRequest.paymentMethod === 'MERCADOPAGO_CARD' &&
      offer.serviceRequest.paymentStatus === 'PENDING') ||
    (offer.serviceRequest.paymentMethod === 'CARD' &&
      offer.serviceRequest.paymentStatus === 'AUTHORIZED');
  if (!hasAvailablePaymentMethod) {
    res.status(410).json({
      code: 'PAYMENT_METHOD_UNAVAILABLE',
      error: 'Esta solicitação usa uma forma de pagamento que não está mais disponível.',
    });
    return;
  }
  if (offer.status !== 'PENDING' || (offer.expiresAt && offer.expiresAt <= new Date()) || !['PENDING', 'OFFERED'].includes(offer.serviceRequest.status)) {
    if (offer.status === 'PENDING' && offer.expiresAt && offer.expiresAt <= new Date()) {
      await prisma.serviceOffer.updateMany({ where: { id: offer.id, status: 'PENDING' }, data: { status: 'DECLINED', respondedAt: new Date() } });
    }
    res.status(409).json({ error: 'Esta solicitação já foi aceita ou encerrada' });
    return;
  }

  const provider = await prisma.provider.findUnique({
    where: { userId: req.auth!.userId },
    include: { locations: true },
  });
  if (!provider) { res.status(404).json({ error: 'Perfil de prestador não encontrado' }); return; }
  if (provider.vehicleVerificationStatus !== 'APPROVED') {
    res.status(403).json({
      code: 'VEHICLE_APPROVAL_REQUIRED',
      error: 'A aprovação do veículo é necessária para aceitar esta corrida.',
    });
    return;
  }
  if (
    offer.serviceRequest.paymentMethod === 'MERCADOPAGO_POINT' &&
    (!provider.mercadoPagoPointAccountId ||
      !provider.mercadoPagoPointCredentialsEncrypted ||
      !provider.mercadoPagoPointDeviceId)
  ) {
    res.status(410).json({
      code: 'POINT_PAYMENT_UNAVAILABLE',
      error: 'Conecte sua conta Mercado Pago e configure uma maquininha Point antes de aceitar esta corrida.',
    });
    return;
  }
  if (
    offer.serviceRequest.paymentMethod === 'MERCADOPAGO_CARD' &&
    (!provider.mercadoPagoAccountId ||
      !provider.mercadoPagoCredentialsEncrypted)
  ) {
    res.status(410).json({
      code: 'MERCADOPAGO_CARD_PAYMENT_UNAVAILABLE',
      error: 'Conecte sua conta Mercado Pago antes de aceitar esta corrida.',
    });
    return;
  }

  const accepted = await prisma.$transaction(async (tx) => {
    const latestProvider = await tx.provider.findUnique({
      where: { id: provider.id },
      select: { vehicleVerificationStatus: true },
    });
    if (!latestProvider || latestProvider.vehicleVerificationStatus !== 'APPROVED') {
      return 'vehicle-not-approved' as const;
    }

    const activeRide = await tx.serviceRequest.count({
      where: {
        providerId: provider.id,
        id: { not: offer.serviceRequestId },
        status: { in: ['ACCEPTED', 'MISSED_PICKUP', 'ARRIVED', 'IN_PROGRESS'] },
      },
    });
    if (activeRide > 0) return 'busy' as const;

    const claimed = await tx.serviceRequest.updateMany({
      where: {
        id: offer.serviceRequestId,
        status: { in: ['PENDING', 'OFFERED'] },
        providerId: null,
        acceptedOfferId: null,
      },
      data: {
        status: 'ACCEPTED', providerId: provider.id, acceptedOfferId: offer.id,
        driverAcceptedAt: new Date(),
        driverStartLat: provider.locations?.lat ?? null,
        driverStartLng: provider.locations?.lng ?? null,
      },
    });
    if (claimed.count !== 1) return 'closed' as const;
    const pendingOffers = await tx.serviceOffer.findMany({
      where: { serviceRequestId: offer.serviceRequestId, status: 'PENDING' },
      select: { id: true, providerId: true },
    });
    await tx.serviceOffer.updateMany({
      where: { serviceRequestId: offer.serviceRequestId, status: 'PENDING' },
      data: { status: 'DECLINED', respondedAt: new Date() },
    });
    const losingOffers = pendingOffers.filter((pendingOffer) => pendingOffer.id !== offer.id);
    if (losingOffers.length > 0) {
      await tx.serviceOutboxEvent.createMany({
        data: losingOffers.map((losingOffer) => ({
          serviceRequestId: offer.serviceRequestId,
          type: 'DISPATCH_CANCELLED_NOTIFICATION',
          eventKey: `DISPATCH_CANCELLED:${offer.serviceRequestId}:${losingOffer.id}`,
          payload: {
            offerId: losingOffer.id,
            providerId: losingOffer.providerId,
          } as Prisma.InputJsonValue,
        })),
      });
    }
    await tx.serviceOffer.update({
      where: { id: offer.id },
      data: { status: 'ACCEPTED', respondedAt: new Date() },
    });
    await tx.auditLog.create({
      data: {
        id: randomUUID(),
        actorId: req.auth!.userId,
        action: 'RIDE_ACCEPTED_BY_PROVIDER',
        entityType: 'ServiceRequest',
        entityId: offer.serviceRequestId,
        metadata: { offerId: offer.id, providerId: provider.id },
        ip: req.ip,
      },
    });
    return 'accepted' as const;
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  if (accepted === 'busy') {
    res.status(409).json({ error: 'O prestador já possui uma corrida ativa' });
    return;
  }
  if (accepted === 'vehicle-not-approved') {
    res.status(403).json({
      code: 'VEHICLE_APPROVAL_REQUIRED',
      error: 'A aprovação do veículo é necessária para aceitar esta corrida.',
    });
    return;
  }
  if (accepted !== 'accepted') {
    res.status(409).json({ error: 'A solicitação já foi aceita ou fechada' });
    return;
  }

  liveHub.sendToService(offer.serviceRequestId, 'service:accepted', {
    serviceId: offer.serviceRequestId,
    providerId: provider.id,
  });
  liveHub.sendToUser(offer.serviceRequest.clientId, 'service:accepted', {
    serviceId: offer.serviceRequestId,
    providerId: provider.id,
  });
  // Cliente precisa de push quando o motorista aceita (app pode estar fechado).
  sendPushToUser(offer.serviceRequest.clientId, {
    title: 'Motorista a caminho!',
    body: 'Sua corrida foi aceita. Acompanhe a chegada.',
    data: { serviceId: offer.serviceRequestId, type: 'RIDE_ACCEPTED' },
  }).catch((err) => logger.warn('Falha push corrida aceita:', err));
  processDispatchOutbox(offer.serviceRequestId)
    .catch((error) => logger.warn('Falha ao processar cancelamentos de ofertas:', error));
  res.json({ message: 'Viagem aceita', serviceId: offer.serviceRequestId });
}));

// Cliente ou prestador recusa oferta
router.post('/offers/:offerId/decline', requireRole('CLIENT', 'PROVIDER'), asyncHandler(async (req, res) => {
  const offer = await prisma.serviceOffer.findUnique({
    where: { id: req.params.offerId },
    include: { serviceRequest: true },
  });
  if (!offer) { res.status(404).json({ error: 'Oferta não encontrada' }); return; }
  const isClient = offer.serviceRequest.clientId === req.auth!.userId;
  const isProvider = offer.providerId === req.auth!.userId;
  if ((req.auth!.role === 'CLIENT' && !isClient) || (req.auth!.role === 'PROVIDER' && !isProvider)) {
    res.status(403).json({ error: 'Apenas o solicitante pode recusar' });
    return;
  }
  if (req.auth!.role === 'PROVIDER') {
    const declined = await prisma.$transaction(async (tx) => {
      const result = await tx.serviceOffer.updateMany({
        where: { id: offer.id, providerId: req.auth!.userId, status: 'PENDING' },
        data: { status: 'DECLINED', respondedAt: new Date() },
      });
      if (result.count !== 1) return false;
      if (offer.isFavoriteDriver) {
        await tx.serviceOutboxEvent.updateMany({
          where: {
            serviceRequestId: offer.serviceRequestId,
            type: 'RIDE_DISPATCH_FAVORITE_FALLBACK',
            processedAt: null,
          },
          data: { availableAt: new Date(), lockedUntil: null },
        });
      }

      const pendingOffers = await tx.serviceOffer.count({
        where: { serviceRequestId: offer.serviceRequestId, status: 'PENDING' },
      });
      if (pendingOffers === 0) {
        await tx.serviceRequest.updateMany({
          where: { id: offer.serviceRequestId, status: 'OFFERED' },
          data: { status: 'PENDING' },
        });
      }
      await tx.auditLog.create({
        data: {
          id: randomUUID(),
          actorId: req.auth!.userId,
          action: 'RIDE_OFFER_DECLINED',
          entityType: 'ServiceOffer',
          entityId: offer.id,
          metadata: { serviceRequestId: offer.serviceRequestId },
          ip: req.ip,
        },
      });
      return true;
    }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
    if (!declined) {
      res.status(409).json({ error: 'Oferta não está pendente ou já foi respondida' });
      return;
    }

    const pendingOffers = await prisma.serviceOffer.count({
      where: { serviceRequestId: offer.serviceRequestId, status: 'PENDING' },
    });
    if (pendingOffers === 0) {
      if (offer.isFavoriteDriver) {
        processDispatchOutbox(offer.serviceRequestId)
          .catch((error) => logger.warn('Favorite driver fallback failed:', error));
      } else {
        const request = await prisma.serviceRequest.findUnique({ where: { id: offer.serviceRequestId } });
        if (request?.status === 'PENDING') await dispatch(request);
      }
    }
  } else {
    const declined = await prisma.$transaction(async (tx) => {
      const result = await tx.serviceOffer.updateMany({
        where: { id: offer.id, serviceRequestId: offer.serviceRequestId, status: 'PENDING' },
        data: { status: 'DECLINED', respondedAt: new Date() },
      });
      if (result.count !== 1) return false;
      await tx.auditLog.create({
        data: {
          id: randomUUID(),
          actorId: req.auth!.userId,
          action: 'RIDE_OFFER_DECLINED',
          entityType: 'ServiceOffer',
          entityId: offer.id,
          metadata: { serviceRequestId: offer.serviceRequestId },
          ip: req.ip,
        },
      });
      return true;
    }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
    if (!declined) {
      res.status(409).json({ error: 'Oferta não está pendente ou já foi respondida' });
      return;
    }
  }
  res.json({ message: 'Oferta recusada' });
}));

// Negociação
router.post('/:id/negotiate', asyncHandler(async (req, res) => {
  const parsed = parseBody(negotiationSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const { data } = parsed;

  const svc = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
  });
  if (!svc) { res.status(404).json({ error: 'Solicitação não encontrada' }); return; }
  if (!(await canAccess(req.auth!, svc))) { res.status(403).json({ error: 'Acesso negado' }); return; }

  const isClient = svc.clientId === req.auth!.userId;
  const isProvider = svc.providerId === req.auth!.userId || req.auth!.role === 'PROVIDER';
  if (!isClient && !isProvider) {
    res.status(403).json({ error: 'Apenas participantes podem negociar' });
    return;
  }

  const neg = await prisma.negotiationOffer.create({
    data: {
      serviceRequestId: svc.id,
      fromClientId: isClient ? req.auth!.userId : null,
      fromProviderId: isProvider ? req.auth!.userId : null,
      price: data.price,
      message: data.message,
    },
  });
  liveHub.sendToService(svc.id, 'service:negotiation', { negotiation: serializeNegotiation(neg) });
  res.status(201).json(serializeNegotiation(neg));
}));

router.post('/:id/share-link', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const service = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
    select: { id: true, clientId: true, status: true },
  });
  if (!service || service.clientId !== req.auth!.userId) {
    res.status(404).json({ error: 'Corrida não encontrada.' });
    return;
  }
  if (!SHAREABLE_RIDE_STATUSES.includes(service.status)) {
    res.status(409).json({ error: 'Esta corrida não está disponível para compartilhamento.' });
    return;
  }
  const url = await createRideShareAccess(service.id);
  res.set('Cache-Control', 'no-store, private');
  res.status(201).json({ url });
}));

router.delete('/:id/share-link', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const service = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
    select: { id: true, clientId: true },
  });
  if (!service || service.clientId !== req.auth!.userId) {
    res.status(404).json({ error: 'Corrida não encontrada.' });
    return;
  }
  await prisma.rideShareAccess.updateMany({
    where: { serviceRequestId: service.id, revokedAt: null },
    data: { revokedAt: new Date() },
  });
  res.set('Cache-Control', 'no-store, private');
  res.status(204).end();
}));

router.post('/:id/sos', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  if (!config.twilioAccountSid || !config.twilioAuthToken || !config.twilioFromNumber) {
    res.status(503).json({
      code: 'SMS_NOT_CONFIGURED',
      error: 'O envio de SMS de emergência ainda não está configurado. Ligue para os serviços de emergência locais.',
    });
    return;
  }
  const service = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
    select: {
      id: true,
      clientId: true,
      status: true,
      client: { select: { name: true } },
    },
  });
  if (!service || service.clientId !== req.auth!.userId) {
    res.status(404).json({ error: 'Corrida não encontrada.' });
    return;
  }
  if (!SHAREABLE_RIDE_STATUSES.includes(service.status)) {
    res.status(409).json({ error: 'O SOS só pode ser usado enquanto a corrida estiver ativa.' });
    return;
  }
  const contacts = await prisma.trustedContact.findMany({
    where: { userId: req.auth!.userId },
    select: { phone: true },
  });
  if (contacts.length === 0) {
    res.status(409).json({
      code: 'TRUSTED_CONTACTS_REQUIRED',
      error: 'Cadastre pelo menos um contato de confiança no perfil antes de usar o SOS.',
    });
    return;
  }

  const trackingUrl = await createRideShareAccess(service.id);
  const message = `Kelpy: ${service.client.name} ativou o SOS da corrida. Acompanhe a localização: ${trackingUrl}`;
  const results = await Promise.allSettled(
    contacts.map(({ phone }) => sendRideSafetySms(phone, message)),
  );
  const acceptedByProvider = results.filter((result) => result.status === 'fulfilled').length;
  const failedCount = results.length - acceptedByProvider;
  if (failedCount > 0) {
    res.status(502).json({
      code: 'SOS_SMS_PARTIAL_FAILURE',
      acceptedByProvider,
      failedCount,
      error: acceptedByProvider > 0
        ? 'O provedor aceitou apenas parte dos SMS. Verifique com seus contatos e ligue para os serviços de emergência locais.'
        : 'Não foi possível enviar o SMS. Ligue para os serviços de emergência locais.',
    });
    return;
  }
  res.status(202).json({
    acceptedByProvider,
    message: 'O provedor aceitou o envio dos SMS. Se estiver em perigo imediato, ligue para os serviços de emergência locais.',
  });
}));

router.post('/:id/stops', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const parsed = parseBody(rideStopSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const stop = parsed.data;
  const service = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
    include: {
      provider: { include: { locations: true } },
      stops: { orderBy: { sequence: 'asc' } },
    },
  });
  if (!service || service.clientId !== req.auth!.userId) { res.status(404).json({ error: 'Corrida não encontrada' }); return; }
  if (service.status !== 'IN_PROGRESS' || service.destLat == null || service.destLng == null) {
    res.status(409).json({ error: 'A parada só pode ser solicitada durante a viagem' }); return;
  }
  const existingStops = service.stops ?? [];
  if (existingStops.length >= 4) {
    res.status(409).json({ error: 'Esta corrida já atingiu o limite de 4 paradas.' });
    return;
  }
  const location = service.provider?.locations;
  if (!location || Date.now() - location.updatedAt.getTime() > LOCATION_FRESHNESS_MS) {
    res.status(409).json({ error: 'A localização atual do motorista é necessária para cotar a parada' }); return;
  }
  const routeFee = 0;
  const now = new Date();
  const updatedCount = await prisma.$transaction(async (tx) => {
    const result = await tx.serviceRequest.updateMany({
      where: { id: service.id, status: 'IN_PROGRESS' },
      data: {
        plannedRoutePolyline: null,
      } as any,
    });
    if (result.count !== 1) return 0;
    await closeOpenRouteIncident(tx, service.id, now);
    await tx.rideStop.create({
      data: {
        serviceRequestId: service.id,
        sequence: existingStops.length + 1,
        address: stop.destAddress,
        lat: stop.destLat,
        lng: stop.destLng,
        routeFee,
      },
    });
    await tx.auditLog.create({
      data: {
        id: randomUUID(),
        actorId: req.auth!.userId,
        action: 'RIDE_STOP_REQUESTED',
        entityType: 'ServiceRequest',
        entityId: service.id,
        metadata: { address: stop.destAddress, routeFee },
        ip: req.ip,
      },
    });
    return 1;
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  if (updatedCount !== 1) {
    res.status(409).json({ error: 'A corrida não está mais em andamento' });
    return;
  }
  const updated = await prisma.serviceRequest.findUnique({
    where: { id: service.id },
    include: {
      fareAdjustments: true,
      stops: { orderBy: { sequence: 'asc' } },
      offers: true,
      negotiations: true,
    },
  });
  const payload = serializeRequest(updated as any, true);
  liveHub.sendToService(service.id, 'service:stops', {
    serviceId: service.id,
    stops: payload.stops,
  });
  liveHub.sendToUser(service.clientId, 'service:stops', {
    serviceId: service.id,
    stops: payload.stops,
  });
  liveHub.sendToService(service.id, 'service:fare', { serviceId: service.id, finalAmount: payload.finalAmount, fareAdjustments: payload.fareAdjustments });
  liveHub.sendToUser(service.clientId, 'service:fare', { serviceId: service.id, finalAmount: payload.finalAmount, fareAdjustments: payload.fareAdjustments });
  res.status(201).json(payload);
}));

router.post('/:id/stops/:stopId/complete', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const service = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
    include: { provider: { select: { userId: true } } },
  });
  if (!service || service.provider?.userId !== req.auth!.userId) {
    res.status(404).json({ error: 'Corrida não encontrada.' });
    return;
  }
  if (service.status !== 'IN_PROGRESS') {
    res.status(409).json({ error: 'A parada só pode ser concluída durante a viagem.' });
    return;
  }
  const updated = await prisma.rideStop.updateMany({
    where: {
      id: req.params.stopId,
      serviceRequestId: service.id,
      completedAt: null,
    },
    data: { arrivedAt: new Date(), completedAt: new Date() },
  });
  if (updated.count !== 1) {
    res.status(409).json({ error: 'A parada já foi concluída ou não pertence a esta corrida.' });
    return;
  }
  const current = await prisma.serviceRequest.findUnique({
    where: { id: service.id },
    include: { stops: { orderBy: { sequence: 'asc' } } },
  });
  const stops = current?.stops ?? [];
  liveHub.sendToService(service.id, 'service:stops', { serviceId: service.id, stops });
  liveHub.sendToUser(service.clientId, 'service:stops', { serviceId: service.id, stops });
  res.json({ stops });
}));

router.post('/:id/route-change', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const parsed = parseBody(routeChangeSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const routeChange = parsed.data;
  const service = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
    include: { provider: { include: { locations: true } } },
  });
  if (!service || service.clientId !== req.auth!.userId) {
    res.status(404).json({ error: 'Corrida não encontrada' });
    return;
  }
  if (service.status !== 'IN_PROGRESS' || service.destLat == null || service.destLng == null) {
    res.status(409).json({ error: 'O destino só pode ser alterado durante a viagem' });
    return;
  }
  const location = service.provider?.locations;
  if (!location || Date.now() - location.updatedAt.getTime() > LOCATION_FRESHNESS_MS) {
    res.status(409).json({ error: 'A localização atual do motorista é necessária para recalcular a rota' });
    return;
  }
  const current = { originLat: location.lat, originLng: location.lng, category: service.category };
  const nextQuote = await quoteRide({ ...current, ...routeChange });
  const now = new Date();
  const updatedCount = await prisma.$transaction(async (tx) => {
    const result = await tx.serviceRequest.updateMany({
      where: { id: service.id, status: 'IN_PROGRESS' },
      data: {
        destAddress: routeChange.destAddress,
        destLat: routeChange.destLat,
        destLng: routeChange.destLng,
        plannedRoutePolyline: nextQuote.routePolyline,
      } as any,
    });
    if (result.count !== 1) return 0;
    await closeOpenRouteIncident(tx, service.id, now);
    await tx.auditLog.create({
      data: {
        id: randomUUID(),
        actorId: req.auth!.userId,
        action: 'RIDE_ROUTE_CHANGED',
        entityType: 'ServiceRequest',
        entityId: service.id,
        metadata: { previousDestination: service.destAddress, requestedDestination: routeChange.destAddress },
        ip: req.ip,
      },
    });
    return 1;
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  if (updatedCount !== 1) {
    res.status(409).json({ error: 'A corrida não está mais em andamento' });
    return;
  }
  const updated = await prisma.serviceRequest.findUnique({
    where: { id: service.id },
    include: { fareAdjustments: true, provider: { include: { user: true, services: true, locations: true } }, offers: true, negotiations: true } as any,
  });
  const payload = serializeRequest(updated as any, true);
  liveHub.sendToService(service.id, 'service:fare', { serviceId: service.id, finalAmount: payload.finalAmount, fareAdjustments: payload.fareAdjustments });
  liveHub.sendToUser(service.clientId, 'service:fare', { serviceId: service.id, finalAmount: payload.finalAmount, fareAdjustments: payload.fareAdjustments });
  res.json(payload);
}));

router.post('/:id/redispatch', asyncHandler(async (req, res) => {
  const request = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
    select: {
      id: true,
      clientId: true,
      status: true,
      providerId: true,
      expiresAt: true,
    },
  });
  if (!request) {
    res.status(404).json({ error: 'Solicitação não encontrada' });
    return;
  }
  if (req.auth!.role !== 'CLIENT' || request.clientId !== req.auth!.userId) {
    res.status(403).json({ error: 'Somente o passageiro pode buscar outro motorista' });
    return;
  }

  const now = new Date();
  if (
    !['PENDING', 'OFFERED'].includes(request.status) ||
    request.providerId != null ||
    (request.expiresAt != null && request.expiresAt <= now)
  ) {
    res.status(409).json({ error: 'Esta corrida não está disponível para nova busca' });
    return;
  }

  const retryEventKeyPrefix = `RIDE_DISPATCH:${request.id}:RETRY:`;
  const retryWindowStart = new Date(now.getTime() - 30_000);
  const result = await prisma.$transaction(async (tx) => {
    const recentRetry = await tx.serviceOutboxEvent.findFirst({
      where: {
        serviceRequestId: request.id,
        type: 'RIDE_DISPATCH',
        eventKey: { startsWith: retryEventKeyPrefix },
        createdAt: { gte: retryWindowStart },
      },
      select: { id: true },
    });
    if (recentRetry) return 'ALREADY_QUEUED';

    const stillEligible = await tx.serviceRequest.updateMany({
      where: {
        id: request.id,
        clientId: req.auth!.userId,
        status: { in: ['PENDING', 'OFFERED'] },
        providerId: null,
        OR: [{ expiresAt: null }, { expiresAt: { gt: now } }],
      },
      data: { updatedAt: now },
    });
    if (stillEligible.count !== 1) return 'NOT_ELIGIBLE';

    await tx.serviceOutboxEvent.create({
      data: {
        serviceRequestId: request.id,
        type: 'RIDE_DISPATCH',
        eventKey: `${retryEventKeyPrefix}${randomUUID()}`,
        payload: { reason: 'CLIENT_RETRY' } as Prisma.InputJsonValue,
        availableAt: now,
      },
    });
    return 'QUEUED';
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });

  if (result === 'NOT_ELIGIBLE') {
    res.status(409).json({ error: 'Esta corrida não está mais disponível para nova busca' });
    return;
  }

  if (result === 'ALREADY_QUEUED') {
    res.status(202).json({
      serviceId: request.id,
      status: request.status,
      dispatchQueued: false,
      alreadyQueued: true,
    });
    return;
  }

  processDispatchOutbox().catch((error) => logger.warn('Passenger dispatch retry failed:', error));
  res.status(202).json({
    serviceId: request.id,
    status: request.status,
    dispatchQueued: true,
  });
}));

// Atualização de status
router.post('/:id/status', asyncHandler(async (req, res) => {
  const parsed = parseBody(statusSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const { data } = parsed;

  const svc = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
  });
  if (!svc) { res.status(404).json({ error: 'Solicitação não encontrada' }); return; }
  const assignedProvider = svc.providerId
    ? await prisma.provider.findUnique({ where: { id: svc.providerId }, select: { userId: true, vehicleType: true, vehicleBrand: true, vehicleModel: true, vehicleColor: true, vehicleYear: true, vehiclePlate: true } })
    : null;
  const providerRequeue = data.status === 'CANCELLED' &&
    req.auth!.role === 'PROVIDER' &&
    assignedProvider?.userId === req.auth!.userId &&
    ['ACCEPTED', 'MISSED_PICKUP', 'ARRIVED'].includes(svc.status);
  if (!canChangeServiceStatus({
    actor: req.auth!,
    isClient: svc.clientId === req.auth!.userId,
    isAssignedProvider: assignedProvider?.userId === req.auth!.userId,
    current: svc.status,
    next: data.status,
  })) {
    res.status(403).json({ error: 'Você não pode alterar este estado da corrida' });
    return;
  }

  if (!canTransitionServiceStatus(svc.status, data.status)) {
    res.status(409).json({ error: serviceStatusError(svc.status, data.status) });
    return;
  }

  if (data.status === 'COMPLETED' && svc.paymentStatus !== 'PAID') {
    if (
      svc.paymentMethod === 'MERCADOPAGO_POINT' &&
      svc.paymentStatus === 'PENDING'
    ) {
      // A cobrança Point é iniciada pelo motorista após concluir a corrida.
    } else if (
      svc.paymentMethod === 'MERCADOPAGO_CARD' &&
      ['PENDING', 'FAILED'].includes(svc.paymentStatus)
    ) {
      // O passageiro confirma o cartão após o PIN; uma recusa ainda permite escolher dinheiro.
    } else if (svc.paymentMethod === 'CARD' && ['AUTHORIZED', 'PENDING'].includes(svc.paymentStatus)) {
      const authorization = await prisma.paymentTransaction.findUnique({
        where: { idempotencyKey: `ride:${svc.id}:authorization` },
      });
      if (
        !authorization?.externalId ||
        !['AUTHORIZED', 'PENDING'].includes(authorization.status)
      ) {
        res.status(409).json({
          code: 'CARD_PAYMENT_NOT_READY',
          error: 'A autorização do cartão ainda não está disponível para captura.',
        });
        return;
      }

      await prisma.$transaction(async (tx) => {
        await enqueueRideCardEvent(tx, svc.id, 'RIDE_CARD_CAPTURE', new Date());
      });
      processDispatchOutbox().catch((error) => logger.warn('Card payment outbox failed:', error));
      res.status(202).json({
        ...serializeRequest(svc, true),
        code: 'CARD_PAYMENT_PROCESSING',
        message: 'O pagamento está sendo confirmado. A corrida será concluída após a confirmação.',
      });
      return;
    } else {
      res.status(409).json({
        code: 'PAYMENT_REQUIRED_BEFORE_COMPLETE',
        error: 'Confirme o pagamento antes de concluir a corrida.',
      });
      return;
    }
  }

  if (data.status === 'IN_PROGRESS') {
    if (req.auth!.role !== 'PROVIDER' || !data.pin) {
      res.status(400).json({ error: 'Informe o PIN de embarque de 4 dígitos' });
      return;
    }
    if (
      svc.paymentStatus !== 'PAID' &&
      !(svc.paymentMethod === 'CARD' && svc.paymentStatus === 'AUTHORIZED') &&
      !(svc.paymentMethod === 'MERCADOPAGO_CARD' && svc.paymentStatus === 'PENDING') &&
      svc.paymentMethod !== 'MERCADOPAGO_POINT' &&
      svc.paymentMethod !== 'CASH'
    ) {
      res.status(409).json({
        code: 'PAYMENT_REQUIRED_BEFORE_START',
        error: 'Autorize o pagamento da corrida antes de iniciar a viagem.',
      });
      return;
    }
    if (svc.paymentMethod === 'CARD') {
      const authorization = await prisma.paymentTransaction.findUnique({
        where: { idempotencyKey: `ride:${svc.id}:authorization` },
      });
      if (
        !authorization?.externalId ||
        authorization.status !== 'AUTHORIZED' ||
        svc.paymentExternalId !== authorization.externalId
      ) {
        res.status(409).json({
          code: 'CARD_AUTHORIZATION_NOT_ACTIVE',
          error: 'A autorização do cartão não está mais ativa. Confirme o cartão novamente.',
        });
        return;
      }
      const intent = await getStripe().paymentIntents.retrieve(authorization.externalId);
      if (
        intent.status !== 'requires_capture' ||
        intent.capture_method !== 'manual' ||
        intent.metadata.service_id !== svc.id ||
        intent.metadata.client_id !== svc.clientId ||
        intent.metadata.purpose !== 'ride_authorization' ||
        intent.amount !== toStripeCents(authorization.amount)
      ) {
        res.status(409).json({
          code: 'CARD_AUTHORIZATION_NOT_ACTIVE',
          error: 'A Stripe não confirmou uma autorização ativa para esta corrida.',
        });
        return;
      }
    }
    if (svc.startPin !== data.pin) {
      await recordPinAttempt({
        serviceId: svc.id,
        actorId: req.auth!.userId,
        ip: req.ip,
        valid: false,
      });
      res.status(400).json({ error: 'PIN de embarque inválido' });
      return;
    }
    await recordPinAttempt({
      serviceId: svc.id,
      actorId: req.auth!.userId,
      ip: req.ip,
      valid: true,
    });
  }

  if (data.status === 'ARRIVED' && data.lat != null && data.lng != null && svc.providerId != null) {
    const dataGeo = {
      lat: data.lat,
      lng: data.lng,
      h3Cell: h3CellFor({ lat: data.lat, lng: data.lng }),
    };
    const existingLoc = await prisma.providerLocation.findFirst({ where: { providerId: svc.providerId } });
    if (existingLoc) {
      await prisma.providerLocation.update({ where: { id: existingLoc.id }, data: dataGeo });
    } else {
      await prisma.providerLocation.create({ data: { providerId: svc.providerId, ...dataGeo } });
    }
  }

  let providerLocation = svc.providerId
    ? await prisma.providerLocation.findFirst({ where: { providerId: svc.providerId } })
    : null;
  if (data.status === 'ARRIVED') {
    if (!providerLocation) {
      res.status(409).json({ error: 'Atualize sua localização antes de confirmar a chegada' });
      return;
    }
    const locationAgeMs = Date.now() - providerLocation.updatedAt.getTime();
    if (!Number.isFinite(locationAgeMs) || locationAgeMs < 0 || locationAgeMs > LOCATION_FRESHNESS_MS) {
      res.status(409).json({ error: 'A localização do motorista está desatualizada' });
      return;
    }
    if (
      !Number.isFinite(providerLocation.lat) ||
      !Number.isFinite(providerLocation.lng) ||
      !Number.isFinite(svc.originLat) ||
      !Number.isFinite(svc.originLng) ||
      providerLocation.lat < -90 ||
      providerLocation.lat > 90 ||
      providerLocation.lng < -180 ||
      providerLocation.lng > 180 ||
      svc.originLat < -90 ||
      svc.originLat > 90 ||
      svc.originLng < -180 ||
      svc.originLng > 180
    ) {
      res.status(409).json({ error: 'Atualize sua localização antes de confirmar a chegada' });
      return;
    }
    const distanceToOriginKm = haversineKm(
      { lat: providerLocation.lat, lng: providerLocation.lng },
      { lat: svc.originLat, lng: svc.originLng },
    );
    if (distanceToOriginKm > ARRIVAL_RADIUS_KM) {
      res.status(409).json({ error: 'Você ainda está distante do ponto de embarque' });
      return;
    }
  }
  const movedDistanceKm = providerLocation != null && svc.driverStartLat != null && svc.driverStartLng != null
    ? haversineKm(
      { lat: svc.driverStartLat, lng: svc.driverStartLng },
      { lat: providerLocation.lat, lng: providerLocation.lng },
    )
    : 0;
  // Total corrente da viagem: finalAmount já reflete adicionais (rota, espera);
  // sem ele, cai para baseFare/suggestedPrice + taxa de espera registrada.
  const rideTotal = dec(svc.finalAmount) ??
    ((dec(svc.baseFare) ?? dec(svc.suggestedPrice) ?? 0) + (dec(svc.waitingFee) ?? 0));
  const fee = data.status === 'CANCELLED'
    ? cancellationFee({
        current: svc.status,
        actor: req.auth!.role,
        driverMovedAt: svc.driverMovedAt,
        driverAcceptedAt: svc.driverAcceptedAt,
        distanceKm: movedDistanceKm,
        fare: dec(svc.suggestedPrice),
        total: rideTotal,
      })
    : 0;
  const now = new Date();
  const waitingCharge = data.status === 'IN_PROGRESS' && svc.waitingStartedAt
    ? calculateWaitingCharge(svc.waitingStartedAt, now)
    : null;
  const waitingSeconds = waitingCharge?.waitingSeconds ?? null;
  const waitingFee = waitingCharge == null ? null : 0;
  // Compensation is only due when the passenger cancels after five minutes
  // waiting at pickup. A provider cancellation never creates compensation.
  const compensation = data.status === 'CANCELLED' && req.auth!.role === 'CLIENT' && svc.providerId != null
    ? driverCompensation({
        current: svc.status,
        actor: req.auth!.role,
        waitingStartedAt: svc.waitingStartedAt,
        now,
        driverMovedAt: svc.driverMovedAt,
        driverAcceptedAt: svc.driverAcceptedAt,
        distanceKm: movedDistanceKm,
        fare: dec(svc.suggestedPrice),
        suggestedPrice: dec(svc.suggestedPrice),
      })
    : 0;

  const updatedCount = await prisma.$transaction(async (tx) => {
    const result = await tx.serviceRequest.updateMany({
      where: { id: svc.id, status: svc.status },
      data: {
        status: providerRequeue ? 'PENDING' : data.status,
        ...(providerRequeue
          ? {
              providerId: null,
              acceptedOfferId: null,
              driverAcceptedAt: null,
              driverStartLat: null,
              driverStartLng: null,
            }
          : {}),
        ...(data.status === 'ARRIVED'
          ? {
              arrivedAt: now,
              waitingStartedAt: now,
              waitingFreeUntil: new Date(now.getTime() + WAITING_FARE_POLICY.freeMinutes * 60_000),
            }
          : {}),
        ...(data.status === 'MISSED_PICKUP'
          ? {
              missedPickupAt: now,
              missedPickupLat: providerLocation?.lat ?? null,
              missedPickupLng: providerLocation?.lng ?? null,
            }
          : {}),
        ...(data.status === 'IN_PROGRESS'
          ? {
              pinVerifiedAt: now,
              waitingChargedAt: waitingFee != null && waitingFee > 0 ? now : null,
              waitingSeconds,
              waitingFee,
            }
          : {}),
        ...(data.status === 'CANCELLED' && !providerRequeue
          ? {
              cancelledBy: req.auth!.userId,
              cancellationReason: data.reason ?? 'Cancelamento solicitado',
              cancellationFee: compensation, // valor entregue ao motorista (compensação)
            }
          : {}),
        ...(data.status === 'CANCELLED' && !providerRequeue && compensation > 0 && svc.paymentStatus === 'PENDING'
          ? { paymentStatus: 'PAID', paidAt: now, paymentMethod: 'CANCELLATION' }
          : {}),
      } as any,
    });
    if (result.count === 1 && (data.status === 'CANCELLED' || providerRequeue)) {
      await tx.serviceOffer.updateMany({
        where: { serviceRequestId: svc.id, status: 'PENDING' },
        data: { status: 'DECLINED', respondedAt: now },
      });
    }
    if (result.count === 1) {
      if (providerRequeue) {
        await tx.serviceOutboxEvent.create({
          data: {
            serviceRequestId: svc.id,
            type: 'RIDE_DISPATCH',
            eventKey: `RIDE_DISPATCH:${svc.id}:REQUEUED:${randomUUID()}`,
            payload: {
              reason: 'PROVIDER_CANCELLED',
              excludeProviderUserId: assignedProvider!.userId,
            } as Prisma.InputJsonValue,
            availableAt: now,
          },
        });
      }
      if (data.status === 'CANCELLED') {
        await restoreCarriedRideBalances(tx, svc);
        if (svc.paymentMethod === 'CARD') {
          await enqueueRideCardEvent(tx, svc.id, 'RIDE_CARD_RELEASE', now);
        }
      }
      if (data.status === 'CANCELLED' && req.auth!.role === 'CLIENT' && fee > 0) {
        await tx.user.update({
          where: { id: svc.clientId },
          data: { pendingCancellationFee: { increment: fee } },
        });
      }
      if (data.status === 'CANCELLED' && compensation > 0 && svc.paymentStatus === 'PENDING') {
        await tx.auditLog.create({
          data: {
            id: randomUUID(),
            actorId: req.auth!.userId,
            action: 'CANCELLATION_COMPENSATION_PAID',
            entityType: 'ServiceRequest',
            entityId: svc.id,
            metadata: { compensation, driverUserId: assignedProvider?.userId },
            ip: req.ip,
          },
        });
      }
      const effectiveStatus = providerRequeue ? 'PENDING' : data.status;
      await tx.auditLog.create({
        data: {
          id: randomUUID(),
          actorId: req.auth!.userId,
          action: `RIDE_STATUS_${data.status}`,
          entityType: 'ServiceRequest',
          entityId: svc.id,
          metadata: {
            from: svc.status,
            to: effectiveStatus,
            ...(providerRequeue ? { providerRequeue: true } : {}),
            ...(data.status === 'ARRIVED' || data.status === 'IN_PROGRESS'
              ? {
                  waitingPolicy: {
                    version: WAITING_FARE_POLICY.version,
                    freeMinutes: WAITING_FARE_POLICY.freeMinutes,
                    ratePerMinute: WAITING_FARE_POLICY.ratePerMinute,
                    ...(data.status === 'IN_PROGRESS' ? { waitingSeconds, waitingFee } : {}),
                  },
                }
              : {}),
            ...(data.status === 'CANCELLED'
              ? { reason: data.reason ?? 'Cancelamento solicitado', fee, compensation }
              : {}),
          } as Prisma.InputJsonValue,
          ip: req.ip,
        },
      });
    }
    return result;
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  if (updatedCount.count !== 1) {
    res.status(409).json({ error: 'A solicitação foi atualizada por outra operação' });
    return;
  }
  if (!providerRequeue && (data.status === 'COMPLETED' || data.status === 'CANCELLED')) {
    processDispatchOutbox().catch((error) => logger.warn('Card payment outbox failed:', error));
  }

  if (providerRequeue) {
    const requeued = await prisma.serviceRequest.findUnique({
      where: { id: svc.id },
      include: { offers: true, negotiations: true, fareAdjustments: true } as any,
    });
    await processDispatchOutbox(svc.id);
    liveHub.sendToUser(svc.clientId, 'service:requeued', {
      serviceId: svc.id,
      status: 'PENDING',
      reason: data.reason ?? 'O motorista cancelou a viagem',
    });
    sendPushToUser(svc.clientId, {
      title: 'Procurando outro motorista',
      body: 'O motorista cancelou. Estamos buscando outro motorista para você.',
      data: { serviceId: svc.id, status: 'PENDING', type: 'RIDE_REQUEUED' },
    }).catch((err) => logger.warn('Falha push reoferta:', err));
    res.json(serializeRequest(requeued as any, true));
    return;
  }

  liveHub.sendToService(svc.id, 'service:status', { serviceId: svc.id, status: data.status });
  liveHub.sendToUser(svc.clientId, 'service:status', { serviceId: svc.id, status: data.status });
  if (assignedProvider?.userId) {
    liveHub.sendToUser(assignedProvider.userId, 'service:status', { serviceId: svc.id, status: data.status });
  }
  if (data.status === 'ARRIVED' || data.status === 'IN_PROGRESS') {
    const waiting = {
      serviceId: svc.id,
      waitingStartedAt: data.status === 'ARRIVED' ? now.toISOString() : svc.waitingStartedAt?.toISOString() ?? null,
      waitingFreeUntil: data.status === 'ARRIVED'
        ? new Date(now.getTime() + WAITING_FARE_POLICY.freeMinutes * 60_000).toISOString()
        : svc.waitingFreeUntil?.toISOString() ?? null,
      waitingSeconds,
      waitingFee,
      waitingRuleVersion: WAITING_FARE_POLICY.version,
      waitingFreeMinutes: WAITING_FARE_POLICY.freeMinutes,
      waitingRatePerMinute: WAITING_FARE_POLICY.ratePerMinute,
    };
    liveHub.sendToService(svc.id, 'service:waiting', waiting);
    liveHub.sendToUser(svc.clientId, 'service:waiting', waiting);
  }

  // Push FCM de acordo com o status.
  const statusPush: Record<string, { title: string; body: string }> = {
    MISSED_PICKUP: { title: 'Motorista passou do ponto', body: 'O motorista passou pelo ponto de embarque e ainda não iniciou a viagem.' },
    ARRIVED: { title: 'Seu motorista chegou!', body: 'O motorista ja esta no local de embarque.' },
    IN_PROGRESS: { title: 'Viagem iniciada!', body: 'Tenha uma excelente viagem.' },
    COMPLETED: { title: 'Viagem concluida!', body: 'Obrigado! Avalie seu motorista.' },
    CANCELLED: { title: 'Corrida cancelada', body: data.reason ?? 'A corrida foi cancelada.' },
  };
  const push = statusPush[data.status];
  if (push) {
    createRideNotification({
      userId: svc.clientId,
      type: `RIDE_${data.status}`,
      title: push.title,
      body: push.body,
      serviceId: svc.id,
      amount: dec(svc.finalAmount) ?? dec(svc.baseFare) ?? dec(svc.suggestedPrice),
      vehicle: assignedProvider ? {
        vehicleType: assignedProvider.vehicleType,
        vehicleBrand: assignedProvider.vehicleBrand,
        vehicleModel: assignedProvider.vehicleModel,
        vehicleColor: assignedProvider.vehicleColor,
        vehicleYear: assignedProvider.vehicleYear,
        vehiclePlate: assignedProvider.vehiclePlate,
      } : null,
      metadata: { status: data.status, reason: data.reason },
    }).catch((err) => logger.warn('Falha push status p/ cliente:', err));
    // Motorista também precisa saber (ex.: cliente cancelou).
    if (assignedProvider?.userId && data.status === 'CANCELLED' && compensation > 0) {
      sendPushToUser(assignedProvider.userId, {
        title: 'Viagem cancelada — compensação creditada',
        body: `A viagem foi cancelada. Voce recebeu R$ ${compensation.toFixed(2)} como compensacao.`,
        data: { serviceId: svc.id, status: data.status, type: 'RIDE_CANCELLED_COMPENSATION', compensation: compensation.toString() },
      }).catch((err) => logger.warn('Falha push compensacao p/ motorista:', err));
    }
  }
  const updated = await prisma.serviceRequest.findUnique({
    where: { id: svc.id },
    include: {
      offers: true,
      negotiations: true,
      fareAdjustments: true,
      provider: { include: { user: true, services: true, locations: true } },
    } as any,
  });
  res.json(serializeRequest(
    updated as any,
    req.auth!.role === 'CLIENT' && svc.clientId === req.auth!.userId,
    req.auth!.role === 'PROVIDER' ? req.auth!.userId : undefined,
  ));
}));

// Cancelamento direto de corrida (Passageiro ou Motorista)
router.post('/:id/cancel', asyncHandler(async (req, res) => {
  const reason = typeof req.body?.reason === 'string' ? req.body.reason : undefined;
  const data = { status: 'CANCELLED' as const, reason };

  const svc = await prisma.serviceRequest.findUnique({ where: { id: req.params.id } });
  if (!svc) { res.status(404).json({ error: 'Solicitação não encontrada' }); return; }
  const assignedProvider = svc.providerId
    ? await prisma.provider.findUnique({ where: { id: svc.providerId }, select: { userId: true } })
    : null;
  if (!canChangeServiceStatus({
    actor: req.auth!,
    isClient: svc.clientId === req.auth!.userId,
    isAssignedProvider: assignedProvider?.userId === req.auth!.userId,
    current: svc.status,
    next: data.status,
  })) {
    res.status(403).json({ error: 'Você não pode alterar este estado da corrida' });
    return;
  }
  if (!canTransitionServiceStatus(svc.status, data.status)) {
    res.status(409).json({ error: serviceStatusError(svc.status, data.status) });
    return;
  }
  const providerLocation = svc.providerId
    ? await prisma.providerLocation.findUnique({ where: { providerId: svc.providerId } })
    : null;
  const movedDistanceKm = providerLocation != null && svc.driverStartLat != null && svc.driverStartLng != null
    ? haversineKm({ lat: svc.driverStartLat, lng: svc.driverStartLng }, { lat: providerLocation.lat, lng: providerLocation.lng })
    : 0;
  const rideTotal = dec(svc.finalAmount) ?? ((dec(svc.baseFare) ?? dec(svc.suggestedPrice) ?? 0) + (dec(svc.waitingFee) ?? 0));
  const fee = cancellationFee({
    current: svc.status,
    actor: req.auth!.role,
    driverMovedAt: svc.driverMovedAt,
    driverAcceptedAt: svc.driverAcceptedAt,
    distanceKm: movedDistanceKm,
    fare: dec(svc.suggestedPrice),
    total: rideTotal,
  });
  const now = new Date();
  const compensation = req.auth!.role === 'CLIENT' && svc.providerId != null
    ? driverCompensation({
        current: svc.status,
        actor: req.auth!.role,
        waitingStartedAt: svc.waitingStartedAt,
        driverMovedAt: svc.driverMovedAt,
        driverAcceptedAt: svc.driverAcceptedAt,
        distanceKm: movedDistanceKm,
        fare: dec(svc.suggestedPrice),
        suggestedPrice: dec(svc.suggestedPrice),
      })
    : 0;

  const updatedCount = await prisma.$transaction(async (tx) => {
    const result = await tx.serviceRequest.updateMany({
      where: { id: svc.id, status: svc.status },
      data: {
        status: 'CANCELLED',
        cancelledBy: req.auth!.userId,
        cancellationReason: data.reason ?? 'Cancelamento solicitado',
        cancellationFee: compensation,
        ...(compensation > 0 && svc.paymentStatus === 'PENDING'
          ? { paymentStatus: 'PAID', paidAt: now, paymentMethod: 'CANCELLATION' }
          : {}),
      } as any,
    });
    if (result.count !== 1) return 0;
    await tx.serviceOffer.updateMany({
      where: { serviceRequestId: svc.id, status: 'PENDING' },
      data: { status: 'DECLINED', respondedAt: now },
    });
    await restoreCarriedRideBalances(tx, svc);
    if (svc.paymentMethod === 'CARD') {
      await enqueueRideCardEvent(tx, svc.id, 'RIDE_CARD_RELEASE', now);
    }
    if (fee > 0 && req.auth!.role === 'CLIENT') {
      await tx.user.update({
        where: { id: svc.clientId },
        data: { pendingCancellationFee: { increment: fee } },
      });
    }
    if (compensation > 0 && svc.paymentStatus === 'PENDING') {
      await tx.auditLog.create({
        data: {
          id: randomUUID(),
          actorId: req.auth!.userId,
          action: 'CANCELLATION_COMPENSATION_PAID',
          entityType: 'ServiceRequest',
          entityId: svc.id,
          metadata: { compensation, driverUserId: assignedProvider?.userId },
          ip: req.ip,
        },
      });
    }
    await tx.auditLog.create({
      data: {
        id: randomUUID(),
        actorId: req.auth!.userId,
        action: 'RIDE_STATUS_CANCELLED',
        entityType: 'ServiceRequest',
        entityId: svc.id,
        metadata: { from: svc.status, to: 'CANCELLED', reason: data.reason ?? 'Cancelamento solicitado', fee, compensation },
        ip: req.ip,
      },
    });
    return 1;
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  if (updatedCount !== 1) {
    res.status(409).json({ error: 'A solicitação foi atualizada por outra operação' });
    return;
  }
  processDispatchOutbox().catch((error) => logger.warn('Card payment outbox failed:', error));

  liveHub.sendToService(svc.id, 'service:status', { serviceId: svc.id, status: 'CANCELLED' });
  liveHub.sendToUser(svc.clientId, 'service:status', { serviceId: svc.id, status: 'CANCELLED' });
  if (assignedProvider?.userId) {
    liveHub.sendToUser(assignedProvider.userId, 'service:status', { serviceId: svc.id, status: 'CANCELLED' });
  }

  sendPushToUser(svc.clientId, {
    title: 'Corrida cancelada',
    body: data.reason ?? 'A corrida foi cancelada.',
    data: { serviceId: svc.id, status: 'CANCELLED', type: 'RIDE_STATUS' },
  }).catch((err) => logger.warn('Falha push status p/ cliente:', err));

  if (assignedProvider?.userId) {
    sendPushToUser(assignedProvider.userId, {
      title: 'Viagem cancelada',
      body: `A viagem foi cancelada. ${compensation > 0 ? `Voce recebeu R$ ${compensation.toFixed(2)} como compensacao.` : ''}`,
      data: { serviceId: svc.id, status: 'CANCELLED', type: 'RIDE_CANCELLED', compensation: compensation.toString() },
    }).catch((err) => logger.warn('Falha push cancelamento p/ motorista:', err));
  }

  const updated = await prisma.serviceRequest.findUnique({
    where: { id: svc.id },
    include: {
      offers: true,
      negotiations: true,
      fareAdjustments: true,
      provider: { include: { user: true, services: true, locations: true } },
    } as any,
  });
  res.json(serializeRequest(
    updated as any,
    req.auth!.role === 'CLIENT' && svc.clientId === req.auth!.userId,
    req.auth!.role === 'PROVIDER' ? req.auth!.userId : undefined,
  ));
}));

// O motorista confirma o recebimento antes de concluir a corrida.
router.post('/:id/payment', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const parsed = parseBody(paymentSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }

  const svc = await prisma.serviceRequest.findUnique({ where: { id: req.params.id } });
  if (!svc) { res.status(404).json({ error: 'Solicitação não encontrada' }); return; }
  const provider = svc.providerId
    ? await prisma.provider.findUnique({ where: { id: svc.providerId }, select: { userId: true } })
    : null;
  if (provider?.userId !== req.auth!.userId) {
    res.status(403).json({ error: 'Apenas o motorista vinculado pode confirmar o pagamento' });
    return;
  }
  if (
    (parsed.data.method === 'DIRECT' && svc.paymentMethod !== 'DIRECT') ||
    (parsed.data.method === 'CASH' && svc.paymentMethod !== 'CASH')
  ) {
    res.status(409).json({ error: 'A forma informada não corresponde ao pagamento selecionado para a corrida' });
    return;
  }
  if (
    parsed.data.method === 'CASH' &&
    svc.paymentMethod === 'CASH' &&
    !['IN_PROGRESS', 'COMPLETED'].includes(svc.status)
  ) {
    res.status(409).json({ error: 'O dinheiro só pode ser confirmado durante ou após a corrida' });
    return;
  }
  if (
    parsed.data.method === 'DIRECT' &&
    (svc.paymentMethod !== 'DIRECT' || !['IN_PROGRESS', 'COMPLETED'].includes(svc.status))
  ) {
    res.status(409).json({ error: 'A confirmação direta só é permitida durante ou após a corrida' });
    return;
  }

  if (parsed.data.method === 'DIRECT') {
    const updated = await prisma.serviceRequest.updateMany({
      where: {
        id: svc.id,
        status: { in: ['IN_PROGRESS', 'COMPLETED'] },
        paymentStatus: 'PENDING',
      },
      data: { paymentMethod: 'DIRECT', paymentStatus: 'PAID', paidAt: new Date() },
    });
    if (updated.count !== 1) {
      res.status(409).json({ error: 'O pagamento já foi confirmado ou a corrida mudou de estado' });
      return;
    }
    const current = await prisma.serviceRequest.findUnique({
      where: { id: svc.id },
      include: { offers: true, negotiations: true },
    });
    liveHub.sendToService(svc.id, 'service:payment', {
      serviceId: svc.id,
      paymentStatus: 'PAID',
    });
    liveHub.sendToUser(svc.clientId, 'service:payment', {
      serviceId: svc.id,
      paymentStatus: 'PAID',
    });
    res.json(serializeRequest(current as any));
    return;
  }

  const cashTendered = parsed.data.cashTendered;
  const fare = dec(svc.finalAmount) ?? dec(svc.baseFare) ?? dec(svc.suggestedPrice);
  if (
    parsed.data.method === 'CASH' &&
    cashTendered == null
  ) {
    res.status(400).json({ error: 'Informe o valor da nota recebida' });
    return;
  }
  if (parsed.data.method === 'CASH' && (fare == null || !Number.isFinite(fare) || fare <= 0)) {
    res.status(409).json({ error: 'O valor final da corrida ainda não está disponível' });
    return;
  }
  if (parsed.data.method === 'CASH' && cashTendered! < fare!) {
    res.status(400).json({ error: 'O valor recebido não cobre o preço da corrida' });
    return;
  }
  const changeDue = parsed.data.method === 'CASH' && cashTendered != null
    ? Math.round((cashTendered! - fare!) * 100) / 100
    : 0;
  const now = new Date();
  const updatedCount = await prisma.$transaction(async (tx) => {
    const updated = await tx.serviceRequest.updateMany({
      where: {
        id: svc.id,
        status: { in: ['IN_PROGRESS', 'COMPLETED'] },
        paymentStatus: 'PENDING',
      },
      data: {
        paymentMethod: parsed.data!.method,
        paymentStatus: 'PAID',
        paidAt: now,
      },
    });
    if (updated.count !== 1) return 0;
    if (parsed.data!.method === 'CASH') {
      await tx.paymentTransaction.upsert({
        where: { idempotencyKey: `cash:${svc.id}` },
        create: {
          serviceRequestId: svc.id,
          method: 'CASH',
          status: 'PAID',
          amount: fare!,
          idempotencyKey: `cash:${svc.id}`,
          providerPayload: { cashTendered: cashTendered!, changeDue } as Prisma.InputJsonValue,
        },
        update: {
          status: 'PAID',
          amount: fare!,
          providerPayload: { cashTendered: cashTendered!, changeDue } as Prisma.InputJsonValue,
        },
      });
    }
    return 1;
  });
  if (updatedCount !== 1) {
    res.status(409).json({ error: 'O pagamento já foi confirmado ou a corrida mudou de estado' });
    return;
  }
  if (parsed.data.method === 'CASH') {
    await writeAuditLog({
      actorId: req.auth!.userId,
      action: 'PAYMENT_CONFIRMED_BY_DRIVER',
      entityType: 'ServiceRequest',
      entityId: svc.id,
      metadata: { method: 'CASH', cashTendered, changeDue },
      ip: req.ip,
    });
  }

  const current = await prisma.serviceRequest.findUnique({
    where: { id: svc.id },
    include: { offers: true, negotiations: true },
  });
  liveHub.sendToService(svc.id, 'service:payment', {
    serviceId: svc.id,
    paymentStatus: 'PAID',
    ...(parsed.data.method === 'CASH' ? { cashTendered, changeDue } : {}),
  });
  liveHub.sendToUser(svc.clientId, 'service:payment', {
    serviceId: svc.id,
    paymentStatus: 'PAID',
    ...(parsed.data.method === 'CASH' ? { cashTendered, changeDue } : {}),
  });
  sendPushToUser(svc.clientId, {
    title: 'Pagamento confirmado',
    body: 'O pagamento da sua corrida foi confirmado.',
    data: { serviceId: svc.id, type: 'PAYMENT' },
  }).catch((err) => logger.warn('Falha push pagamento:', err));
  res.json({
    ...serializeRequest(current as any),
    ...(parsed.data.method === 'CASH' ? { cashTendered, changeDue } : {}),
  });
}));

// Avaliação
router.post('/:id/review', asyncHandler(async (req, res) => {
  const parsed = parseBody(reviewSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const { data } = parsed;

  const svc = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
    include: { reviews: true },
  });
  if (!svc) { res.status(404).json({ error: 'Solicitação não encontrada' }); return; }
  if (!(await canAccess(req.auth!, svc))) { res.status(403).json({ error: 'Acesso negado' }); return; }
  if (svc.status !== 'COMPLETED') {
    res.status(409).json({ error: 'Conclua o serviço antes de avaliar' });
    return;
  }
  // A avaliação é liberada somente depois da confirmação do pagamento.
  if (svc.paymentStatus !== 'PAID') {
    res.status(409).json({ error: 'Confirme o pagamento antes de avaliar' });
    return;
  }
  if (!svc.providerId) { res.status(400).json({ error: 'Serviço sem prestador' }); return; }
  const already = svc.reviews.some((r: any) => r.reviewerId === req.auth!.userId);
  if (already) { res.status(409).json({ error: 'Você já avaliou' }); return; }

  const isClient = svc.clientId === req.auth!.userId;
  const assignedProvider = await prisma.provider.findUnique({
    where: { id: svc.providerId },
    select: { userId: true },
  });
  const isProvider = assignedProvider?.userId === req.auth!.userId;
  if (!isClient && !isProvider) {
    res.status(403).json({ error: 'Apenas os participantes podem avaliar' });
    return;
  }

  const subject = isClient ? 'CLIENT_TO_PROVIDER' : 'PROVIDER_TO_CLIENT';

  const review = await prisma.review.create({
    data: {
      serviceRequestId: svc.id,
      subject,
      reviewerId: req.auth!.userId,
      providerId: isClient ? svc.providerId : null,
      targetUserId: isProvider ? svc.clientId : null,
      rating: data.rating,
      comment: data.comment,
    },
  });

  const provider = isClient ? await prisma.provider.findUnique({
    where: { id: svc.providerId },
  }) : null;
  if (provider) {
    const count = provider.ratingCount + 1;
    const avg = (provider.ratingAvg * provider.ratingCount + data.rating) / count;
    await prisma.provider.update({
      where: { id: provider.id },
      data: { ratingAvg: Math.round(avg * 10) / 10, ratingCount: count },
    });
  }

  res.status(201).json(review);
}));

export default router;
