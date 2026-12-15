import type { D1Database } from '@cloudflare/workers-types';
import { containsProhibitedChatContent } from './lib/chatModeration';

export type WorkerUser = { id: string; role: string };
export type NetworkNotification = {
  dedupeKey: string;
  type: string;
  title: string;
  body: string;
  connectionId: string;
};

type JsonResponder = (body: unknown, status?: number) => Response;
type Notify = (userId: string, notification: NetworkNotification) => Promise<void>;
type Env = { DB: D1Database };

function publicProvider(
  row: Record<string, unknown>,
  includeVehicleRegistration = false,
) {
  return {
    id: row.id,
    name: row.name,
    avatarUrl: row.avatarUrl ?? null,
    bio: row.bio ?? null,
    vehicleType: row.vehicleType ?? null,
    vehicleModel: row.vehicleModel ?? null,
    ...(includeVehicleRegistration
      ? {
          vehicleBrand: row.vehicleBrand ?? null,
          vehicleYear: row.vehicleYear ?? null,
        }
      : {}),
    ratingAvg: row.ratingAvg ?? 0,
    ratingCount: row.ratingCount ?? 0,
    passengerFavoriteCount: row.passengerFavoriteCount ?? 0,
    completedTrips: row.completedTrips == null ? null : Number(row.completedTrips),
    passengerCount: row.passengerCount == null ? null : Number(row.passengerCount),
    registeredAt: row.registeredAt ?? null,
    operatingCity: row.operatingCity ?? null,
  };
}

function validProviderId(value: unknown): value is string {
  return typeof value === 'string'
    && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
}

async function readBody(request: Request): Promise<Record<string, unknown> | null> {
  try {
    const value = await request.json();
    return value && typeof value === 'object' && !Array.isArray(value)
      ? value as Record<string, unknown>
      : null;
  } catch {
    return null;
  }
}

async function currentProvider(env: Env, userId: string) {
  return env.DB.prepare('SELECT "id","userId" FROM "Provider" WHERE "userId"=? AND "active"=1 LIMIT 1')
    .bind(userId)
    .first<{ id: string; userId: string }>();
}

async function approvedProvider(env: Env, providerId: string) {
  return env.DB.prepare(`
    SELECT p."id",p."userId"
    FROM "Provider" p
    JOIN "User" u ON u."id"=p."userId"
    WHERE p."id"=? AND p."active"=1 AND p."vehicleVerificationStatus"='APPROVED'
      AND u."active"=1
      AND EXISTS (
        SELECT 1 FROM "VerificationCase" verification
        WHERE verification."userId"=u."id" AND verification."status"='APPROVED'
      )
    LIMIT 1
  `).bind(providerId).first<{ id: string; userId: string }>();
}

async function providerDetails(env: Env, providerId: string) {
  return env.DB.prepare(`
    SELECT p."id",p."vehicleType",p."vehicleBrand",p."vehicleModel",p."vehicleYear",
           p."ratingAvg",p."ratingCount",p."bio",
           u."id" AS "userId",COALESCE(NULLIF(p."displayName",''),u."name") AS "name",u."avatarUrl",
           u."createdAt" AS "registeredAt",
           (SELECT COUNT(*) FROM "ServiceRequest" trip
            WHERE trip."providerId"=p."id" AND trip."status"='COMPLETED') AS "completedTrips",
           (SELECT COUNT(DISTINCT trip."clientId") FROM "ServiceRequest" trip
            WHERE trip."providerId"=p."id" AND trip."status"='COMPLETED') AS "passengerCount",
           (SELECT MIN(TRIM(trip."city")) FROM "ServiceRequest" trip
            WHERE trip."providerId"=p."id" AND trip."status"='COMPLETED'
              AND COALESCE(TRIM(trip."city"),'')<>''
            GROUP BY lower(TRIM(trip."city"))
            ORDER BY COUNT(*) DESC,MAX(trip."createdAt") DESC LIMIT 1) AS "operatingCity",
           (SELECT COUNT(*) FROM "User" passenger WHERE passenger."favoriteProviderId"=p."id"
             AND passenger."role"='CLIENT' AND passenger."active"=1) AS "passengerFavoriteCount"
    FROM "Provider" p
    JOIN "User" u ON u."id"=p."userId"
    WHERE p."id"=?
    LIMIT 1
  `).bind(providerId).first<Record<string, unknown>>();
}

async function sendNotification(
  notify: Notify,
  userId: string,
  connectionId: string,
  type: string,
  title: string,
  body: string,
  keySuffix = '',
) {
  await notify(userId, {
    connectionId,
    dedupeKey: `DRIVER_NETWORK_${type}:${connectionId}${keySuffix ? `:${keySuffix}` : ''}`,
    type: `DRIVER_NETWORK_${type}`,
    title,
    body,
  });
}

