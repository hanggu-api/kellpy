import { Router } from 'express';
import { prisma } from '../lib/prisma';
import { requireAuth, requireRole, signToken } from '../lib/auth';
import { userRateLimit } from '../lib/rateLimit';
import { asyncHandler } from '../lib/asyncHandler';
import { updateMeSchema, becomeProviderSchema, parseBody } from '../lib/validation';
import {
  createProviderWithConnectAccount,
} from '../lib/providerOnboarding';

const router = Router();
router.use(requireAuth, userRateLimit);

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
  });
}));

router.post('/me/provider', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const { data, error } = parseBody(becomeProviderSchema, req.body);
  if (error || !data) { res.status(400).json({ error: error ?? 'Dados invalidos' }); return; }

  const existing = await prisma.provider.findUnique({
    where: { userId: req.auth!.userId },
  });
  if (existing) { res.status(409).json({ error: 'Voce ja e prestador' }); return; }

  const user = await prisma.user.findUnique({
    where: { id: req.auth!.userId },
    select: { name: true, email: true, phone: true },
  });
  if (!user) { res.status(404).json({ error: 'Usuario nao encontrado' }); return; }

  const result = await createProviderWithConnectAccount({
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
  res.status(result.stripeConnected ? 201 : 202).json({
    message: result.stripeConnected
      ? 'Perfil de motorista criado; conclua a verificação Stripe no app.'
      : 'Cadastro de motorista salvo; a configuração Stripe continua pendente.',
    id: result.provider.id,
    userId: result.provider.userId,
    serviceAreaRadiusKm: result.provider.serviceAreaRadiusKm,
    status: result.stripeConnected ? 'stripe_account_created' : 'stripe_pending',
    stripeAccountCreated: result.stripeConnected,
    onboardingError: result.stripeConnected
      ? null
      : { message: result.provider.stripeConnectLastErrorMessage },
    token: signToken(req.auth!.userId, 'PROVIDER', req.auth!.sessionVersion),
    role: 'PROVIDER',
  });
}));

export default router;
