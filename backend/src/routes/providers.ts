import { Router } from 'express';
import { z } from 'zod';
import { prisma } from '../lib/prisma';
import { requireAuth, requireRole, signToken } from '../lib/auth';
import { userRateLimit } from '../lib/rateLimit';
import { asyncHandler } from '../lib/asyncHandler';
import { parseBody, becomeProviderSchema, providerProfileSchema, providerServicesSchema, locationSchema, availabilitySchema } from '../lib/validation';
import { liveHub } from '../lib/ws';
import { h3CellFor, haversineKm } from '../lib/geo';
import { FARE_CONFIG } from '../lib/fare';
import { writeAuditLog } from '../lib/audit';
import { sendPushToUser } from '../lib/fcm';
import logger from '../lib/logger';
import {
  createProviderWithConnectAccount,
} from '../lib/providerOnboarding';
import { stripeAccountTransfersEnabled } from '../lib/stripeConnectAccount';

const router = Router();
router.use(requireAuth, userRateLimit);

function omitConnectSecrets<T extends {
  stripeConnectProfileEncrypted: string | null;
  stripeConnectTermsAcceptedAt: Date | null;
  stripeConnectLastErrorCode: string | null;
  stripeConnectLastErrorType: string | null;
  stripeConnectLastErrorParam: string | null;
  stripeConnectLastErrorStatus: number | null;
  stripeConnectLastErrorRequestId: string | null;
  stripeConnectLastErrorMessage: string | null;
  stripeConnectLastErrorAt: Date | null;
}>(provider: T): Omit<T,
  | 'stripeConnectProfileEncrypted'
  | 'stripeConnectTermsAcceptedAt'
  | 'stripeConnectLastErrorCode'
  | 'stripeConnectLastErrorType'
  | 'stripeConnectLastErrorParam'
  | 'stripeConnectLastErrorStatus'
  | 'stripeConnectLastErrorRequestId'
  | 'stripeConnectLastErrorMessage'
  | 'stripeConnectLastErrorAt'
> {
  const {
    stripeConnectProfileEncrypted: _encryptedProfile,
    stripeConnectTermsAcceptedAt: _termsAcceptedAt,
    stripeConnectLastErrorCode: _errorCode,
    stripeConnectLastErrorType: _errorType,
    stripeConnectLastErrorParam: _errorParam,
    stripeConnectLastErrorStatus: _errorStatus,
    stripeConnectLastErrorRequestId: _errorRequestId,
    stripeConnectLastErrorMessage: _errorMessage,
    stripeConnectLastErrorAt: _errorAt,
    ...safeProvider
  } = provider;
  void _encryptedProfile;
  void _termsAcceptedAt;
  void _errorCode;
  void _errorType;
  void _errorParam;
  void _errorStatus;
  void _errorRequestId;
  void _errorMessage;
  void _errorAt;
  return safeProvider;
}

router.get('/me', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findUnique({
    where: { userId: req.auth!.userId },
    include: { services: { where: { active: true } }, locations: true, user: { select: { avatarUrl: true } } },
  });
  if (!provider) { res.status(404).json({ error: 'Prestador não encontrado' }); return; }
  const { user, ...providerData } = provider;
  res.json({ ...omitConnectSecrets(providerData), avatarUrl: user.avatarUrl ?? null });
}));

// Histórico próprio: inclui ofertas aceitas para usar o preço combinado.
router.get('/history', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const before = typeof req.query.before === 'string' ? new Date(req.query.before) : undefined;
  if (before && !Number.isFinite(before.getTime())) {
    res.status(400).json({ error: 'Data inválida' }); return;
  }
  const rides = await prisma.serviceRequest.findMany({
    where: { provider: { userId: req.auth!.userId }, ...(before ? { createdAt: { lt: before } } : {}) },
    include: { offers: { where: { status: 'ACCEPTED', providerId: req.auth!.userId } } },
    orderBy: [{ createdAt: 'desc' }, { id: 'desc' }], take: 50,
  });
  res.json(rides.map(({ offers, ...ride }) => ({
    ...ride, suggestedPrice: dec(ride.suggestedPrice),
    agreedPrice: dec(offers.find(o => o.id === ride.acceptedOfferId)?.price ?? ride.suggestedPrice),
  })));
}));

