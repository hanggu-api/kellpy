import type { D1Database, R2Bucket } from '@cloudflare/workers-types';
import { containsProhibitedChatContent } from './lib/chatModeration';

type SocialEnv = { DB: D1Database; ASSETS_BUCKET: R2Bucket };
type SocialUser = { id: string; role: string };
type JsonResponder = (body: unknown, status?: number) => Response;
type GroupMessageNotification = {
  type: 'DRIVER_GROUP_MESSAGE';
  title: string;
  body: string;
  groupId: string;
  messageId: string;
};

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

async function bodyOf(request: Request): Promise<Record<string, unknown> | null> {
  try {
    const body = await request.json();
    return body && typeof body === 'object' && !Array.isArray(body)
      ? body as Record<string, unknown>
      : null;
  } catch {
    return null;
  }
}

function uuid(value: unknown): value is string {
  return typeof value === 'string'
    && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
}

function text(value: unknown, max: number): string | null {
  if (typeof value !== 'string') return null;
  const result = value.trim();
  return result.length > 0 && result.length <= max ? result : null;
}

async function approvedProvider(env: SocialEnv, userId: string) {
  return env.DB.prepare(`
    SELECT p."id",p."userId"
    FROM "Provider" p JOIN "User" u ON u."id"=p."userId"
    WHERE p."userId"=? AND p."active"=1 AND p."vehicleVerificationStatus"='APPROVED'
      AND u."active"=1
      AND EXISTS (SELECT 1 FROM "VerificationCase" v
        WHERE v."userId"=u."id" AND v."status"='APPROVED')
    LIMIT 1
  `).bind(userId).first<{ id: string; userId: string }>();
}

async function ownedReadyMedia(env: SocialEnv, mediaId: unknown, providerId: string, type?: string) {
  if (!uuid(mediaId)) return null;
  return env.DB.prepare(`
    SELECT "id","objectKey","contentType","mediaType","sizeBytes"
    FROM "DriverNetworkMedia"
    WHERE "id"=? AND "uploaderProviderId"=? AND "status"='READY'
      AND (? IS NULL OR "mediaType"=?)
      AND NOT EXISTS (SELECT 1 FROM "DriverMessage" WHERE "mediaId"=?)
      AND NOT EXISTS (SELECT 1 FROM "DriverGroupMessage" WHERE "mediaId"=?)
      AND NOT EXISTS (SELECT 1 FROM "DriverPostPhoto" WHERE "mediaId"=?)
      AND NOT EXISTS (SELECT 1 FROM "DriverPost" WHERE "audioMediaId"=?)
      AND NOT EXISTS (SELECT 1 FROM "DriverStory" WHERE "mediaId"=?)
  `).bind(
    mediaId,
    providerId,
    type ?? null,
    type ?? null,
    mediaId,
    mediaId,
    mediaId,
    mediaId,
    mediaId,
  )
    .first<{ id: string; objectKey: string; contentType: string; mediaType: string; sizeBytes: number }>();
}

async function isGroupMember(env: SocialEnv, groupId: string, providerId: string) {
  return env.DB.prepare(`
    SELECT "role" FROM "DriverGroupMember" WHERE "groupId"=? AND "providerId"=? LIMIT 1
  `).bind(groupId, providerId).first<{ role: string }>();
}

function corsHeaders(request: Request, contentType: string) {
  const origin = request.headers.get('Origin');
  return {
    'Content-Type': contentType,
    'Cache-Control': 'private, no-store',
    'Access-Control-Allow-Origin': origin ?? '*',
    'Access-Control-Allow-Headers': 'authorization, content-type',
    'Access-Control-Allow-Methods': 'GET,POST,PUT,DELETE,OPTIONS',
    Vary: 'Origin',
  };
}

