import { Router } from 'express';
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
  parseBody,
} from '../lib/validation';
import { findNearbyProviders, haversineKm } from '../lib/geo';
import { liveHub } from '../lib/ws';
import { calculateFare } from '../lib/fare';
import { canTransitionServiceStatus, serviceStatusError } from '../lib/serviceStatus';
import { canChangeServiceStatus } from '../lib/servicePolicy';
import { cancellationFee, driverCompensation } from '../lib/cancellationPolicy';
import { writeAuditLog } from '../lib/audit';
import { sendPushToUser } from '../lib/fcm';
import logger from '../lib/logger';

const router = Router();
router.use(requireAuth, userRateLimit);
const OFFER_TTL_MS = 45_000;
const MAX_OFFER_ATTEMPTS = 3;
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

function serializeRequest(s: any): any {
  const provider = s.provider;
  const vehicleService = provider?.services?.find((service: any) =>
    service.category === 'carro' || service.category === 'moto',
  );
  return {
    ...s,
    waitingFee: dec(s.waitingFee),
    totalAmount: (dec(s.suggestedPrice) ?? 0) + (dec(s.waitingFee) ?? 0),
    assignedDriver: provider
      ? {
          id: provider.id,
          name: provider.user?.name ?? 'Motorista',
          vehicleType: provider.vehicleType ?? vehicleService?.category ?? s.category,
          vehicleModel: provider.vehicleModel,
          vehicleColor: provider.vehicleColor,
          vehiclePlate: provider.vehiclePlate,
          lat: provider.locations?.lat ?? null,
          lng: provider.locations?.lng ?? null,
        }
      : null,
    suggestedPrice: dec(s.suggestedPrice),
    offers: (s.offers ?? []).map((o: any) => serializeOffer(o)),
    negotiations: (s.negotiations ?? []).map((n: any) => serializeNegotiation(n)),
  };
}

