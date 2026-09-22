import { Router } from 'express';
import { randomInt } from 'node:crypto';
import { Prisma } from '@prisma/client';
import { prisma } from '../lib/prisma';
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
  routeChangeSchema,
  rideStopSchema,
  parseBody,
} from '../lib/validation';
import { findNearbyProviders, haversineKm } from '../lib/geo';
import { liveHub } from '../lib/ws';
import { quoteRide } from '../lib/rideQuote';
import { calculateFareForDistance } from '../lib/fare';
import { canTransitionServiceStatus, serviceStatusError } from '../lib/serviceStatus';
import { canChangeServiceStatus } from '../lib/servicePolicy';
import { cancellationFee, driverCompensation } from '../lib/cancellationPolicy';
import { writeAuditLog } from '../lib/audit';
import { sendPushToUser } from '../lib/fcm';
import logger from '../lib/logger';

const router = Router();
router.use(requireAuth, userRateLimit);
const OFFER_TTL_MS = 45_000;
const REQUEST_TTL_MS = 5 * 60_000;
const DISPATCH_MAX_PROVIDERS = Math.max(1, Number(process.env.DISPATCH_MAX_PROVIDERS ?? 50));
const ARRIVAL_RADIUS_KM = 0.08;
const LOCATION_FRESHNESS_MS = 90_000;
const WAITING_FREE_MINUTES = 2;
const WAITING_RATE_PER_MINUTE = 0.1;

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

function serializeOffer(o: any): any {
  return { ...o, price: dec(o.price) };
}

function serializeNegotiation(n: any): any {
  return { ...n, price: dec(n.price) };
}

function serializeRequest(s: any, includeSensitive = false): any {
  const provider = s.provider;
  const vehicleService = provider?.services?.find((service: any) =>
    service.category === 'carro' || service.category === 'moto',
  );
  return {
    ...s,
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
          vehicleType: provider.vehicleType ?? vehicleService?.category ?? s.category,
          vehicleModel: provider.vehicleModel,
          vehicleColor: provider.vehicleColor,
          vehiclePlate: provider.vehiclePlate,
          lat: provider.locations?.lat ?? null,
          lng: provider.locations?.lng ?? null,
          speedKmh: provider.locations?.speedKmh ?? null,
        }
      : null,
    suggestedPrice: dec(s.suggestedPrice),
    fareAdjustments: (s.fareAdjustments ?? []).map((adjustment: any) => ({ ...adjustment, amount: dec(adjustment.amount) })),
    offers: (s.offers ?? []).map((o: any) => serializeOffer(o)),
    negotiations: (s.negotiations ?? []).map((n: any) => serializeNegotiation(n)),
    ...(includeSensitive && s.startPin ? { startPin: s.startPin } : {}),
  };
}

