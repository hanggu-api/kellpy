import { Router } from 'express';
import { z } from 'zod';
import { prisma } from '../lib/prisma';
import { requireAuth, requireRole } from '../lib/auth';
import { userRateLimit } from '../lib/rateLimit';
import { asyncHandler } from '../lib/asyncHandler';
import { liveHub } from '../lib/ws';
import { createRideNotification } from '../lib/notifications';
import logger from '../lib/logger';
import { createHash, randomBytes } from 'crypto';
import { Prisma } from '@prisma/client';

const router = Router();

router.post('/referrals/:code/click', asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findFirst({
    where: {
      referralCode: req.params.code,
      active: true,
      user: { active: true },
    },
    select: { id: true },
  });
  if (!provider) {
    res.status(404).json({ error: 'Link de indicação inválido.' });
    return;
  }
  const visitorKey = createHash('sha256')
    .update(`${req.ip}:${req.get('user-agent') ?? 'unknown'}`)
    .digest('hex');
  await prisma.driverReferralClick.upsert({
    where: { providerId_visitorKey: { providerId: provider.id, visitorKey } },
    create: { providerId: provider.id, visitorKey },
    update: {},
  });
  res.json({ ok: true });
}));

router.use(requireAuth, userRateLimit);

function referralCode() {
  return randomBytes(6).toString('base64url');
}

async function ensureReferralCode(providerId: string) {
  const provider = await prisma.provider.findUnique({
    where: { id: providerId },
    select: { referralCode: true },
  });
  if (provider?.referralCode) return provider.referralCode;
  for (let attempt = 0; attempt < 3; attempt += 1) {
    const code = referralCode();
    try {
      await prisma.provider.updateMany({
        where: { id: providerId, referralCode: null },
        data: { referralCode: code },
      });
      const current = await prisma.provider.findUnique({
        where: { id: providerId },
        select: { referralCode: true },
      });
      if (current?.referralCode) return current.referralCode;
    } catch (error) {
      if (!(error instanceof Error) || !('code' in error) || error.code !== 'P2002') {
        throw error;
      }
    }
  }
  throw new Error('Não foi possível gerar o link de indicação.');
}

async function conversationForProvider(conversationId: string, providerId: string) {
  return prisma.driverConversation.findFirst({
    where: {
      id: conversationId,
      OR: [{ firstProviderId: providerId }, { secondProviderId: providerId }],
    },
    include: {
      firstProvider: { select: publicProviderSelect },
      secondProvider: { select: publicProviderSelect },
    },
  });
}

const publicProviderSelect = {
  id: true,
  vehicleType: true,
  vehicleModel: true,
  ratingAvg: true,
  ratingCount: true,
  bio: true,
  user: { select: { id: true, name: true, avatarUrl: true, createdAt: true } },
} as const;

const connectionInclude = {
  firstProvider: { select: publicProviderSelect },
  secondProvider: { select: publicProviderSelect },
  requestedByProvider: { select: { userId: true } },
} as const;

type PublicDriverStats = {
  completedTrips: number;
  passengerCount: number;
  operatingCity: string | null;
};

function publicProvider(
  provider: {
    id: string;
    vehicleType: string | null;
    vehicleModel: string | null;
    ratingAvg: number;
    ratingCount: number;
    bio: string | null;
    user: {
      id: string;
      name: string;
      avatarUrl: string | null;
      createdAt: Date;
    };
  },
  stats?: PublicDriverStats,
) {
  return {
    id: provider.id,
    name: provider.user.name,
    avatarUrl: provider.user.avatarUrl,
    vehicleType: provider.vehicleType,
    vehicleModel: provider.vehicleModel,
    ratingAvg: provider.ratingAvg,
    ratingCount: provider.ratingCount,
    bio: provider.bio,
    ...(stats
      ? {
          ...stats,
          registeredAt: provider.user.createdAt.toISOString(),
        }
      : {}),
  };
}

