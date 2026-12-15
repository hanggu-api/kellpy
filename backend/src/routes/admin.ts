import { Router } from 'express';
import { prisma } from '../lib/prisma';
import { requireAuth, requireRole } from '../lib/auth';
import { userRateLimit } from '../lib/rateLimit';
import { asyncHandler } from '../lib/asyncHandler';
import { writeAuditLog } from '../lib/audit';
import { createVerificationAssetDownloadUrl, verifyVerificationAsset } from '../lib/verificationStorage';
import { Prisma, PaymentStatus } from '@prisma/client';
import {
  Role,
  ServiceStatus,
  VerificationAssetType,
  VerificationStatus,
} from '../lib/legacyEnums';
import { decodePolylineCoordinates, distanceBetweenCoordinatesMeters, secondsBetween } from '../lib/rideTelemetry';
import { z } from 'zod';
import { getStripeConnectAccountStatus } from '../lib/stripeConnectAccount';
import logger from '../lib/logger';

const router = Router();
router.use(requireAuth, requireRole('ADMIN'), userRateLimit);

/** Converte query params em inteiros validados, com limites. */
function intParam(value: unknown, fallback: number, min: number, max: number): number {
  const parsed = parseInt(String(value ?? ''), 10);
  if (Number.isNaN(parsed)) return fallback;
  return Math.min(max, Math.max(min, parsed));
}

function parsePage(req: { query: Record<string, unknown> }): { page: number; take: number; skip: number } | null {
  const page = parseInt(String(req.query.page ?? '1'), 10);
  const take = parseInt(String(req.query.take ?? '50'), 10);
  if (Number.isNaN(page) || page < 1) return null;
  if (Number.isNaN(take) || take < 1 || take > 100) return null;
  return { page, take, skip: (page - 1) * take };
}

// ── Verificação ──────────────────────────────────────────────────────────────

router.get('/verification/cases', asyncHandler(async (req, res) => {
  const status = typeof req.query.status === 'string' ? req.query.status : undefined;
  const reviewableStatuses = [VerificationStatus.PENDING, VerificationStatus.IN_REVIEW];
  const statusFilter = status === 'REVIEWABLE'
    ? reviewableStatuses
    : status && Object.values(VerificationStatus).includes(status as VerificationStatus)
      ? [status as VerificationStatus]
      : null;
  if (status && !statusFilter) {
    res.status(400).json({ error: 'Status de verificação inválido' });
    return;
  }
  const where: Prisma.VerificationCaseWhereInput = {
    user: { role: Role.PROVIDER },
    ...(statusFilter
      ? {
          OR: [
            { status: { in: statusFilter } },
            { user: { provider: { is: { vehicleVerificationStatus: { in: statusFilter } } } } },
          ],
        }
      : {}),
  };
  const cases = await prisma.verificationCase.findMany({
    where,
    orderBy: { createdAt: 'desc' },
    take: 100,
    include: {
      user: {
        select: {
          name: true,
          email: true,
          phone: true,
          role: true,
          provider: {
            select: {
              id: true,
              vehicleType: true,
              vehicleBrand: true,
              vehicleModel: true,
              vehicleColor: true,
              vehicleYear: true,
              vehiclePlate: true,
              vehicleVerificationStatus: true,
              vehicleVerificationRejectionReason: true,
              vehicleVerificationReviewedAt: true,
            },
          },
        },
      },
      assets: { select: { type: true, contentType: true, sizeBytes: true, createdAt: true } },
    },
  });
  res.json(cases);
}));

router.get('/verification/cases/:id/assets/:type/url', asyncHandler(async (req, res) => {
  const type = Object.values(VerificationAssetType).find((assetType) => assetType === req.params.type);
  if (!type) { res.status(400).json({ error: 'Tipo de arquivo inválido' }); return; }
  const asset = await prisma.verificationAsset.findUnique({
    where: { caseId_type: { caseId: req.params.id, type } },
    select: { s3Key: true, contentType: true, sizeBytes: true },
  });
  if (!asset) { res.status(404).json({ error: 'Arquivo de verificação não encontrado' }); return; }

  try {
    if (!(await verifyVerificationAsset(asset))) {
      res.status(404).json({ error: 'Arquivo ainda não está disponível no armazenamento' });
      return;
    }
    const url = await createVerificationAssetDownloadUrl({
      s3Key: asset.s3Key,
      contentType: asset.contentType,
    });
    res.json({ url, expiresIn: 60 });
  } catch {
    res.status(503).json({ error: 'Não foi possível acessar o armazenamento de verificação' });
  }
}));

