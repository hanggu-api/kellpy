import type { D1Database } from '@cloudflare/workers-types';

type RecentHistoryEnvironment = {
  DB: D1Database;
};

type RecentHistoryUser = {
  id: string;
  role: string;
};

type RecentHistoryJson = (body: unknown, status?: number) => Response;

type SelectionInput = {
  query: string;
  placeId: string;
  name: string;
  address: string;
  group: string;
  types: string[];
  lat: number | null;
  lng: number | null;
  storeSlug: string | null;
};

const placeGroups = new Set(['food', 'pharmacy', 'fuel', 'hotel', 'generic']);

function jsonResponse(
  json: RecentHistoryJson,
  body: unknown,
  status = 200,
): Response {
  const response = json(body, status);
  response.headers.set('Cache-Control', 'private, no-store');
  return response;
}

function parseSelection(value: unknown): SelectionInput | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  const input = value as Record<string, unknown>;
  if (
    (input.query != null && typeof input.query !== 'string') ||
    (input.storeSlug != null && typeof input.storeSlug !== 'string')
  ) {
    return null;
  }
  const query = typeof input.query === 'string' ? input.query.trim() : '';
  const placeId = typeof input.placeId === 'string' ? input.placeId.trim() : '';
  const name = typeof input.name === 'string' ? input.name.trim() : '';
  const address = typeof input.address === 'string' ? input.address.trim() : '';
  const group = typeof input.group === 'string' ? input.group : '';
  const types = input.types === undefined ? [] : input.types;
  const lat = input.lat == null ? null : input.lat;
  const lng = input.lng == null ? null : input.lng;
  const storeSlug =
    typeof input.storeSlug === 'string' && input.storeSlug.trim()
      ? input.storeSlug.trim()
      : null;

  if (
    query.length > 300 ||
    !placeId ||
    placeId.length > 200 ||
    !name ||
    name.length > 200 ||
    !address ||
    address.length > 500 ||
    !placeGroups.has(group) ||
    !Array.isArray(types) ||
    types.length > 12 ||
    !types.every(
      (type): type is string =>
        typeof type === 'string' && type.length > 0 && type.length <= 80,
    ) ||
    (lat !== null && (typeof lat !== 'number' || !Number.isFinite(lat) || lat < -90 || lat > 90)) ||
    (lng !== null && (typeof lng !== 'number' || !Number.isFinite(lng) || lng < -180 || lng > 180)) ||
    ((lat === null) !== (lng === null)) ||
    (storeSlug !== null && storeSlug.length > 180)
  ) {
    return null;
  }

  return {
    query,
    placeId,
    name,
    address,
    group,
    types,
    lat,
    lng,
    storeSlug,
  };
}

async function getRecentHistory(
  env: RecentHistoryEnvironment,
  userId: string,
  json: RecentHistoryJson,
): Promise<Response> {
  const [searches, stores] = await Promise.all([
    env.DB.prepare(
      `SELECT "query","selectedName"
       FROM "ClientRecentSearch"
       WHERE "userId"=?
       ORDER BY "createdAt" DESC,rowid DESC
       LIMIT 3`,
    )
      .bind(userId)
      .all<{ query: string; selectedName: string }>(),
    env.DB.prepare(
      `SELECT "placeId","name","address","group","typesJson","lat","lng","storeSlug"
       FROM "ClientRecentStore"
       WHERE "userId"=?
       ORDER BY "createdAt" DESC,rowid DESC
       LIMIT 3`,
    )
      .bind(userId)
      .all<{
        placeId: string;
        name: string;
        address: string;
        group: string;
        typesJson: string;
        lat: number | null;
        lng: number | null;
        storeSlug: string | null;
      }>(),
  ]);

  return jsonResponse(json, {
    recentSearches: searches.results ?? [],
    recentStores: (stores.results ?? []).map((store) => ({
      placeId: store.placeId,
      name: store.name,
      address: store.address,
      group: store.group,
      types: JSON.parse(store.typesJson) as string[],
      lat: store.lat,
      lng: store.lng,
      storeSlug: store.storeSlug,
    })),
  });
}

