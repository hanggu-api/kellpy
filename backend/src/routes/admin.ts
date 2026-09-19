import { Router } from 'express';
import { prisma } from '../lib/prisma';
import { requireAuth, requireRole } from '../lib/auth';
import { userRateLimit } from '../lib/rateLimit';
import { asyncHandler } from '../lib/asyncHandler';
import { writeAuditLog } from '../lib/audit';
import { VerificationStatus } from '@prisma/client';

const router = Router();
router.use(requireAuth, requireRole('ADMIN'), userRateLimit);

// ── Verificação ──────────────────────────────────────────────────────────────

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

// ── Usuários (com paginação) ─────────────────────────────────────────────────

router.get('/users', asyncHandler(async (req, res) => {
  const page = parseInt(req.query.page as string ?? '1', 10);
  const take = parseInt(req.query.take as string ?? '50', 10);
  if (isNaN(page) || page < 1) { res.status(400).json({ error: 'Página inválida' }); return; }
  if (isNaN(take) || take < 1 || take > 100) { res.status(400).json({ error: 'Tamanho inválido (1-100)' }); return; }
  const skip = (page - 1) * take;

  const [usersList, total] = await Promise.all([
    prisma.user.findMany({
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
    prisma.user.count(),
  ]);
  res.json({ data: usersList, pagination: { page, take, total, hasMore: skip + take < total } });
}));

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

// ── Prestadores (com paginação) ──────────────────────────────────────────────

router.get('/providers', asyncHandler(async (req, res) => {
  const page = parseInt(req.query.page as string ?? '1', 10);
  const take = parseInt(req.query.take as string ?? '50', 10);
  if (isNaN(page) || page < 1) { res.status(400).json({ error: 'Página inválida' }); return; }
  if (isNaN(take) || take < 1 || take > 100) { res.status(400).json({ error: 'Tamanho inválido (1-100)' }); return; }
  const skip = (page - 1) * take;

  const [providers, total] = await Promise.all([
    prisma.provider.findMany({
      orderBy: { createdAt: 'desc' },
      skip,
      take,
      include: {
        user: { select: { id: true, name: true, email: true, phone: true, active: true } },
        _count: { select: { requests: true, reviews: true } },
      },
    }),
    prisma.provider.count(),
  ]);
  res.json({ data: providers, pagination: { page, take, total, hasMore: skip + take < total } });
}));

// ── Serviços (com paginação) ─────────────────────────────────────────────────

router.get('/services', asyncHandler(async (req, res) => {
  const page = parseInt(req.query.page as string ?? '1', 10);
  const take = parseInt(req.query.take as string ?? '50', 10);
  if (isNaN(page) || page < 1) { res.status(400).json({ error: 'Página inválida' }); return; }
  if (isNaN(take) || take < 1 || take > 100) { res.status(400).json({ error: 'Tamanho inválido (1-100)' }); return; }
  const skip = (page - 1) * take;

  const [services, total] = await Promise.all([
    prisma.serviceRequest.findMany({
      orderBy: { createdAt: 'desc' },
      skip,
      take,
      include: {
        client: { select: { name: true } },
        provider: { include: { user: { select: { name: true } } } },
      },
    }),
    prisma.serviceRequest.count(),
  ]);
  res.json({ data: services, pagination: { page, take, total, hasMore: skip + take < total } });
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
