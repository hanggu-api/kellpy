import { Router } from 'express';
import { prisma } from '../lib/prisma';
import { requireAuth, requireRole } from '../lib/auth';
import { userRateLimit } from '../lib/rateLimit';
import { asyncHandler } from '../lib/asyncHandler';
import { writeAuditLog } from '../lib/audit';
import { VerificationStatus } from '@prisma/client';

const router = Router();
router.use(requireAuth, requireRole('ADMIN'), userRateLimit);

// Casos de verificação (identidade/documentos/veículo) para revisão manual.
// NÃO expõe s3Key — referências privadas ficam somente no servidor.
router.get('/verification/cases', asyncHandler(async (req, res) => {
  const status = typeof req.query.status === 'string' ? req.query.status : undefined;
  const cases = await prisma.verificationCase.findMany({
    where: { ...(status && status in VerificationStatus ? { status: status as VerificationStatus } : {}) },
    orderBy: { createdAt: 'desc' },
    take: 100,
    include: {
      user: { select: { name: true, email: true, phone: true, role: true } },
      assets: { select: { type: true, contentType: true, sizeBytes: true, createdAt: true } },
    },
  });
  res.json(cases);
}));

router.post('/verification/cases/:id/approve', asyncHandler(async (req, res) => {
  const verification = await prisma.verificationCase.findUnique({ where: { id: req.params.id } });
  if (!verification) { res.status(404).json({ error: 'Caso de verificacao nao encontrado' }); return; }
  const updated = await prisma.verificationCase.update({
    where: { id: verification.id },
    data: { status: VerificationStatus.APPROVED, reviewedAt: new Date(), rejectionReason: null },
  });
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'VERIFICATION_APPROVED',
    entityType: 'VerificationCase',
    entityId: updated.id,
    ip: req.ip,
  });
  res.json({ id: updated.id, status: updated.status, reviewedAt: updated.reviewedAt });
}));

router.post('/verification/cases/:id/reject', asyncHandler(async (req, res) => {
  const reason = typeof req.body?.reason === 'string' ? req.body.reason.trim() : '';
  if (reason.length < 3) { res.status(400).json({ error: 'Motivo da rejeicao e obrigatorio' }); return; }
  const verification = await prisma.verificationCase.findUnique({ where: { id: req.params.id } });
  if (!verification) { res.status(404).json({ error: 'Caso de verificacao nao encontrado' }); return; }
  const updated = await prisma.verificationCase.update({
    where: { id: verification.id },
    data: { status: VerificationStatus.REJECTED, reviewedAt: new Date(), rejectionReason: reason },
  });
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'VERIFICATION_REJECTED',
    entityType: 'VerificationCase',
    entityId: updated.id,
    metadata: { reason },
    ip: req.ip,
  });
  res.json({ id: updated.id, status: updated.status, reviewedAt: updated.reviewedAt });
}));

// Visão geral do painel de controle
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

// Listar todos os usuários
router.get('/users', asyncHandler(async (_req, res) => {
  const usersList = await prisma.user.findMany({
    orderBy: { createdAt: 'desc' },
    take: 100,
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
  });
  res.json(usersList);
}));

// Atualizar status ativo/inativo de um usuário
router.patch('/users/:id/status', asyncHandler(async (req, res) => {
  const active = req.body.active;
  if (typeof active !== 'boolean') { res.status(400).json({ error: 'Campo active e obrigatorio' }); return; }
  const user = await prisma.user.update({
    where: { id: req.params.id },
    data: { active },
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

// Listar todos os prestadores com dados completos
router.get('/providers', asyncHandler(async (_req, res) => {
  const providers = await prisma.provider.findMany({
    orderBy: { createdAt: 'desc' },
    take: 100,
    include: {
      user: { select: { id: true, name: true, email: true, phone: true, active: true } },
      _count: { select: { reviews: true } },
    },
  });
  res.json(providers);
}));

// Listar todos os serviços
router.get('/services', asyncHandler(async (_req, res) => {
  const services = await prisma.serviceRequest.findMany({
    orderBy: { createdAt: 'desc' },
    take: 100,
    include: {
      client: { select: { name: true } },
      provider: { include: { user: { select: { name: true } } } },
    },
  });
  res.json(services);
}));

// Auditoria operacional para investigacao de incidentes e suporte.
router.get('/audit-logs', asyncHandler(async (req, res) => {
  const take = Math.min(Math.max(Number(req.query.take ?? 100), 1), 500);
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
