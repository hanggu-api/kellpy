import type { Ai, D1Database, R2Bucket } from '@cloudflare/workers-types';
import { containsProhibitedChatContent } from './lib/chatModeration';

type RideChatEnv = { DB: D1Database; ASSETS_BUCKET: R2Bucket; AI: Ai };
type RideChatUser = { id: string; role: string };
type JsonResponder = (body: unknown, status?: number) => Response;
type RidePublisher = (
  serviceId: string,
  event: string,
  data: Record<string, unknown>,
) => Promise<void>;
type RideChatNotifier = (
  userId: string,
  notification: {
    type: string;
    title: string;
    body: string;
    serviceId: string;
    dedupeKey: string;
    metadata: Record<string, unknown>;
    extraData: Record<string, string>;
  },
) => Promise<boolean>;

const activeStatuses = ['ACCEPTED', 'MISSED_PICKUP', 'ARRIVED', 'IN_PROGRESS'];
const imageLimits: Record<string, number> = {
  'image/jpeg': 10 * 1024 * 1024,
  'image/png': 10 * 1024 * 1024,
  'image/webp': 10 * 1024 * 1024,
};
const mediaLimits: Record<string, Record<string, number>> = {
  AUDIO: {
    'audio/aac': 20 * 1024 * 1024,
    'audio/m4a': 20 * 1024 * 1024,
    'audio/mpeg': 20 * 1024 * 1024,
    'audio/mp4': 20 * 1024 * 1024,
    'audio/ogg': 20 * 1024 * 1024,
    'audio/wav': 20 * 1024 * 1024,
    'audio/webm': 20 * 1024 * 1024,
  },
  VIDEO: {
    'video/mp4': 25 * 1024 * 1024,
    'video/quicktime': 25 * 1024 * 1024,
    'video/webm': 25 * 1024 * 1024,
  },
  DOCUMENT: {
    'application/pdf': 20 * 1024 * 1024,
    'application/msword': 20 * 1024 * 1024,
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document':
      20 * 1024 * 1024,
  },
};

type RideContext = {
  id: string;
  clientId: string;
  providerId: string | null;
  providerUserId: string | null;
  status: string;
  clientName: string;
  providerName: string | null;
};

async function bodyOf(
  request: Request,
): Promise<Record<string, unknown> | null> {
  try {
    const body = await request.json();
    return body && typeof body === 'object' && !Array.isArray(body)
      ? (body as Record<string, unknown>)
      : null;
  } catch {
    return null;
  }
}

function isUuid(value: unknown): value is string {
  return (
    typeof value === 'string' &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
      value,
    )
  );
}

async function rideContext(
  env: RideChatEnv,
  serviceId: string,
  user: RideChatUser,
  json: JsonResponder,
): Promise<RideContext | Response> {
  if (!['CLIENT', 'PROVIDER'].includes(user.role)) {
    return json({ error: 'Acesso permitido somente ao passageiro e motorista da corrida.' }, 403);
  }
  const service = await env.DB.prepare(`
    SELECT service."id",service."clientId",service."providerId",service."status",
      client."name" AS "clientName",provider."userId" AS "providerUserId",
      COALESCE(NULLIF(provider."displayName",''),providerUser."name") AS "providerName"
    FROM "ServiceRequest" service
    JOIN "User" client ON client."id"=service."clientId"
    LEFT JOIN "Provider" provider ON provider."id"=service."providerId"
    LEFT JOIN "User" providerUser ON providerUser."id"=provider."userId"
    WHERE service."id"=? LIMIT 1
  `).bind(serviceId).first<RideContext>();
  if (!service) return json({ error: 'Corrida não encontrada.' }, 404);

  const isClient = user.role === 'CLIENT' && service.clientId === user.id;
  const isAssignedDriver =
    user.role === 'PROVIDER' && service.providerUserId === user.id;
  if (!isClient && !isAssignedDriver) {
    return json({ error: 'Apenas os participantes desta corrida podem acessar o chat.' }, 403);
  }
  if (!activeStatuses.includes(service.status) || !service.providerId) {
    return json({ error: 'O chat desta corrida está encerrado ou ainda não foi liberado.' }, 409);
  }
  return service;
}

function isResponse(value: RideContext | Response): value is Response {
  return value instanceof Response;
}

function activeRideSql(alias = 'service') {
  return `${alias}."status" IN ('ACCEPTED','MISSED_PICKUP','ARRIVED','IN_PROGRESS')`;
}