async function publicDriverStats(providerIds: string[]) {
  const ids = [...new Set(providerIds)];
  const stats = new Map<string, PublicDriverStats>();
  for (const id of ids) {
    stats.set(id, {
      completedTrips: 0,
      passengerCount: 0,
      operatingCity: null,
    });
  }
  if (ids.length === 0) return stats;

  const [cityGroups, passengerGroups] = await Promise.all([
    prisma.$queryRaw<Array<{
      providerId: string;
      city: string | null;
      tripCount: bigint | number;
      latestTripAt: Date | null;
    }>>(Prisma.sql`
      SELECT "providerId",MIN(TRIM("city")) AS "city",COUNT(*) AS "tripCount",
             MAX("createdAt") AS "latestTripAt"
      FROM "ServiceRequest"
      WHERE "providerId" IN (${Prisma.join(ids)}) AND "status"='COMPLETED'
      GROUP BY "providerId",LOWER(COALESCE(TRIM("city"),''))
    `),
    prisma.$queryRaw<Array<{
      providerId: string;
      passengerCount: bigint | number;
    }>>(Prisma.sql`
      SELECT "providerId",COUNT(DISTINCT "clientId") AS "passengerCount"
      FROM "ServiceRequest"
      WHERE "providerId" IN (${Prisma.join(ids)}) AND "status"='COMPLETED'
      GROUP BY "providerId"
    `),
  ]);
  const cityCandidates = new Map<
    string,
    Map<string, { city: string; trips: number; latestTripAt: number }>
  >();

  for (const group of cityGroups) {
    const providerStats = stats.get(group.providerId);
    if (!providerStats) continue;
    providerStats.completedTrips += Number(group.tripCount);

    const city = group.city?.trim() ?? '';
    if (!city) continue;
    addCityBucket(
      cityCandidates,
      group.providerId,
      city,
      Number(group.tripCount),
      group.latestTripAt?.getTime() ?? 0,
    );
  }

  for (const group of passengerGroups) {
    const providerStats = stats.get(group.providerId);
    if (providerStats) providerStats.passengerCount = Number(group.passengerCount);
  }

  for (const [providerId, candidates] of cityCandidates) {
    const mostFrequentCity = [...candidates.values()].sort(
      (left, right) =>
        right.trips - left.trips ||
        right.latestTripAt - left.latestTripAt ||
        left.city.localeCompare(right.city, 'pt-BR'),
    )[0];
    const providerStats = stats.get(providerId);
    if (providerStats && mostFrequentCity) {
      providerStats.operatingCity = mostFrequentCity.city;
    }
  }
  return stats;
}

function addCityBucket(
  cityCandidates: Map<
    string,
    Map<string, { city: string; trips: number; latestTripAt: number }>
  >,
  providerId: string,
  city: string,
  trips: number,
  latestTripAt: number,
) {
  const byCity = cityCandidates.get(providerId) ?? new Map();
  const normalizedCity = city.toLocaleLowerCase('pt-BR');
  const current = byCity.get(normalizedCity);
  if (current) {
    current.trips += trips;
    if (latestTripAt > current.latestTripAt) {
      current.city = city;
      current.latestTripAt = latestTripAt;
    }
  } else {
    byCity.set(normalizedCity, { city, trips, latestTripAt });
  }
  cityCandidates.set(providerId, byCity);
}

async function sendNetworkNotification(input: {
  userId: string;
  dedupeKey: string;
  type: string;
  title: string;
  body: string;
  connectionId: string;
}) {
  try {
    await createRideNotification({
      userId: input.userId,
      dedupeKey: input.dedupeKey,
      type: input.type,
      title: input.title,
      body: input.body,
      metadata: { connectionId: input.connectionId },
    });
  } catch (error) {
    logger.warn('Falha ao registrar notificação da rede de motoristas', {
      connectionId: input.connectionId,
      userId: input.userId,
      error,
    });
  }
  liveHub.sendToUser(input.userId, 'driver-network:updated', {
    connectionId: input.connectionId,
    type: input.type,
  });
}

async function currentProvider(userId: string) {
  return prisma.provider.findUnique({
    where: { userId },
    select: { id: true, userId: true },
  });
}