router.get('/earnings', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const dayStart = typeof req.query.dayStart === 'string'
    ? new Date(req.query.dayStart)
    : null;
  if (dayStart && !Number.isFinite(dayStart.getTime())) {
    res.status(400).json({ error: 'Data inicial inválida' });
    return;
  }
  const offers = await prisma.serviceOffer.findMany({
    where: { providerId: req.auth!.userId, status: 'ACCEPTED',
      serviceRequest: { provider: { userId: req.auth!.userId }, status: 'COMPLETED' } },
    select: { id: true, price: true, serviceRequest: { select: { acceptedOfferId: true, paymentStatus: true, updatedAt: true, finalAmount: true } } },
  });
  let paidCents = 0;
  let pendingCents = 0;
  let completedTrips = 0;
  let todayNetCents = 0;
  for (const offer of offers) {
    if (offer.serviceRequest.acceptedOfferId !== offer.id) continue;
    completedTrips++;
    const fare = dec(offer.serviceRequest.finalAmount) ?? dec(offer.price) ?? 0;
    const cents = Math.round(fare * 100);
    if (dayStart && offer.serviceRequest.updatedAt >= dayStart) {
      todayNetCents += Math.round(fare * (1 - FARE_CONFIG.platformFeeRate) * 100);
    }
    if (offer.serviceRequest.paymentStatus === 'PAID') paidCents += cents;
    else pendingCents += cents;
  }
  res.json({ received: paidCents / 100, pending: pendingCents / 100, completedTrips, todayNet: todayNetCents / 100, method: 'CASH' });
}));

router.put('/me', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const parsed = parseBody(providerProfileSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados invalidos' }); return; }
  const provider = await prisma.provider.findUnique({ where: { userId: req.auth!.userId } });
  if (!provider) { res.status(404).json({ error: 'Prestador nao encontrado' }); return; }
  const updated = await prisma.$transaction(async (tx) => {
    const updatedProvider = await tx.provider.update({ where: { id: provider.id }, data: parsed.data! });
    if (parsed.data!.vehicleType) {
      const category = parsed.data!.vehicleType;
      await tx.providerService.updateMany({
        where: { providerId: provider.id, category: { in: ['carro', 'moto'] } }, data: { active: false },
      });
      const existing = await tx.providerService.findFirst({ where: { providerId: provider.id, category } });
      if (existing) await tx.providerService.update({ where: { id: existing.id }, data: { active: true } });
      else await tx.providerService.create({ data: {
        providerId: provider.id, category, title: category === 'moto' ? 'Viagem de moto' : 'Viagem de carro', active: true,
      } });
    }
    return updatedProvider;
  });
  await writeAuditLog({ actorId: req.auth!.userId, action: 'PROVIDER_PROFILE_UPDATED', entityType: 'Provider', entityId: provider.id, ip: req.ip });
  res.json(omitConnectSecrets(updated));
}));

// Foto do motorista (avatar). Guardada em User.avatarUrl como data URL
// (data:image/...;base64,...) para dispensar bucket público/serving de S3.
const avatarDataUrlSchema = z.object({ avatarUrl: z.string().max(800_000) });
const AVATAR_DATA_URL = /^data:(image\/(?:jpeg|png|webp));base64,([A-Za-z0-9+/]+={0,2})$/;
const AVATAR_MAX_BYTES = 512 * 1024;

function isRealImageBytes(mime: string, bytes: Buffer): boolean {
  if (mime === 'image/jpeg') {
    return bytes.length > 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
  }
  if (mime === 'image/png') {
    return bytes.length > 8 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47;
  }
  return bytes.length > 12 && bytes.toString('ascii', 0, 4) === 'RIFF' && bytes.toString('ascii', 8, 12) === 'WEBP';
}

router.put('/me/avatar', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const parsed = parseBody(avatarDataUrlSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados invalidos' }); return; }
  const raw = parsed.data.avatarUrl.trim();

  let avatarUrl: string | null = null;
  if (raw !== '') {
    const match = AVATAR_DATA_URL.exec(raw);
    if (!match) { res.status(400).json({ error: 'Envie uma imagem JPEG, PNG ou WebP em base64' }); return; }
    const bytes = Buffer.from(match[2], 'base64');
    if (bytes.length === 0 || bytes.length > AVATAR_MAX_BYTES) {
      res.status(400).json({ error: 'A imagem deve ter no maximo 512KB' });
      return;
    }
    if (!isRealImageBytes(match[1], bytes)) { res.status(400).json({ error: 'Arquivo de imagem invalido' }); return; }
    avatarUrl = raw;
  }

  await prisma.user.update({ where: { id: req.auth!.userId }, data: { avatarUrl } });
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: avatarUrl ? 'PROVIDER_AVATAR_UPDATED' : 'PROVIDER_AVATAR_REMOVED',
    entityType: 'User',
    entityId: req.auth!.userId,
    ip: req.ip,
  });
  res.json({ avatarUrl });
}));