async function dispatch(req: any): Promise<string[]> {
  const nearby = await findNearbyProviders(req.originLat, req.originLng, 50, req.category);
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
    select: { providerId: true },
  });
  const alreadyContacted = new Set(previousOffers.map((offer) => offer.providerId));
  const created: string[] = [];
  const calculatedPrice = req.baseFare ?? req.suggestedPrice ?? 5.5;
  for (const p of nearby
    .filter((provider) => !alreadyContacted.has(provider.userId))
    .slice(0, DISPATCH_MAX_PROVIDERS)) {
    const offer = await prisma.serviceOffer.upsert({
      where: {
        serviceRequestId_providerId: {
          serviceRequestId: req.id,
          providerId: p.userId,
        },
      },
      // Um simulador ou motorista real pode aceitar entre a consulta e o
      // despacho. Nunca rebaixe uma oferta já respondida para PENDING.
      update: {},
      create: {
        serviceRequestId: req.id,
        providerId: p.userId,
        price: (req.suggestedPrice ?? calculatedPrice),
        message: 'Despacho automático',
        expiresAt: new Date(Math.min(Date.now() + OFFER_TTL_MS, req.expiresAt?.getTime?.() ?? Date.now() + OFFER_TTL_MS)),
      },
    });
    liveHub.sendToUser(p.userId, 'service:dispatch', { serviceId: req.id, offerId: offer.id });
    // Push é best-effort: awaited com catch para não derrubar o despacho,
    // mas SEM engolir o erro com .catch(()=>{}) silencioso.
    const destination = typeof req.destAddress === 'string' && req.destAddress.trim()
      ? req.destAddress.trim()
      : 'o destino informado';
    sendPushToUser(p.userId, {
      title: 'Nova corrida disponivel!',
      body: `Corrida para ${destination}. Toque para ver e aceitar.`,
      data: {
        serviceId: req.id,
        offerId: offer.id,
        type: 'DISPATCH',
        destination,
      },
    }).catch((err) => logger.warn('Falha push dispatch (best-effort):', err));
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

async function renewExpiredOffers(): Promise<void> {
  const now = new Date();
  const expiredRequests = await prisma.serviceRequest.findMany({
    where: { status: { in: ['PENDING', 'OFFERED'] }, expiresAt: { lte: now } },
    select: { id: true, clientId: true },
    take: 200,
  } as any) as Array<{ id: string; clientId: string }>;
  for (const request of expiredRequests) {
    const closed = await prisma.$transaction(async (tx) => {
      const result = await tx.serviceRequest.updateMany({
        where: { id: request.id, status: { in: ['PENDING', 'OFFERED'] }, expiresAt: { lte: now } },
        data: { status: 'CANCELLED', cancellationReason: 'NO_DRIVER_FOUND' },
      } as any);
      if (result.count === 1) {
        await tx.serviceOffer.updateMany({
          where: { serviceRequestId: request.id, status: 'PENDING' },
          data: { status: 'DECLINED', respondedAt: now },
        });
      }
      return result.count === 1;
    }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
    if (!closed) continue;
    liveHub.sendToUser(request.clientId, 'service:expired', { serviceId: request.id, reason: 'NO_DRIVER_FOUND' });
    sendPushToUser(request.clientId, {
      title: 'Nenhum motorista encontrado',
      body: 'Não encontramos um motorista disponível em cinco minutos.',
      data: { serviceId: request.id, type: 'RIDE_EXPIRED' },
    }).catch((err) => logger.warn('Falha push corrida expirada:', err));
    await writeAuditLog({ action: 'RIDE_EXPIRED_NO_DRIVER', entityType: 'ServiceRequest', entityId: request.id });
  }
  const expired = await prisma.serviceOffer.findMany({
    where: { status: 'PENDING', expiresAt: { lte: now }, serviceRequest: { expiresAt: { gt: now } } },
    select: { id: true, serviceRequestId: true, providerId: true, attempts: true, serviceRequest: { select: { expiresAt: true } } },
    take: 200,
  } as any) as unknown as Array<{ id: string; serviceRequestId: string; providerId: string; attempts: number; serviceRequest: { expiresAt: Date | null } }>;
  for (const offer of expired) {
    const renewed = await prisma.serviceOffer.updateMany({
      where: { id: offer.id, status: 'PENDING' },
      data: {
        attempts: { increment: 1 },
        expiresAt: new Date(Math.min(Date.now() + OFFER_TTL_MS, offer.serviceRequest.expiresAt!.getTime())),
        respondedAt: null,
      },
    });
    if (renewed.count === 1) {
      liveHub.sendToUser(offer.providerId, 'service:dispatch', {
        serviceId: offer.serviceRequestId,
        offerId: offer.id,
        retry: true,
      });
      await writeAuditLog({
        action: 'OFFER_RENEWED',
        entityType: 'ServiceOffer',
        entityId: offer.id,
        metadata: { serviceRequestId: offer.serviceRequestId, attempts: offer.attempts + 1 },
      });
    }
  }
}

const offerExpiryTimer = setInterval(() => {
  renewExpiredOffers().catch(() => undefined);
}, 10_000);
offerExpiryTimer.unref();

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

// Criar solicitação + despacho inteligente
router.post('/', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const parsed = parseBody(serviceRequestSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const { data } = parsed;
  const idempotencyKey = req.header('Idempotency-Key')?.trim() || null;
  if (idempotencyKey && (idempotencyKey.length < 8 || idempotencyKey.length > 100)) {
    res.status(400).json({ error: 'Idempotency-Key inválida' });
    return;
  }

  if (idempotencyKey) {
    const previous = await prisma.serviceRequest.findUnique({
      where: { clientId_idempotencyKey: { clientId: req.auth!.userId, idempotencyKey } },
      include: { offers: true, negotiations: true },
    });
    if (previous) {
      res.status(200).json(serializeRequest(previous as any));
      return;
    }
  }

  const client = await prisma.user.findUnique({
    where: { id: req.auth!.userId },
    select: { pendingCancellationFee: true },
  });
  const pendingCancellationFee = dec(client?.pendingCancellationFee) ?? 0;
  const quote = await quoteRide({ ...data, category: data.category ?? 'transporte' });
  const totalSuggestedPrice = quote.baseFare + pendingCancellationFee;
  let service;
  try {
    service = await prisma.serviceRequest.create({
      data: {
        clientId: req.auth!.userId,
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
        baseFare: quote.baseFare,
        finalAmount: totalSuggestedPrice,
        routeDistanceM: quote.distanceM,
        routeDurationS: quote.durationS,
        expiresAt: new Date(Date.now() + REQUEST_TTL_MS),
        paymentMethod: data.paymentMethod,
        startPin: String(randomInt(1000, 10000)),
        status: 'PENDING',
      } as any,
    });
  } catch (error) {
    if (idempotencyKey && error instanceof Prisma.PrismaClientKnownRequestError && error.code === 'P2002') {
      const previous = await prisma.serviceRequest.findUnique({
        where: { clientId_idempotencyKey: { clientId: req.auth!.userId, idempotencyKey } },
        include: { offers: true, negotiations: true },
      });
      if (previous) {
        res.status(200).json(serializeRequest(previous as any));
        return;
      }
    }
    throw error;
  }
  if (pendingCancellationFee > 0) {
    await prisma.user.update({
      where: { id: req.auth!.userId },
      data: { pendingCancellationFee: 0 },
    });
    await writeAuditLog({
      actorId: req.auth!.userId,
      action: 'CANCELLATION_FEE_APPLIED_TO_NEXT_RIDE',
      entityType: 'ServiceRequest',
      entityId: service.id,
      metadata: { pendingCancellationFee, quotedFare: quote.baseFare, totalSuggestedPrice },
      ip: req.ip,
    });
  }

  await dispatch(service as any);
  liveHub.sendToService(service.id, 'service:created', { id: service.id, status: service.status });
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'RIDE_CREATED',
    entityType: 'ServiceRequest',
    entityId: service.id,
    metadata: { category: service.category, quoteSource: quote.source, baseFare: quote.baseFare },
    ip: req.ip,
  });

  const full = await prisma.serviceRequest.findUnique({
    where: { id: service.id },
    include: { offers: true, negotiations: true, fareAdjustments: true } as any,
  });
  res.status(201).json(serializeRequest(full as any, true));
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
    },
  });

  res.json(list.map((s: any) => serializeRequest(s)));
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
    },
  });
  if (!svc) { res.status(404).json({ error: 'Solicitação não encontrada' }); return; }
  if (!(await canAccess(req.auth!, svc))) { res.status(403).json({ error: 'Acesso negado' }); return; }
  const now = new Date();
  if (svc.status === 'ARRIVED' && svc.waitingStartedAt) {
    const waitingSeconds = Math.max(0, Math.floor((now.getTime() - svc.waitingStartedAt.getTime()) / 1000));
    const chargeableSeconds = Math.max(0, waitingSeconds - WAITING_FREE_MINUTES * 60);
    const waitingFee = Math.round((chargeableSeconds / 60) * WAITING_RATE_PER_MINUTE * 100) / 100;
    if (waitingSeconds !== svc.waitingSeconds || waitingFee !== dec(svc.waitingFee)) {
      await prisma.serviceRequest.update({
        where: { id: svc.id },
        data: {
          waitingSeconds,
          waitingFee,
          ...(waitingFee > 0 && !svc.waitingChargedAt ? { waitingChargedAt: now } : {}),
        },
      });
      Object.assign(svc, { waitingSeconds, waitingFee });
    }
  }
  res.json(serializeRequest(svc as any, req.auth!.role === 'CLIENT' && svc.clientId === req.auth!.userId));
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

  const accepted = await prisma.$transaction(async (tx) => {
    const activeRide = await tx.serviceRequest.count({
      where: {
        providerId: provider.id,
        id: { not: offer.serviceRequestId },
        status: { in: ['ACCEPTED', 'ARRIVED', 'IN_PROGRESS'] },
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
    await tx.serviceOffer.updateMany({
      where: { serviceRequestId: offer.serviceRequestId, status: 'PENDING' },
      data: { status: 'DECLINED', respondedAt: new Date() },
    });
    await tx.serviceOffer.update({
      where: { id: offer.id },
      data: { status: 'ACCEPTED', respondedAt: new Date() },
    });
    return 'accepted' as const;
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  if (accepted === 'busy') {
    res.status(409).json({ error: 'O prestador já possui uma corrida ativa' });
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
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'RIDE_ACCEPTED_BY_PROVIDER',
    entityType: 'ServiceRequest',
    entityId: offer.serviceRequestId,
    metadata: { offerId: offer.id, providerId: provider.id },
    ip: req.ip,
  });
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

      const pendingOffers = await tx.serviceOffer.count({
        where: { serviceRequestId: offer.serviceRequestId, status: 'PENDING' },
      });
      if (pendingOffers === 0) {
        await tx.serviceRequest.updateMany({
          where: { id: offer.serviceRequestId, status: 'OFFERED' },
          data: { status: 'PENDING' },
        });
      }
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
      const request = await prisma.serviceRequest.findUnique({ where: { id: offer.serviceRequestId } });
      if (request?.status === 'PENDING') await dispatch(request);
    }
  } else {
    await prisma.serviceOffer.updateMany({
      where: { id: offer.id, status: 'PENDING' },
      data: { status: 'DECLINED', respondedAt: new Date() },
    });
  }
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'RIDE_OFFER_DECLINED',
    entityType: 'ServiceOffer',
    entityId: offer.id,
    metadata: { serviceRequestId: offer.serviceRequestId },
    ip: req.ip,
  });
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