router.post('/verification/cases/:id/approve', asyncHandler(async (req, res) => {
  const scope = req.body?.scope;
  if (scope !== 'identity' && scope !== 'vehicle') {
    res.status(400).json({ error: 'Informe se a aprovação é de identidade ou veículo' });
    return;
  }
  const verification = await prisma.verificationCase.findUnique({
    where: { id: req.params.id },
    include: {
      assets: true,
      user: { select: { provider: { select: { id: true, vehicleVerificationStatus: true } } } },
    },
  });
  if (!verification) { res.status(404).json({ error: 'Caso de verificacao nao encontrado' }); return; }
  const provider = verification.user.provider;
  if (!provider) { res.status(409).json({ error: 'O caso não pertence a um prestador' }); return; }
  const statusToReview = scope === 'identity' ? verification.status : provider.vehicleVerificationStatus;
  if (
    statusToReview !== VerificationStatus.IN_REVIEW &&
    statusToReview !== VerificationStatus.PENDING
  ) {
    res.status(409).json({ error: 'Envie os documentos para análise antes de aprovar' });
    return;
  }
  const requiredTypes = scope === 'identity'
    ? [VerificationAssetType.ID_FRONT, VerificationAssetType.ID_BACK]
    : [VerificationAssetType.VEHICLE_PHOTO, VerificationAssetType.VEHICLE_VIDEO];
  const assets = requiredTypes.map((type) => verification.assets.find((asset) => asset.type === type));
  if (assets.some((asset) => !asset)) {
    res.status(409).json({ error: 'Faltam arquivos obrigatórios para esta aprovação' });
    return;
  }
  try {
    const availableAssets = await Promise.all(assets.map((asset) => verifyVerificationAsset(asset!)));
    if (availableAssets.some((available) => !available)) {
      res.status(409).json({ error: 'Um ou mais arquivos não estão disponíveis no armazenamento privado' });
      return;
    }
  } catch {
    logger.error('Private verification assets could not be checked for approval', {
      caseId: verification.id,
      scope,
    });
    res.status(503).json({ error: 'Não foi possível validar os arquivos no armazenamento privado' });
    return;
  }
  const reviewedAt = new Date();
  if (scope === 'identity') {
    const updated = await prisma.verificationCase.update({
        where: { id: verification.id },
        data: { status: VerificationStatus.APPROVED, reviewedAt, rejectionReason: null },
      })
    await writeAuditLog({
      actorId: req.auth!.userId,
      action: 'VERIFICATION_IDENTITY_APPROVED',
      entityType: 'VerificationCase',
      entityId: verification.id,
      metadata: { scope },
      ip: req.ip,
    });
    res.json({ id: verification.id, scope, status: updated.status, reviewedAt: updated.reviewedAt });
    return;
  }
  const updated = await prisma.provider.update({
    where: { id: provider.id },
    data: {
      vehicleVerificationStatus: VerificationStatus.APPROVED,
      vehicleVerificationReviewedAt: reviewedAt,
      vehicleVerificationRejectionReason: null,
    },
  });
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'VERIFICATION_VEHICLE_APPROVED',
    entityType: 'Provider',
    entityId: provider.id,
    metadata: { scope },
    ip: req.ip,
  });
  res.json({ id: provider.id, scope, status: updated.vehicleVerificationStatus, reviewedAt: updated.vehicleVerificationReviewedAt });
}));

router.post('/verification/cases/:id/reject', asyncHandler(async (req, res) => {
  const scope = req.body?.scope;
  if (scope !== 'identity' && scope !== 'vehicle') {
    res.status(400).json({ error: 'Informe se a recusa é de identidade ou veículo' });
    return;
  }
  const reason = typeof req.body?.reason === 'string' ? req.body.reason.trim() : '';
  if (reason.length < 3) { res.status(400).json({ error: 'Motivo da rejeicao e obrigatorio' }); return; }
  const verification = await prisma.verificationCase.findUnique({
    where: { id: req.params.id },
    include: {
      assets: true,
      user: { select: { provider: { select: { id: true, vehicleVerificationStatus: true } } } },
    },
  });
  if (!verification) { res.status(404).json({ error: 'Caso de verificacao nao encontrado' }); return; }
  const provider = verification.user.provider;
  if (!provider) { res.status(409).json({ error: 'O caso não pertence a um prestador' }); return; }
  const statusToReview = scope === 'identity' ? verification.status : provider.vehicleVerificationStatus;
  if (
    statusToReview !== VerificationStatus.IN_REVIEW &&
    statusToReview !== VerificationStatus.PENDING
  ) {
    res.status(409).json({ error: 'Envie os documentos para análise antes de recusar' });
    return;
  }
  const requiredTypes = scope === 'identity'
    ? [VerificationAssetType.ID_FRONT, VerificationAssetType.ID_BACK]
    : [VerificationAssetType.VEHICLE_PHOTO, VerificationAssetType.VEHICLE_VIDEO];
  if (requiredTypes.some((type) => !verification.assets.some((asset) => asset.type === type))) {
    res.status(409).json({ error: 'Faltam arquivos obrigatórios para revisar esta documentação' });
    return;
  }
  const reviewedAt = new Date();
  if (scope === 'identity') {
    const updated = await prisma.$transaction(async (tx) => {
      const result = await tx.verificationCase.update({
        where: { id: verification.id },
        data: { status: VerificationStatus.REJECTED, reviewedAt, rejectionReason: reason },
      });
      await tx.provider.update({
        where: { id: provider.id },
        data: { available: false },
      });
      return result;
    });
    await writeAuditLog({
      actorId: req.auth!.userId,
      action: 'VERIFICATION_IDENTITY_REJECTED',
      entityType: 'VerificationCase',
      entityId: verification.id,
      metadata: { scope, reason },
      ip: req.ip,
    });
    res.json({ id: verification.id, scope, status: updated.status, reviewedAt: updated.reviewedAt });
    return;
  }
  const updated = await prisma.provider.update({
    where: { id: provider.id },
    data: {
      available: false,
      vehicleVerificationStatus: VerificationStatus.REJECTED,
      vehicleVerificationReviewedAt: reviewedAt,
      vehicleVerificationRejectionReason: reason,
    },
  });
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'VERIFICATION_VEHICLE_REJECTED',
    entityType: 'Provider',
    entityId: provider.id,
    metadata: { scope, reason },
    ip: req.ip,
  });
  res.json({ id: provider.id, scope, status: updated.vehicleVerificationStatus, reviewedAt: updated.vehicleVerificationReviewedAt });
}));

// ── Dashboard ────────────────────────────────────────────────────────────────