// Tornar-se prestador
router.post('/become', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findUnique({ where: { userId: req.auth!.userId } });
  if (provider) { res.status(409).json({ error: 'Usuario ja e prestador' }); return; }

  const parsed = parseBody(becomeProviderSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const { data } = parsed;
  const user = await prisma.user.findUnique({
    where: { id: req.auth!.userId },
    select: { name: true, email: true, phone: true },
  });
  if (!user) { res.status(404).json({ error: 'Usuario nao encontrado' }); return; }

  let result;
  try {
    result = await createProviderWithConnectAccount({
      userId: req.auth!.userId,
      name: user.name,
      email: user.email,
      phone: user.phone,
      bio: data.bio,
      serviceAreaRadiusKm: data.serviceAreaRadiusKm ?? 20,
      connectProfile: {
        ...data.connectProfile,
        address: {
          ...data.connectProfile.address,
          complement: data.connectProfile.address.complement ?? '',
        },
      },
      ip: req.ip ?? '',
      userAgent: req.get('user-agent'),
    });
  } catch (error) {
    logger.error('Provider profile creation failed', {
      userId: req.auth!.userId,
      error: error instanceof Error ? error.message : 'Unknown error',
    });
    throw error;
  }
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: result.stripeConnected
      ? 'PROVIDER_PROFILE_CREATED'
      : 'PROVIDER_PROFILE_CREATED_STRIPE_PENDING',
    entityType: 'Provider',
    entityId: result.provider.id,
    metadata: {
      serviceAreaRadiusKm: result.provider.serviceAreaRadiusKm,
      stripeConnected: result.stripeConnected,
    },
    ip: req.ip,
  });
  res.status(result.stripeConnected ? 201 : 202).json({
    id: result.provider.id,
    userId: result.provider.userId,
    serviceAreaRadiusKm: result.provider.serviceAreaRadiusKm,
    status: result.stripeConnected ? 'stripe_account_created' : 'stripe_pending',
    stripeAccountCreated: result.stripeConnected,
    onboardingError: result.stripeConnected
      ? null
      : {
          message: result.provider.stripeConnectLastErrorMessage,
        },
    token: signToken(req.auth!.userId, 'PROVIDER', req.auth!.sessionVersion),
    role: 'PROVIDER',
  });
}));

// Listar serviços do prestador (CRUD de ofertas de serviço)
router.get('/services', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findUnique({
    where: { userId: req.auth!.userId },
    include: { services: true },
  });
  if (!provider) { res.status(404).json({ error: 'Prestador nao encontrado' }); return; }
  res.json(provider.services);
}));

// Adicionar um serviço/area oferecida
router.post('/services', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findUnique({ where: { userId: req.auth!.userId } });
  if (!provider) { res.status(404).json({ error: 'Prestador nao encontrado' }); return; }

  const parsed = parseBody(providerServicesSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const { data } = parsed;

  const svc = await prisma.providerService.create({
    data: {
      providerId: provider.id,
      title: data.title,
      category: data.category,
      priceHint: data.priceHint ?? null,
      active: true,
    },
  });
  res.status(201).json(svc);
}));

// Atualizar disponibilidade
router.patch('/availability', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findUnique({ where: { userId: req.auth!.userId } });
  if (!provider) { res.status(404).json({ error: 'Prestador nao encontrado' }); return; }

  const parsed = parseBody(availabilitySchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const { data } = parsed;

  // Disponibilidade só é livre entre viagens. Com uma corrida em andamento
  // (aceita, a caminho, aguardando ou em viagem) o prestador não pode ficar
  // online nem offline: o cliente contaria com um motorista que sumiu do radar
  // ou que sumiria no meio do trajeto.
  const activeTrip = await prisma.serviceRequest.findFirst({
    where: {
      status: { in: ['ACCEPTED', 'MISSED_PICKUP', 'ARRIVED', 'IN_PROGRESS'] },
      OR: [
        // `ServiceRequest.providerId` guarda o id do prestador.
        { providerId: provider.id },
        // `ServiceOffer.providerId` guarda o id do usuário; cobre a janela
        // entre o aceite da oferta e a consolidação da corrida.
        { offers: { some: { providerId: req.auth!.userId, status: 'ACCEPTED' } } },
      ],
    },
    select: { id: true, status: true },
  });
  if (activeTrip) {
    res.status(409).json({
      error: 'Você está em viagem. Finalize o atendimento antes de mudar sua disponibilidade.',
    });
    return;
  }

  if (data.available && !provider.active) {
    await prisma.provider.updateMany({
      where: { id: provider.id, active: false },
      data: { available: false },
    });
    res.status(403).json({ error: 'Perfil de prestador inativo' });
    return;
  }

  if (data.available) {
    const verification = await prisma.verificationCase.findUnique({
      where: { userId: req.auth!.userId },
      select: { status: true },
    });
    if (verification?.status !== 'APPROVED') {
      await prisma.provider.updateMany({
        where: { id: provider.id, available: true },
        data: { available: false },
      });
      res.status(403).json({ error: 'Verificação de identidade precisa estar aprovada' });
      return;
    }

    if (
      !provider.stripeAccountId ||
      !(await stripeAccountTransfersEnabled(provider.stripeAccountId))
    ) {
      await prisma.provider.updateMany({
        where: { id: provider.id, available: true },
        data: { available: false },
      });
      res.status(403).json({
        error: 'A Stripe ainda não liberou as transferências. Conclua as pendências na tela de recebimentos.',
        code: 'stripe_transfers_pending',
      });
      return;
    }
  }

  const updated = await prisma.provider.updateMany({
    where: { id: provider.id, ...(data.available ? { active: true } : {}) },
    data: { available: data.available },
  });
  if (updated.count !== 1) {
    if (data.available) {
      await prisma.provider.updateMany({
        where: { id: provider.id, active: false },
        data: { available: false },
      });
      res.status(403).json({ error: 'Perfil de prestador inativo' });
      return;
    }
    res.status(404).json({ error: 'Prestador não encontrado' });
    return;
  }
  res.json({ id: provider.id, available: data.available });
}));