function participantSql(alias = 'service') {
  return `(
    (?='CLIENT' AND ${alias}."clientId"=?)
    OR
    (?='PROVIDER' AND EXISTS (
      SELECT 1 FROM "Provider" rideProvider
      WHERE rideProvider."id"=${alias}."providerId" AND rideProvider."userId"=?
    ))
  )`;
}

async function authorizedWrite(
  env: RideChatEnv,
  serviceId: string,
  user: RideChatUser,
  messageId: string,
  body: string,
  kind: string,
  mediaId: string | null,
  locationLat: number | null,
  locationLng: number | null,
  createdAt: string,
) {
  return env.DB.prepare(`
    INSERT INTO "RideChatMessage"
      ("id","serviceId","senderUserId","body","kind","mediaId","locationLat","locationLng","createdAt")
    SELECT ?,?,?,?,?,?,?,?,?
    WHERE EXISTS (
      SELECT 1 FROM "ServiceRequest" service
      WHERE service."id"=? AND ${activeRideSql()}
        AND ${participantSql()}
    )
  `).bind(
    messageId,
    serviceId,
    user.id,
    body,
    kind,
    mediaId,
    locationLat,
    locationLng,
    createdAt,
    serviceId,
    user.role,
    user.id,
    user.role,
    user.id,
  ).run();
}

async function transcribeDriverAudio(
  env: RideChatEnv,
  serviceId: string,
  media: { id: string; objectKey: string; contentType: string },
): Promise<string | null> {
  try {
    const object = await env.ASSETS_BUCKET.get(media.objectKey);
    if (!object) throw new Error('Arquivo de áudio ausente no armazenamento.');
    const result = await env.AI.run('@cf/openai/whisper-large-v3-turbo', {
      audio: {
        body: new Uint8Array(await object.arrayBuffer()),
        contentType: media.contentType,
      },
      task: 'transcribe',
      language: 'portuguese',
      vad_filter: true,
      condition_on_previous_text: false,
    });
    const transcription = result.text.trim();
    return transcription ? transcription.slice(0, 2000) : null;
  } catch (error) {
    console.warn('Transcrição do áudio do chat da corrida indisponível.', {
      serviceId,
      mediaId: media.id,
      error,
    });
    return null;
  }
}