router.get('/dashboard', asyncHandler(async (_req, res) => {
  const counts = await Promise.all([
    prisma.user.count(),
    prisma.provider.count(),
    prisma.serviceRequest.count(),
    prisma.serviceRequest.count({ where: { status: { in: ['ACCEPTED', 'ARRIVED', 'IN_PROGRESS'] } } }),
    prisma.serviceRequest.count({ where: { status: 'COMPLETED' } }),
  ]);

  const recent = await prisma.serviceRequest.findMany({
    orderBy: { createdAt: 'desc' },
    take: 15,
    include: {
      client: { select: { name: true } },
      provider: { include: { user: { select: { name: true } } } },
    },
  });

  res.json({
    users: counts[0],
    providers: counts[1],
    services: counts[2],
    inProgress: counts[3],
    completed: counts[4],
    recent: recent.map((s: any) => ({
      id: s.id,
      title: s.title,
      status: s.status,
      client: s.client.name,
      provider: s.provider && s.provider.user ? s.provider.user.name : null,
      createdAt: s.createdAt,
    })),
  });
}));

// ── Métricas da operação ──────────────────────────────────────────────────────

/**
 * Indicadores de negócio para a janela pedida: volume, receita, taxa de
 * conclusão, cancelamento e avaliação média. `days` é limitado a 1–90 para
 * nunca varrer a tabela inteira sem necessidade.
 */
router.get('/metrics', asyncHandler(async (req, res) => {
  const days = intParam(req.query.days, 30, 1, 90);
  const since = new Date();
  since.setHours(0, 0, 0, 0);
  since.setDate(since.getDate() - (days - 1));

  const [byStatus, revenue, cancelled, rating, activeTrips, dailyRaw] = await Promise.all([
    prisma.serviceRequest.groupBy({
      by: ['status'],
      where: { createdAt: { gte: since } },
      _count: { _all: true },
    }),
    prisma.serviceRequest.aggregate({
      where: { createdAt: { gte: since }, status: 'COMPLETED' },
      _sum: { finalAmount: true },
      _count: { _all: true },
    }),
    prisma.serviceRequest.count({ where: { createdAt: { gte: since }, status: 'CANCELLED' } }),
    prisma.review.aggregate({
      where: { createdAt: { gte: since } },
      _avg: { rating: true },
      _count: { _all: true },
    }),
    prisma.serviceRequest.count({
      where: { status: { in: ['PENDING', 'OFFERED', 'ACCEPTED', 'ARRIVED', 'IN_PROGRESS'] } },
    }),
    prisma.serviceRequest.findMany({
      where: { createdAt: { gte: since } },
      select: { createdAt: true, status: true },
    }),
  ]);

  const statusCounts = Object.fromEntries(byStatus.map((s) => [s.status, s._count._all])) as Record<string, number>;
  const total = Object.values(statusCounts).reduce((sum, n) => sum + n, 0);
  const completed = statusCounts.COMPLETED ?? 0;

  // Série diária com dias zerados: o gráfico precisa de uma entrada por dia,
  // mesmo nos dias sem viagem, para não distorcer a escala de tempo.
  const buckets = new Map<string, number>();
  for (let i = 0; i < days; i++) {
    const d = new Date(since);
    d.setDate(since.getDate() + i);
    buckets.set(d.toISOString().slice(0, 10), 0);
  }
  for (const row of dailyRaw) {
    const key = new Date(row.createdAt).toISOString().slice(0, 10);
    if (buckets.has(key)) buckets.set(key, (buckets.get(key) ?? 0) + 1);
  }

  res.json({
    days,
    since: since.toISOString(),
    total,
    completed,
    cancelled,
    active: activeTrips,
    revenue: revenue._sum.finalAmount ? Number(revenue._sum.finalAmount) : 0,
    ticket: completed > 0 && revenue._sum.finalAmount
      ? Number(revenue._sum.finalAmount) / completed
      : 0,
    completionRate: total > 0 ? completed / total : 0,
    cancellationRate: total > 0 ? cancelled / total : 0,
    ratingAvg: rating._avg.rating != null ? Number(rating._avg.rating) : null,
    ratingCount: rating._count._all,
    byStatus: statusCounts,
    daily: [...buckets.entries()].map(([date, count]) => ({ date, count })),
  });
}));

router.get('/ride-operations', asyncHandler(async (req, res) => {
  const days = intParam(req.query.days, 30, 1, 90);
  const since = new Date();
  since.setHours(0, 0, 0, 0);
  since.setDate(since.getDate() - (days - 1));

  const [activeByStatus, incidentsToReview, failedPayments, completedUnpaid, recentRides] = await Promise.all([
    prisma.serviceRequest.groupBy({
      by: ['status'],
      where: { status: { in: ['PAYMENT_AUTHORIZING', 'PENDING', 'OFFERED', 'ACCEPTED', 'MISSED_PICKUP', 'ARRIVED', 'IN_PROGRESS'] } },
      _count: { _all: true },
    }),
    prisma.rideIncident.count({ where: { status: 'NEEDS_REVIEW' } }),
    prisma.serviceRequest.count({
      where: { createdAt: { gte: since }, paymentStatus: 'FAILED' },
    }),
    prisma.serviceRequest.count({
      where: { createdAt: { gte: since }, status: 'COMPLETED', paymentStatus: 'PENDING' },
    }),
    prisma.serviceRequest.findMany({
      where: { createdAt: { gte: since } },
      orderBy: { createdAt: 'desc' },
      take: 1000,
      select: {
        id: true,
        createdAt: true,
        driverAcceptedAt: true,
        driverMovedAt: true,
        arrivedAt: true,
        pinVerifiedAt: true,
        paidAt: true,
      },
    }),
  ]);

  const serviceIds = recentRides.map((ride) => ride.id);
  const completedEvents = serviceIds.length > 0
    ? await prisma.auditLog.findMany({
        where: {
          entityType: 'ServiceRequest',
          entityId: { in: serviceIds },
          action: 'RIDE_STATUS_COMPLETED',
        },
        select: { entityId: true, createdAt: true },
      })
    : [];
  const completedAtByService = new Map(
    completedEvents.flatMap((event) => event.entityId ? [[event.entityId, event.createdAt] as const] : []),
  );
  const valuesFor = (select: (service: typeof recentRides[number]) => number | null) =>
    recentRides.map(select).filter((value): value is number => value != null);
  const elapsed = (start: Date | null, end: Date | null): number | null => secondsBetween(start, end);
  const averages = {
    requestToAcceptance: valuesFor((ride) => elapsed(ride.createdAt, ride.driverAcceptedAt)),
    driverDepartureToPickup: valuesFor((ride) => elapsed(ride.driverMovedAt, ride.arrivedAt)),
    pickupWait: valuesFor((ride) => elapsed(ride.arrivedAt, ride.pinVerifiedAt)),
    tripDuration: valuesFor((ride) => elapsed(ride.pinVerifiedAt, completedAtByService.get(ride.id) ?? null)),
    dropoffToPayment: valuesFor((ride) => elapsed(completedAtByService.get(ride.id) ?? null, ride.paidAt)),
  };
  const average = (values: number[]) => ({
    seconds: values.length > 0
      ? Math.round(values.reduce((sum, value) => sum + value, 0) / values.length)
      : null,
    sampleSize: values.length,
  });

  res.json({
    days,
    since: since.toISOString(),
    activeByStatus: Object.fromEntries(activeByStatus.map((entry) => [entry.status, entry._count._all])),
    incidentsToReview,
    failedPayments,
    completedUnpaid,
    averages: {
      requestToAcceptance: average(averages.requestToAcceptance),
      driverDepartureToPickup: average(averages.driverDepartureToPickup),
      pickupWait: average(averages.pickupWait),
      tripDuration: average(averages.tripDuration),
      dropoffToPayment: average(averages.dropoffToPayment),
    },
  });
}));

