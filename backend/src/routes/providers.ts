import { Router } from 'express';
import { prisma } from '../lib/prisma';
import { requireAuth, requireRole, signToken } from '../lib/auth';
import { userRateLimit } from '../lib/rateLimit';
import { asyncHandler } from '../lib/asyncHandler';
import { parseBody, becomeProviderSchema, providerProfileSchema, providerServicesSchema, locationSchema, availabilitySchema } from '../lib/validation';
import { config } from '../lib/config';
import { VerificationStatus } from '@prisma/client';
import { liveHub } from '../lib/ws';
import { h3CellFor } from '../lib/geo';
import { writeAuditLog } from '../lib/audit';

const router = Router();
router.use(requireAuth, userRateLimit);

router.put('/me', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const parsed = parseBody(providerProfileSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados invalidos' }); return; }
  const provider = await prisma.provider.findUnique({ where: { userId: req.auth!.userId } });
  if (!provider) { res.status(404).json({ error: 'Prestador nao encontrado' }); return; }
  const updated = await prisma.provider.update({ where: { id: provider.id }, data: parsed.data });
  await writeAuditLog({ actorId: req.auth!.userId, action: 'PROVIDER_PROFILE_UPDATED', entityType: 'Provider', entityId: provider.id, ip: req.ip });
  res.json(updated);
}));

// Tornar-se prestador
router.post('/become', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findUnique({ where: { userId: req.auth!.userId } });
  if (provider) { res.status(409).json({ error: 'Usuario ja e prestador' }); return; }

  const parsed = parseBody(becomeProviderSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const { data } = parsed;

  const newProvider = await prisma.$transaction(async (tx) => {
    const provider = await tx.provider.create({
      data: {
        user: { connect: { id: req.auth!.userId } },
        bio: data.bio,
        serviceAreaRadiusKm: data.serviceAreaRadiusKm,
      },
    });
    await tx.user.update({
      where: { id: req.auth!.userId },
      data: { role: 'PROVIDER' },
    });
    return provider;
  });
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'PROVIDER_PROFILE_CREATED',
    entityType: 'Provider',
    entityId: newProvider.id,
    metadata: { serviceAreaRadiusKm: newProvider.serviceAreaRadiusKm },
    ip: req.ip,
  });
  res.status(201).json({
    id: newProvider.id,
    userId: newProvider.userId,
    serviceAreaRadiusKm: newProvider.serviceAreaRadiusKm,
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

  if (config.isProduction && data.available) {
    const verification = await prisma.verificationCase.findUnique({ where: { userId: req.auth!.userId } });
    if (verification?.status !== VerificationStatus.APPROVED) {
      res.status(403).json({ error: 'Aprovacao de documentos e veiculo obrigatoria antes de ficar disponivel' });
      return;
    }
  }

  const updated = await prisma.provider.update({
    where: { id: provider.id },
    data: { available: data.available },
  });
  res.json({ id: updated.id, available: updated.available });
}));

// Atualizar localização (tracking em tempo real)
router.post('/location', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findUnique({ where: { userId: req.auth!.userId } });
  if (!provider) { res.status(404).json({ error: 'Prestador nao encontrado' }); return; }

  const parsed = parseBody(locationSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados inválidos' }); return; }
  const { data } = parsed;

  const loc = await prisma.providerLocation.upsert({
    where: { providerId: provider.id },
    create: {
      providerId: provider.id,
      lat: data.lat,
      lng: data.lng,
      h3Cell: h3CellFor({ lat: data.lat, lng: data.lng }),
      heading: data.heading ?? null,
      speedKmh: data.speedKmh ?? null,
    },
    update: {
      lat: data.lat,
      lng: data.lng,
      h3Cell: h3CellFor({ lat: data.lat, lng: data.lng }),
      heading: data.heading ?? null,
      speedKmh: data.speedKmh ?? null,
    },
  });

  // Notifica via WebSocket sobre a nova localização
  liveHub.sendToService(`provider:${provider.id}`, 'location:update', { lat: data.lat, lng: data.lng });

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
      OR: [{ expiresAt: null }, { expiresAt: { gt: new Date() } }],
    },
    include: { serviceRequest: true },
    orderBy: { createdAt: 'desc' },
    take: 50,
  });
  res.json(offers.map(o => ({
    offerId: o.id,
    service: o.serviceRequest,
    price: dec(o.price),
    message: o.message,
    status: o.status,
  })));
}));

export default router;
