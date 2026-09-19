import { Router } from 'express';
import { prisma } from '../lib/prisma';
import {
  hashPassword,
  comparePassword,
  signToken,
  requireAuth,
} from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';
import { registerSchema, loginSchema, parseBody } from '../lib/validation';
import { writeAuditLog } from '../lib/audit';
import { randomUUID } from 'crypto';
import { ServiceStatus } from '@prisma/client';

const router = Router();

type PublicUser = { id: string; name: string; email: string | null; phone: string | null; role: string; active: boolean; createdAt: Date };

function sanitize(user: PublicUser): any {
  return {
    id: user.id,
    name: user.name,
    email: user.email,
    phone: user.phone,
    role: user.role,
    active: user.active,
    createdAt: user.createdAt,
  };
}

router.post('/register', asyncHandler(async (req, res) => {
  const { data, error } = parseBody(registerSchema, req.body);
  if (error || !data) { res.status(400).json({ error: error ?? 'Dados invalidos' }); return; }
  const { name, email, phone, password } = data;
  const role = 'CLIENT' as const;

  if (!email && !phone) {
    res.status(400).json({ error: 'Informe e-mail ou telefone para login' });
    return;
  }

  const conflicting = await prisma.user.findFirst({
    where: {
      OR: [
        ...(email ? [{ email }] : []),
        ...(phone ? [{ phone }] : []),
      ],
    },
  });
  if (conflicting) {
    res.status(409).json({ error: 'Ja existe uma conta com este e-mail ou telefone' });
    return;
  }

  const passwordHash = await hashPassword(password);
  const user = await prisma.user.create({
    data: {
      name,
      email: email || null,
      phone: phone || null,
      passwordHash,
      role,
    },
  });

  await writeAuditLog({
    actorId: user.id,
    action: 'USER_REGISTERED',
    entityType: 'User',
    entityId: user.id,
    metadata: { role },
    ip: req.ip,
  });

  res.status(201).json({
    token: signToken(user.id, user.role as 'CLIENT' | 'PROVIDER', user.sessionVersion),
    user: sanitize(user),
  });
}));

/** Login com Google (Web / Mobile) */
router.post('/google', asyncHandler(async (req, res) => {
  const { googleId, email, name, avatarUrl } = req.body || {};
  if (!googleId || typeof googleId !== 'string') {
    res.status(400).json({ error: 'googleId e obrigatorio' });
    return;
  }

  let user = await prisma.user.findFirst({
    where: {
      OR: [
        { googleId },
        ...(email ? [{ email }] : []),
      ],
    },
  });

  if (user) {
    if (!user.googleId) {
      user = await prisma.user.update({
        where: { id: user.id },
        data: { googleId, avatarUrl: avatarUrl || user.avatarUrl, authProvider: 'GOOGLE' },
      });
    }
  } else {
    user = await prisma.user.create({
      data: {
        id: randomUUID(),
        name: name || 'Usuario Google',
        email: email || null,
        googleId,
        avatarUrl: avatarUrl || null,
        authProvider: 'GOOGLE',
        role: 'CLIENT',
        updatedAt: new Date(),
      },
    });
  }

  if (!user.active) {
    res.status(403).json({ error: 'Conta desativada' });
    return;
  }

  await writeAuditLog({
    actorId: user.id,
    action: 'USER_LOGGED_IN_GOOGLE',
    entityType: 'User',
    entityId: user.id,
    ip: req.ip,
  });

  res.json({
    token: signToken(user.id, user.role as 'CLIENT' | 'PROVIDER', user.sessionVersion),
    user: sanitize(user),
  });
}));

/** Login com Apple (Web / Mobile) */
router.post('/apple', asyncHandler(async (req, res) => {
  const { appleId, email, name } = req.body || {};
  if (!appleId || typeof appleId !== 'string') {
    res.status(400).json({ error: 'appleId e obrigatorio' });
    return;
  }

  let user = await prisma.user.findFirst({
    where: {
      OR: [
        { appleId },
        ...(email ? [{ email }] : []),
      ],
    },
  });

  if (user) {
    if (!user.appleId) {
      user = await prisma.user.update({
        where: { id: user.id },
        data: { appleId, authProvider: 'APPLE' },
      });
    }
  } else {
    user = await prisma.user.create({
      data: {
        id: randomUUID(),
        name: name || 'Usuario Apple',
        email: email || null,
        appleId,
        authProvider: 'APPLE',
        role: 'CLIENT',
        updatedAt: new Date(),
      },
    });
  }

  if (!user.active) {
    res.status(403).json({ error: 'Conta desativada' });
    return;
  }

  await writeAuditLog({
    actorId: user.id,
    action: 'USER_LOGGED_IN_APPLE',
    entityType: 'User',
    entityId: user.id,
    ip: req.ip,
  });

  res.json({
    token: signToken(user.id, user.role as 'CLIENT' | 'PROVIDER', user.sessionVersion),
    user: sanitize(user),
  });
}));