async function dispatch(req: any): Promise<string[]> {
  const nearby = await findNearbyProviders(req.originLat, req.originLng, 50, req.category);
  const previousOffers = await prisma.serviceOffer.findMany({
    where: { serviceRequestId: req.id },
    select: { providerId: true },
  });
  const alreadyContacted = new Set(previousOffers.map((offer) => offer.providerId));
  const created: string[] = [];
  const calculatedPrice = req.destLat != null && req.destLng != null
    ? calculateFare(
      { lat: req.originLat, lng: req.originLng },
      { lat: req.destLat, lng: req.destLng },
      req.category,
  ).fare
    : 5.5;
  for (const p of nearby.filter((provider) => !alreadyContacted.has(provider.userId)).slice(0, 10)) {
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
        expiresAt: new Date(Date.now() + OFFER_TTL_MS),
      },
    });
    liveHub.sendToUser(p.userId, 'service:dispatch', { serviceId: req.id, offerId: offer.id });
    // Push é best-effort: awaited com catch para não derrubar o despacho,
    // mas SEM engolir o erro com .catch(()=>{}) silencioso.
    sendPushToUser(p.userId, {
      title: 'Nova corrida disponivel!',
      body: `Corrida de ${req.category} solicitada. Toque para ver detalhes.`,
      data: { serviceId: req.id, offerId: offer.id, type: 'DISPATCH' },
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
  const expired = await prisma.serviceOffer.findMany({
    where: { status: 'PENDING', expiresAt: { lte: new Date() } },
    select: { id: true, serviceRequestId: true, providerId: true, attempts: true },
    take: 200,
  });
  for (const offer of expired) {
    if (offer.attempts >= MAX_OFFER_ATTEMPTS) {
      await prisma.serviceOffer.updateMany({
        where: { id: offer.id, status: 'PENDING' },
        data: { status: 'DECLINED', respondedAt: new Date() },
      });
      await writeAuditLog({
        action: 'OFFER_EXPIRED',
        entityType: 'ServiceOffer',
        entityId: offer.id,
        metadata: { serviceRequestId: offer.serviceRequestId, attempts: offer.attempts },
      });
      const pendingOffers = await prisma.serviceOffer.count({
        where: { serviceRequestId: offer.serviceRequestId, status: 'PENDING' },
      });
      if (pendingOffers === 0) {
        const reopened = await prisma.serviceRequest.updateMany({
          where: { id: offer.serviceRequestId, status: 'OFFERED' },
          data: { status: 'PENDING' },
        });
        if (reopened.count === 1) {
          const request = await prisma.serviceRequest.findUnique({
            where: { id: offer.serviceRequestId },
          });
          if (request) await dispatch(request);
        }
      }
      continue;
    }
    const renewed = await prisma.serviceOffer.updateMany({
      where: { id: offer.id, status: 'PENDING' },
      data: {
        attempts: { increment: 1 },
        expiresAt: new Date(Date.now() + OFFER_TTL_MS),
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
  const quotedFare = data.suggestedPrice ?? calculateFare(
    { lat: data.originLat, lng: data.originLng },
    { lat: data.destLat ?? data.originLat, lng: data.destLng ?? data.originLng },
    data.category,
  ).fare;
  const totalSuggestedPrice = quotedFare + pendingCancellationFee;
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
        status: 'PENDING',
      },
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
      metadata: { pendingCancellationFee, quotedFare, totalSuggestedPrice },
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
    metadata: { category: service.category },
    ip: req.ip,
  });

  const full = await prisma.serviceRequest.findUnique({
    where: { id: service.id },
    include: { offers: true, negotiations: true },
  });
  res.status(201).json(serializeRequest(full as any));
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
          user: { select: { id: true, name: true, phone: true } },
          services: { where: { active: true }, select: { category: true } },
          locations: true,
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
  res.json(serializeRequest(svc as any));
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

// Cliente aceita oferta
router.post('/offers/:offerId/accept', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const offer = await prisma.serviceOffer.findUnique({
    where: { id: req.params.offerId },
    include: { serviceRequest: true },
  });
  if (!offer) { res.status(404).json({ error: 'Oferta não encontrada' }); return; }
  if (offer.serviceRequest.clientId !== req.auth!.userId) {
    res.status(403).json({ error: 'Apenas o solicitante pode aceitar' });
    return;
  }
  if (offer.status !== 'PENDING' || (offer.expiresAt && offer.expiresAt <= new Date())) {
    res.status(409).json({ error: 'Oferta não está pendente ou expirou' });
    return;
  }

  const provider = await prisma.provider.findUnique({
    where: { userId: offer.providerId },
  });
  if (!provider) { res.status(400).json({ error: 'Prestador não encontrado' }); return; }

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
      data: { status: 'ACCEPTED', providerId: provider.id, acceptedOfferId: offer.id },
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

  liveHub.sendToService(offer.serviceRequestId, 'service:accepted', { offerId: offer.id, providerId: offer.providerId });
  liveHub.sendToUser(offer.providerId, 'service:accepted', { serviceId: offer.serviceRequestId, offerId: offer.id });
  // LINHA NOVA: motorista não recebia push quando o cliente aceita a oferta.
  // Antes: só WS (morto com app fechado). Agora: push best-effort.
  sendPushToUser(offer.providerId, {
    title: 'Oferta aceita!',
    body: 'O cliente aceitou sua oferta. Prepare-se para a corrida.',
    data: { serviceId: offer.serviceRequestId, offerId: offer.id, type: 'OFFER_ACCEPTED' },
  }).catch((err) => logger.warn('Falha push oferta aceita:', err));
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'RIDE_ACCEPTED_BY_CLIENT',
    entityType: 'ServiceRequest',
    entityId: offer.serviceRequestId,
    metadata: { offerId: offer.id, providerId: offer.providerId },
    ip: req.ip,
  });
  res.json({ message: 'Oferta aceita', serviceId: offer.serviceRequestId });
}));

// Cliente recusa oferta
router.post('/offers/:offerId/decline', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const offer = await prisma.serviceOffer.findUnique({
    where: { id: req.params.offerId },
    include: { serviceRequest: true },
  });
  if (!offer) { res.status(404).json({ error: 'Oferta não encontrada' }); return; }
  if (offer.serviceRequest.clientId !== req.auth!.userId) {
    res.status(403).json({ error: 'Apenas o solicitante pode recusar' });
    return;
  }
  await prisma.serviceOffer.update({
    where: { id: offer.id },
    data: { status: 'DECLINED', respondedAt: new Date() },
  });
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

  const updatedCount = await prisma.serviceRequest.updateMany({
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
            waitingChargedAt: waitingFee != null && waitingFee > 0 ? now : null,
            waitingSeconds,
            waitingFee,
          }
        : {}),
      ...(data.status === 'CANCELLED'
        ? {
            cancelledBy: req.auth!.userId,
            cancellationReason: data.reason ?? 'Cancelamento solicitado',
            cancellationFee: compensation, // valor entregue ao motorista (compensação)
          }
        : {}),
    },
  });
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
      provider: { include: { user: true, services: true, locations: true } },
    },
  });
  res.json(serializeRequest(updated as any));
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
