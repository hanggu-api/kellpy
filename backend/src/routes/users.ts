import { Router } from 'express';
import { prisma } from '../lib/prisma';
import { requireAuth, requireRole, signToken } from '../lib/auth';
import { userRateLimit } from '../lib/rateLimit';
import { asyncHandler } from '../lib/asyncHandler';
import { updateMeSchema, becomeProviderSchema, parseBody } from '../lib/validation';
import { createProviderProfile } from '../lib/providerOnboarding';

const router = Router();
router.use(requireAuth, userRateLimit);

router.get('/me/trusted-contacts', asyncHandler(async (req, res) => {
  const contacts = await prisma.trustedContact.findMany({
    where: { userId: req.auth!.userId },
    orderBy: { createdAt: 'asc' },
    select: { id: true, name: true, phone: true, createdAt: true },
  });
  res.json(contacts);
}));

router.post('/me/trusted-contacts', asyncHandler(async (req, res) => {
  const name = typeof req.body?.name === 'string' ? req.body.name.trim() : '';
  const phone = typeof req.body?.phone === 'string' ? req.body.phone.trim() : '';
  if (name.length < 2 || name.length > 80 || !/^\+[1-9]\d{7,14}$/.test(phone)) {
    res.status(400).json({
      error: 'Informe um nome válido e telefone internacional com código do país (ex.: +5511999999999).',
    });
    return;
  }

  const contact = await prisma.$transaction(async (tx) => {
    const existing = await tx.trustedContact.count({
      where: { userId: req.auth!.userId },
    });
    if (existing >= 5) return null;
    return tx.trustedContact.create({
      data: { userId: req.auth!.userId, name, phone },
      select: { id: true, name: true, phone: true, createdAt: true },
    });
  }, { isolationLevel: 'Serializable' });

  if (!contact) {
    res.status(409).json({ error: 'Você pode cadastrar até 5 contatos de confiança.' });
    return;
  }
  res.status(201).json(contact);
}));

router.delete('/me/trusted-contacts/:id', asyncHandler(async (req, res) => {
  const result = await prisma.trustedContact.deleteMany({
    where: { id: req.params.id, userId: req.auth!.userId },
  });
  if (result.count === 0) {
    res.status(404).json({ error: 'Contato de confiança não encontrado.' });
    return;
  }
  res.status(204).end();
}));

router.patch('/me', asyncHandler(async (req, res) => {
  const { data, error } = parseBody(updateMeSchema, req.body);
  if (error || !data) { res.status(400).json({ error: error ?? 'Dados invalidos' }); return; }

  const current = await prisma.user.findUnique({
    where: { id: req.auth!.userId },
  });
  if (!current) { res.status(404).json({ error: 'Usuario nao encontrado' }); return; }

  if (data.email && data.email !== current.email) {
    const conflicting = await prisma.user.findFirst({
      where: {
        email: data.email,
        NOT: { id: current.id },
      },
    });
    if (conflicting) { res.status(409).json({ error: 'E-mail ja em uso' }); return; }
  }

  const user = await prisma.user.update({
    where: { id: current.id },
    data: {
      name: data.name ?? current.name,
      email: data.email !== undefined ? (data.email || null) : current.email,
      phone: data.phone !== undefined ? (data.phone || null) : current.phone,
      // data.fcmToken pode ser: undefined (mantém), null (limpa), string (atualiza).
      // Antes: `data.fcmToken !== undefined ? data.fcmToken : current.fcmToken`
      // — funcionava mas não removia token de outro usuário que fez login
      // no mesmo aparelho. Limpeza cross-user feita abaixo.
      fcmToken: data.fcmToken !== undefined ? data.fcmToken : current.fcmToken,
      pushNotificationsEnabled:
        data.pushNotificationsEnabled ?? current.pushNotificationsEnabled,
    },
  });
  // Se este aparelho/token estava vinculado a OUTRO usuário (troca de conta
  // no mesmo celular), remove de lá para não vazar push entre contas.
  if (typeof data.fcmToken === 'string' && data.fcmToken.length > 0) {
    await prisma.user.updateMany({
      where: { fcmToken: data.fcmToken, NOT: { id: current.id } },
      data: { fcmToken: null },
    });
  }
  res.json({
    id: user.id,
    name: user.name,
    email: user.email,
    phone: user.phone,
    avatarUrl: user.avatarUrl ?? null,
    role: user.role,
    active: user.active,
    createdAt: user.createdAt,
    pushNotificationsEnabled: user.pushNotificationsEnabled,
  });
}));

router.post('/me/provider', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const { data, error } = parseBody(becomeProviderSchema, req.body);
  if (error || !data) { res.status(400).json({ error: error ?? 'Dados invalidos' }); return; }

  const existing = await prisma.provider.findUnique({
    where: { userId: req.auth!.userId },
  });
  if (existing) { res.status(409).json({ error: 'Voce ja e prestador' }); return; }

  const provider = await createProviderProfile({
    userId: req.auth!.userId,
    bio: data.bio,
    serviceAreaRadiusKm: data.serviceAreaRadiusKm ?? 20,
  });
  res.status(201).json({
    message: 'Perfil de motorista criado.',
    id: provider.id,
    userId: provider.userId,
    serviceAreaRadiusKm: provider.serviceAreaRadiusKm,
    token: signToken(req.auth!.userId, 'PROVIDER', req.auth!.sessionVersion),
    role: 'PROVIDER',
  });
}));

export default router;