router.get('/ride-operations/incidents', asyncHandler(async (req, res) => {
  const take = intParam(req.query.take, 50, 1, 100);
  const where = { type: 'ROUTE_DEVIATION', status: 'NEEDS_REVIEW' };
  const [incidents, total] = await Promise.all([
    prisma.rideIncident.findMany({
      where,
      orderBy: { startedAt: 'asc' },
      take,
      select: {
        id: true,
        type: true,
        status: true,
        startedAt: true,
        detectedAt: true,
        maxDistanceM: true,
        serviceRequest: {
          select: {
            id: true,
            title: true,
            status: true,
            originAddress: true,
            destAddress: true,
            client: { select: { name: true } },
            provider: { select: { user: { select: { name: true } } } },
          },
        },
      },
    }),
    prisma.rideIncident.count({ where }),
  ]);
  res.json({ data: incidents, total });
}));

// ── Usuários (com paginação) ─────────────────────────────────────────────────

router.get('/users', asyncHandler(async (req, res) => {
  const paging = parsePage(req);
  if (!paging) { res.status(400).json({ error: 'Parâmetros de paginação inválidos (page >= 1, take entre 1 e 100)' }); return; }
  const { page, take, skip } = paging;

  const role = typeof req.query.role === 'string' && req.query.role ? req.query.role : undefined;
  const q = typeof req.query.q === 'string' ? req.query.q.trim() : '';
  const active = req.query.active === 'true' ? true : req.query.active === 'false' ? false : undefined;

  const where: Prisma.UserWhereInput = {
    ...(role === 'CLIENT' || role === 'PROVIDER' || role === 'ADMIN' ? { role: role as Role } : {}),
    ...(active !== undefined ? { active } : {}),
    ...(q
      ? {
        OR: [
          { name: { contains: q, mode: 'insensitive' } },
          { email: { contains: q, mode: 'insensitive' } },
          { phone: { contains: q, mode: 'insensitive' } },
        ],
      }
      : {}),
  };

  const [usersList, total] = await Promise.all([
    prisma.user.findMany({
      where,
      orderBy: { createdAt: 'desc' },
      skip,
      take,
      select: {
        id: true,
        name: true,
        email: true,
        phone: true,
        role: true,
        active: true,
        createdAt: true,
        provider: { select: { available: true, ratingAvg: true } },
      },
    }),
    prisma.user.count({ where }),
  ]);
  res.json({ data: usersList, pagination: { page, take, total, hasMore: skip + take < total } });
}));

/** Edita os dados de um usuário (nome, e-mail, telefone, papel). */
router.patch('/users/:id', asyncHandler(async (req, res) => {
  const body = req.body ?? {};
  const data: Prisma.UserUpdateInput = {};

  if (body.name !== undefined) {
    const name = String(body.name).trim();
    if (name.length < 2) { res.status(400).json({ error: 'Nome deve ter ao menos 2 caracteres' }); return; }
    data.name = name;
  }
  if (body.email !== undefined) {
    const email = String(body.email ?? '').trim().toLowerCase();
    if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      res.status(400).json({ error: 'E-mail inválido' }); return;
    }
    data.email = email || null;
  }
  if (body.phone !== undefined) {
    const phone = String(body.phone ?? '').replace(/\s+/g, '');
    if (phone && !/^\+?\d{8,15}$/.test(phone)) {
      res.status(400).json({ error: 'Telefone inválido. Use de 8 a 15 dígitos.' }); return;
    }
    data.phone = phone || null;
  }
  if (body.role !== undefined) {
    if (!['CLIENT', 'PROVIDER', 'ADMIN'].includes(String(body.role))) {
      res.status(400).json({ error: 'Papel inválido' }); return;
    }
    if (String(body.role) !== 'ADMIN' && req.params.id === req.auth!.userId) {
      res.status(400).json({ error: 'Você não pode rebaixar o próprio acesso de administrador' }); return;
    }
    data.role = body.role as Role;
  }
  if (Object.keys(data).length === 0) {
    res.status(400).json({ error: 'Nenhum campo editável foi enviado' }); return;
  }

  const target = await prisma.user.findUnique({ where: { id: req.params.id } });
  if (!target) { res.status(404).json({ error: 'Usuário não encontrado' }); return; }

  // E-mail e telefone são únicos: um conflito aqui é erro do admin, não 500.
  const nextEmail = data.email as string | null | undefined;
  const nextPhone = data.phone as string | null | undefined;
  if (nextEmail || nextPhone) {
    const clash = await prisma.user.findFirst({
      where: {
        id: { not: target.id },
        OR: [
          ...(nextEmail ? [{ email: nextEmail }] : []),
          ...(nextPhone ? [{ phone: nextPhone }] : []),
        ],
      },
      select: { email: true, phone: true },
    });
    if (clash) {
      res.status(409).json({ error: 'E-mail ou telefone já usado por outro usuário' }); return;
    }
  }

  const user = await prisma.user.update({ where: { id: target.id }, data });
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'USER_UPDATED',
    entityType: 'User',
    entityId: user.id,
    metadata: { before: { name: target.name, email: target.email, phone: target.phone, role: target.role }, after: data },
    ip: req.ip,
  });
  res.json({
    id: user.id, name: user.name, email: user.email, phone: user.phone,
    role: user.role, active: user.active, createdAt: user.createdAt,
  });
}));