router.get('/drivers/search', requireRole('CLIENT', 'PROVIDER'), asyncHandler(async (req, res) => {
  const query = typeof req.query.q === 'string' ? req.query.q.trim() : '';
  if (query.length < 2 || query.length > 80) {
    res.status(400).json({ error: 'Pesquise pelo menos 2 caracteres do nome.' });
    return;
  }
  const self = req.auth!.role === 'PROVIDER'
    ? await currentProvider(req.auth!.userId)
    : null;
  const providers = await prisma.provider.findMany({
    where: {
      id: self ? { not: self.id } : undefined,
      active: true,
      vehicleVerificationStatus: 'APPROVED',
      user: {
        active: true,
        verification: { is: { status: 'APPROVED' } },
        name: { contains: query, mode: 'insensitive' },
      },
    },
    select: publicProviderSelect,
    orderBy: { user: { name: 'asc' } },
    take: 30,
  });
  const stats = await publicDriverStats(providers.map((provider) => provider.id));
  res.json(providers.map((provider) => publicProvider(provider, stats.get(provider.id))));
}));

router.get('/favorite', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const client = await prisma.user.findUnique({
    where: { id: req.auth!.userId },
    select: {
      favoriteProvider: { select: publicProviderSelect },
    },
  });
  res.json({
    favorite: client?.favoriteProvider
      ? publicProvider(client.favoriteProvider)
      : null,
  });
}));

router.put('/favorite', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const parsed = z.object({ providerId: z.string().uuid().nullable() }).safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: 'Motorista favorito inválido.' });
    return;
  }
  if (parsed.data.providerId != null) {
    const provider = await prisma.provider.findFirst({
      where: {
        id: parsed.data.providerId,
        active: true,
        vehicleVerificationStatus: 'APPROVED',
        user: { active: true, verification: { is: { status: 'APPROVED' } } },
      },
      select: { id: true },
    });
    if (!provider) {
      res.status(404).json({ error: 'Motorista aprovado não encontrado.' });
      return;
    }
  }
  const client = await prisma.user.update({
    where: { id: req.auth!.userId },
    data: { favoriteProviderId: parsed.data.providerId },
    select: { favoriteProvider: { select: publicProviderSelect } },
  });
  res.json({
    favorite: client.favoriteProvider
      ? publicProvider(client.favoriteProvider)
      : null,
  });
}));

router.get('/connections', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await currentProvider(req.auth!.userId);
  if (!provider) {
    res.status(404).json({ error: 'Perfil de motorista não encontrado.' });
    return;
  }
  const connections = await prisma.driverNetworkConnection.findMany({
    where: {
      OR: [
        { firstProviderId: provider.id },
        { secondProviderId: provider.id },
      ],
    },
    include: connectionInclude,
    orderBy: { createdAt: 'desc' },
  });
  const counterpartProviders = connections.map((connection) =>
    connection.firstProviderId === provider.id
      ? connection.secondProvider
      : connection.firstProvider,
  );
  const stats = await publicDriverStats(
    counterpartProviders.map((counterpart) => counterpart.id),
  );
  const mapped = connections.map((connection) => {
    const counterpart = connection.firstProviderId === provider.id
      ? connection.secondProvider
      : connection.firstProvider;
    return {
      id: connection.id,
      status: connection.status,
      createdAt: connection.createdAt,
      requestedByMe: connection.requestedByProviderId === provider.id,
      counterpart: publicProvider(counterpart, stats.get(counterpart.id)),
    };
  });
  res.json({
    connections: mapped.filter((connection) => connection.status === 'ACTIVE'),
    incoming: mapped.filter((connection) =>
      connection.status === 'PENDING' && !connection.requestedByMe,
    ),
    outgoing: mapped.filter((connection) =>
      connection.status === 'PENDING' && connection.requestedByMe,
    ),
  });
}));

router.get('/profile', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await prisma.provider.findUnique({
    where: { userId: req.auth!.userId },
    include: { user: { select: { name: true, avatarUrl: true } } },
  });
  if (!provider) {
    res.status(404).json({ error: 'Perfil de motorista não encontrado.' });
    return;
  }
  res.json({
    id: provider.id,
    name: provider.user.name,
    avatarUrl: provider.user.avatarUrl,
    bio: provider.bio,
    vehicleType: provider.vehicleType,
    vehicleModel: provider.vehicleModel,
    ratingAvg: provider.ratingAvg,
    ratingCount: provider.ratingCount,
  });
}));