// Atualizar localização (tracking em tempo real)
router.post('/location', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findUnique({ where: { userId: req.auth!.userId } });
  if (!provider) { res.status(404).json({ error: 'Prestador nao encontrado' }); return; }

  const parsed = parseBody(locationSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const { data } = parsed;

  // A VPS database created before the current Prisma migration may not have
  // the unique constraint on providerId. Avoid ON CONFLICT/upsert here so
  // location updates keep working during that migration window.
  const locationData = {
    lat: data.lat,
    lng: data.lng,
    h3Cell: h3CellFor({ lat: data.lat, lng: data.lng }),
    heading: data.heading ?? null,
    speedKmh: data.speedKmh ?? null,
  };
  const existingLocation = await prisma.providerLocation.findFirst({
    where: { providerId: provider.id },
    orderBy: { updatedAt: 'desc' },
  });
  const loc = existingLocation
    ? await prisma.providerLocation.update({ where: { id: existingLocation.id }, data: locationData })
    : await prisma.providerLocation.create({ data: { providerId: provider.id, ...locationData } });

  // Notifica via WebSocket sobre a nova localização
  const trips = await prisma.serviceRequest.findMany({
      where: { providerId: provider.id, status: { in: ['ACCEPTED', 'MISSED_PICKUP', 'ARRIVED', 'IN_PROGRESS'] } },
    select: { id: true, clientId: true, status: true },
  });
  for (const trip of trips) {
    // Registra a partida apenas depois de 50 m do ponto em que o motorista aceitou.
    // Esse marco é a base para uma cobrança de cancelamento justa e auditável.
    const activeRide = await prisma.serviceRequest.findUnique({
      where: { id: trip.id },
      select: {
        clientId: true, originLat: true, originLng: true,
        driverStartLat: true, driverStartLng: true, driverMovedAt: true,
        passenger500mNotifiedAt: true, driverArrivalNotifiedAt: true,
      },
    });
    if (activeRide != null && activeRide.driverMovedAt == null &&
        activeRide.driverStartLat != null && activeRide.driverStartLng != null &&
        haversineKm(
          { lat: activeRide.driverStartLat, lng: activeRide.driverStartLng },
          { lat: data.lat, lng: data.lng },
        ) >= 0.05) {
      await prisma.serviceRequest.update({
        where: { id: trip.id }, data: { driverMovedAt: new Date() },
      });
    }
    if (activeRide) {
      await prisma.serviceRequest.update({
        where: { id: trip.id },
        data: { lastProviderLocationAt: new Date() },
      });
      const distanceToPassengerKm = haversineKm(
        { lat: data.lat, lng: data.lng },
        { lat: activeRide.originLat, lng: activeRide.originLng },
      );
      if (distanceToPassengerKm <= 0.5 && activeRide.passenger500mNotifiedAt == null) {
        const marked = await prisma.serviceRequest.updateMany({
          where: { id: trip.id, passenger500mNotifiedAt: null },
          data: { passenger500mNotifiedAt: new Date() },
        });
        if (marked.count === 1) {
          sendPushToUser(activeRide.clientId, {
            title: 'Motorista a menos de 500 m',
            body: 'Prepare-se: seu motorista está chegando.',
            data: { serviceId: trip.id, type: 'DRIVER_NEARBY' },
          }).catch((error) => logger.warn('Falha push motorista a 500m:', error));
        }
      }
      if (distanceToPassengerKm <= 0.08 && activeRide.driverArrivalNotifiedAt == null) {
        const marked = await prisma.serviceRequest.updateMany({
          where: { id: trip.id, driverArrivalNotifiedAt: null },
          data: { driverArrivalNotifiedAt: new Date() },
        });
        if (marked.count === 1) {
          // Proximidade apenas avisa o passageiro que o motorista está por perto.
          // A chegada so vale depois que o motorista confirma em /services/:id/status,
          // que valida raio, auditoria e evento. Promover o estado aqui esconderia a
          // chegada do log de auditoria e tornaria a acao do motorista um no-op.
          sendPushToUser(activeRide.clientId, {
            title: 'Motorista próximo ao embarque',
            body: 'Seu motorista está chegando ao ponto de embarque.',
            data: { serviceId: trip.id, type: 'DRIVER_NEARBY_PICKUP' },
          }).catch((error) => logger.warn('Falha push motorista proximo:', error));
        }
      }
    }
    const payload = {
      serviceId: trip.id,
      providerId: provider.id,
      lat: data.lat,
      lng: data.lng,
      speedKmh: data.speedKmh ?? null,
      updatedAt: loc.updatedAt.toISOString(),
    };

    // Mantém o histórico do serviço consistente com o que o passageiro acompanha
    // em tempo real. O mapa do cliente usa a última posição da corrida, não apenas
    // o providerLocation global, então a simulação e o GPS real precisam gravar
    // também nesta tabela de trajetos.
    const latestProviderRideLocation = await prisma.rideLocation.findFirst({
      where: {
        serviceRequestId: trip.id,
        userId: req.auth!.userId,
        role: 'PROVIDER',
      },
      orderBy: { capturedAt: 'desc' },
    });
    if (latestProviderRideLocation) {
      await prisma.rideLocation.update({
        where: { id: latestProviderRideLocation.id },
        data: {
          lat: data.lat,
          lng: data.lng,
          capturedAt: loc.updatedAt,
        },
      });
    } else {
      await prisma.rideLocation.create({
        data: {
          id: crypto.randomUUID(),
          serviceRequestId: trip.id,
          userId: req.auth!.userId,
          role: 'PROVIDER',
          lat: data.lat,
          lng: data.lng,
          capturedAt: loc.updatedAt,
        },
      });
    }

    liveHub.sendToService(trip.id, 'location:update', payload);
    liveHub.sendToUser(trip.clientId, 'location:update', payload);
  }

  res.status(201).json({ lat: loc.lat, lng: loc.lng, updatedAt: loc.updatedAt });
}));