router.post('/:id/stops', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const parsed = parseBody(rideStopSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const stop = parsed.data;
  const service = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
    include: { provider: { include: { locations: true } } },
  });
  if (!service || service.clientId !== req.auth!.userId) { res.status(404).json({ error: 'Corrida não encontrada' }); return; }
  if (service.status !== 'IN_PROGRESS' || service.destLat == null || service.destLng == null) {
    res.status(409).json({ error: 'A parada só pode ser solicitada durante a viagem' }); return;
  }
  const location = service.provider?.locations;
  if (!location || Date.now() - location.updatedAt.getTime() > LOCATION_FRESHNESS_MS) {
    res.status(409).json({ error: 'A localização atual do motorista é necessária para cotar a parada' }); return;
  }
  const current = { originLat: location.lat, originLng: location.lng, category: service.category };
  const [direct, toStop, toDestination] = await Promise.all([
    quoteRide({ ...current, destLat: service.destLat, destLng: service.destLng }),
    quoteRide({ ...current, destLat: stop.destLat, destLng: stop.destLng }),
    quoteRide({ originLat: stop.destLat, originLng: stop.destLng, destLat: service.destLat, destLng: service.destLng, category: service.category }),
  ]);
  const viaStopFare = calculateFareForDistance((toStop.distanceM + toDestination.distanceM) / 1000, service.category).fare;
  const directFare = calculateFareForDistance(direct.distanceM / 1000, service.category).fare;
  const routeFee = Math.max(0, Math.round((viaStopFare - directFare) * 100) / 100);
  const now = new Date();
  await prisma.$transaction(async (tx) => {
    await (tx as any).rideStop.create({ data: { serviceRequestId: service.id, address: stop.destAddress, lat: stop.destLat, lng: stop.destLng, routeFee } });
    if (routeFee > 0) {
      await (tx as any).fareAdjustment.create({ data: {
        serviceRequestId: service.id, type: 'STOP', amount: routeFee,
        reason: 'Parada solicitada pelo passageiro', startedAt: now,
        metadata: { stop: { address: stop.destAddress, lat: stop.destLat, lng: stop.destLng }, directRoute: direct, routeViaStop: { toStop, toDestination } },
      } });
      await tx.serviceRequest.update({ where: { id: service.id }, data: { finalAmount: { increment: routeFee } } as any });
    }
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  const updated = await prisma.serviceRequest.findUnique({ where: { id: service.id }, include: { fareAdjustments: true, stops: true, offers: true, negotiations: true } as any });
  const payload = serializeRequest(updated as any);
  liveHub.sendToService(service.id, 'service:fare', { serviceId: service.id, finalAmount: payload.finalAmount, fareAdjustments: payload.fareAdjustments });
  liveHub.sendToUser(service.clientId, 'service:fare', { serviceId: service.id, finalAmount: payload.finalAmount, fareAdjustments: payload.fareAdjustments });
  await writeAuditLog({ actorId: req.auth!.userId, action: 'RIDE_STOP_REQUESTED', entityType: 'ServiceRequest', entityId: service.id, metadata: { address: stop.destAddress, routeFee }, ip: req.ip });
  res.status(201).json(payload);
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
  if (service.status !== 'IN_PROGRESS' || !service.destLat || !service.destLng) {
    res.status(409).json({ error: 'O destino só pode ser alterado durante a viagem' });
    return;
  }
  const location = service.provider?.locations;
  if (!location || Date.now() - location.updatedAt.getTime() > LOCATION_FRESHNESS_MS) {
    res.status(409).json({ error: 'A localização atual do motorista é necessária para recalcular a rota' });
    return;
  }
  const current = { originLat: location.lat, originLng: location.lng, category: service.category };
  const [previousQuote, nextQuote] = await Promise.all([
    quoteRide({ ...current, destLat: service.destLat, destLng: service.destLng }),
    quoteRide({ ...current, ...routeChange }),
  ]);
  const additional = Math.max(0, Math.round((nextQuote.baseFare - previousQuote.baseFare) * 100) / 100);
  const now = new Date();
  await prisma.$transaction(async (tx) => {
    await tx.serviceRequest.update({
      where: { id: service.id },
      data: {
        destAddress: routeChange.destAddress,
        destLat: routeChange.destLat,
        destLng: routeChange.destLng,
        ...(additional > 0 ? { finalAmount: { increment: additional } } : {}),
      } as any,
    });
    if (additional > 0) {
      await (tx as any).fareAdjustment.create({
        data: {
          serviceRequestId: service.id,
          type: 'ROUTE_CHANGE',
          amount: additional,
          reason: 'Mudança de destino solicitada pelo passageiro',
          createdAt: now,
          metadata: {
            previousDestination: { address: service.destAddress, lat: service.destLat, lng: service.destLng },
            requestedDestination: routeChange,
            previousRoute: previousQuote,
            newRoute: nextQuote,
          },
        },
      });
    }
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  const updated = await prisma.serviceRequest.findUnique({
    where: { id: service.id },
    include: { fareAdjustments: true, provider: { include: { user: true, services: true, locations: true } }, offers: true, negotiations: true } as any,
  });
  const payload = serializeRequest(updated as any);
  liveHub.sendToService(service.id, 'service:fare', { serviceId: service.id, finalAmount: payload.finalAmount, fareAdjustments: payload.fareAdjustments });
  liveHub.sendToUser(service.clientId, 'service:fare', { serviceId: service.id, finalAmount: payload.finalAmount, fareAdjustments: payload.fareAdjustments });
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'RIDE_ROUTE_CHANGED',
    entityType: 'ServiceRequest',
    entityId: service.id,
    metadata: { additional, previousDestination: service.destAddress, requestedDestination: routeChange.destAddress },
    ip: req.ip,
  });
  res.json(payload);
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

  if (data.status === 'IN_PROGRESS') {
    if (req.auth!.role !== 'PROVIDER' || !data.pin) {
      res.status(400).json({ error: 'Informe o PIN de embarque de 4 dígitos' });
      return;
    }
    if (svc.startPin !== data.pin) {
      res.status(400).json({ error: 'PIN de embarque inválido' });
      return;
    }
  }

  const providerLocation = svc.providerId
    ? await prisma.providerLocation.findUnique({ where: { providerId: svc.providerId } })
    : null;
  if (data.status === 'ARRIVED') {
    if (!providerLocation) {
      res.status(409).json({ error: 'Atualize sua localização antes de confirmar a chegada' });
      return;
    }
    if (Date.now() - providerLocation.updatedAt.getTime() > LOCATION_FRESHNESS_MS) {
      res.status(409).json({ error: 'A localização do motorista está desatualizada' });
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
  const fee = data.status === 'CANCELLED'
    ? cancellationFee({
        current: svc.status,
        actor: req.auth!.role,
        driverMovedAt: svc.driverMovedAt,
        driverAcceptedAt: svc.driverAcceptedAt,
        distanceKm: movedDistanceKm,
        fare: dec(svc.suggestedPrice),
      })
    : 0;
  const now = new Date();
  const waitingSeconds = data.status === 'IN_PROGRESS' && svc.waitingStartedAt
    ? Math.max(0, Math.floor((now.getTime() - svc.waitingStartedAt.getTime()) / 1000))
    : null;
  const chargeableWaitingSeconds = waitingSeconds == null
    ? null
    : Math.max(0, waitingSeconds - WAITING_FREE_MINUTES * 60);
  const waitingFee = chargeableWaitingSeconds == null
    ? null
    : Math.round((chargeableWaitingSeconds / 60) * WAITING_RATE_PER_MINUTE * 100) / 100;

  // Compensation paid to the assigned driver when the client cancels.
  // Per product decision: driver receives the full suggested price.
  const compensation = data.status === 'CANCELLED' && req.auth!.role === 'CLIENT' && svc.providerId != null
    ? driverCompensation({
        current: svc.status,
        actor: req.auth!.role,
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
        status: data.status,
        ...(data.status === 'ARRIVED'
          ? {
              arrivedAt: now,
              waitingStartedAt: now,
              waitingFreeUntil: new Date(now.getTime() + WAITING_FREE_MINUTES * 60_000),
            }
          : {}),
        ...(data.status === 'IN_PROGRESS'
          ? {
              pinVerifiedAt: now,
              waitingChargedAt: waitingFee != null && waitingFee > 0 ? now : null,
              waitingSeconds,
              waitingFee,
              ...(waitingFee != null && waitingFee > 0 ? { finalAmount: { increment: waitingFee } } : {}),
            }
          : {}),
        ...(data.status === 'CANCELLED'
          ? {
              cancelledBy: req.auth!.userId,
              cancellationReason: data.reason ?? 'Cancelamento solicitado',
              cancellationFee: compensation, // valor entregue ao motorista (compensação)
            }
          : {}),
      } as any,
    });
    if (result.count === 1 && data.status === 'IN_PROGRESS' && waitingFee != null && waitingFee > 0) {
      await (tx as any).fareAdjustment.create({
        data: {
          serviceRequestId: svc.id,
          type: 'WAITING',
          amount: waitingFee,
          reason: 'Tempo de espera após a franquia',
          startedAt: svc.waitingFreeUntil ?? svc.waitingStartedAt,
          endedAt: now,
          metadata: { waitingSeconds, freeMinutes: WAITING_FREE_MINUTES, ratePerMinute: WAITING_RATE_PER_MINUTE },
        },
      });
    }
    if (result.count === 1 && data.status === 'CANCELLED') {
      await tx.serviceOffer.updateMany({
        where: { serviceRequestId: svc.id, status: 'PENDING' },
        data: { status: 'DECLINED', respondedAt: now },
      });
    }
    return result;
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  if (updatedCount.count !== 1) {
    res.status(409).json({ error: 'A solicitação foi atualizada por outra operação' });
    return;
  }

  // Registrar pagamento do motorista (compensação da viagem cancelada).
  if (data.status === 'CANCELLED' && compensation > 0) {
    const paymentUpdate = await prisma.serviceRequest.updateMany({
      where: { id: svc.id, paymentStatus: 'PENDING' },
      data: {
        paymentStatus: 'PAID',
        paidAt: new Date(),
        paymentMethod: 'CANCELLATION',
      },
    });
    if (paymentUpdate.count === 1) {
      await writeAuditLog({
        actorId: req.auth!.userId,
        action: 'CANCELLATION_COMPENSATION_PAID',
        entityType: 'ServiceRequest',
        entityId: svc.id,
        metadata: { compensation, driverUserId: assignedProvider?.userId },
        ip: req.ip,
      });
    }
  }

  if (data.status === 'CANCELLED' && fee > 0 && req.auth!.role === 'CLIENT') {
    await prisma.user.update({
      where: { id: svc.clientId },
      data: { pendingCancellationFee: { increment: fee } },
    });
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
        ? new Date(now.getTime() + WAITING_FREE_MINUTES * 60_000).toISOString()
        : svc.waitingFreeUntil?.toISOString() ?? null,
      waitingSeconds,
      waitingFee,
    };
    liveHub.sendToService(svc.id, 'service:waiting', waiting);
    liveHub.sendToUser(svc.clientId, 'service:waiting', waiting);
  }

  // Push FCM de acordo com o status.
  const statusPush: Record<string, { title: string; body: string }> = {
    ARRIVED: { title: 'Seu motorista chegou!', body: 'O motorista ja esta no local de embarque.' },
    IN_PROGRESS: { title: 'Viagem iniciada!', body: 'Tenha uma excelente viagem.' },
    COMPLETED: { title: 'Viagem concluida!', body: 'Obrigado! Avalie seu motorista.' },
    CANCELLED: { title: 'Corrida cancelada', body: data.reason ?? 'A corrida foi cancelada.' },
  };
  const push = statusPush[data.status];
  if (push) {
    sendPushToUser(svc.clientId, {
      title: push.title,
      body: push.body,
      data: { serviceId: svc.id, status: data.status, type: 'RIDE_STATUS' },
    }).catch((err) => logger.warn('Falha push status p/ cliente:', err));
    // Motorista também precisa saber (ex.: cliente cancelou).
    if (assignedProvider?.userId && data.status === 'CANCELLED') {
      sendPushToUser(assignedProvider.userId, {
        title: 'Viagem cancelada — compensação creditada',
        body: `A viagem foi cancelada. Voce recebeu R$ ${compensation.toFixed(2)} como compensacao.`,
        data: { serviceId: svc.id, status: data.status, type: 'RIDE_CANCELLED_COMPENSATION', compensation: compensation.toString() },
      }).catch((err) => logger.warn('Falha push compensacao p/ motorista:', err));
    }
  }
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: `RIDE_STATUS_${data.status}`,
    entityType: 'ServiceRequest',
    entityId: svc.id,
    metadata: {
      from: svc.status,
      to: data.status,
      ...(data.status === 'CANCELLED'
        ? { reason: data.reason ?? 'Cancelamento solicitado', fee, compensation }
        : {}),
    },
    ip: req.ip,
  });

  const updated = await prisma.serviceRequest.findUnique({
    where: { id: svc.id },
    include: {
      offers: true,
      negotiations: true,
      fareAdjustments: true,
      provider: { include: { user: true, services: true, locations: true } },
    } as any,
  });
  res.json(serializeRequest(updated as any, req.auth!.role === 'CLIENT' && svc.clientId === req.auth!.userId));
}));