router.post('/login', asyncHandler(async (req, res) => {
  const { data, error } = parseBody(loginSchema, req.body);
  if (error || !data) { res.status(400).json({ error: error ?? 'Dados invalidos' }); return; }
  const { identifier, password } = data;

  const user = await prisma.user.findFirst({
    where: { OR: [{ email: identifier }, { phone: identifier }] },
  });
  if (!user || !(await comparePassword(password, user.passwordHash))) {
    res.status(401).json({ error: 'Credenciais invalidas' });
    return;
  }
  if (!user.active) {
    res.status(403).json({ error: 'Conta desativada' });
    return;
  }

  await writeAuditLog({
    actorId: user.id,
    action: 'USER_LOGGED_IN',
    entityType: 'User',
    entityId: user.id,
    ip: req.ip,
  });

  res.json({
    token: signToken(user.id, user.role as 'CLIENT' | 'PROVIDER' | 'ADMIN', user.sessionVersion),
    user: sanitize(user),
  });
}));

router.post('/logout', requireAuth, asyncHandler(async (req, res) => {
  await prisma.user.update({
    where: { id: req.auth!.userId },
    data: { sessionVersion: { increment: 1 } },
  });
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'USER_LOGGED_OUT',
    entityType: 'User',
    entityId: req.auth!.userId,
    ip: req.ip,
  });
  res.status(204).send();
}));

router.post('/change-password', requireAuth, asyncHandler(async (req, res) => {
  const currentPassword = typeof req.body?.currentPassword === 'string' ? req.body.currentPassword : '';
  const newPassword = typeof req.body?.newPassword === 'string' ? req.body.newPassword : '';
  if (!currentPassword || newPassword.length < 8 || newPassword.length > 100) {
    res.status(400).json({ error: 'Informe a senha atual e uma nova senha com 8 a 100 caracteres' });
    return;
  }
  const user = await prisma.user.findUnique({ where: { id: req.auth!.userId } });
  if (!user || !(await comparePassword(currentPassword, user.passwordHash))) {
    res.status(401).json({ error: 'Senha atual incorreta' });
    return;
  }
  await prisma.user.update({
    where: { id: user.id },
    data: { passwordHash: await hashPassword(newPassword), sessionVersion: { increment: 1 } },
  });
  res.status(204).send();
}));

// Apple exige que contas criadas no app possam ser excluidas no proprio app.
// Mantemos apenas os registros operacionais anonimizados quando necessario
// para historico, seguranca e obrigacoes legais.
router.delete('/me', requireAuth, asyncHandler(async (req, res) => {
  const userId = req.auth!.userId;
  const password = typeof req.body?.password === 'string' ? req.body.password : '';
  if (!password) {
    res.status(400).json({ error: 'Digite sua senha para excluir a conta' });
    return;
  }
  const user = await prisma.user.findUnique({
    where: { id: userId },
    include: { provider: { select: { id: true } } },
  });
  if (!user) { res.status(404).json({ error: 'Usuario nao encontrado' }); return; }
  if (!(await comparePassword(password, user.passwordHash))) {
    res.status(401).json({ error: 'Senha incorreta' });
    return;
  }

  const anonymizedPassword = await hashPassword(`deleted:${randomUUID()}`);
  await prisma.$transaction(async (tx) => {
    const activeStatuses: ServiceStatus[] = [
      ServiceStatus.PENDING,
      ServiceStatus.OFFERED,
      ServiceStatus.ACCEPTED,
      ServiceStatus.ARRIVED,
      ServiceStatus.IN_PROGRESS,
    ];
    const where = user.provider
      ? { OR: [{ clientId: userId }, { providerId: user.provider.id }], status: { in: activeStatuses } }
      : { clientId: userId, status: { in: activeStatuses } };

    await tx.serviceRequest.updateMany({
      where,
      data: {
        status: 'CANCELLED',
        cancelledBy: userId,
        cancellationReason: 'Conta excluida pelo titular',
      },
    });
    if (user.provider) {
      await tx.provider.update({
        where: { id: user.provider.id },
        data: { active: false, available: false },
      });
      await tx.providerService.updateMany({
        where: { providerId: user.provider.id },
        data: { active: false },
      });
    }
    await tx.user.update({
      where: { id: userId },
      data: {
        name: 'Conta excluida',
        email: null,
        phone: null,
        passwordHash: anonymizedPassword,
        active: false,
        sessionVersion: { increment: 1 },
      },
    });
  });

  await writeAuditLog({
    actorId: userId,
    action: 'ACCOUNT_DELETED',
    entityType: 'User',
    entityId: userId,
    ip: req.ip,
  });
  res.status(204).send();
}));

router.get('/me', requireAuth, asyncHandler(async (req, res) => {
  const user = await prisma.user.findUnique({
    where: { id: req.auth!.userId },
    include: { provider: true },
  });
  if (!user) { res.status(404).json({ error: 'Usuario nao encontrado' }); return; }
  res.json(sanitize(user));
}));

export default router;