export async function handleDriverSocialRequest(
  path: string,
  request: Request,
  env: SocialEnv,
  user: SocialUser,
  json: JsonResponder,
  publish?: (
    userId: string,
    event: string,
    data: Record<string, unknown>,
  ) => Promise<void>,
  notify?: (
    userId: string,
    notification: GroupMessageNotification,
  ) => Promise<void>,
): Promise<Response | null> {
  if (!path.startsWith('/driver-network/feed')
    && !path.startsWith('/driver-network/stories')
    && !path.startsWith('/driver-network/groups')
    && !path.startsWith('/driver-network/media')) return null;
  if (user.role !== 'PROVIDER') return json({ error: 'Acesso permitido somente a motoristas.' }, 403);
  const provider = await approvedProvider(env, user.id);
  if (!provider) return json({ error: 'Perfil de motorista aprovado não encontrado.' }, 403);

  const storyDeleteMatch = path.match(/^\/driver-network\/stories\/([0-9a-f-]+)$/i);
  if (storyDeleteMatch && request.method === 'DELETE') {
    const story = await env.DB.prepare(`
      SELECT s."id",m."id" AS "mediaId",m."objectKey"
      FROM "DriverStory" s
      LEFT JOIN "DriverNetworkMedia" m ON m."id"=s."mediaId"
      WHERE s."id"=? AND s."providerId"=?
    `).bind(storyDeleteMatch[1], provider.id)
      .first<{ id: string; mediaId: string | null; objectKey: string | null }>();
    if (!story) return json({ error: 'Story não encontrado.' }, 404);
    if (story.mediaId && story.objectKey) {
      await env.ASSETS_BUCKET.delete(story.objectKey);
    }
    await env.DB.prepare('DELETE FROM "DriverStory" WHERE "id"=? AND "providerId"=?')
      .bind(story.id, provider.id).run();
    if (story.mediaId) {
      await env.DB.prepare('DELETE FROM "DriverNetworkMedia" WHERE "id"=?')
        .bind(story.mediaId).run();
    }
    return new Response(null, { status: 204 });
  }

  const storiesMatch = path.match(/^\/driver-network\/stories(?:\/([0-9a-f-]+))?$/i);
  if (storiesMatch && request.method === 'GET') {
    const now = new Date().toISOString();
    const expiredStories = await env.DB.prepare(`
      SELECT s."id",m."id" AS "mediaId",m."objectKey"
      FROM "DriverStory" s
      LEFT JOIN "DriverNetworkMedia" m ON m."id"=s."mediaId"
      WHERE s."expiresAt"<=?
      ORDER BY s."expiresAt" ASC LIMIT 50
    `).bind(now).all<{ id: string; mediaId: string | null; objectKey: string | null }>();
    for (const story of expiredStories.results ?? []) {
      if (story.mediaId && story.objectKey) {
        await env.ASSETS_BUCKET.delete(story.objectKey);
      }
      await env.DB.prepare('DELETE FROM "DriverStory" WHERE "id"=?')
        .bind(story.id).run();
      if (story.mediaId) {
        await env.DB.prepare('DELETE FROM "DriverNetworkMedia" WHERE "id"=?')
          .bind(story.mediaId).run();
      }
    }
    const stories = await env.DB.prepare(`
      SELECT s."id",s."providerId",s."type",s."content",s."bgColor",
        s."createdAt",s."expiresAt",COALESCE(NULLIF(author."displayName",''),u."name") AS "name",
        u."avatarUrl",m."id" AS "mediaId"
      FROM "DriverStory" s
      JOIN "Provider" author ON author."id"=s."providerId" AND author."active"=1
      JOIN "User" u ON u."id"=author."userId" AND u."active"=1
      LEFT JOIN "DriverNetworkMedia" m ON m."id"=s."mediaId" AND m."status"='READY'
      WHERE s."expiresAt">?
        AND (s."type"='TEXT' OR m."id" IS NOT NULL)
        AND author."vehicleVerificationStatus"='APPROVED'
        AND EXISTS (SELECT 1 FROM "VerificationCase" v
          WHERE v."userId"=u."id" AND v."status"='APPROVED')
        AND (? IS NULL OR s."providerId"=?)
      ORDER BY s."createdAt" ASC LIMIT 500
    `).bind(
      now,
      storiesMatch[1] ?? null,
      storiesMatch[1] ?? null,
    ).all<Record<string, unknown>>();
    return json({
      stories: (stories.results ?? []).map((story) => ({
        id: story.id,
        authorId: story.providerId,
        type: typeof story.type === 'string' ? story.type.toLowerCase() : story.type,
        content: story.content ?? '',
        bgColor: story.bgColor,
        createdAt: story.createdAt,
        expiresAt: story.expiresAt,
        mediaUrl: story.mediaId ? `/driver-network/media/${story.mediaId}` : null,
        author: {
          id: story.providerId,
          name: story.name,
          avatarUrl: story.avatarUrl ?? null,
        },
      })),
    });
  }

  if (path === '/driver-network/stories' && request.method === 'POST') {
    const input = await bodyOf(request);
    const type = input?.type === 'text' ? 'TEXT' : input?.type === 'image' ? 'IMAGE' : null;
    const content = typeof input?.content === 'string' ? input.content.trim() : '';
    const color = typeof input?.bgColor === 'string' ? input.bgColor.trim() : '0xFF4B67CA';
    const mediaId = input?.mediaId;
    if (!type || content.length > 2000
      || (type === 'TEXT' && (content.length < 1 || content.length > 280))
      || !/^#?(?:[0-9a-f]{6}|[0-9a-f]{8})$/i.test(color.replace(/^0x/i, ''))
      || (type === 'TEXT' && mediaId != null)
      || (type === 'IMAGE' && mediaId == null)) {
      return json({ error: 'Informe um story de texto ou imagem válido.' }, 400);
    }
    const media = type === 'IMAGE'
      ? await ownedReadyMedia(env, mediaId, provider.id, 'IMAGE')
      : null;
    if (type === 'IMAGE' && !media) {
      return json({ error: 'A imagem do story não está disponível.' }, 400);
    }
    const id = crypto.randomUUID();
    const createdAt = new Date();
    const expiresAt = new Date(createdAt.getTime() + 24 * 60 * 60 * 1000);
    await env.DB.prepare(`
      INSERT INTO "DriverStory"
        ("id","providerId","type","content","bgColor","mediaId","createdAt","expiresAt")
      VALUES (?,?,?,?,?,?,?,?)
    `).bind(
      id,
      provider.id,
      type,
      content || null,
      color,
      media?.id ?? null,
      createdAt.toISOString(),
      expiresAt.toISOString(),
    ).run();
    return json({
      id,
      authorId: provider.id,
      type: type.toLowerCase(),
      content,
      bgColor: color,
      createdAt: createdAt.toISOString(),
      expiresAt: expiresAt.toISOString(),
      mediaUrl: media ? `/driver-network/media/${media.id}` : null,
    }, 201);
  }

  if (path === '/driver-network/feed' && request.method === 'GET') {
    const rows = await env.DB.prepare(`
      SELECT p."id",p."text",p."createdAt",p."providerId",p."audioMediaId",
        p."locationLat",p."locationLng",
        COALESCE(NULLIF(author."displayName",''),u."name") AS "name",u."avatarUrl",
        author."bio",author."vehicleType",author."vehicleModel",author."ratingAvg",
        (SELECT COUNT(*) FROM "User" passenger
          WHERE passenger."favoriteProviderId"=author."id"
            AND passenger."role"='CLIENT' AND passenger."active"=1) AS "passengerFavoriteCount",
        (SELECT COUNT(*) FROM "DriverPostLike" l WHERE l."postId"=p."id") AS "likeCount",
        (SELECT COUNT(*) FROM "DriverPostComment" c WHERE c."postId"=p."id") AS "commentCount",
        EXISTS (SELECT 1 FROM "DriverPostLike" l
          WHERE l."postId"=p."id" AND l."providerId"=?) AS "likedByMe"
      FROM "DriverPost" p
      JOIN "Provider" author ON author."id"=p."providerId" AND author."active"=1
      JOIN "User" u ON u."id"=author."userId" AND u."active"=1
      WHERE author."vehicleVerificationStatus"='APPROVED'
        AND EXISTS (SELECT 1 FROM "VerificationCase" v
          WHERE v."userId"=u."id" AND v."status"='APPROVED')
      ORDER BY p."createdAt" DESC LIMIT 50
    `).bind(provider.id).all<Record<string, unknown>>();
    const posts = await Promise.all((rows.results ?? []).map(async (row) => {
      const photos = await env.DB.prepare(`
        SELECT "mediaId" FROM "DriverPostPhoto" WHERE "postId"=? ORDER BY "position" ASC
      `).bind(row.id).all<{ mediaId: string }>();
      return {
        id: row.id,
        text: row.text,
        createdAt: row.createdAt,
        author: {
          id: row.providerId,
          name: row.name,
          avatarUrl: row.avatarUrl ?? null,
          bio: row.bio ?? null,
          vehicleType: row.vehicleType ?? null,
          vehicleModel: row.vehicleModel ?? null,
          ratingAvg: row.ratingAvg ?? 0,
          passengerFavoriteCount: Number(row.passengerFavoriteCount ?? 0),
        },
        likeCount: Number(row.likeCount ?? 0),
        commentCount: Number(row.commentCount ?? 0),
        likedByMe: Boolean(row.likedByMe),
        photos: (photos.results ?? []).map((photo) => ({
          id: photo.mediaId,
          url: `/driver-network/media/${photo.mediaId}`,
        })),
        audio: row.audioMediaId
          ? {
            id: row.audioMediaId,
            url: `/driver-network/media/${row.audioMediaId}`,
          }
          : null,
        location: typeof row.locationLat === 'number'
            && typeof row.locationLng === 'number'
          ? {
            latitude: row.locationLat,
            longitude: row.locationLng,
          }
          : null,
      };
    }));
    return json({ posts });
  }

  if (path === '/driver-network/feed' && request.method === 'POST') {
    const input = await bodyOf(request);
    const caption = typeof input?.text === 'string' ? input.text.trim() : '';
    const mediaIds = Array.isArray(input?.photoIds) ? input.photoIds : [];
    const audioId = input?.audioId == null ? null : input.audioId;
    const latitude = input?.locationLat;
    const longitude = input?.locationLng;
    const hasLocation = latitude != null || longitude != null;
    const validLocation = typeof latitude === 'number'
      && Number.isFinite(latitude)
      && latitude >= -90
      && latitude <= 90
      && typeof longitude === 'number'
      && Number.isFinite(longitude)
      && longitude >= -180
      && longitude <= 180;
    if (caption.length > 2000 || mediaIds.length > 10
      || (caption.length === 0 && mediaIds.length === 0 && audioId === null && !hasLocation)
      || mediaIds.some((id) => !uuid(id))) {
      return json({
        error: 'A publicação precisa de texto, foto, áudio ou localização.',
      }, 400);
    }
    if (hasLocation && !validLocation) {
      return json({ error: 'A localização da publicação é inválida.' }, 400);
    }
    if (audioId !== null && !uuid(audioId)) {
      return json({ error: 'O áudio da publicação é inválido.' }, 400);
    }
    const photos = [];
    for (const mediaId of mediaIds) {
      const media = await ownedReadyMedia(env, mediaId, provider.id, 'IMAGE');
      if (!media) return json({ error: 'Uma das fotos não está disponível para publicação.' }, 400);
      photos.push(media);
    }
    const audio = audioId === null
      ? null
      : await ownedReadyMedia(env, audioId, provider.id, 'AUDIO');
    if (audioId !== null && !audio) {
      return json({ error: 'O áudio não está disponível para publicação.' }, 400);
    }
    const id = crypto.randomUUID();
    const now = new Date().toISOString();
    const statements = [
      env.DB.prepare(`
        INSERT INTO "DriverPost"
          ("id","providerId","text","audioMediaId","locationLat","locationLng","createdAt","updatedAt")
        VALUES (?,?,?,?,?,?,?,?)
      `).bind(
        id,
        provider.id,
        caption || null,
        audio?.id ?? null,
        validLocation ? latitude : null,
        validLocation ? longitude : null,
        now,
        now,
      ),
      ...photos.map((photo, position) => env.DB.prepare(
        'INSERT INTO "DriverPostPhoto" ("id","postId","mediaId","position") VALUES (?,?,?,?)',
      ).bind(crypto.randomUUID(), id, photo.id, position)),
    ];
    await env.DB.batch(statements);
    return json({ id, text: caption || null, createdAt: now }, 201);
  }

  const postMatch = path.match(/^\/driver-network\/feed\/([0-9a-f-]+)(?:\/(like|comments))?$/i);
  if (postMatch && !postMatch[2] && request.method === 'DELETE') {
    const post = await env.DB.prepare(`
      SELECT p."id",m."objectKey" AS "audioObjectKey",
        p."audioMediaId" AS "audioMediaId"
      FROM "DriverPost" p
      LEFT JOIN "DriverNetworkMedia" m ON m."id"=p."audioMediaId"
      WHERE p."id"=? AND p."providerId"=?
    `).bind(postMatch[1], provider.id)
      .first<{ id: string; audioMediaId: string | null; audioObjectKey: string | null }>();
    if (!post) return json({ error: 'Publicação não encontrada.' }, 404);
    const media = await env.DB.prepare(`
      SELECT m."id",m."objectKey" FROM "DriverPostPhoto" photo
      JOIN "DriverNetworkMedia" m ON m."id"=photo."mediaId"
      WHERE photo."postId"=?
    `).bind(postMatch[1]).all<{ id: string; objectKey: string }>();
    await env.DB.prepare('DELETE FROM "DriverPost" WHERE "id"=? AND "providerId"=?')
      .bind(postMatch[1], provider.id).run();
    for (const item of media.results ?? []) {
      await env.ASSETS_BUCKET.delete(item.objectKey);
      await env.DB.prepare('DELETE FROM "DriverNetworkMedia" WHERE "id"=?')
        .bind(item.id).run();
    }
    if (post.audioMediaId && post.audioObjectKey) {
      await env.ASSETS_BUCKET.delete(post.audioObjectKey);
      await env.DB.prepare('DELETE FROM "DriverNetworkMedia" WHERE "id"=?')
        .bind(post.audioMediaId).run();
    }
    return new Response(null, { status: 204 });
  }

  if (postMatch && postMatch[2] === 'like' && request.method === 'POST') {
    const post = await env.DB.prepare(`
      SELECT p."id" FROM "DriverPost" p
      JOIN "Provider" author ON author."id"=p."providerId" AND author."active"=1
      JOIN "User" u ON u."id"=author."userId" AND u."active"=1
      WHERE p."id"=? AND author."vehicleVerificationStatus"='APPROVED'
        AND EXISTS (SELECT 1 FROM "VerificationCase" v
          WHERE v."userId"=u."id" AND v."status"='APPROVED')
    `)
      .bind(postMatch[1]).first();
    if (!post) return json({ error: 'Publicação não encontrada.' }, 404);
    const existing = await env.DB.prepare(
      'SELECT "id" FROM "DriverPostLike" WHERE "postId"=? AND "providerId"=?',
    ).bind(postMatch[1], provider.id).first<{ id: string }>();
    if (existing) {
      await env.DB.prepare('DELETE FROM "DriverPostLike" WHERE "id"=?').bind(existing.id).run();
    } else {
      await env.DB.prepare(
        'INSERT INTO "DriverPostLike" ("id","postId","providerId","createdAt") VALUES (?,?,?,?)',
      ).bind(crypto.randomUUID(), postMatch[1], provider.id, new Date().toISOString()).run();
    }
    const result = await env.DB.prepare(
      'SELECT COUNT(*) AS "count" FROM "DriverPostLike" WHERE "postId"=?',
    ).bind(postMatch[1]).first<{ count: number }>();
    return json({ liked: !existing, likeCount: Number(result?.count ?? 0) });
  }

  if (postMatch && postMatch[2] === 'comments' && request.method === 'GET') {
    const post = await env.DB.prepare(`
      SELECT p."id" FROM "DriverPost" p
      JOIN "Provider" author ON author."id"=p."providerId" AND author."active"=1
      JOIN "User" u ON u."id"=author."userId" AND u."active"=1
      WHERE p."id"=? AND author."vehicleVerificationStatus"='APPROVED'
        AND EXISTS (SELECT 1 FROM "VerificationCase" v
          WHERE v."userId"=u."id" AND v."status"='APPROVED')
    `).bind(postMatch[1]).first();
    if (!post) return json({ error: 'Publicação não encontrada.' }, 404);
    const comments = await env.DB.prepare(`
      SELECT c."id",c."body",c."createdAt",c."providerId",
        COALESCE(NULLIF(p."displayName",''),u."name") AS "name",u."avatarUrl"
      FROM "DriverPostComment" c JOIN "Provider" p ON p."id"=c."providerId"
      JOIN "User" u ON u."id"=p."userId"
      WHERE c."postId"=? ORDER BY c."createdAt" ASC LIMIT 100
    `).bind(postMatch[1]).all<Record<string, unknown>>();
    return json({ comments: comments.results ?? [] });
  }

  if (postMatch && postMatch[2] === 'comments' && request.method === 'POST') {
    const input = await bodyOf(request);
    const comment = text(input?.body, 1000);
    if (!comment) return json({ error: 'O comentário deve ter entre 1 e 1000 caracteres.' }, 400);
    const post = await env.DB.prepare(`
      SELECT post."id" FROM "DriverPost" post
      JOIN "Provider" author ON author."id"=post."providerId" AND author."active"=1
      JOIN "User" u ON u."id"=author."userId" AND u."active"=1
      WHERE post."id"=? AND author."vehicleVerificationStatus"='APPROVED'
        AND EXISTS (SELECT 1 FROM "VerificationCase" v
          WHERE v."userId"=u."id" AND v."status"='APPROVED')
    `).bind(postMatch[1]).first();
    if (!post) return json({ error: 'Publicação não encontrada.' }, 404);
    const id = crypto.randomUUID();
    const createdAt = new Date().toISOString();
    await env.DB.prepare(`
      INSERT INTO "DriverPostComment" ("id","postId","providerId","body","createdAt")
      VALUES (?,?,?,?,?)
    `).bind(id, postMatch[1], provider.id, comment, createdAt).run();
    return json({ id, body: comment, createdAt }, 201);
  }

  if (path === '/driver-network/groups' && request.method === 'GET') {
    const groups = await env.DB.prepare(`
      SELECT g."id",g."name",g."description",g."isPrivate",g."createdAt",g."updatedAt",
        g."ownerProviderId",ownerUser."name" AS "ownerName",
        (SELECT COUNT(*) FROM "DriverGroupMember" m WHERE m."groupId"=g."id") AS "memberCount",
        (SELECT COUNT(*) FROM "Notification" notification
          WHERE notification."userId"=? AND notification."type"='DRIVER_GROUP_MESSAGE'
            AND notification."dedupeKey" LIKE 'DRIVER_GROUP_MESSAGE:'||g."id"||':%'
            AND notification."readAt" IS NULL) AS "unreadCount",
        (SELECT mineRole."role" FROM "DriverGroupMember" mineRole
          WHERE mineRole."groupId"=g."id" AND mineRole."providerId"=? LIMIT 1) AS "myRole",
        EXISTS (SELECT 1 FROM "DriverGroupMember" mine
          WHERE mine."groupId"=g."id" AND mine."providerId"=?) AS "isMember",
        (SELECT i."id" FROM "DriverGroupInvite" i
          WHERE i."groupId"=g."id" AND i."providerId"=? LIMIT 1) AS "inviteId"
      FROM "DriverGroup" g
      JOIN "Provider" owner ON owner."id"=g."ownerProviderId"
      JOIN "User" ownerUser ON ownerUser."id"=owner."userId"
      WHERE g."isPrivate"=0
        OR EXISTS (SELECT 1 FROM "DriverGroupMember" m
          WHERE m."groupId"=g."id" AND m."providerId"=?)
        OR EXISTS (SELECT 1 FROM "DriverGroupInvite" i
          WHERE i."groupId"=g."id" AND i."providerId"=?)
      ORDER BY g."updatedAt" DESC LIMIT 100
    `).bind(user.id, provider.id, provider.id, provider.id, provider.id, provider.id)
      .all<Record<string, unknown>>();
    return json({ groups: groups.results ?? [] });
  }

  if (path === '/driver-network/groups' && request.method === 'POST') {
    const input = await bodyOf(request);
    const name = text(input?.name, 80);
    const description = typeof input?.description === 'string' ? input.description.trim() : '';
    if (!name || name.length < 2 || description.length > 500 || typeof input?.isPrivate !== 'boolean') {
      return json({ error: 'Informe nome, descrição de até 500 caracteres e privacidade do grupo.' }, 400);
    }
    const connection = await env.DB.prepare(`
      SELECT "id" FROM "DriverNetworkConnection"
      WHERE "status"='ACTIVE' AND ("firstProviderId"=? OR "secondProviderId"=?) LIMIT 1
    `).bind(provider.id, provider.id).first();
    if (!connection) return json({ error: 'Conecte-se a outro motorista antes de criar um grupo.' }, 403);
    const id = crypto.randomUUID();
    const now = new Date().toISOString();
    await env.DB.batch([
      env.DB.prepare(`
        INSERT INTO "DriverGroup" ("id","ownerProviderId","name","description","isPrivate","createdAt","updatedAt")
        VALUES (?,?,?,?,?,?,?)
      `).bind(id, provider.id, name, description || null, input.isPrivate ? 1 : 0, now, now),
      env.DB.prepare(`
        INSERT INTO "DriverGroupMember" ("id","groupId","providerId","role","joinedAt")
        VALUES (?,?,?,?,?)
      `).bind(crypto.randomUUID(), id, provider.id, 'OWNER', now),
    ]);
    return json({ id, name, description: description || null, isPrivate: input.isPrivate, createdAt: now }, 201);
  }

  const groupMatch = path.match(/^\/driver-network\/groups\/([0-9a-f-]+)(?:\/(join|members\/me|invites|invites\/[0-9a-f-]+\/respond|messages))?$/i);
  if (groupMatch && groupMatch[2] === 'join' && request.method === 'POST') {
    const group = await env.DB.prepare('SELECT "id","isPrivate" FROM "DriverGroup" WHERE "id"=?')
      .bind(groupMatch[1]).first<{ id: string; isPrivate: number }>();
    if (!group || group.isPrivate) return json({ error: 'Grupo aberto não encontrado.' }, 404);
    const now = new Date().toISOString();
    await env.DB.prepare(`
      INSERT INTO "DriverGroupMember" ("id","groupId","providerId","role","joinedAt")
      VALUES (?,?,?,?,?) ON CONFLICT("groupId","providerId") DO NOTHING
    `).bind(crypto.randomUUID(), group.id, provider.id, 'MEMBER', now).run();
    return json({ groupId: group.id, joined: true });
  }

  if (groupMatch && groupMatch[2] === 'members/me' && request.method === 'DELETE') {
    const group = await env.DB.prepare(
      'SELECT "ownerProviderId" FROM "DriverGroup" WHERE "id"=?',
    ).bind(groupMatch[1]).first<{ ownerProviderId: string }>();
    if (!group) return json({ error: 'Grupo não encontrado.' }, 404);
    if (group.ownerProviderId === provider.id) {
      return json({ error: 'O criador não pode sair do grupo sem transferir a administração.' }, 409);
    }
    await env.DB.prepare('DELETE FROM "DriverGroupMember" WHERE "groupId"=? AND "providerId"=?')
      .bind(groupMatch[1], provider.id).run();
    return new Response(null, { status: 204 });
  }

  if (groupMatch && groupMatch[2] === 'invites' && request.method === 'POST') {
    const input = await bodyOf(request);
    if (!uuid(input?.providerId) || input.providerId === provider.id) {
      return json({ error: 'Informe um motorista válido para convidar.' }, 400);
    }
    const group = await env.DB.prepare('SELECT "isPrivate" FROM "DriverGroup" WHERE "id"=?')
      .bind(groupMatch[1]).first<{ isPrivate: number }>();
    if (!group || !group.isPrivate) return json({ error: 'Convites são exclusivos para grupos privados.' }, 404);
    if (!await isGroupMember(env, groupMatch[1], provider.id)) {
      return json({ error: 'Somente membros podem convidar para este grupo.' }, 403);
    }
    const recipient = await env.DB.prepare(`
      SELECT p."id" FROM "Provider" p JOIN "User" u ON u."id"=p."userId"
      WHERE p."id"=? AND p."active"=1 AND u."active"=1
        AND p."vehicleVerificationStatus"='APPROVED'
        AND EXISTS (SELECT 1 FROM "VerificationCase" v
          WHERE v."userId"=u."id" AND v."status"='APPROVED')
    `).bind(input.providerId).first();
    if (!recipient) return json({ error: 'Motorista aprovado não encontrado.' }, 404);
    const alreadyMember = await isGroupMember(env, groupMatch[1], input.providerId);
    if (alreadyMember) return json({ error: 'Este motorista já participa do grupo.' }, 409);
    const id = crypto.randomUUID();
    await env.DB.prepare(`
      INSERT INTO "DriverGroupInvite" ("id","groupId","providerId","invitedByProviderId","createdAt")
      VALUES (?,?,?,?,?) ON CONFLICT("groupId","providerId") DO NOTHING
    `).bind(id, groupMatch[1], input.providerId, provider.id, new Date().toISOString()).run();
    return json({ invited: true }, 201);
  }

  const groupInviteResponseMatch = path.match(/^\/driver-network\/groups\/([0-9a-f-]+)\/invites\/([0-9a-f-]+)\/respond$/i);
  if (groupInviteResponseMatch && request.method === 'POST') {
    const input = await bodyOf(request);
    if (typeof input?.accept !== 'boolean') {
      return json({ error: 'Informe se deseja aceitar o convite.' }, 400);
    }
    const invite = await env.DB.prepare(`
      SELECT "id","groupId" FROM "DriverGroupInvite"
      WHERE "id"=? AND "groupId"=? AND "providerId"=?
    `).bind(groupInviteResponseMatch[2], groupInviteResponseMatch[1], provider.id)
      .first<{ id: string; groupId: string }>();
    if (!invite) return json({ error: 'Convite não encontrado.' }, 404);
    if (input.accept) {
      const now = new Date().toISOString();
      await env.DB.batch([
        env.DB.prepare(`
          INSERT INTO "DriverGroupMember" ("id","groupId","providerId","role","joinedAt")
          VALUES (?,?,?,?,?) ON CONFLICT("groupId","providerId") DO NOTHING
        `).bind(crypto.randomUUID(), invite.groupId, provider.id, 'MEMBER', now),
        env.DB.prepare('DELETE FROM "DriverGroupInvite" WHERE "id"=?').bind(invite.id),
      ]);
    } else {
      await env.DB.prepare('DELETE FROM "DriverGroupInvite" WHERE "id"=?').bind(invite.id).run();
    }
    return json({ accepted: input.accept });
  }

  if (groupMatch && groupMatch[2] === 'messages' && request.method === 'GET') {
    if (!await isGroupMember(env, groupMatch[1], provider.id)) {
      return json({ error: 'Somente membros podem ver as mensagens do grupo.' }, 403);
    }
    await env.DB.prepare(
      `UPDATE "Notification" SET "readAt"=?
       WHERE "userId"=? AND "type"='DRIVER_GROUP_MESSAGE'
         AND "dedupeKey" LIKE ? AND "readAt" IS NULL`,
    ).bind(
      new Date().toISOString(),
      user.id,
      `DRIVER_GROUP_MESSAGE:${groupMatch[1]}:%`,
    ).run();
    const presence = await env.DB.prepare(`
      SELECT COUNT(DISTINCT member."providerId") AS "onlineCount"
      FROM "DriverGroupMember" member
      JOIN "DriverNetworkPresence" presence ON presence."providerId"=member."providerId"
      WHERE member."groupId"=?
        AND presence."isOnline"=1
        AND datetime(presence."lastSeenAt") >= datetime('now','-90 seconds')
    `).bind(groupMatch[1]).first<{ onlineCount: number }>();
    const messages = await env.DB.prepare(`
      SELECT m."id",m."body",m."kind",m."mediaId",media."contentType" AS "mediaContentType",
        m."locationLat",m."locationLng",
        m."createdAt",m."senderProviderId",
        COALESCE(NULLIF(p."displayName",''),u."name") AS "name"
      FROM "DriverGroupMessage" m JOIN "Provider" p ON p."id"=m."senderProviderId"
      JOIN "User" u ON u."id"=p."userId"
      LEFT JOIN "DriverNetworkMedia" media ON media."id"=m."mediaId"
      WHERE m."groupId"=? ORDER BY m."createdAt" DESC LIMIT 100
    `).bind(groupMatch[1]).all<Record<string, unknown>>();
    return json({
      presence: { onlineCount: Number(presence?.onlineCount ?? 0) },
      messages: (messages.results ?? []).reverse().map((message) => ({
        ...message,
        mine: message.senderProviderId === provider.id,
        mediaContentType: message.mediaContentType ?? null,
        mediaUrl: message.mediaId ? `/driver-network/media/${message.mediaId}` : null,
      })),
    });
  }

  if (groupMatch && groupMatch[2] === 'messages' && request.method === 'POST') {
    if (!await isGroupMember(env, groupMatch[1], provider.id)) {
      return json({ error: 'Somente membros podem enviar mensagens ao grupo.' }, 403);
    }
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
    if (kind === 'LOCATION' && (typeof locationLat !== 'number' || typeof locationLng !== 'number'
      || locationLat < -90 || locationLat > 90 || locationLng < -180 || locationLng > 180)) {
      return json({ error: 'Informe uma localização válida.' }, 400);
    }
    const media = kind === 'IMAGE' || kind === 'AUDIO' || kind === 'VIDEO' || kind === 'DOCUMENT'
      ? await ownedReadyMedia(env, input?.mediaId, provider.id, kind)
      : null;
    if ((kind === 'IMAGE' || kind === 'AUDIO' || kind === 'VIDEO' || kind === 'DOCUMENT') && !media) {
      return json({ error: 'O arquivo de mídia não está disponível.' }, 400);
    }
    const id = crypto.randomUUID();
    const createdAt = new Date().toISOString();
    const storedBody = kind === 'TEXT' ? message : kind === 'LOCATION' ? 'Localização atual compartilhada' : `Arquivo de ${kind.toLowerCase()}`;
    await env.DB.prepare(`
      INSERT INTO "DriverGroupMessage"
        ("id","groupId","senderProviderId","body","kind","mediaId","locationLat","locationLng","createdAt")
      VALUES (?,?,?,?,?,?,?,?,?)
    `).bind(id, groupMatch[1], provider.id, storedBody, kind, media?.id ?? null,
      kind === 'LOCATION' ? locationLat : null, kind === 'LOCATION' ? locationLng : null, createdAt).run();
    await env.DB.prepare('UPDATE "DriverGroup" SET "updatedAt"=? WHERE "id"=?')
      .bind(createdAt, groupMatch[1]).run();
    if (publish) {
      const recipients = await env.DB.prepare(`
        SELECT u."id" AS "userId"
        FROM "DriverGroupMember" member
        JOIN "Provider" p ON p."id"=member."providerId"
        JOIN "User" u ON u."id"=p."userId"
        WHERE member."groupId"=? AND member."providerId"<>?
      `).bind(groupMatch[1], provider.id).all<{ userId: string }>();
      await Promise.all((recipients.results ?? []).map(async ({ userId }) => {
        await Promise.all([
          publish(userId, 'driver-network:updated', {
            type: 'DRIVER_GROUP_MESSAGE',
            connectionId: groupMatch[1],
            messageId: id,
          }),
          notify?.(userId, {
            type: 'DRIVER_GROUP_MESSAGE',
            title: 'Nova mensagem no grupo',
            body: storedBody.slice(0, 120),
            groupId: groupMatch[1],
            messageId: id,
          }),
        ]);
      }));
    } else if (notify) {
      const recipients = await env.DB.prepare(`
        SELECT u."id" AS "userId"
        FROM "DriverGroupMember" member
        JOIN "Provider" p ON p."id"=member."providerId"
        JOIN "User" u ON u."id"=p."userId"
        WHERE member."groupId"=? AND member."providerId"<>?
      `).bind(groupMatch[1], provider.id).all<{ userId: string }>();
      await Promise.all((recipients.results ?? []).map((recipient) =>
        notify(recipient.userId, {
          type: 'DRIVER_GROUP_MESSAGE',
          title: 'Nova mensagem no grupo',
          body: storedBody.slice(0, 120),
          groupId: groupMatch[1],
          messageId: id,
        }),
      ));
    }
    return json({ id, body: storedBody, kind, mediaId: media?.id ?? null, createdAt }, 201);
  }

  if (path === '/driver-network/media' && request.method === 'POST') {
    const input = await bodyOf(request);
    const type = typeof input?.mediaType === 'string' ? input.mediaType : '';
    const contentType = typeof input?.contentType === 'string' ? input.contentType.toLowerCase() : '';
    const sizeBytes = input?.sizeBytes;
    const limit = type === 'IMAGE' ? imageLimits[contentType] : mediaLimits[type]?.[contentType];
    if (!limit || typeof sizeBytes !== 'number' || !Number.isInteger(sizeBytes)
      || sizeBytes < 1 || sizeBytes > limit) {
      return json({ error: 'Tipo de arquivo não aceito ou tamanho acima do limite.' }, 400);
    }
    const id = crypto.randomUUID();
    const now = new Date().toISOString();
    const objectKey = `driver-network/${provider.id}/${id}`;
    await env.DB.prepare(`
      INSERT INTO "DriverNetworkMedia"
        ("id","uploaderProviderId","objectKey","contentType","mediaType","sizeBytes","status","createdAt")
      VALUES (?,?,?,?,?,?,?,?)
    `).bind(id, provider.id, objectKey, contentType, type, sizeBytes, 'PENDING', now).run();
    return json({ id, uploadPath: `/driver-network/media/${id}/upload` }, 201);
  }

  const uploadMatch = path.match(/^\/driver-network\/media\/([0-9a-f-]+)\/upload$/i);
  if (uploadMatch && request.method === 'PUT') {
    const media = await env.DB.prepare(`
      SELECT "objectKey","contentType","sizeBytes","status"
      FROM "DriverNetworkMedia" WHERE "id"=? AND "uploaderProviderId"=?
    `).bind(uploadMatch[1], provider.id)
      .first<{ objectKey: string; contentType: string; sizeBytes: number; status: string }>();
    if (!media) return json({ error: 'Upload não encontrado.' }, 404);
    if (media.status !== 'PENDING') return json({ error: 'Este arquivo já foi enviado.' }, 409);
    const declaredLength = request.headers.get('content-length');
    if (!request.body || request.headers.get('content-type')?.toLowerCase() !== media.contentType
      || (declaredLength !== null && Number(declaredLength) !== Number(media.sizeBytes))) {
      return json({ error: 'Tipo ou tamanho do arquivo não corresponde ao envio preparado.' }, 400);
    }
    const bytes = await request.arrayBuffer();
    if (bytes.byteLength !== Number(media.sizeBytes)) {
      return json({ error: 'O tamanho real do arquivo não corresponde ao informado.' }, 400);
    }
    await env.ASSETS_BUCKET.put(media.objectKey, bytes, {
      httpMetadata: { contentType: media.contentType },
    });
    const uploaded = await env.ASSETS_BUCKET.head(media.objectKey);
    if (!uploaded || uploaded.size !== Number(media.sizeBytes)
      || uploaded.httpMetadata?.contentType !== media.contentType) {
      await env.ASSETS_BUCKET.delete(media.objectKey);
      return json({ error: 'O arquivo enviado não corresponde ao tamanho ou tipo declarado.' }, 400);
    }
    await env.DB.prepare(`
      UPDATE "DriverNetworkMedia" SET "status"='READY',"uploadedAt"=?
      WHERE "id"=? AND "uploaderProviderId"=? AND "status"='PENDING'
    `).bind(new Date().toISOString(), uploadMatch[1], provider.id).run();
    return json({ id: uploadMatch[1], uploaded: true }, 201);
  }

  const mediaMatch = path.match(/^\/driver-network\/media\/([0-9a-f-]+)$/i);
  if (mediaMatch && request.method === 'DELETE') {
    const media = await env.DB.prepare(`
      SELECT "objectKey","status" FROM "DriverNetworkMedia"
      WHERE "id"=? AND "uploaderProviderId"=? AND "status" IN ('PENDING','READY')
        AND NOT EXISTS (SELECT 1 FROM "DriverMessage" WHERE "mediaId"=?)
        AND NOT EXISTS (SELECT 1 FROM "DriverGroupMessage" WHERE "mediaId"=?)
        AND NOT EXISTS (SELECT 1 FROM "DriverPostPhoto" WHERE "mediaId"=?)
        AND NOT EXISTS (SELECT 1 FROM "DriverPost" WHERE "audioMediaId"=?)
        AND NOT EXISTS (SELECT 1 FROM "DriverStory" WHERE "mediaId"=? AND "expiresAt">?)
    `).bind(
      mediaMatch[1],
      provider.id,
      mediaMatch[1],
      mediaMatch[1],
      mediaMatch[1],
      mediaMatch[1],
      mediaMatch[1],
      new Date().toISOString(),
    )
      .first<{ objectKey: string; status: string }>();
    if (!media) return json({ error: 'Arquivo não encontrado ou já utilizado.' }, 404);
    await env.DB.prepare('DELETE FROM "DriverNetworkMedia" WHERE "id"=? AND "uploaderProviderId"=?')
      .bind(mediaMatch[1], provider.id).run();
    if (media.status === 'READY') await env.ASSETS_BUCKET.delete(media.objectKey);
    return new Response(null, { status: 204 });
  }

  if (mediaMatch && request.method === 'GET') {
    const media = await env.DB.prepare(`
      SELECT m."objectKey",m."contentType"
      FROM "DriverNetworkMedia" m
      WHERE m."id"=? AND m."status"='READY'
        AND (
          EXISTS (SELECT 1 FROM "DriverPostPhoto" photo
            JOIN "DriverPost" post ON post."id"=photo."postId"
            JOIN "Provider" author ON author."id"=post."providerId"
            JOIN "User" authorUser ON authorUser."id"=author."userId" AND authorUser."active"=1
            WHERE photo."mediaId"=m."id" AND author."active"=1
              AND author."vehicleVerificationStatus"='APPROVED'
              AND EXISTS (SELECT 1 FROM "VerificationCase" v
                WHERE v."userId"=authorUser."id" AND v."status"='APPROVED'))
          OR EXISTS (SELECT 1 FROM "DriverPost" post
            JOIN "Provider" author ON author."id"=post."providerId"
            JOIN "User" authorUser ON authorUser."id"=author."userId" AND authorUser."active"=1
            WHERE post."audioMediaId"=m."id" AND author."active"=1
              AND author."vehicleVerificationStatus"='APPROVED'
              AND EXISTS (SELECT 1 FROM "VerificationCase" v
                WHERE v."userId"=authorUser."id" AND v."status"='APPROVED'))
          OR EXISTS (SELECT 1 FROM "DriverMessage" dm
            JOIN "DriverConversation" c ON c."id"=dm."conversationId"
            JOIN "DriverNetworkConnection" n ON n."firstProviderId"=c."firstProviderId"
              AND n."secondProviderId"=c."secondProviderId" AND n."status"='ACTIVE'
            WHERE dm."mediaId"=m."id" AND (c."firstProviderId"=? OR c."secondProviderId"=?))
          OR EXISTS (SELECT 1 FROM "DriverGroupMessage" gm
            JOIN "DriverGroupMember" member ON member."groupId"=gm."groupId"
            WHERE gm."mediaId"=m."id" AND member."providerId"=?)
          OR EXISTS (SELECT 1 FROM "DriverStory" story
            JOIN "Provider" author ON author."id"=story."providerId" AND author."active"=1
            JOIN "User" authorUser ON authorUser."id"=author."userId" AND authorUser."active"=1
            WHERE story."mediaId"=m."id" AND story."expiresAt">?
              AND author."vehicleVerificationStatus"='APPROVED'
              AND EXISTS (SELECT 1 FROM "VerificationCase" v
                WHERE v."userId"=authorUser."id" AND v."status"='APPROVED'))
        )
      LIMIT 1
    `).bind(mediaMatch[1], provider.id, provider.id, provider.id, new Date().toISOString())
      .first<{ objectKey: string; contentType: string }>();
    if (!media) return json({ error: 'Arquivo não encontrado ou acesso negado.' }, 404);
    const object = await env.ASSETS_BUCKET.get(media.objectKey);
    if (!object) return json({ error: 'Arquivo não encontrado.' }, 404);
    return new Response(object.body as ConstructorParameters<typeof Response>[0], {
      headers: corsHeaders(request, media.contentType),
    });
  }

  return null;
}