router.patch('/users/:id/status', asyncHandler(async (req, res) => {
  const active = req.body.active;
  if (typeof active !== 'boolean') { res.status(400).json({ error: 'Campo active e obrigatorio' }); return; }
  // Suspender a própria conta deixaria o painel sem nenhum administrador capaz de desfazer.
  if (!active && req.params.id === req.auth!.userId) {
    res.status(400).json({ error: 'Você não pode suspender a própria conta' }); return;
  }
  const user = await prisma.user.update({
    where: { id: req.params.id },
    // Suspender invalida as sessões abertas: o app do usuário passa a receber 401
    // já na próxima requisição, sem esperar o token expirar.
    data: active ? { active } : { active, sessionVersion: { increment: 1 } },
  });
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: active ? 'USER_ACTIVATED' : 'USER_DEACTIVATED',
    entityType: 'User',
    entityId: user.id,
    metadata: { active },
    ip: req.ip,
  });
  res.json({ id: user.id, active: user.active });
}));

// ── Prestadores (com paginação) ──────────────────────────────────────────────

router.get('/providers', asyncHandler(async (req, res) => {
  const paging = parsePage(req);
  if (!paging) { res.status(400).json({ error: 'Parâmetros de paginação inválidos (page >= 1, take entre 1 e 100)' }); return; }
  const { page, take, skip } = paging;

  const q = typeof req.query.q === 'string' ? req.query.q.trim() : '';
  const available = req.query.available === 'true' ? true : req.query.available === 'false' ? false : undefined;

  const where: Prisma.ProviderWhereInput = {
    ...(available !== undefined ? { available } : {}),
    ...(q
      ? {
        user: {
          OR: [
            { name: { contains: q, mode: 'insensitive' } },
            { email: { contains: q, mode: 'insensitive' } },
            { phone: { contains: q, mode: 'insensitive' } },
          ],
        },
      }
      : {}),
  };

  const [providers, total] = await Promise.all([
    prisma.provider.findMany({
      where,
      orderBy: { createdAt: 'desc' },
      skip,
      take,
      include: {
        user: { select: { id: true, name: true, email: true, phone: true, active: true } },
        _count: {
          select: { requests: true, reviews: true, demoPayouts: true },
        },
      },
    }),
    prisma.provider.count({ where }),
  ]);
  res.json({
    data: providers.map(({
      stripeConnectProfileEncrypted: _encryptedProfile,
      stripeConnectTermsAcceptedAt: _termsAcceptedAt,
      stripeConnectLastErrorCode: _errorCode,
      stripeConnectLastErrorType: _errorType,
      stripeConnectLastErrorParam: _errorParam,
      stripeConnectLastErrorStatus: _errorStatus,
      stripeConnectLastErrorRequestId: _errorRequestId,
      stripeConnectLastErrorMessage: _errorMessage,
      stripeConnectLastErrorAt: _errorAt,
      ...provider
    }) => provider),
    pagination: { page, take, total, hasMore: skip + take < total },
  });
}));

router.get('/providers/:id/connect-status', asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findUnique({
    where: { id: req.params.id },
    select: {
      id: true,
      stripeAccountId: true,
      stripeConnectLastErrorCode: true,
      stripeConnectLastErrorType: true,
      stripeConnectLastErrorParam: true,
      stripeConnectLastErrorStatus: true,
      stripeConnectLastErrorRequestId: true,
      stripeConnectLastErrorMessage: true,
      stripeConnectLastErrorAt: true,
    },
  });
  if (!provider) {
    res.status(404).json({ error: 'Prestador não encontrado' });
    return;
  }

  const stripeStatus = provider.stripeAccountId
    ? await getStripeConnectAccountStatus(provider.stripeAccountId)
    : null;
  res.json({
    stripeStatus: stripeStatus ?? {
      connected: false,
      detailsSubmitted: false,
      transfersEnabled: false,
      payoutsEnabled: false,
      requirementsDue: [],
      requirementsPastDue: [],
      requirementsPendingVerification: [],
      requirementsEventuallyDue: [],
      requirementErrors: [],
      disabledReason: null,
    },
    stripeAccountId: provider.stripeAccountId,
    lastError: provider.stripeConnectLastErrorCode
      ? {
          code: provider.stripeConnectLastErrorCode,
          type: provider.stripeConnectLastErrorType,
          param: provider.stripeConnectLastErrorParam,
          status: provider.stripeConnectLastErrorStatus,
          requestId: provider.stripeConnectLastErrorRequestId,
          message: provider.stripeConnectLastErrorMessage,
          occurredAt: provider.stripeConnectLastErrorAt,
        }
      : null,
  });
}));