// Listar serviços ativos para o prestador verificar
function dec(v: unknown): number | null {
  if (v == null) return null;
  if (typeof v === 'number') return v;
  if (typeof v === 'string') return Number(v);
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

router.get('/active-requests', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findUnique({ where: { userId: req.auth!.userId } });
  if (!provider) { res.status(404).json({ error: 'Prestador nao encontrado' }); return; }

  const offers = await prisma.serviceOffer.findMany({
    // ServiceOffer.providerId guarda o id do usuario prestador.
    where: {
      providerId: req.auth!.userId,
      OR: [
        { status: 'PENDING', serviceRequest: { status: { in: ['PENDING', 'OFFERED'] } },
          OR: [{ expiresAt: null }, { expiresAt: { gt: new Date() } }] },
        { status: 'ACCEPTED', serviceRequest: { providerId: provider.id,
          OR: [{ status: { in: ['ACCEPTED', 'MISSED_PICKUP', 'ARRIVED', 'IN_PROGRESS'] } },
            { status: 'COMPLETED', paymentStatus: 'PENDING' }] } },
      ],
    },
    include: {
      serviceRequest: {
        include: {
          client: { select: { name: true, avatarUrl: true } },
          reviews: {
            where: { reviewerId: req.auth!.userId },
            select: { id: true },
          },
        },
      },
    },
    orderBy: { createdAt: 'desc' },
    take: 50,
  });
  res.json(offers.map(o => {
    const { reviews, ...service } = o.serviceRequest;
    return {
      offerId: o.id,
      service: {
        ...service,
        hasProviderReview: reviews.length > 0,
        startPin: undefined,
        suggestedPrice: dec(o.serviceRequest.suggestedPrice),
      },
      price: dec(o.price),
      message: o.message,
      status: o.status,
    };
  }));
}));

export default router;