export async function handleDriverNetworkRequest(
  path: string,
  request: Request,
  env: Env,
  user: WorkerUser,
  json: JsonResponder,
  notify: Notify,
  publish?: (
    userId: string,
    event: string,
    data: Record<string, unknown>,
  ) => Promise<void>,
): Promise<Response | null> {
  if (!path.startsWith('/driver-network/')) return null;
  if (!['CLIENT', 'PROVIDER'].includes(user.role)) return json({ error: 'Acesso negado' }, 403);

  if (path === '/driver-network/presence' && request.method === 'POST') {
    if (user.role !== 'PROVIDER') return json({ error: 'Acesso negado' }, 403);
    const input = await readBody(request);
    if (typeof input?.online !== 'boolean'
      || (input.typingTargetId != null && !validProviderId(input.typingTargetId))
      || (input.isTyping != null && typeof input.isTyping !== 'boolean')) {
      return json({ error: 'Estado de presença inválido.' }, 400);
    }
    const provider = await currentProvider(env, user.id);
    if (!provider) return json({ error: 'Perfil de motorista não encontrado.' }, 404);
    const targetId = input.online && input.isTyping === true
      && validProviderId(input.typingTargetId)
      ? input.typingTargetId
      : undefined;
    if (targetId) {
      const [conversation, group] = await Promise.all([
        env.DB.prepare(`
          SELECT c."id" FROM "DriverConversation" c
          JOIN "DriverNetworkConnection" n
            ON n."firstProviderId"=c."firstProviderId"
            AND n."secondProviderId"=c."secondProviderId" AND n."status"='ACTIVE'
          WHERE c."id"=? AND (c."firstProviderId"=? OR c."secondProviderId"=?) LIMIT 1
        `).bind(targetId, provider.id, provider.id).first(),
        env.DB.prepare(`
          SELECT "groupId" AS "id" FROM "DriverGroupMember"
          WHERE "groupId"=? AND "providerId"=? LIMIT 1
        `).bind(targetId, provider.id).first(),
      ]);
      if (!conversation && !group) {
        return json({ error: 'Conversa não encontrada.' }, 404);
      }
    }
    const previous = await env.DB.prepare(`
      SELECT "isOnline","typingTargetId","typingUntil"
      FROM "DriverNetworkPresence" WHERE "providerId"=? LIMIT 1
    `).bind(provider.id).first<{
      isOnline: number;
      typingTargetId: string | null;
      typingUntil: string | null;
    }>();
    const keepTyping = input.online && input.isTyping == null
      && previous?.typingUntil != null
      && Date.parse(previous.typingUntil) > Date.now();
    const effectiveTargetId = targetId ?? (keepTyping ? previous?.typingTargetId : null);
    const now = new Date();
    const timestamp = now.toISOString();
    const typingUntil = targetId || keepTyping
      ? new Date(now.getTime() + 5_000).toISOString()
      : null;
    await env.DB.prepare(`
      INSERT INTO "DriverNetworkPresence"
        ("providerId","lastSeenAt","isOnline","typingTargetId","typingUntil")
      VALUES (?,?,?,?,?)
      ON CONFLICT("providerId") DO UPDATE SET
        "lastSeenAt"=excluded."lastSeenAt",
        "isOnline"=excluded."isOnline",
        "typingTargetId"=excluded."typingTargetId",
        "typingUntil"=excluded."typingUntil"
    `).bind(
      provider.id,
      timestamp,
      input.online ? 1 : 0,
      effectiveTargetId ?? null,
      typingUntil,
    ).run();
    const presenceChanged = Boolean(previous?.isOnline) !== input.online;
    const typingChanged = targetId != null
      && (previous?.typingTargetId !== effectiveTargetId
        || !previous.typingUntil
        || Date.parse(previous.typingUntil) <= now.getTime());
    if (publish && (presenceChanged || typingChanged)) {
      const connections = await env.DB.prepare(`
        SELECT DISTINCT otherUser."id" AS "userId"
        FROM "DriverNetworkConnection" connection
        JOIN "Provider" otherProvider
          ON otherProvider."id"=CASE
            WHEN connection."firstProviderId"=? THEN connection."secondProviderId"
            ELSE connection."firstProviderId" END
        JOIN "User" otherUser ON otherUser."id"=otherProvider."userId"
        WHERE connection."status"='ACTIVE'
          AND (connection."firstProviderId"=? OR connection."secondProviderId"=?)
      `).bind(provider.id, provider.id, provider.id).all<{ userId: string }>();
      const groups = await env.DB.prepare(`
        SELECT DISTINCT u."id" AS "userId"
        FROM "DriverGroupMember" member
        JOIN "Provider" otherProvider ON otherProvider."id"=member."providerId"
        JOIN "User" u ON u."id"=otherProvider."userId"
        WHERE member."groupId" IN (
          SELECT "groupId" FROM "DriverGroupMember" WHERE "providerId"=?
        ) AND member."providerId"<>?
      `).bind(provider.id, provider.id).all<{ userId: string }>();
      const recipients = new Set([
        ...(connections.results ?? []).map(({ userId }) => userId),
        ...(groups.results ?? []).map(({ userId }) => userId),
      ]);
      await Promise.all([...recipients].map((userId) =>
        publish(userId, 'driver-network:presence', {
          providerId: provider.id,
          online: input.online,
          typingTargetId: effectiveTargetId ?? null,
          typingUntil,
        }),
      ));
    }
    return json({ online: input.online, lastSeenAt: timestamp, typingUntil });
  }

  if (path === '/driver-network/referral/dashboard' && request.method === 'GET') {
    if (user.role !== 'PROVIDER') return json({ error: 'Acesso negado' }, 403);
    const provider = await currentProvider(env, user.id);
    if (!provider) return json({ error: 'Perfil de motorista não encontrado.' }, 404);
    let row = await env.DB.prepare('SELECT "referralCode" FROM "Provider" WHERE "id"=?')
      .bind(provider.id).first<{ referralCode: string | null }>();
    for (let attempt = 0; !row?.referralCode && attempt < 3; attempt += 1) {
      const bytes = crypto.getRandomValues(new Uint8Array(8));
      const code = Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0')).join('');
      try {
        await env.DB.prepare('UPDATE "Provider" SET "referralCode"=? WHERE "id"=? AND "referralCode" IS NULL')
          .bind(code, provider.id).run();
        row = await env.DB.prepare('SELECT "referralCode" FROM "Provider" WHERE "id"=?')
          .bind(provider.id).first<{ referralCode: string | null }>();
      } catch (error) {
        if (!(error instanceof Error) || !/UNIQUE constraint failed/.test(error.message)) throw error;
      }
    }
    if (!row?.referralCode) return json({ error: 'Não foi possível gerar o link de indicação.' }, 500);
    const counts = await env.DB.prepare(`
      SELECT
        (SELECT COUNT(*) FROM "DriverReferralClick" WHERE "providerId"=?) AS "clicks",
        (SELECT COUNT(*) FROM "DriverReferralSignup" WHERE "providerId"=?) AS "signups",
        (SELECT COUNT(*) FROM "DriverReferralSignup" s
          JOIN "User" u ON u."id"=s."userId"
          WHERE s."providerId"=? AND u."active"=1) AS "activeUsers"
    `).bind(provider.id, provider.id, provider.id)
      .first<{ clicks: number; signups: number; activeUsers: number }>();
    return json({
      code: row.referralCode,
      link: `https://velodireto-passageiro.pages.dev/register?ref=${encodeURIComponent(row.referralCode)}`,
      clicks: counts?.clicks ?? 0,
      signups: counts?.signups ?? 0,
      activeUsers: counts?.activeUsers ?? 0,
    });
  }

  if (path === '/driver-network/conversations' && request.method === 'GET') {
    if (user.role !== 'PROVIDER') return json({ error: 'Acesso negado' }, 403);
    const provider = await currentProvider(env, user.id);
    if (!provider) return json({ error: 'Perfil de motorista não encontrado.' }, 404);
    const rows = await env.DB.prepare(`
      SELECT c."id",c."updatedAt",
        p."id" AS "counterpartId",p."vehicleType",p."vehicleModel",p."ratingAvg",p."ratingCount",p."bio",
        COALESCE(NULLIF(p."displayName",''),u."name") AS "name",u."avatarUrl",
        (SELECT m."body" FROM "DriverMessage" m WHERE m."conversationId"=c."id"
          ORDER BY m."createdAt" DESC LIMIT 1) AS "lastMessage",
        (SELECT m."createdAt" FROM "DriverMessage" m WHERE m."conversationId"=c."id"
          ORDER BY m."createdAt" DESC LIMIT 1) AS "lastMessageAt",
        (SELECT m."senderProviderId" FROM "DriverMessage" m WHERE m."conversationId"=c."id"
          ORDER BY m."createdAt" DESC LIMIT 1) AS "lastSenderProviderId",
        (SELECT m."kind" FROM "DriverMessage" m WHERE m."conversationId"=c."id"
          ORDER BY m."createdAt" DESC LIMIT 1) AS "lastMessageKind",
        (SELECT COUNT(*) FROM "DriverMessage" unread
          WHERE unread."conversationId"=c."id"
            AND unread."senderProviderId"<>?
            AND unread."readAt" IS NULL) AS "unreadCount",
        (SELECT presence."lastSeenAt" FROM "DriverNetworkPresence" presence
          WHERE presence."providerId"=CASE WHEN c."firstProviderId"=? THEN c."secondProviderId" ELSE c."firstProviderId" END
          LIMIT 1) AS "counterpartLastSeenAt",
        EXISTS (SELECT 1 FROM "DriverNetworkPresence" presence
          WHERE presence."providerId"=CASE WHEN c."firstProviderId"=? THEN c."secondProviderId" ELSE c."firstProviderId" END
            AND presence."isOnline"=1
            AND datetime(presence."lastSeenAt") >= datetime('now','-90 seconds')) AS "counterpartIsOnline",
        EXISTS (SELECT 1 FROM "DriverNetworkPresence" presence
          WHERE presence."providerId"=CASE WHEN c."firstProviderId"=? THEN c."secondProviderId" ELSE c."firstProviderId" END
            AND presence."typingTargetId"=c."id"
            AND datetime(presence."typingUntil") > datetime('now')) AS "counterpartIsTyping"
      FROM "DriverConversation" c
      JOIN "DriverNetworkConnection" n
        ON n."firstProviderId"=c."firstProviderId"
        AND n."secondProviderId"=c."secondProviderId" AND n."status"='ACTIVE'
      JOIN "Provider" p ON p."id"=CASE WHEN c."firstProviderId"=? THEN c."secondProviderId" ELSE c."firstProviderId" END
      JOIN "User" u ON u."id"=p."userId"
      WHERE c."firstProviderId"=? OR c."secondProviderId"=?
      ORDER BY c."updatedAt" DESC LIMIT 100
    `).bind(
      provider.id,
      provider.id,
      provider.id,
      provider.id,
      provider.id,
      provider.id,
      provider.id,
    ).all<Record<string, unknown>>();
    return json({
      conversations: (rows.results ?? []).map((row) => ({
        id: row.id,
        updatedAt: row.updatedAt,
        counterpart: {
          id: row.counterpartId,
          name: row.name,
          avatarUrl: row.avatarUrl ?? null,
          bio: row.bio ?? null,
          vehicleType: row.vehicleType ?? null,
          vehicleModel: row.vehicleModel ?? null,
          ratingAvg: row.ratingAvg ?? 0,
          ratingCount: row.ratingCount ?? 0,
          isOnline: Boolean(row.counterpartIsOnline),
          lastSeenAt: row.counterpartLastSeenAt ?? null,
          isTyping: Boolean(row.counterpartIsTyping),
        },
        lastMessage: row.lastMessage == null ? null : {
          body: row.lastMessage,
          kind: row.lastMessageKind ?? 'TEXT',
          createdAt: row.lastMessageAt,
          mine: row.lastSenderProviderId === provider.id,
        },
        unreadCount: Number(row.unreadCount ?? 0),
      })),
    });
  }

  if (path === '/driver-network/conversations' && request.method === 'POST') {
    if (user.role !== 'PROVIDER') return json({ error: 'Acesso negado' }, 403);
    const input = await readBody(request);
    if (!input || !validProviderId(input.providerId)) {
      return json({ error: 'Informe o motorista da conversa.' }, 400);
    }
    const provider = await currentProvider(env, user.id);
    if (!provider) return json({ error: 'Perfil de motorista não encontrado.' }, 404);
    if (provider.id === input.providerId) return json({ error: 'Não é possível conversar consigo mesmo.' }, 400);
    const [firstProviderId, secondProviderId] = [provider.id, input.providerId].sort();
    const connection = await env.DB.prepare(`
      SELECT "id" FROM "DriverNetworkConnection"
      WHERE "firstProviderId"=? AND "secondProviderId"=? AND "status"='ACTIVE' LIMIT 1
    `).bind(firstProviderId, secondProviderId).first();
    if (!connection) return json({ error: 'Conecte-se ao motorista antes de iniciar uma conversa.' }, 403);
    const now = new Date().toISOString();
    const id = crypto.randomUUID();
    await env.DB.prepare(`
      INSERT INTO "DriverConversation" ("id","firstProviderId","secondProviderId","createdAt","updatedAt")
      VALUES (?,?,?,?,?) ON CONFLICT("firstProviderId","secondProviderId") DO NOTHING
    `).bind(id, firstProviderId, secondProviderId, now, now).run();
    const conversation = await env.DB.prepare(`
      SELECT "id" FROM "DriverConversation" WHERE "firstProviderId"=? AND "secondProviderId"=? LIMIT 1
    `).bind(firstProviderId, secondProviderId).first<{ id: string }>();
    if (!conversation) throw new Error('Não foi possível criar a conversa.');
    return json({ id: conversation.id }, 201);
  }

  const messagesMatch = path.match(/^\/driver-network\/conversations\/([0-9a-f-]+)\/messages$/i);
  if (messagesMatch && request.method === 'GET') {
    if (user.role !== 'PROVIDER') return json({ error: 'Acesso negado' }, 403);
    const provider = await currentProvider(env, user.id);
    if (!provider) return json({ error: 'Perfil de motorista não encontrado.' }, 404);
    const conversation = await env.DB.prepare(`
      SELECT c."id",c."firstProviderId",c."secondProviderId"
      FROM "DriverConversation" c
      JOIN "DriverNetworkConnection" n
        ON n."firstProviderId"=c."firstProviderId" AND n."secondProviderId"=c."secondProviderId" AND n."status"='ACTIVE'
      WHERE c."id"=? AND (c."firstProviderId"=? OR c."secondProviderId"=?) LIMIT 1
    `).bind(messagesMatch[1], provider.id, provider.id).first();
    if (!conversation) return json({ error: 'Conversa não encontrada.' }, 404);
    const presence = await env.DB.prepare(`
      SELECT presence."lastSeenAt",
        CASE WHEN presence."isOnline"=1
          AND datetime(presence."lastSeenAt") >= datetime('now','-90 seconds')
          THEN 1 ELSE 0 END AS "isOnline",
        EXISTS (SELECT 1 FROM "DriverNetworkPresence" typing
          WHERE typing."providerId"=presence."providerId"
            AND typing."typingTargetId"=? AND datetime(typing."typingUntil") > datetime('now'))
          AS "isTyping"
      FROM "DriverConversation" c
      LEFT JOIN "DriverNetworkPresence" presence
        ON presence."providerId"=CASE WHEN c."firstProviderId"=? THEN c."secondProviderId" ELSE c."firstProviderId" END
      WHERE c."id"=? LIMIT 1
    `).bind(messagesMatch[1], provider.id, messagesMatch[1])
      .first<{ lastSeenAt: string | null; isOnline: number; isTyping: number }>();
    const now = new Date().toISOString();
    const [result] = await env.DB.batch<Record<string, unknown>>([
      env.DB.prepare(`
        SELECT "id","body","kind","mediaId","locationLat","locationLng","senderProviderId","createdAt",
          "mediaContentType","readAt"
        FROM (
          SELECT message."id",message."body",message."kind",message."mediaId",
            message."locationLat",message."locationLng",message."senderProviderId",message."createdAt",
            (SELECT media."contentType" FROM "DriverNetworkMedia" media
              WHERE media."id"=message."mediaId") AS "mediaContentType",
            message."readAt"
          FROM "DriverMessage" message WHERE message."conversationId"=?
          ORDER BY message."createdAt" DESC LIMIT 100
        ) ORDER BY "createdAt" ASC
      `).bind(messagesMatch[1]),
      env.DB.prepare(`
        UPDATE "DriverMessage" SET "readAt"=?
        WHERE "conversationId"=? AND "senderProviderId"<>? AND "readAt" IS NULL
      `).bind(now, messagesMatch[1], provider.id),
      env.DB.prepare(
        `UPDATE "Notification" SET "readAt"=?
         WHERE "userId"=? AND "type"='DRIVER_MESSAGE'
           AND "dedupeKey" LIKE ? AND "readAt" IS NULL`,
      ).bind(
        now,
        user.id,
        `DRIVER_MESSAGE:${messagesMatch[1]}:%`,
      ),
    ]);
    return json({
      presence: {
        isOnline: Boolean(presence?.isOnline),
        lastSeenAt: presence?.lastSeenAt ?? null,
        isTyping: Boolean(presence?.isTyping),
      },
      messages: (result.results ?? []).map((message) => ({
        id: message.id,
        body: message.body,
        kind: message.kind,
        mediaId: message.mediaId ?? null,
        mediaContentType: message.mediaContentType ?? null,
        readAt: message.readAt ?? null,
        mediaUrl: message.mediaId ? `/driver-network/media/${message.mediaId}` : null,
        locationLat: message.locationLat ?? null,
        locationLng: message.locationLng ?? null,
        createdAt: message.createdAt,
        mine: message.senderProviderId === provider.id,
      })),
    });
  }

  if (messagesMatch && request.method === 'POST') {
    if (user.role !== 'PROVIDER') return json({ error: 'Acesso negado' }, 403);
    const input = await readBody(request);
    const kind = typeof input?.kind === 'string' ? input.kind : 'TEXT';
    const messageBody = typeof input?.body === 'string' ? input.body.trim() : '';
    if (!['TEXT', 'IMAGE', 'AUDIO', 'VIDEO', 'DOCUMENT', 'LOCATION'].includes(kind)) {
      return json({ error: 'Tipo de mensagem inválido.' }, 400);
    }
    if (kind === 'TEXT' && (messageBody.length < 1 || messageBody.length > 2000)) {
      return json({ error: 'A mensagem deve ter entre 1 e 2000 caracteres.' }, 400);
    }
    if (kind === 'LOCATION' && (typeof input?.locationLat !== 'number'
      || typeof input.locationLng !== 'number' || input.locationLat < -90
      || input.locationLat > 90 || input.locationLng < -180 || input.locationLng > 180)) {
      return json({ error: 'Informe uma localização válida.' }, 400);
    }
    const provider = await currentProvider(env, user.id);
    if (!provider) return json({ error: 'Perfil de motorista não encontrado.' }, 404);
    let media: { id: string } | null = null;
    if (kind === 'IMAGE' || kind === 'AUDIO' || kind === 'VIDEO' || kind === 'DOCUMENT') {
      if (!validProviderId(input?.mediaId)) return json({ error: 'Arquivo de mídia inválido.' }, 400);
      media = await env.DB.prepare(`
        SELECT "id" FROM "DriverNetworkMedia"
        WHERE "id"=? AND "uploaderProviderId"=? AND "mediaType"=? AND "status"='READY'
          AND NOT EXISTS (SELECT 1 FROM "DriverMessage" WHERE "mediaId"=?)
          AND NOT EXISTS (SELECT 1 FROM "DriverGroupMessage" WHERE "mediaId"=?)
          AND NOT EXISTS (SELECT 1 FROM "DriverPostPhoto" WHERE "mediaId"=?)
      `).bind(input.mediaId, provider.id, kind, input.mediaId, input.mediaId, input.mediaId)
        .first<{ id: string }>();
      if (!media) return json({ error: 'Arquivo de mídia indisponível.' }, 400);
    }
    const conversation = await env.DB.prepare(`
      SELECT c."id",c."firstProviderId",c."secondProviderId",
        firstUser."id" AS "firstUserId",firstUser."name" AS "firstName",
        secondUser."id" AS "secondUserId",secondUser."name" AS "secondName"
      FROM "DriverConversation" c
      JOIN "DriverNetworkConnection" n
        ON n."firstProviderId"=c."firstProviderId" AND n."secondProviderId"=c."secondProviderId" AND n."status"='ACTIVE'
      JOIN "Provider" firstProvider ON firstProvider."id"=c."firstProviderId"
      JOIN "User" firstUser ON firstUser."id"=firstProvider."userId"
      JOIN "Provider" secondProvider ON secondProvider."id"=c."secondProviderId"
      JOIN "User" secondUser ON secondUser."id"=secondProvider."userId"
      WHERE c."id"=? AND (c."firstProviderId"=? OR c."secondProviderId"=?) LIMIT 1
    `).bind(messagesMatch[1], provider.id, provider.id)
      .first<Record<string, unknown>>();
    if (!conversation) return json({ error: 'Conversa não encontrada.' }, 404);
    if (
    kind === 'TEXT' &&
    await containsProhibitedChatContent(env.DB, messageBody)
    ) {
    return json(
      {
        code: 'CHAT_CONTENT_BLOCKED',
        error: 'Esta mensagem parece conter linguagem inadequada. Revise o texto para continuar.',
      },
      422,
    );
    }
    const now = new Date().toISOString();
    const id = crypto.randomUUID();
    await env.DB.batch([
      env.DB.prepare(`
        INSERT INTO "DriverMessage"
          ("id","conversationId","senderProviderId","body","kind","mediaId","locationLat","locationLng","createdAt")
        VALUES (?,?,?,?,?,?,?,?,?)
      `).bind(
        id,
        conversation.id,
        provider.id,
        kind === 'TEXT' ? messageBody : kind === 'LOCATION' ? 'Localização atual compartilhada' : `Arquivo de ${kind.toLowerCase()}`,
        kind,
        media?.id ?? null,
        kind === 'LOCATION' ? input?.locationLat : null,
        kind === 'LOCATION' ? input?.locationLng : null,
        now,
      ),
      env.DB.prepare('UPDATE "DriverConversation" SET "updatedAt"=? WHERE "id"=?')
        .bind(now, conversation.id),
    ]);
    const isFirst = conversation.firstProviderId === provider.id;
    const recipientId = isFirst ? conversation.secondUserId : conversation.firstUserId;
    const senderName = isFirst ? conversation.firstName : conversation.secondName;
    await notify(String(recipientId), {
      dedupeKey: `DRIVER_MESSAGE:${conversation.id}:${id}`,
      type: 'DRIVER_MESSAGE',
      title: `Mensagem de ${String(senderName)}`,
      body: (kind === 'TEXT' ? messageBody : kind === 'LOCATION' ? 'Localização compartilhada' : `Arquivo de ${kind.toLowerCase()}`).slice(0, 120),
      connectionId: String(conversation.id),
    });
    if (publish) {
      await Promise.all([String(recipientId), user.id].map((userId) =>
        publish(userId, 'driver-network:updated', {
          type: 'DRIVER_MESSAGE',
          connectionId: conversation.id,
          messageId: id,
        }),
      ));
    }
    return json({
      id,
      body: kind === 'TEXT' ? messageBody : kind === 'LOCATION' ? 'Localização atual compartilhada' : `Arquivo de ${kind.toLowerCase()}`,
      kind,
      mediaId: media?.id ?? null,
      mediaUrl: media ? `/driver-network/media/${media.id}` : null,
      locationLat: kind === 'LOCATION' ? input?.locationLat : null,
      locationLng: kind === 'LOCATION' ? input?.locationLng : null,
      createdAt: now,
      mine: true,
    }, 201);
  }

  if (path === '/driver-network/drivers/search' && request.method === 'GET') {
    const query = (new URL(request.url).searchParams.get('q') ?? '').trim();
    if (query.length < 2 || query.length > 80) {
      return json({ error: 'Pesquise pelo menos 2 caracteres do nome.' }, 400);
    }
    const self = user.role === 'PROVIDER' ? await currentProvider(env, user.id) : null;
    const rows = await env.DB.prepare(`
      SELECT p."id",p."vehicleType",p."vehicleBrand",p."vehicleModel",p."vehicleYear",
             p."ratingAvg",p."ratingCount",p."bio",
             u."id" AS "userId",COALESCE(NULLIF(p."displayName",''),u."name") AS "name",
             u."avatarUrl",u."createdAt" AS "registeredAt",
             (SELECT COUNT(*) FROM "ServiceRequest" trip
              WHERE trip."providerId"=p."id" AND trip."status"='COMPLETED') AS "completedTrips",
             (SELECT COUNT(DISTINCT trip."clientId") FROM "ServiceRequest" trip
              WHERE trip."providerId"=p."id" AND trip."status"='COMPLETED') AS "passengerCount",
             (SELECT MIN(TRIM(trip."city")) FROM "ServiceRequest" trip
              WHERE trip."providerId"=p."id" AND trip."status"='COMPLETED'
                AND COALESCE(TRIM(trip."city"),'')<>''
              GROUP BY lower(TRIM(trip."city"))
              ORDER BY COUNT(*) DESC,MAX(trip."createdAt") DESC LIMIT 1) AS "operatingCity",
             (SELECT COUNT(*) FROM "User" passenger
              WHERE passenger."favoriteProviderId"=p."id" AND passenger."role"='CLIENT'
                AND passenger."active"=1) AS "passengerFavoriteCount"
      FROM "Provider" p
      JOIN "User" u ON u."id"=p."userId"
      WHERE p."active"=1 AND p."vehicleVerificationStatus"='APPROVED'
        AND u."active"=1
        AND EXISTS (
          SELECT 1 FROM "VerificationCase" verification
          WHERE verification."userId"=u."id" AND verification."status"='APPROVED'
        )
        AND lower(COALESCE(NULLIF(p."displayName",''),u."name")) LIKE lower(?)
        AND (? IS NULL OR p."id"<>?)
      ORDER BY COALESCE(NULLIF(p."displayName",''),u."name") COLLATE NOCASE ASC
      LIMIT 30
    `).bind(`%${query}%`, self?.id ?? null, self?.id ?? null).all<Record<string, unknown>>();
    return json((rows.results ?? []).map((row) => publicProvider(row, true)));
  }

  if (path === '/driver-network/favorite' && request.method === 'GET') {
    if (user.role !== 'CLIENT') return json({ error: 'Acesso negado' }, 403);
    const row = await env.DB.prepare(`
      SELECT p."id",p."vehicleType",p."vehicleModel",p."ratingAvg",p."ratingCount",
             u."id" AS "userId",COALESCE(NULLIF(p."displayName",''),u."name") AS "name",
             u."avatarUrl"
      FROM "User" client
      LEFT JOIN "Provider" p ON p."id"=client."favoriteProviderId"
      LEFT JOIN "User" u ON u."id"=p."userId"
      WHERE client."id"=?
    `).bind(user.id).first<Record<string, unknown>>();
    return json({ favorite: row?.id ? publicProvider(row) : null });
  }

  if (path === '/driver-network/favorite' && request.method === 'PUT') {
    if (user.role !== 'CLIENT') return json({ error: 'Acesso negado' }, 403);
    const input = await readBody(request);
    if (!input || (input.providerId !== null && !validProviderId(input.providerId))) {
      return json({ error: 'Motorista favorito inválido.' }, 400);
    }
    if (input.providerId != null && !await approvedProvider(env, input.providerId)) {
      return json({ error: 'Motorista aprovado não encontrado.' }, 404);
    }
    await env.DB.prepare('UPDATE "User" SET "favoriteProviderId"=?,"updatedAt"=? WHERE "id"=?')
      .bind(input.providerId, new Date().toISOString(), user.id).run();
    const row = input.providerId == null ? null : await providerDetails(env, input.providerId);
    return json({ favorite: row ? publicProvider(row) : null });
  }

  if (path === '/driver-network/connections' && request.method === 'GET') {
    if (user.role !== 'PROVIDER') return json({ error: 'Acesso negado' }, 403);
    const provider = await currentProvider(env, user.id);
    if (!provider) return json({ error: 'Perfil de motorista não encontrado.' }, 404);
    const result = await env.DB.prepare(`
      SELECT c."id",c."status",c."createdAt",c."requestedByProviderId",c."respondedAt",
             c."respondedAt",
             CASE WHEN c."firstProviderId"=? THEN c."secondProviderId" ELSE c."firstProviderId" END AS "counterpartId"
      FROM "DriverNetworkConnection" c
      WHERE c."firstProviderId"=? OR c."secondProviderId"=?
      ORDER BY c."createdAt" DESC
    `).bind(provider.id, provider.id, provider.id)
      .all<Record<string, unknown>>();
    const mapped = await Promise.all((result.results ?? []).map(async (connection) => {
      const counterpart = await providerDetails(env, String(connection.counterpartId));
      if (!counterpart) return null;
      return {
        id: connection.id,
        status: connection.status,
        createdAt: connection.respondedAt ?? connection.createdAt,
        requestedByMe: connection.requestedByProviderId === provider.id,
        counterpart: publicProvider(counterpart, true),
      };
    }));
    const connections = mapped.filter((entry): entry is NonNullable<typeof entry> => entry !== null);
    return json({
      connections: connections.filter((entry) => entry.status === 'ACTIVE'),
      incoming: connections.filter((entry) => entry.status === 'PENDING' && !entry.requestedByMe),
      outgoing: connections.filter((entry) => entry.status === 'PENDING' && entry.requestedByMe),
    });
  }

  if (path === '/driver-network/connections' && request.method === 'POST') {
    if (user.role !== 'PROVIDER') return json({ error: 'Acesso negado' }, 403);
    const input = await readBody(request);
    if (!input || !validProviderId(input.providerId)) {
      return json({ error: 'Informe o motorista que deseja convidar.' }, 400);
    }
    const requester = await currentProvider(env, user.id);
    if (!requester) return json({ error: 'Perfil de motorista não encontrado.' }, 404);
    if (requester.id === input.providerId) {
      return json({ error: 'Não é possível criar uma rede consigo mesmo.' }, 400);
    }
    const recipient = await approvedProvider(env, input.providerId);
    if (!recipient) return json({ error: 'Motorista aprovado não encontrado.' }, 404);

    const [firstProviderId, secondProviderId] = [requester.id, recipient.id].sort();
    const existing = await env.DB.prepare(`
      SELECT "id","status","requestedByProviderId"
      FROM "DriverNetworkConnection"
      WHERE "firstProviderId"=? AND "secondProviderId"=?
    `).bind(firstProviderId, secondProviderId)
      .first<{ id: string; status: string; requestedByProviderId: string }>();
    if (existing) {
      const message = existing.status === 'ACTIVE'
        ? 'Vocês já fazem parte da mesma rede direta.'
        : existing.requestedByProviderId === requester.id
          ? 'O convite já está aguardando resposta.'
          : 'Este motorista já enviou um convite para você.';
      return json({ error: message, connectionId: existing.id }, 409);
    }

    const connectionId = crypto.randomUUID();
    const createdAt = new Date().toISOString();
    try {
      await env.DB.prepare(`
        INSERT INTO "DriverNetworkConnection"
          ("id","firstProviderId","secondProviderId","requestedByProviderId","status","createdAt")
        VALUES (?,?,?,?,?,?)
      `).bind(connectionId, firstProviderId, secondProviderId, requester.id, 'PENDING', createdAt).run();
    } catch (error) {
      if (error instanceof Error && /UNIQUE constraint failed/.test(error.message)) {
        return json({ error: 'O convite ou a conexão já existe.' }, 409);
      }
      throw error;
    }
    await sendNotification(notify, recipient.userId, connectionId, 'INVITATION',
      'Convite para rede de motoristas',
      'Um motorista quer compartilhar oportunidades de corrida com você.');
    return json({ id: connectionId, status: 'PENDING', createdAt }, 201);
  }

  const respondMatch = path.match(/^\/driver-network\/connections\/([0-9a-f-]+)\/respond$/i);
  if (respondMatch && request.method === 'POST') {
    if (user.role !== 'PROVIDER') return json({ error: 'Acesso negado' }, 403);
    const input = await readBody(request);
    if (!input || typeof input.accept !== 'boolean') {
      return json({ error: 'Informe se deseja aceitar o convite.' }, 400);
    }
    const provider = await currentProvider(env, user.id);
    if (!provider) return json({ error: 'Perfil de motorista não encontrado.' }, 404);
    const connection = await env.DB.prepare(`
      SELECT c."id",c."requestedByProviderId",requester."userId" AS "requesterUserId"
      FROM "DriverNetworkConnection" c
      JOIN "Provider" requester ON requester."id"=c."requestedByProviderId"
      WHERE c."id"=? AND c."status"='PENDING'
        AND c."requestedByProviderId"<>?
        AND (c."firstProviderId"=? OR c."secondProviderId"=?)
      LIMIT 1
    `).bind(respondMatch[1], provider.id, provider.id, provider.id)
      .first<{ id: string; requestedByProviderId: string; requesterUserId: string }>();
    if (!connection) return json({ error: 'Convite recebido não encontrado.' }, 404);

    const result = input.accept
      ? await env.DB.prepare(`
          UPDATE "DriverNetworkConnection" SET "status"='ACTIVE',"respondedAt"=?
          WHERE "id"=? AND "status"='PENDING' AND "requestedByProviderId"<>?
        `).bind(new Date().toISOString(), connection.id, provider.id).run()
      : await env.DB.prepare(`
          DELETE FROM "DriverNetworkConnection"
          WHERE "id"=? AND "status"='PENDING' AND "requestedByProviderId"<>?
        `).bind(connection.id, provider.id).run();
    if ((result.meta?.changes ?? 0) !== 1) {
      return json({ error: 'O convite já foi respondido.' }, 409);
    }
    if (input.accept) {
      await sendNotification(notify, connection.requesterUserId, connection.id, 'ACCEPTED',
        'Convite aceito', 'O motorista aceitou entrar na sua rede.');
      return json({ id: connection.id, status: 'ACTIVE' });
    }
    await sendNotification(notify, connection.requesterUserId, connection.id, 'DECLINED',
      'Convite recusado', 'O motorista recusou entrar na sua rede.');
    return new Response(null, { status: 204 });
  }

  const deleteMatch = path.match(/^\/driver-network\/connections\/([0-9a-f-]+)$/i);
  if (deleteMatch && request.method === 'DELETE') {
    if (user.role !== 'PROVIDER') return json({ error: 'Acesso negado' }, 403);
    const provider = await currentProvider(env, user.id);
    if (!provider) return json({ error: 'Perfil de motorista não encontrado.' }, 404);
    const connection = await env.DB.prepare(`
      SELECT c."id",c."firstProviderId",c."secondProviderId",
             firstProvider."userId" AS "firstUserId",secondProvider."userId" AS "secondUserId"
      FROM "DriverNetworkConnection" c
      JOIN "Provider" firstProvider ON firstProvider."id"=c."firstProviderId"
      JOIN "Provider" secondProvider ON secondProvider."id"=c."secondProviderId"
      WHERE c."id"=? AND c."status"='ACTIVE'
        AND (c."firstProviderId"=? OR c."secondProviderId"=?)
      LIMIT 1
    `).bind(deleteMatch[1], provider.id, provider.id)
      .first<{
        id: string;
        firstProviderId: string;
        secondProviderId: string;
        firstUserId: string;
        secondUserId: string;
      }>();
    if (!connection) return json({ error: 'Conexão direta não encontrada.' }, 404);
    const removed = await env.DB.prepare(`
      DELETE FROM "DriverNetworkConnection"
      WHERE "id"=? AND "status"='ACTIVE'
        AND ("firstProviderId"=? OR "secondProviderId"=?)
    `).bind(connection.id, provider.id, provider.id).run();
    if ((removed.meta?.changes ?? 0) !== 1) {
      return json({ error: 'A conexão já foi desfeita.' }, 409);
    }
    await env.DB.prepare(`
      DELETE FROM "DriverConversation"
      WHERE "firstProviderId"=? AND "secondProviderId"=?
    `).bind(connection.firstProviderId, connection.secondProviderId).run();
    const otherUserId = connection.firstProviderId === provider.id
      ? connection.secondUserId
      : connection.firstUserId;
    await Promise.all([
      sendNotification(notify, user.id, connection.id, 'REMOVED',
        'Conexão removida', 'A conexão direta da rede foi desfeita.', user.id),
      sendNotification(notify, otherUserId, connection.id, 'REMOVED',
        'Conexão removida', 'O outro motorista desfez a conexão direta da rede.', otherUserId),
    ]);
    return new Response(null, { status: 204 });
  }

  return null;
}