export async function handleRideChatRequest(
  path: string,
  request: Request,
  env: RideChatEnv,
  user: RideChatUser,
  json: JsonResponder,
  publish?: RidePublisher,
  notify?: RideChatNotifier,
): Promise<Response | null> {
  if (!path.startsWith('/services/')) return null;

  const messagesMatch = path.match(
    /^\/services\/([0-9a-f-]+)\/chat\/messages$/i,
  );
  const presenceMatch = path.match(
    /^\/services\/([0-9a-f-]+)\/chat\/presence$/i,
  );
  const mediaMatch = path.match(
    /^\/services\/([0-9a-f-]+)\/chat\/media(?:\/([0-9a-f-]+)(\/upload)?)?$/i,
  );
  if (!messagesMatch && !presenceMatch && !mediaMatch) return null;

  const serviceId =
    messagesMatch?.[1] ?? presenceMatch?.[1] ?? mediaMatch?.[1] ?? '';
  if (!isUuid(serviceId)) return json({ error: 'Corrida inválida.' }, 400);

  if (
    mediaMatch &&
    request.method === 'DELETE' &&
    mediaMatch[2] &&
    !mediaMatch[3]
  ) {
    if (!['CLIENT', 'PROVIDER'].includes(user.role)) {
      return json({ error: 'Acesso permitido somente ao passageiro e motorista da corrida.' }, 403);
    }
    const media = await env.DB.prepare(`
      SELECT "objectKey","status" FROM "RideChatMedia"
      WHERE "id"=? AND "serviceId"=? AND "uploaderUserId"=?
        AND "status" IN ('PENDING','READY')
        AND NOT EXISTS (
          SELECT 1 FROM "RideChatMessage" message
          WHERE message."mediaId"="RideChatMedia"."id"
        )
    `).bind(mediaMatch[2], serviceId, user.id)
      .first<{ objectKey: string; status: string }>();
    if (!media) {
      return json({ error: 'Arquivo não encontrado ou já utilizado.' }, 404);
    }
    await env.DB.prepare(`
      DELETE FROM "RideChatMedia"
      WHERE "id"=? AND "serviceId"=? AND "uploaderUserId"=?
    `).bind(mediaMatch[2], serviceId, user.id).run();
    if (media.status === 'READY') {
      await env.ASSETS_BUCKET.delete(media.objectKey);
    }
    return new Response(null, { status: 204 });
  }

  const access = await rideContext(env, serviceId, user, json);
  if (isResponse(access)) return access;

  if (messagesMatch && request.method === 'GET') {
    const readAt = new Date().toISOString();
    const updated = await env.DB.prepare(`
      UPDATE "RideChatMessage" SET "readAt"=?
      WHERE "serviceId"=? AND "senderUserId"<>? AND "readAt" IS NULL
        AND EXISTS (
          SELECT 1 FROM "ServiceRequest" service
          WHERE service."id"=? AND ${activeRideSql()}
            AND ${participantSql()}
        )
    `).bind(
      readAt,
      serviceId,
      user.id,
      serviceId,
      user.role,
      user.id,
      user.role,
      user.id,
    ).run();
    if ((updated.meta?.changes ?? 0) > 0) {
      await publish?.(serviceId, 'ride-chat:read', {
        serviceId,
        userId: user.id,
        readAt,
      });
    }

    const [presence, messages] = await Promise.all([
      env.DB.prepare(`
        SELECT "userId","lastSeenAt",
          CASE WHEN "isOnline"=1
            AND datetime("lastSeenAt") >= datetime('now','-90 seconds')
            THEN 1 ELSE 0 END AS "isOnline",
          CASE WHEN datetime("typingUntil") > datetime('now')
            THEN 1 ELSE 0 END AS "isTyping"
        FROM "RideChatPresence"
        WHERE "serviceId"=? AND "userId"<>?
          AND EXISTS (
            SELECT 1 FROM "ServiceRequest" service
            WHERE service."id"=? AND ${activeRideSql()}
              AND ${participantSql()}
          )
        LIMIT 1
      `).bind(
        serviceId,
        user.id,
        serviceId,
        user.role,
        user.id,
        user.role,
        user.id,
      ).first<{
        userId: string;
        lastSeenAt: string;
        isOnline: number;
        isTyping: number;
      }>(),
      env.DB.prepare(`
        SELECT message."id",message."body",message."kind",message."automatedEvent",message."mediaId",
          media."contentType" AS "mediaContentType",
          message."locationLat",message."locationLng",message."senderUserId",
          sender."name" AS "senderName",message."createdAt",message."readAt"
        FROM (
          SELECT * FROM "RideChatMessage"
          WHERE "serviceId"=?
            AND EXISTS (
              SELECT 1 FROM "ServiceRequest" service
              WHERE service."id"=? AND ${activeRideSql()}
                AND ${participantSql()}
            )
          ORDER BY "createdAt" DESC LIMIT 100
        ) message
        JOIN "User" sender ON sender."id"=message."senderUserId"
        LEFT JOIN "RideChatMedia" media ON media."id"=message."mediaId"
        ORDER BY message."createdAt" ASC
      `).bind(
        serviceId,
        serviceId,
        user.role,
        user.id,
        user.role,
        user.id,
      ).all<Record<string, unknown>>(),
    ]);

    return json({
      presence: {
        isOnline: Boolean(presence?.isOnline),
        lastSeenAt: presence?.lastSeenAt ?? null,
        isTyping: Boolean(presence?.isTyping),
      },
      messages: (messages.results ?? []).map((message) => ({
        ...message,
        mine: message.senderUserId === user.id,
        mediaContentType: message.mediaContentType ?? null,
        mediaUrl: message.mediaId
          ? `/services/${serviceId}/chat/media/${message.mediaId}`
          : null,
      })),
    });
  }

  if (messagesMatch && request.method === 'POST') {
    const input = await bodyOf(request);
    const kind = typeof input?.kind === 'string' ? input.kind : 'TEXT';
    const message = typeof input?.body === 'string' ? input.body.trim() : '';
    const locationLat = input?.locationLat;
    const locationLng = input?.locationLng;
    if (!['TEXT', 'IMAGE', 'AUDIO', 'VIDEO', 'DOCUMENT', 'LOCATION'].includes(kind)) {
      return json({ error: 'Tipo de mensagem inválido.' }, 400);
    }
    if (kind === 'TEXT' && (message.length < 1 || message.length > 2000)) {
      return json({ error: 'A mensagem deve ter entre 1 e 2000 caracteres.' }, 400);
    }
    if (
      kind === 'TEXT' &&
      await containsProhibitedChatContent(env.DB, message)
    ) {
      return json(
        {
          code: 'CHAT_CONTENT_BLOCKED',
          error: 'Esta mensagem parece conter linguagem inadequada. Revise o texto para continuar.',
        },
        422,
      );
    }
    if (
      kind === 'LOCATION' &&
      (typeof locationLat !== 'number' ||
        typeof locationLng !== 'number' ||
        !Number.isFinite(locationLat) ||
        !Number.isFinite(locationLng) ||
        locationLat < -90 ||
        locationLat > 90 ||
        locationLng < -180 ||
        locationLng > 180)
    ) {
      return json({ error: 'Informe uma localização válida.' }, 400);
    }
    if (
      (kind === 'IMAGE' || kind === 'AUDIO' || kind === 'VIDEO' || kind === 'DOCUMENT') &&
      !isUuid(input?.mediaId)
    ) {
      return json({ error: 'Arquivo de mídia inválido.' }, 400);
    }

    let media: { id: string; objectKey: string; contentType: string } | null =
      null;
    if (kind === 'IMAGE' || kind === 'AUDIO' || kind === 'VIDEO' || kind === 'DOCUMENT') {
      media = await env.DB.prepare(`
        SELECT media."id",media."objectKey",media."contentType"
        FROM "RideChatMedia" media
        WHERE media."id"=? AND media."serviceId"=? AND media."uploaderUserId"=?
          AND media."mediaType"=? AND media."status"='READY'
          AND NOT EXISTS (
            SELECT 1 FROM "RideChatMessage" message WHERE message."mediaId"=media."id"
          )
      `).bind(input?.mediaId, serviceId, user.id, kind)
        .first<{ id: string; objectKey: string; contentType: string }>();
      if (!media) return json({ error: 'O arquivo de mídia não está disponível.' }, 400);
    }

    const id = crypto.randomUUID();
    const createdAt = new Date().toISOString();
    let storedBody =
      kind === 'TEXT'
        ? message
        : kind === 'LOCATION'
          ? 'Localização atual compartilhada'
          : `Arquivo de ${kind.toLowerCase()}`;
    if (kind === 'AUDIO' && user.role === 'PROVIDER' && media) {
      const transcription = await transcribeDriverAudio(env, serviceId, media);
      if (transcription) {
        if (await containsProhibitedChatContent(env.DB, transcription)) {
          return json(
            {
              code: 'CHAT_CONTENT_BLOCKED',
              error: 'O áudio contém linguagem inadequada. Revise a mensagem para continuar.',
            },
            422,
          );
        }
        storedBody = transcription;
      } else {
        storedBody = 'Não foi possível transcrever este áudio.';
      }
    }
    const result = await authorizedWrite(
      env,
      serviceId,
      user,
      id,
      storedBody,
      kind,
      media?.id ?? null,
      kind === 'LOCATION' ? locationLat as number : null,
      kind === 'LOCATION' ? locationLng as number : null,
      createdAt,
    );
    if ((result.meta?.changes ?? 0) === 0) {
      return json({ error: 'O chat desta corrida foi encerrado.' }, 409);
    }
    await publish?.(serviceId, 'ride-chat:message', {
      serviceId,
      messageId: id,
      senderUserId: user.id,
    });
    const recipientUserId = user.role === 'CLIENT'
      ? access.providerUserId
      : access.clientId;
    if (recipientUserId && notify) {
      const recipientRole = user.role === 'CLIENT' ? 'PROVIDER' : 'CLIENT';
      const senderName = (
        user.role === 'CLIENT' ? access.clientName : access.providerName
      )?.trim() || (user.role === 'CLIENT' ? 'Passageiro' : 'Motorista');
      const delivered = await notify(recipientUserId, {
        type: 'RIDE_CHAT_MESSAGE',
        title: `${senderName.slice(0, 70)} enviou uma mensagem`,
        body: 'Toque para abrir o chat da corrida.',
        serviceId,
        dedupeKey: `RIDE_CHAT_MESSAGE:${id}`,
        metadata: { senderUserId: user.id, messageKind: kind },
        extraData: {
          type: 'RIDE_CHAT_MESSAGE',
          serviceId,
          audience: recipientRole,
          screen: 'ride_chat',
        },
      });
      if (!delivered) {
        console.warn('Push de mensagem do chat não entregue', {
          serviceId,
          recipientUserId,
        });
      }
    }
    return json(
      { id, body: storedBody, kind, mediaId: media?.id ?? null, createdAt },
      201,
    );
  }

  if (presenceMatch && request.method === 'POST') {
    const input = await bodyOf(request);
    if (
      typeof input?.online !== 'boolean' ||
      (input.isTyping != null && typeof input.isTyping !== 'boolean')
    ) {
      return json({ error: 'Estado de presença inválido.' }, 400);
    }
    const now = new Date();
    const timestamp = now.toISOString();
    const typingUntil = input.online && input.isTyping === true
      ? new Date(now.getTime() + 5_000).toISOString()
      : null;
    const result = await env.DB.prepare(`
      INSERT INTO "RideChatPresence"
        ("serviceId","userId","lastSeenAt","isOnline","typingUntil")
      SELECT ?,?,?,?,?
      WHERE EXISTS (
        SELECT 1 FROM "ServiceRequest" service
        WHERE service."id"=? AND ${activeRideSql()}
          AND ${participantSql()}
      )
      ON CONFLICT("serviceId","userId") DO UPDATE SET
        "lastSeenAt"=excluded."lastSeenAt",
        "isOnline"=excluded."isOnline",
        "typingUntil"=excluded."typingUntil"
    `).bind(
      serviceId,
      user.id,
      timestamp,
      input.online ? 1 : 0,
      typingUntil,
      serviceId,
      user.role,
      user.id,
      user.role,
      user.id,
    ).run();
    if ((result.meta?.changes ?? 0) === 0) {
      return json({ error: 'O chat desta corrida foi encerrado.' }, 409);
    }
    await publish?.(serviceId, 'ride-chat:presence', {
      serviceId,
      userId: user.id,
      online: input.online,
      isTyping: typingUntil !== null,
    });
    return json({
      online: input.online,
      isTyping: typingUntil !== null,
      lastSeenAt: timestamp,
      typingUntil,
    });
  }

  if (mediaMatch && request.method === 'POST' && !mediaMatch[2]) {
    const input = await bodyOf(request);
    const mediaType =
      typeof input?.mediaType === 'string' ? input.mediaType : '';
    const contentType =
      typeof input?.contentType === 'string'
        ? input.contentType.toLowerCase()
        : '';
    const sizeBytes = input?.sizeBytes;
    const limit =
      mediaType === 'IMAGE'
        ? imageLimits[contentType]
        : mediaLimits[mediaType]?.[contentType];
    if (
      !limit ||
      typeof sizeBytes !== 'number' ||
      !Number.isInteger(sizeBytes) ||
      sizeBytes < 1 ||
      sizeBytes > limit
    ) {
      return json(
        { error: 'Tipo de arquivo não aceito ou tamanho acima do limite.' },
        400,
      );
    }
    const id = crypto.randomUUID();
    const objectKey = `ride-chat/${serviceId}/${user.id}/${id}`;
    const now = new Date().toISOString();
    const result = await env.DB.prepare(`
      INSERT INTO "RideChatMedia"
        ("id","serviceId","uploaderUserId","objectKey","contentType","mediaType","sizeBytes","status","createdAt")
      SELECT ?,?,?,?,?,?,?,?,?
      WHERE EXISTS (
        SELECT 1 FROM "ServiceRequest" service
        WHERE service."id"=? AND ${activeRideSql()}
          AND ${participantSql()}
      )
    `).bind(
      id,
      serviceId,
      user.id,
      objectKey,
      contentType,
      mediaType,
      sizeBytes,
      'PENDING',
      now,
      serviceId,
      user.role,
      user.id,
      user.role,
      user.id,
    ).run();
    if ((result.meta?.changes ?? 0) === 0) {
      return json({ error: 'O chat desta corrida foi encerrado.' }, 409);
    }
    return json(
      {
        id,
        uploadPath: `/services/${serviceId}/chat/media/${id}/upload`,
      },
      201,
    );
  }

  if (mediaMatch && request.method === 'PUT' && mediaMatch[2] && mediaMatch[3]) {
    const media = await env.DB.prepare(`
      SELECT "objectKey","contentType","sizeBytes","status"
      FROM "RideChatMedia"
      WHERE "id"=? AND "serviceId"=? AND "uploaderUserId"=?
    `).bind(mediaMatch[2], serviceId, user.id)
      .first<{
        objectKey: string;
        contentType: string;
        sizeBytes: number;
        status: string;
      }>();
    if (!media) return json({ error: 'Upload não encontrado.' }, 404);
    if (media.status !== 'PENDING') {
      return json({ error: 'Este arquivo já foi enviado.' }, 409);
    }
    const declaredLength = request.headers.get('content-length');
    if (
      !request.body ||
      request.headers.get('content-type')?.toLowerCase() !== media.contentType ||
      (declaredLength !== null && Number(declaredLength) !== Number(media.sizeBytes))
    ) {
      return json(
        { error: 'Tipo ou tamanho do arquivo não corresponde ao envio preparado.' },
        400,
      );
    }
    const bytes = await request.arrayBuffer();
    if (bytes.byteLength !== Number(media.sizeBytes)) {
      return json(
        { error: 'O tamanho real do arquivo não corresponde ao informado.' },
        400,
      );
    }
    await env.ASSETS_BUCKET.put(media.objectKey, bytes, {
      httpMetadata: { contentType: media.contentType },
    });
    const uploaded = await env.ASSETS_BUCKET.head(media.objectKey);
    if (
      !uploaded ||
      uploaded.size !== Number(media.sizeBytes) ||
      uploaded.httpMetadata?.contentType !== media.contentType
    ) {
      await env.ASSETS_BUCKET.delete(media.objectKey);
      return json(
        { error: 'O arquivo enviado não corresponde ao tamanho ou tipo declarado.' },
        400,
      );
    }
    const completedAt = new Date().toISOString();
    const result = await env.DB.prepare(`
      UPDATE "RideChatMedia" SET "status"='READY',"uploadedAt"=?
      WHERE "id"=? AND "serviceId"=? AND "uploaderUserId"=? AND "status"='PENDING'
        AND EXISTS (
          SELECT 1 FROM "ServiceRequest" service
          WHERE service."id"=? AND ${activeRideSql()}
            AND ${participantSql()}
        )
    `).bind(
      completedAt,
      mediaMatch[2],
      serviceId,
      user.id,
      serviceId,
      user.role,
      user.id,
      user.role,
      user.id,
    ).run();
    if ((result.meta?.changes ?? 0) === 0) {
      await env.ASSETS_BUCKET.delete(media.objectKey);
      return json({ error: 'O chat desta corrida foi encerrado.' }, 409);
    }
    return json({ id: mediaMatch[2], uploaded: true }, 201);
  }

  if (
    mediaMatch &&
    request.method === 'GET' &&
    mediaMatch[2] &&
    !mediaMatch[3]
  ) {
    const media = await env.DB.prepare(`
      SELECT media."objectKey",media."contentType"
      FROM "RideChatMedia" media
      WHERE media."id"=? AND media."serviceId"=? AND media."status"='READY'
        AND EXISTS (
          SELECT 1 FROM "RideChatMessage" message
          WHERE message."mediaId"=media."id" AND message."serviceId"=?
        )
        AND EXISTS (
          SELECT 1 FROM "ServiceRequest" service
          WHERE service."id"=? AND ${activeRideSql()}
            AND ${participantSql()}
        )
    `).bind(
      mediaMatch[2],
      serviceId,
      serviceId,
      serviceId,
      user.role,
      user.id,
      user.role,
      user.id,
    )
      .first<{ objectKey: string; contentType: string }>();
    if (!media) return json({ error: 'Arquivo não encontrado.' }, 404);
    const object = await env.ASSETS_BUCKET.get(media.objectKey);
    if (!object) return json({ error: 'Arquivo não encontrado.' }, 404);
    const origin = request.headers.get('Origin');
    return new Response(object.body as ConstructorParameters<typeof Response>[0], {
      headers: {
        'Content-Type': media.contentType,
        'Cache-Control': 'private, no-store',
        'Access-Control-Allow-Origin': origin ?? '*',
        'Access-Control-Allow-Headers': 'authorization, content-type',
        'Access-Control-Allow-Methods': 'GET,POST,PUT,DELETE,OPTIONS',
        Vary: 'Origin',
      },
    });
  }

  return json({ error: 'Operação de chat não suportada.' }, 405);
}