// Confirmacao de recebimento em dinheiro pelo motorista vinculado.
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
  if (svc.status !== 'COMPLETED') {
    res.status(409).json({ error: 'O pagamento só pode ser confirmado após a conclusão' });
    return;
  }
  if (svc.paymentMethod !== 'CASH') {
    res.status(409).json({ error: 'Esta corrida deve ser confirmada pelo Mercado Pago' });
    return;
  }

  const updated = await prisma.serviceRequest.updateMany({
    where: { id: svc.id, paymentStatus: 'PENDING' },
    data: { paymentMethod: parsed.data.method, paymentStatus: 'PAID', paidAt: new Date() },
  });
  if (updated.count === 1) {
    await writeAuditLog({
      actorId: req.auth!.userId,
      action: 'PAYMENT_CONFIRMED_CASH',
      entityType: 'ServiceRequest',
      entityId: svc.id,
      metadata: { method: parsed.data.method },
      ip: req.ip,
    });
  }

  const current = await prisma.serviceRequest.findUnique({
    where: { id: svc.id },
    include: { offers: true, negotiations: true },
  });
  liveHub.sendToService(svc.id, 'service:payment', { serviceId: svc.id, paymentStatus: 'PAID' });
  liveHub.sendToUser(svc.clientId, 'service:payment', { serviceId: svc.id, paymentStatus: 'PAID' });
  sendPushToUser(svc.clientId, {
    title: 'Pagamento confirmado',
    body: 'O pagamento da sua corrida foi confirmado.',
    data: { serviceId: svc.id, type: 'PAYMENT' },
  }).catch((err) => logger.warn('Falha push pagamento:', err));
  res.json(serializeRequest(current as any));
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
