import { Router } from 'express';
import { prisma } from '../lib/prisma';
import {
  hashPassword,
  comparePassword,
  signToken,
  requireAuth,
} from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';
import {
  registerProviderSchema,
  registerSchema,
  loginSchema,
  parseBody,
} from '../lib/validation';
import { createProviderUser } from '../lib/providerOnboarding';
import { writeAuditLog } from '../lib/audit';
import { randomUUID } from 'crypto';
import { ServiceStatus } from '../lib/legacyEnums';

const router = Router();

type PublicUser = {
  id: string;
  name: string;
  email: string | null;
  phone: string | null;
  avatarUrl: string | null;
  role: string;
  active: boolean;
  createdAt: Date;
  pushNotificationsEnabled: boolean;
};

async function createDeviceSession(
  userId: string,
  deviceId: string | undefined,
  deviceName: string | undefined,
) {
  const resolvedDeviceId = deviceId ?? randomUUID();
  const resolvedDeviceName = deviceName?.trim().replace(/\s+/g, ' ').slice(0, 80) || 'Dispositivo';
  const now = new Date();
  const expiresAt = new Date(now.getTime() + 7 * 24 * 60 * 60 * 1000);
  return prisma.$transaction(async (tx) => {
    await tx.userSession.updateMany({
      where: { userId, deviceId: resolvedDeviceId, revokedAt: null },
      data: { revokedAt: now },
    });
    return tx.userSession.create({
      data: {
        userId,
        deviceId: resolvedDeviceId,
        deviceName: resolvedDeviceName,
        expiresAt,
      },
      select: { id: true },
    });
  });
}

async function recordReferralSignup(userId: string, referralCode?: string) {
  if (!referralCode) return;
  const provider = await prisma.provider.findFirst({
    where: {
      referralCode,
      active: true,
      user: { active: true },
    },
    select: { id: true },
  });
  if (!provider) return;
  await prisma.driverReferralSignup.create({
    data: { providerId: provider.id, userId },
  });
}

function sanitize(user: PublicUser): any {
  return {
    id: user.id,
    name: user.name,
    email: user.email,
    phone: user.phone,
    avatarUrl: user.avatarUrl ?? null,
    role: user.role,
    active: user.active,
    createdAt: user.createdAt,
    pushNotificationsEnabled: user.pushNotificationsEnabled,
  };
}

router.post('/register', asyncHandler(async (req, res) => {
  const { data, error } = parseBody(registerSchema, req.body);
  if (error || !data) { res.status(400).json({ error: error ?? 'Dados invalidos' }); return; }
  const { name, email, phone, password, referralCode, deviceId, deviceName } = data;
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
  const session = await createDeviceSession(user.id, deviceId, deviceName);
  await recordReferralSignup(user.id, referralCode);

  await writeAuditLog({
    actorId: user.id,
    action: 'USER_REGISTERED',
    entityType: 'User',
    entityId: user.id,
    metadata: { role },
    ip: req.ip,
  });

  res.status(201).json({
    token: signToken(user.id, user.role as 'CLIENT' | 'PROVIDER', user.sessionVersion, session.id),
    user: sanitize(user),
  });
}));