async function recordSelection(
  request: Request,
  env: RecentHistoryEnvironment,
  userId: string,
  json: RecentHistoryJson,
): Promise<Response> {
  const contentLength = Number(request.headers.get('Content-Length') ?? 0);
  if (contentLength > 16_384) {
    return jsonResponse(json, { error: 'Dados da seleção muito grandes.' }, 413);
  }

  let value: unknown;
  try {
    value = await request.json();
  } catch {
    return jsonResponse(json, { error: 'JSON inválido.' }, 400);
  }
  const input = parseSelection(value);
  if (!input) {
    return jsonResponse(json, { error: 'Dados da seleção inválidos.' }, 400);
  }

  const now = new Date().toISOString();
  if (input.query) {
    const normalizedQuery = input.query.toLowerCase();
    await env.DB.prepare(
      `INSERT INTO "ClientRecentSearch"
       ("userId","normalizedQuery","query","selectedName","createdAt")
       VALUES (?,?,?,?,?)
       ON CONFLICT("userId","normalizedQuery") DO UPDATE SET
         "query"=excluded."query",
         "selectedName"=excluded."selectedName",
         "createdAt"=excluded."createdAt"`,
    )
      .bind(userId, normalizedQuery, input.query, input.name, now)
      .run();
    await env.DB.prepare(
      `DELETE FROM "ClientRecentSearch"
       WHERE "userId"=?
         AND "normalizedQuery" NOT IN (
           SELECT "normalizedQuery"
           FROM "ClientRecentSearch"
           WHERE "userId"=?
           ORDER BY "createdAt" DESC,rowid DESC
           LIMIT 3
         )`,
    )
      .bind(userId, userId)
      .run();
  }

  await env.DB.prepare(
    `INSERT INTO "ClientRecentStore"
     ("userId","placeId","name","address","group","typesJson","lat","lng","storeSlug","createdAt")
     VALUES (?,?,?,?,?,?,?,?,?,?)
     ON CONFLICT("userId","placeId") DO UPDATE SET
       "name"=excluded."name",
       "address"=excluded."address",
       "group"=excluded."group",
       "typesJson"=excluded."typesJson",
       "lat"=excluded."lat",
       "lng"=excluded."lng",
       "storeSlug"=excluded."storeSlug",
       "createdAt"=excluded."createdAt"`,
  )
    .bind(
      userId,
      input.placeId,
      input.name,
      input.address,
      input.group,
      JSON.stringify(input.types),
      input.lat,
      input.lng,
      input.storeSlug,
      now,
    )
    .run();
  await env.DB.prepare(
    `DELETE FROM "ClientRecentStore"
     WHERE "userId"=?
       AND "placeId" NOT IN (
         SELECT "placeId"
         FROM "ClientRecentStore"
         WHERE "userId"=?
         ORDER BY "createdAt" DESC,rowid DESC
         LIMIT 3
       )`,
  )
    .bind(userId, userId)
    .run();

  return jsonResponse(json, { saved: true }, 200);
}

export async function handleRecentHistoryRequest(
  request: Request,
  env: RecentHistoryEnvironment,
  path: string,
  user: RecentHistoryUser,
  json: RecentHistoryJson,
): Promise<Response | null> {
  if (path !== '/search/history' && path !== '/search/history/selection') {
    return null;
  }
  if (user.role !== 'CLIENT') {
    return jsonResponse(json, { error: 'Acesso negado.' }, 403);
  }
  if (path === '/search/history' && request.method === 'GET') {
    return getRecentHistory(env, user.id, json);
  }
  if (path === '/search/history/selection' && request.method === 'POST') {
    return recordSelection(request, env, user.id, json);
  }
  return jsonResponse(json, { error: 'Método não permitido.' }, 405);
}