router.get('/providers/:id/demo-payouts', asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findUnique({
    where: { id: req.params.id },
    select: { id: true },
  });
  if (!provider) {
    res.status(404).json({ error: 'Prestador não encontrado' });
    return;
  }

  const payouts = await prisma.demoPayout.findMany({
    where: { providerId: provider.id },
    orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
    take: 100,
    select: {
      id: true,
      amountCents: true,
      currency: true,
      createdAt: true,
    },
  });
  res.json({
    data: payouts.map((payout) => ({
      ...payout,
      simulated: true,
      label: 'Repasse simulado — sem movimentação financeira',
    })),
  });
}));

/** Suspende ou reativa um prestador, derrubando as sessões ativas dele. */
router.patch('/providers/:id/status', asyncHandler(async (req, res) => {
  const active = req.body.active;
  if (typeof active !== 'boolean') { res.status(400).json({ error: 'Campo active e obrigatório' }); return; }

  const provider = await prisma.provider.findUnique({ where: { id: req.params.id } });
  if (!provider) { res.status(404).json({ error: 'Prestador não encontrado' }); return; }

  // Uma transação mantém usuário e prestador coerentes: não existe prestador ativo
  // com a conta bloqueada, nem o contrário.
  const [updated] = await prisma.$transaction([
    prisma.provider.update({ where: { id: provider.id }, data: { active } }),
    prisma.user.update({
      where: { id: provider.userId },
      data: active ? { active: true } : { active: false, sessionVersion: { increment: 1 } },
    }),
  ]);
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: active ? 'PROVIDER_ACTIVATED' : 'PROVIDER_SUSPENDED',
    entityType: 'Provider',
    entityId: updated.id,
    metadata: { active, userId: provider.userId },
    ip: req.ip,
  });
  res.json({ id: updated.id, active: updated.active, userId: provider.userId });
}));

/** Suspende ou reativa um prestador, derrubando as sessões ativas dele. */
router.patch('/providers/:id/status', asyncHandler(async (req, res) => {
  const active = req.body.active;
  if (typeof active !== 'boolean') { res.status(400).json({ error: 'Campo active e obrigatório' }); return; }

  const provider = await prisma.provider.findUnique({ where: { id: req.params.id } });
  if (!provider) { res.status(404).json({ error: 'Prestador não encontrado' }); return; }

  // Uma transação mantém usuário e prestador coerentes: não existe prestador ativo
  // com a conta bloqueada, nem o contrário.
  const [updated] = await prisma.$transaction([
    prisma.provider.update({ where: { id: provider.id }, data: { active } }),
    prisma.user.update({
      where: { id: provider.userId },
      data: active ? { active: true } : { active: false, sessionVersion: { increment: 1 } },
    }),
  ]);
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: active ? 'PROVIDER_ACTIVATED' : 'PROVIDER_SUSPENDED',
    entityType: 'Provider',
    entityId: updated.id,
    metadata: { active, userId: provider.userId },
    ip: req.ip,
  });
  res.json({ id: updated.id, active: updated.active, userId: provider.userId });
}));

// ── Serviços (com paginação) ─────────────────────────────────────────────────

router.get('/services', asyncHandler(async (req, res) => {
  const paging = parsePage(req);
  if (!paging) { res.status(400).json({ error: 'Parâmetros de paginação inválidos (page >= 1, take entre 1 e 100)' }); return; }
  const { page, take, skip } = paging;

  const q = typeof req.query.q === 'string' ? req.query.q.trim() : '';
  const rawStatus = typeof req.query.status === 'string' ? req.query.status : '';
  const status = Object.values(ServiceStatus).includes(rawStatus as ServiceStatus)
    ? (rawStatus as ServiceStatus)
    : undefined;
  const paymentStatus = Object.values(PaymentStatus).includes(req.query.paymentStatus as PaymentStatus)
    ? (req.query.paymentStatus as PaymentStatus)
    : undefined;

  const where: Prisma.ServiceRequestWhereInput = {
    ...(status ? { status } : {}),
    ...(paymentStatus ? { paymentStatus } : {}),
    ...(q
      ? {
        OR: [
          { title: { contains: q, mode: 'insensitive' } },
          { originAddress: { contains: q, mode: 'insensitive' } },
          { destAddress: { contains: q, mode: 'insensitive' } },
          { client: { name: { contains: q, mode: 'insensitive' } } },
          { provider: { user: { name: { contains: q, mode: 'insensitive' } } } },
        ],
      }
      : {}),
  };

  const [services, total] = await Promise.all([
    prisma.serviceRequest.findMany({
      where,
      orderBy: { createdAt: 'desc' },
      skip,
      take,
      include: {
        client: { select: { id: true, name: true, phone: true } },
        provider: { include: { user: { select: { id: true, name: true, phone: true } } } },
      },
    }),
    prisma.serviceRequest.count({ where }),
  ]);
  res.json({
    data: services.map(({ startPin: _startPin, ...service }) => service),
    pagination: { page, take, total, hasMore: skip + take < total },
  });
}));