router.get('/conversations', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await currentProvider(req.auth!.userId);
  if (!provider) {
    res.status(404).json({ error: 'Perfil de motorista não encontrado.' });
    return;
  }
  const conversations = await prisma.driverConversation.findMany({
    where: { OR: [{ firstProviderId: provider.id }, { secondProviderId: provider.id }] },
    include: {
      firstProvider: { select: publicProviderSelect },
      secondProvider: { select: publicProviderSelect },
      messages: { orderBy: { createdAt: 'desc' }, take: 1 },
    },
    orderBy: { updatedAt: 'desc' },
  });
  res.json({
    conversations: conversations.map((conversation) => ({
      id: conversation.id,
      updatedAt: conversation.updatedAt,
      counterpart: publicProvider(
        conversation.firstProviderId === provider.id
          ? conversation.secondProvider
          : conversation.firstProvider,
      ),
      lastMessage: conversation.messages[0]
        ? {
            body: conversation.messages[0].body,
            createdAt: conversation.messages[0].createdAt,
            mine: conversation.messages[0].senderProviderId === provider.id,
          }
        : null,
    })),
  });
}));

router.post('/conversations', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const parsed = z.object({ providerId: z.string().uuid() }).safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: 'Informe o motorista da conversa.' });
    return;
  }
  const provider = await currentProvider(req.auth!.userId);
  const recipient = await prisma.provider.findUnique({
    where: { id: parsed.data.providerId },
    select: { id: true },
  });
  if (!provider || !recipient || provider.id === recipient.id) {
    res.status(404).json({ error: 'Motorista não encontrado.' });
    return;
  }
  const [firstProviderId, secondProviderId] = [provider.id, recipient.id].sort();
  const connection = await prisma.driverNetworkConnection.findUnique({
    where: { firstProviderId_secondProviderId: { firstProviderId, secondProviderId } },
    select: { status: true },
  });
  if (connection?.status !== 'ACTIVE') {
    res.status(403).json({ error: 'Conecte-se ao motorista antes de iniciar uma conversa.' });
    return;
  }
  const conversation = await prisma.driverConversation.upsert({
    where: { firstProviderId_secondProviderId: { firstProviderId, secondProviderId } },
    create: { firstProviderId, secondProviderId },
    update: {},
    select: { id: true },
  });
  res.status(201).json(conversation);
}));

router.get('/conversations/:id/messages', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await currentProvider(req.auth!.userId);
  if (!provider || !await conversationForProvider(req.params.id, provider.id)) {
    res.status(404).json({ error: 'Conversa não encontrada.' });
    return;
  }
  const messages = await prisma.driverMessage.findMany({
    where: { conversationId: req.params.id },
    orderBy: { createdAt: 'asc' },
    take: 100,
  });
  await prisma.driverMessage.updateMany({
    where: { conversationId: req.params.id, senderProviderId: { not: provider.id }, readAt: null },
    data: { readAt: new Date() },
  });
  res.json({
    messages: messages.map((message) => ({
      id: message.id,
      body: message.body,
      createdAt: message.createdAt,
      mine: message.senderProviderId === provider.id,
    })),
  });
}));

router.post('/conversations/:id/messages', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const parsed = z.object({ body: z.string().trim().min(1).max(2000) }).safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: 'A mensagem deve ter entre 1 e 2000 caracteres.' });
    return;
  }
  const provider = await currentProvider(req.auth!.userId);
  const conversation = provider
    ? await conversationForProvider(req.params.id, provider.id)
    : null;
  if (!provider || !conversation) {
    res.status(404).json({ error: 'Conversa não encontrada.' });
    return;
  }
  const message = await prisma.driverMessage.create({
    data: {
      conversationId: conversation.id,
      senderProviderId: provider.id,
      body: parsed.data.body,
    },
  });
  await prisma.driverConversation.update({
    where: { id: conversation.id },
    data: { updatedAt: new Date() },
  });
  const otherProvider = conversation.firstProviderId === provider.id
    ? conversation.secondProvider
    : conversation.firstProvider;
  await sendNetworkNotification({
    userId: otherProvider.user.id,
    dedupeKey: `DRIVER_MESSAGE:${message.id}`,
    type: 'DRIVER_MESSAGE',
    title: `Mensagem de ${provider.id === conversation.firstProviderId ? conversation.firstProvider.user.name : conversation.secondProvider.user.name}`,
    body: parsed.data.body.slice(0, 120),
    connectionId: conversation.id,
  });
  res.status(201).json({
    id: message.id,
    body: message.body,
    createdAt: message.createdAt,
    mine: true,
  });
}));