router.post('/register/provider', asyncHandler(async (req, res) => {
  const { data, error } = parseBody(registerProviderSchema, req.body);
  if (error || !data) {
    res.status(400).json({ error: error ?? 'Dados inválidos' });
    return;
  }

  const {
    name,
    email,
    phone,
    password,
    referralCode,
    deviceId,
    deviceName,
    vehicleType,
    vehicleBrand,
    vehicleModel,
    vehicleColor,
    vehicleYear,
    vehiclePlate,
  } = data;
  const conflicting = await prisma.user.findFirst({
    where: { OR: [{ email }, { phone }] },
    select: { id: true },
  });
  if (conflicting) {
    res.status(409).json({
      error: 'Ja existe uma conta com este e-mail ou telefone',
    });
    return;
  }

  const passwordHash = await hashPassword(password);
  let result;
  try {
    result = await createProviderUser({
      name,
      email,
      phone,
      passwordHash,
      serviceAreaRadiusKm: 20,
      vehicleType,
      vehicleBrand,
      vehicleModel,
      vehicleColor,
      vehicleYear,
      vehiclePlate,
    });
  } catch (error) {
    if (
      error != null &&
      typeof error === 'object' &&
      'code' in error &&
      error.code === 'P2002'
    ) {
      res.status(409).json({
        error: 'Ja existe uma conta com este e-mail ou telefone',
      });
      return;
    }
    throw error;
  }

  const session = await createDeviceSession(result.user.id, deviceId, deviceName);
  await recordReferralSignup(result.user.id, referralCode);
  await writeAuditLog({
    actorId: result.user.id,
    action: 'USER_REGISTERED',
    entityType: 'User',
    entityId: result.user.id,
    metadata: { role: 'PROVIDER' },
    ip: req.ip,
  });
  await writeAuditLog({
    actorId: result.user.id,
    action: 'PROVIDER_PROFILE_CREATED',
    entityType: 'Provider',
    entityId: result.provider.id,
    ip: req.ip,
  });

  res.status(201).json({
    token: signToken(
      result.user.id,
      'PROVIDER',
      result.user.sessionVersion,
      session.id,
    ),
    user: sanitize(result.user),
    provider: {
      id: result.provider.id,
      serviceAreaRadiusKm: result.provider.serviceAreaRadiusKm,
    },
  });
}));

/** Login com Google (Web / Mobile) */
router.post('/google', (_req, res) => {
  res.status(501).json({ error: 'Login com Google indisponível até validar a credencial do provedor' });
});

/** Login com Apple (Web / Mobile) */
router.post('/apple', (_req, res) => {
  res.status(501).json({ error: 'Login com Apple indisponível até validar a credencial do provedor' });
});


router.post('/login', asyncHandler(async (req, res) => {
  const { data, error } = parseBody(loginSchema, req.body);
  if (error || !data) { res.status(400).json({ error: error ?? 'Dados invalidos' }); return; }
  const { identifier, password, deviceId, deviceName } = data;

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

  const session = await createDeviceSession(user.id, deviceId, deviceName);

  await writeAuditLog({
    actorId: user.id,
    action: 'USER_LOGGED_IN',
    entityType: 'User',
    entityId: user.id,
    ip: req.ip,
  });

  res.json({
    token: signToken(user.id, user.role as 'CLIENT' | 'PROVIDER' | 'ADMIN', user.sessionVersion, session.id),
    user: sanitize(user),
  });
}));

router.post('/logout', requireAuth, asyncHandler(async (req, res) => {
  if (req.auth!.sessionId) {
    await prisma.userSession.updateMany({
      where: { id: req.auth!.sessionId, userId: req.auth!.userId, revokedAt: null },
      data: { revokedAt: new Date() },
    });
  } else {
    await prisma.user.update({
      where: { id: req.auth!.userId },
      data: { sessionVersion: { increment: 1 } },
    });
  }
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
  const now = new Date();
  await prisma.$transaction([
    prisma.userSession.updateMany({
      where: { userId: user.id, revokedAt: null },
      data: { revokedAt: now },
    }),
    prisma.user.update({
      where: { id: user.id },
      data: { passwordHash: await hashPassword(newPassword), sessionVersion: { increment: 1 } },
    }),
  ]);
  res.status(204).send();
}));

router.get('/sessions', requireAuth, asyncHandler(async (req, res) => {
  const sessions = await prisma.userSession.findMany({
    where: {
      userId: req.auth!.userId,
      revokedAt: null,
      expiresAt: { gt: new Date() },
    },
    orderBy: { createdAt: 'desc' },
    select: { id: true, deviceName: true, createdAt: true, expiresAt: true },
  });
  res.json(sessions.map((session) => ({
    id: session.id,
    deviceName: session.deviceName,
    createdAt: session.createdAt,
    expiresAt: session.expiresAt,
    isCurrent: session.id === req.auth!.sessionId,
  })));
}));

router.delete('/sessions/:id', requireAuth, asyncHandler(async (req, res) => {
  const result = await prisma.userSession.updateMany({
    where: { id: req.params.id, userId: req.auth!.userId, revokedAt: null },
    data: { revokedAt: new Date() },
  });
  if (result.count === 0) {
    res.status(404).json({ error: 'Sessão não encontrada ou já encerrada.' });
    return;
  }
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