/** Detalhe completo de uma viagem, para o admin acompanhar e intervir. */
router.get('/services/:id', asyncHandler(async (req, res) => {
  const service = await prisma.serviceRequest.findUnique({
    where: { id: req.params.id },
    include: {
      client: { select: { id: true, name: true, phone: true, email: true, active: true } },
      provider: {
        include: { user: { select: { id: true, name: true, phone: true, active: true } } },
      },
      reviews: true,
      offers: {
        orderBy: { createdAt: 'asc' },
        take: 100,
        include: { provider: { select: { id: true, name: true } } },
      },
      stops: { orderBy: { requestedAt: 'asc' } },
      fareAdjustments: { orderBy: { createdAt: 'asc' } },
      paymentTransactions: {
        orderBy: { createdAt: 'asc' },
        select: {
          id: true,
          method: true,
          status: true,
          amount: true,
          idempotencyKey: true,
          externalId: true,
          createdAt: true,
          updatedAt: true,
        },
      },
      incidents: { orderBy: { createdAt: 'asc' } },
      rideLocations: {
        where: { role: 'PROVIDER' },
        orderBy: { capturedAt: 'asc' },
        take: 2000,
        select: { id: true, lat: true, lng: true, capturedAt: true },
      },
    },
  });
  if (!service) { res.status(404).json({ error: 'Viagem não encontrada' }); return; }

  const events = await prisma.auditLog.findMany({
    where: { entityType: 'ServiceRequest', entityId: service.id },
    orderBy: { createdAt: 'asc' },
    take: 500,
    select: { id: true, actorId: true, action: true, metadata: true, createdAt: true },
  });
  const actorIds = [...new Set(events.map((event) => event.actorId).filter((id): id is string => id != null))];
  const actors = actorIds.length > 0
    ? await prisma.user.findMany({
        where: { id: { in: actorIds } },
        select: { id: true, name: true, role: true },
      })
    : [];
  const actorById = new Map(actors.map((actor) => [actor.id, actor]));
  const completedEvent = events.find((event) => event.action === 'RIDE_STATUS_COMPLETED');
  const completedAt = completedEvent?.createdAt ?? null;
  const pinAttempts = events.filter((event) => event.action === 'RIDE_PIN_ATTEMPT');
  const plannedRoute = service.plannedRoutePolyline
    ? decodePolylineCoordinates(service.plannedRoutePolyline)
    : null;
  const routePoints = service.rideLocations;
  const tripPoints = service.pinVerifiedAt && completedAt
    ? routePoints.filter((point) => point.capturedAt >= service.pinVerifiedAt! && point.capturedAt <= completedAt)
    : service.pinVerifiedAt
      ? routePoints.filter((point) => point.capturedAt >= service.pinVerifiedAt!)
      : [];
  const actualDistanceM = tripPoints.length >= 2
    ? tripPoints.slice(1).reduce(
        (distance, point, index) => distance + distanceBetweenCoordinatesMeters(
          { lat: tripPoints[index]!.lat, lng: tripPoints[index]!.lng },
          { lat: point.lat, lng: point.lng },
        ),
        0,
      )
    : null;
  const tripDurationSeconds = secondsBetween(service.pinVerifiedAt, completedAt);
  const nextRide = service.providerId && completedAt
    ? await prisma.serviceRequest.findFirst({
        where: {
          providerId: service.providerId,
          driverMovedAt: { gt: completedAt },
          status: { in: ['ACCEPTED', 'MISSED_PICKUP', 'ARRIVED', 'IN_PROGRESS', 'COMPLETED'] },
        },
        orderBy: { driverMovedAt: 'asc' },
        select: { driverMovedAt: true },
      })
    : null;
  const safeService = { ...service };
  Reflect.deleteProperty(safeService, 'startPin');
  Reflect.deleteProperty(safeService, 'plannedRoutePolyline');

  res.json({
    ...safeService,
    tripLocations: tripPoints,
    plannedRoute,
    events: events.map((event) => ({
      ...event,
      actor: event.actorId ? actorById.get(event.actorId) ?? null : null,
    })),
    calculated: {
      secondsFromRequestToAcceptance: secondsBetween(service.createdAt, service.driverAcceptedAt),
      secondsFromDriverDepartureToPickup: secondsBetween(service.driverMovedAt, service.arrivedAt),
      secondsFromArrivalToBoarding: secondsBetween(service.arrivedAt, service.pinVerifiedAt),
      tripDurationSeconds,
      secondsFromDropoffToPayment: secondsBetween(completedAt, service.paidAt),
      secondsFromDropoffToNextMovement: secondsBetween(completedAt, nextRide?.driverMovedAt),
      actualDistanceM: actualDistanceM == null ? null : Math.round(actualDistanceM),
      plannedDistanceM: service.routeDistanceM,
      distanceOverPlanRatio: actualDistanceM != null && service.routeDistanceM
        ? Math.round(actualDistanceM / service.routeDistanceM * 100) / 100
        : null,
      averageTripSpeedKmh: actualDistanceM != null && tripDurationSeconds
        ? Math.round(actualDistanceM / tripDurationSeconds * 3.6 * 10) / 10
        : null,
      pinAttempts: pinAttempts.length > 0
        ? {
            total: pinAttempts.length,
            incorrect: pinAttempts.filter((event) =>
              typeof event.metadata === 'object' &&
              event.metadata !== null &&
              'valid' in event.metadata &&
              event.metadata.valid === false,
            ).length,
          }
        : null,
      routeDeviationMonitoringAvailable: plannedRoute != null && service.stops.length === 0,
      providerLocationSamples: routePoints.length,
    },
  });
}));

router.delete('/services/:id', asyncHandler(async (req, res) => {
  const deleted = await prisma.$transaction(async (tx) => {
    const service = await tx.serviceRequest.findUnique({
      where: { id: req.params.id },
      select: { id: true, clientId: true, providerId: true },
    });
    if (!service) return false;

    const offers = await tx.serviceOffer.findMany({
      where: { serviceRequestId: service.id },
      select: { id: true },
    });
    const result = await tx.serviceRequest.deleteMany({ where: { id: service.id } });
    if (result.count !== 1) return false;

    await tx.notification.deleteMany({ where: { serviceId: service.id } });
    await tx.auditLog.deleteMany({
      where: {
        OR: [
          { entityType: 'ServiceRequest', entityId: service.id },
          { entityType: 'ServiceOffer', entityId: { in: offers.map(({ id }) => id) } },
        ],
      },
    });
    await tx.user.update({
      where: { id: service.clientId },
      data: { pendingCancellationFee: 0, pendingCardFareBalance: 0 },
    });

    if (service.providerId) {
      const ratings = await tx.review.aggregate({
        where: { providerId: service.providerId },
        _avg: { rating: true },
        _count: { _all: true },
      });
      await tx.provider.update({
        where: { id: service.providerId },
        data: {
          ratingAvg: Math.round((ratings._avg.rating ?? 0) * 10) / 10,
          ratingCount: ratings._count._all,
        },
      });
    }

    return true;
  });

  if (!deleted) {
    res.status(404).json({ error: 'Viagem não encontrada' });
    return;
  }
  res.json({ deleted: true });
}));