router.get('/referral/dashboard', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await currentProvider(req.auth!.userId);
  if (!provider) {
    res.status(404).json({ error: 'Perfil de motorista não encontrado.' });
    return;
  }
  const code = await ensureReferralCode(provider.id);
  const [clicks, signups, activeUsers] = await Promise.all([
    prisma.driverReferralClick.count({ where: { providerId: provider.id } }),
    prisma.driverReferralSignup.count({ where: { providerId: provider.id } }),
    prisma.driverReferralSignup.count({
      where: { providerId: provider.id, user: { active: true } },
    }),
  ]);
  res.json({
    code,
    link: `https://velodireto-passageiro.pages.dev/register?ref=${encodeURIComponent(code)}`,
    clicks,
    signups,
    activeUsers,
  });
}));

router.post('/connections', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const parsed = z.object({ providerId: z.string().uuid() }).safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: 'Informe o motorista que deseja convidar.' });
    return;
  }
  const requester = await currentProvider(req.auth!.userId);
  if (!requester) {
    res.status(404).json({ error: 'Perfil de motorista não encontrado.' });
    return;
  }
  if (requester.id === parsed.data.providerId) {
    res.status(400).json({ error: 'Não é possível criar uma rede consigo mesmo.' });
    return;
  }
  const recipient = await prisma.provider.findFirst({
    where: {
      id: parsed.data.providerId,
      active: true,
      vehicleVerificationStatus: 'APPROVED',
      user: { active: true, verification: { is: { status: 'APPROVED' } } },
    },
    select: { id: true, userId: true },
  });
  if (!recipient) {
    res.status(404).json({ error: 'Motorista aprovado não encontrado.' });
    return;
  }
  const [firstProviderId, secondProviderId] = [requester.id, recipient.id].sort();
  const existing = await prisma.driverNetworkConnection.findUnique({
    where: { firstProviderId_secondProviderId: { firstProviderId, secondProviderId } },
    select: { id: true, status: true, requestedByProviderId: true },
  });
  if (existing) {
    const message = existing.status === 'ACTIVE'
      ? 'Vocês já fazem parte da mesma rede direta.'
      : existing.requestedByProviderId === requester.id
        ? 'O convite já está aguardando resposta.'
        : 'Este motorista já enviou um convite para você.';
    res.status(409).json({ error: message, connectionId: existing.id });
    return;
  }
  let connection;
  try {
    connection = await prisma.driverNetworkConnection.create({
      data: {
        firstProviderId,
        secondProviderId,
        requestedByProviderId: requester.id,
      },
    });
  } catch (error) {
    if (
      error instanceof Error &&
      'code' in error &&
      error.code === 'P2002'
    ) {
      res.status(409).json({ error: 'O convite ou a conexão já existe.' });
      return;
    }
    throw error;
  }
  await sendNetworkNotification({
    userId: recipient.userId,
    dedupeKey: `DRIVER_NETWORK_INVITATION:${connection.id}`,
    type: 'DRIVER_NETWORK_INVITATION',
    title: 'Convite para rede de motoristas',
    body: 'Um motorista quer compartilhar oportunidades de corrida com você.',
    connectionId: connection.id,
  });
  res.status(201).json({
    id: connection.id,
    status: connection.status,
    createdAt: connection.createdAt,
  });
}));

router.post('/connections/:id/respond', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const parsed = z.object({ accept: z.boolean() }).safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: 'Informe se deseja aceitar o convite.' });
    return;
  }
  const provider = await currentProvider(req.auth!.userId);
  if (!provider) {
    res.status(404).json({ error: 'Perfil de motorista não encontrado.' });
    return;
  }
  const connection = await prisma.driverNetworkConnection.findFirst({
    where: {
      id: req.params.id,
      status: 'PENDING',
      OR: [
        { firstProviderId: provider.id },
        { secondProviderId: provider.id },
      ],
      requestedByProviderId: { not: provider.id },
    },
    include: {
      requestedByProvider: { select: { userId: true } },
    },
  });
  if (!connection) {
    res.status(404).json({ error: 'Convite recebido não encontrado.' });
    return;
  }
  if (parsed.data.accept) {
    const updated = await prisma.driverNetworkConnection.updateMany({
      where: {
        id: connection.id,
        status: 'PENDING',
        OR: [
          { firstProviderId: provider.id },
          { secondProviderId: provider.id },
        ],
        requestedByProviderId: { not: provider.id },
      },
      data: { status: 'ACTIVE', respondedAt: new Date() },
    });
    if (updated.count !== 1) {
      res.status(409).json({ error: 'O convite já foi respondido.' });
      return;
    }
    await sendNetworkNotification({
      userId: connection.requestedByProvider.userId,
      dedupeKey: `DRIVER_NETWORK_ACCEPTED:${connection.id}`,
      type: 'DRIVER_NETWORK_ACCEPTED',
      title: 'Convite aceito',
      body: 'O motorista aceitou entrar na sua rede.',
      connectionId: connection.id,
    });
    res.json({ id: connection.id, status: 'ACTIVE' });
    return;
  }
  const deleted = await prisma.driverNetworkConnection.deleteMany({
    where: {
      id: connection.id,
      status: 'PENDING',
      OR: [
        { firstProviderId: provider.id },
        { secondProviderId: provider.id },
      ],
      requestedByProviderId: { not: provider.id },
    },
  });
  if (deleted.count !== 1) {
    res.status(409).json({ error: 'O convite já foi respondido.' });
    return;
  }
  await prisma.driverConversation.deleteMany({
    where: { firstProviderId: connection.firstProviderId, secondProviderId: connection.secondProviderId },
  });
  await sendNetworkNotification({
    userId: connection.requestedByProvider.userId,
    dedupeKey: `DRIVER_NETWORK_DECLINED:${connection.id}`,
    type: 'DRIVER_NETWORK_DECLINED',
    title: 'Convite recusado',
    body: 'O motorista recusou entrar na sua rede.',
    connectionId: connection.id,
  });
  res.status(204).end();
}));

router.delete('/connections/:id', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const provider = await currentProvider(req.auth!.userId);
  if (!provider) {
    res.status(404).json({ error: 'Perfil de motorista não encontrado.' });
    return;
  }
  const connection = await prisma.driverNetworkConnection.findFirst({
    where: {
      id: req.params.id,
      status: 'ACTIVE',
      OR: [
        { firstProviderId: provider.id },
        { secondProviderId: provider.id },
      ],
    },
    include: {
      firstProvider: { select: { userId: true } },
      secondProvider: { select: { userId: true } },
    },
  });
  if (!connection) {
    res.status(404).json({ error: 'Conexão direta não encontrada.' });
    return;
  }
  const deleted = await prisma.driverNetworkConnection.deleteMany({
    where: {
      id: connection.id,
      status: 'ACTIVE',
      OR: [
        { firstProviderId: provider.id },
        { secondProviderId: provider.id },
      ],
    },
  });
  if (deleted.count !== 1) {
    res.status(409).json({ error: 'A conexão já foi desfeita.' });
    return;
  }
  const otherUserId = connection.firstProviderId === provider.id
    ? connection.secondProvider.userId
    : connection.firstProvider.userId;
  const currentUserId = req.auth!.userId;
  await Promise.all([
    sendNetworkNotification({
      userId: currentUserId,
      dedupeKey: `DRIVER_NETWORK_REMOVED:${connection.id}:${currentUserId}`,
      type: 'DRIVER_NETWORK_REMOVED',
      title: 'Conexão removida',
      body: 'A conexão direta da rede foi desfeita.',
      connectionId: connection.id,
    }),
    sendNetworkNotification({
      userId: otherUserId,
      dedupeKey: `DRIVER_NETWORK_REMOVED:${connection.id}:${otherUserId}`,
      type: 'DRIVER_NETWORK_REMOVED',
      title: 'Conexão removida',
      body: 'O outro motorista desfez a conexão direta da rede.',
      connectionId: connection.id,
    }),
  ]);
  res.status(204).end();
}));

export default router;