router.patch('/services/:id/incidents/:incidentId', asyncHandler(async (req, res) => {
  const status = req.body?.status;
  const note = typeof req.body?.note === 'string' ? req.body.note.trim() : '';
  if (!['CONFIRMED', 'DISMISSED'].includes(status) || note.length < 3 || note.length > 500) {
    res.status(400).json({ error: 'Informe se o alerta foi confirmado ou descartado e o motivo (3 a 500 caracteres).' });
    return;
  }
  const incident = await prisma.rideIncident.findFirst({
    where: {
      id: req.params.incidentId,
      serviceRequestId: req.params.id,
      type: 'ROUTE_DEVIATION',
      status: 'NEEDS_REVIEW',
    },
  });
  if (!incident) { res.status(404).json({ error: 'Alerta não encontrado ou já revisado' }); return; }
  const updated = await prisma.rideIncident.updateMany({
    where: { id: incident.id, status: 'NEEDS_REVIEW', reviewedAt: null },
    data: {
      status,
      reviewedAt: new Date(),
      reviewedById: req.auth!.userId,
      reviewNote: note,
    },
  });
  if (updated.count !== 1) {
    res.status(409).json({ error: 'Este alerta já foi revisado por outro operador' });
    return;
  }
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'RIDE_INCIDENT_REVIEWED',
    entityType: 'ServiceRequest',
    entityId: req.params.id,
    metadata: { incidentId: incident.id, status, note },
    ip: req.ip,
  });
  res.json({ ...incident, status, reviewedAt: new Date(), reviewedById: req.auth!.userId, reviewNote: note });
}));

/** Campos que o admin pode corrigir numa viagem. */
router.patch('/services/:id', asyncHandler(async (req, res) => {
  const body = req.body ?? {};
  const service = await prisma.serviceRequest.findUnique({ where: { id: req.params.id } });
  if (!service) { res.status(404).json({ error: 'Viagem não encontrada' }); return; }

  const data: Prisma.ServiceRequestUpdateInput = {};

  if (body.status !== undefined) {
    if (!Object.values(ServiceStatus).includes(body.status)) {
      res.status(400).json({ error: 'Status inválido' }); return;
    }
    const next = body.status as ServiceStatus;
    if (next === 'COMPLETED' && service.status !== 'IN_PROGRESS') {
      res.status(400).json({ error: 'Só é possível concluir uma viagem em andamento' }); return;
    }
    if (next === 'CANCELLED') {
      if (service.status === 'COMPLETED') {
        res.status(400).json({ error: 'Uma viagem concluída não pode ser cancelada' }); return;
      }
      const reason = typeof body.cancellationReason === 'string' ? body.cancellationReason.trim() : '';
      if (reason.length < 3) { res.status(400).json({ error: 'Informe o motivo do cancelamento' }); return; }
      data.status = 'CANCELLED';
      data.cancelledBy = req.auth!.userId;
      data.cancellationReason = reason;
    } else {
      data.status = next;
    }
  }

  if (body.finalAmount !== undefined) {
    const amount = Number(body.finalAmount);
    if (Number.isNaN(amount) || amount < 0 || amount > 1_000_000) {
      res.status(400).json({ error: 'Valor final inválido' }); return;
    }
    data.finalAmount = new Prisma.Decimal(amount.toFixed(2));
  }

  if (body.title !== undefined) {
    const title = String(body.title).trim();
    if (title.length < 2) { res.status(400).json({ error: 'Título inválido' }); return; }
    data.title = title;
  }

  if (Object.keys(data).length === 0) {
    res.status(400).json({ error: 'Nenhum campo editável foi enviado' }); return;
  }

  const updated = await prisma.serviceRequest.update({
    where: { id: service.id },
    data,
    include: {
      client: { select: { id: true, name: true, phone: true } },
      provider: { include: { user: { select: { id: true, name: true, phone: true } } } },
    },
  });
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: data.status ? 'SERVICE_UPDATED_STATUS' : 'SERVICE_UPDATED',
    entityType: 'ServiceRequest',
    entityId: updated.id,
    metadata: { before: { status: service.status, finalAmount: service.finalAmount?.toString() ?? null }, after: body },
    ip: req.ip,
  });
  res.json(updated);
}));

// ── Auditoria ────────────────────────────────────────────────────────────────

router.get('/audit-logs', asyncHandler(async (req, res) => {
  const rawTake = req.query.take ?? '100';
  const requestedTake = parseInt(rawTake as string, 10);
  if (isNaN(requestedTake) || requestedTake < 1 || requestedTake > 500) {
    res.status(400).json({ error: 'Quantidade inválida. Use um número entre 1 e 500.' });
    return;
  }
  const take = requestedTake;
  const action = typeof req.query.action === 'string' ? req.query.action : undefined;
  const entityType = typeof req.query.entityType === 'string' ? req.query.entityType : undefined;
  const logs = await prisma.auditLog.findMany({
    where: {
      ...(action ? { action } : {}),
      ...(entityType ? { entityType } : {}),
    },
    orderBy: { createdAt: 'desc' },
    take,
  });
  res.json(logs);
}));

export default router;
