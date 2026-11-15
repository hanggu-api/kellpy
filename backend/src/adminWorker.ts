import { decodePolylineCoordinates, distanceBetweenCoordinatesMeters, secondsBetween } from './lib/rideTelemetry';

type AdminUser = { id: string; role: string; sessionVersion: number };
type Row = Record<string, any>;
type AdminStatement = {
  bind(...values: unknown[]): AdminStatement;
  first<T extends Row>(): Promise<T | null>;
  all<T extends Row>(): Promise<{ results?: T[] }>;
  run(): Promise<{ meta: { changes: number } }>;
};
type AdminEnv = {
  DB: {
    prepare(sql: string): AdminStatement;
    batch(statements: AdminStatement[]): Promise<unknown>;
  };
  ASSETS_BUCKET: {
    head(key: string): Promise<unknown>;
    get(key: string): Promise<{ body: ReadableStream<Uint8Array>; size: number } | null>;
  };
  JWT_SECRET: string;
};

const SERVICE_STATUSES = [
  'PAYMENT_AUTHORIZING', 'PENDING', 'OFFERED', 'ACCEPTED', 'MISSED_PICKUP',
  'ARRIVED', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED',
];
const PAYMENT_STATUSES = ['PENDING', 'AUTHORIZED', 'PAID', 'FAILED', 'REFUNDED'];
const ACTIVE_RIDE_STATUSES = ['PAYMENT_AUTHORIZING', 'PENDING', 'OFFERED', 'ACCEPTED', 'MISSED_PICKUP', 'ARRIVED', 'IN_PROGRESS'];

function json(data: unknown, status = 200, headers?: Record<string, string>): Response {
  const responseHeaders = new Headers(headers);
  responseHeaders.set('Content-Type', 'application/json; charset=utf-8');
  responseHeaders.set('Cache-Control', 'no-store, private');
  return new Response(JSON.stringify(data), { status, headers: responseHeaders });
}

function error(message: string, status: number): Response {
  return json({ error: message }, status);
}

async function first<T extends Row>(env: AdminEnv, sql: string, ...values: unknown[]): Promise<T | null> {
  return env.DB.prepare(sql).bind(...values).first<T>();
}

async function all<T extends Row>(env: AdminEnv, sql: string, ...values: unknown[]): Promise<T[]> {
  const result = await env.DB.prepare(sql).bind(...values).all<T>();
  return result.results ?? [];
}

async function audit(
  env: AdminEnv,
  actorId: string,
  action: string,
  entityType: string,
  entityId: string | null,
  metadata: unknown,
  ip: string | null,
): Promise<void> {
  await env.DB.prepare(`
    INSERT INTO "AuditLog" ("id","actorId","action","entityType","entityId","metadata","ip","createdAt")
    VALUES (?,?,?,?,?,?,?,?)
  `).bind(
    crypto.randomUUID(),
    actorId,
    action,
    entityType,
    entityId,
    metadata == null ? null : JSON.stringify(metadata),
    ip,
    new Date().toISOString(),
  ).run();
}

function pageParams(url: URL): { page: number; take: number; skip: number } | null {
  const page = Number.parseInt(url.searchParams.get('page') ?? '1', 10);
  const take = Number.parseInt(url.searchParams.get('take') ?? '50', 10);
  if (!Number.isInteger(page) || page < 1 || !Number.isInteger(take) || take < 1 || take > 100) return null;
  return { page, take, skip: (page - 1) * take };
}

function boundedInt(value: string | null, fallback: number, min: number, max: number): number {
  const parsed = Number.parseInt(value ?? '', 10);
  return Number.isNaN(parsed) ? fallback : Math.min(max, Math.max(min, parsed));
}

function sinceDate(days: number): Date {
  const since = new Date();
  since.setUTCHours(0, 0, 0, 0);
  since.setUTCDate(since.getUTCDate() - (days - 1));
  return since;
}

function asBool(value: unknown): boolean {
  return Number(value) === 1;
}

function parseJson(value: unknown): unknown {
  if (typeof value !== 'string') return value ?? null;
  try { return JSON.parse(value); } catch { return null; }
}

function requestIp(request: Request): string | null {
  return request.headers.get('CF-Connecting-IP');
}

function pagination(page: number, take: number, total: number) {
  const skip = (page - 1) * take;
  return { page, take, total, hasMore: skip + take < total };
}

async function dashboard(env: AdminEnv): Promise<Response> {
  const counts = await Promise.all([
    first<{ count: number }>(env, 'SELECT COUNT(*) AS count FROM "User"'),
    first<{ count: number }>(env, 'SELECT COUNT(*) AS count FROM "Provider"'),
    first<{ count: number }>(env, 'SELECT COUNT(*) AS count FROM "ServiceRequest"'),
    first<{ count: number }>(env, `SELECT COUNT(*) AS count FROM "ServiceRequest" WHERE "status" IN ('ACCEPTED','ARRIVED','IN_PROGRESS')`),
    first<{ count: number }>(env, `SELECT COUNT(*) AS count FROM "ServiceRequest" WHERE "status"='COMPLETED'`),
  ]);
  const recent = await all<Row>(env, `
    SELECT s."id",s."title",s."status",s."createdAt",c."name" AS "clientName",
      d."name" AS "providerName"
    FROM "ServiceRequest" s
    JOIN "User" c ON c."id"=s."clientId"
    LEFT JOIN "Provider" p ON p."id"=s."providerId"
    LEFT JOIN "User" d ON d."id"=p."userId"
    ORDER BY s."createdAt" DESC LIMIT 15
  `);
  return json({
    users: Number(counts[0]?.count ?? 0),
    providers: Number(counts[1]?.count ?? 0),
    services: Number(counts[2]?.count ?? 0),
    inProgress: Number(counts[3]?.count ?? 0),
    completed: Number(counts[4]?.count ?? 0),
    recent: recent.map((row) => ({
      id: row.id, title: row.title, status: row.status,
      client: row.clientName, provider: row.providerName ?? null, createdAt: row.createdAt,
    })),
  });
}

async function metrics(env: AdminEnv, url: URL): Promise<Response> {
  const days = boundedInt(url.searchParams.get('days'), 30, 1, 90);
  const since = sinceDate(days);
  const sinceIso = since.toISOString();
  const [byStatusRows, revenue, cancelled, rating, active, dailyRows] = await Promise.all([
    all<{ status: string; count: number }>(env, `
      SELECT "status",COUNT(*) AS count FROM "ServiceRequest"
      WHERE "createdAt">=? GROUP BY "status"
    `, sinceIso),
    first<{ revenue: number | null; count: number }>(env, `
      SELECT SUM(CAST("finalAmount" AS REAL)) AS revenue,COUNT(*) AS count
      FROM "ServiceRequest" WHERE "createdAt">=? AND "status"='COMPLETED'
    `, sinceIso),
    first<{ count: number }>(env, `SELECT COUNT(*) AS count FROM "ServiceRequest" WHERE "createdAt">=? AND "status"='CANCELLED'`, sinceIso),
    first<{ average: number | null; count: number }>(env, `
      SELECT AVG("rating") AS average,COUNT(*) AS count FROM "Review" WHERE "createdAt">=?
    `, sinceIso),
    first<{ count: number }>(env, `
      SELECT COUNT(*) AS count FROM "ServiceRequest" WHERE "status" IN (?,?,?,?,?)
    `, 'PENDING', 'OFFERED', 'ACCEPTED', 'ARRIVED', 'IN_PROGRESS'),
    all<{ day: string; count: number }>(env, `
      SELECT substr("createdAt",1,10) AS day,COUNT(*) AS count
      FROM "ServiceRequest" WHERE "createdAt">=? GROUP BY substr("createdAt",1,10)
    `, sinceIso),
  ]);
  const byStatus = Object.fromEntries(byStatusRows.map((row) => [row.status, Number(row.count)]));
  const total = Object.values(byStatus).reduce((sum, count) => sum + count, 0);
  const completed = byStatus.COMPLETED ?? 0;
  const dailyMap = new Map(dailyRows.map((row) => [row.day, Number(row.count)]));
  const daily = Array.from({ length: days }, (_, index) => {
    const day = new Date(since);
    day.setUTCDate(day.getUTCDate() + index);
    const date = day.toISOString().slice(0, 10);
    return { date, count: dailyMap.get(date) ?? 0 };
  });
  const revenueAmount = Number(revenue?.revenue ?? 0);
  return json({
    days, since: sinceIso, total, completed,
    cancelled: Number(cancelled?.count ?? 0),
    active: Number(active?.count ?? 0),
    revenue: revenueAmount,
    ticket: completed > 0 ? revenueAmount / completed : 0,
    completionRate: total > 0 ? completed / total : 0,
    cancellationRate: total > 0 ? Number(cancelled?.count ?? 0) / total : 0,
    ratingAvg: rating?.average == null ? null : Number(rating.average),
    ratingCount: Number(rating?.count ?? 0),
    byStatus,
    daily,
  });
}

function averageSeconds(values: Array<number | null>): { seconds: number | null; sampleSize: number } {
  const valid = values.filter((value): value is number => value != null);
  return {
    seconds: valid.length ? Math.round(valid.reduce((sum, value) => sum + value, 0) / valid.length) : null,
    sampleSize: valid.length,
  };
}

async function rideOperations(env: AdminEnv, url: URL): Promise<Response> {
  const days = boundedInt(url.searchParams.get('days'), 30, 1, 90);
  const since = sinceDate(days);
  const sinceIso = since.toISOString();
  const [activeRows, incidents, failedPayments, completedUnpaid, rides] = await Promise.all([
    all<{ status: string; count: number }>(env, `
      SELECT "status",COUNT(*) AS count FROM "ServiceRequest"
      WHERE "status" IN (?,?,?,?,?,?,?) GROUP BY "status"
    `, ...ACTIVE_RIDE_STATUSES),
    first<{ count: number }>(env, `SELECT COUNT(*) AS count FROM "RideIncident" WHERE "status"='NEEDS_REVIEW'`),
    first<{ count: number }>(env, `SELECT COUNT(*) AS count FROM "ServiceRequest" WHERE "createdAt">=? AND "paymentStatus"='FAILED'`, sinceIso),
    first<{ count: number }>(env, `SELECT COUNT(*) AS count FROM "ServiceRequest" WHERE "createdAt">=? AND "status"='COMPLETED' AND "paymentStatus"='PENDING'`, sinceIso),
    all<Row>(env, `
      SELECT "id","createdAt","driverAcceptedAt","driverMovedAt","arrivedAt","pinVerifiedAt","paidAt"
      FROM "ServiceRequest" WHERE "createdAt">=? ORDER BY "createdAt" DESC LIMIT 1000
    `, sinceIso),
  ]);
  const ids = rides.map((ride) => String(ride.id));
  const completionEvents = ids.length
    ? await all<{ entityId: string; createdAt: string }>(env, `
      SELECT "entityId","createdAt" FROM "AuditLog"
      WHERE "entityType"='ServiceRequest' AND "action"='RIDE_STATUS_COMPLETED'
        AND "entityId" IN (${ids.map(() => '?').join(',')})
    `, ...ids)
    : [];
  const completedAt = new Map(completionEvents.map((event) => [event.entityId, event.createdAt]));
  const diff = (start: string | null, end: string | null) => secondsBetween(start, end);
  const activeByStatus = Object.fromEntries(activeRows.map((row) => [row.status, Number(row.count)]));
  return json({
    days,
    since: since.toISOString(),
    activeByStatus,
    incidentsToReview: Number(incidents?.count ?? 0),
    failedPayments: Number(failedPayments?.count ?? 0),
    completedUnpaid: Number(completedUnpaid?.count ?? 0),
    averages: {
      requestToAcceptance: averageSeconds(rides.map((ride) => diff(ride.createdAt, ride.driverAcceptedAt))),
      driverDepartureToPickup: averageSeconds(rides.map((ride) => diff(ride.driverMovedAt, ride.arrivedAt))),
      pickupWait: averageSeconds(rides.map((ride) => diff(ride.arrivedAt, ride.pinVerifiedAt))),
      tripDuration: averageSeconds(rides.map((ride) => diff(ride.pinVerifiedAt, completedAt.get(String(ride.id)) ?? null))),
      dropoffToPayment: averageSeconds(rides.map((ride) => diff(completedAt.get(String(ride.id)) ?? null, ride.paidAt))),
    },
  });
}

async function incidentQueue(env: AdminEnv, url: URL): Promise<Response> {
  const take = boundedInt(url.searchParams.get('take'), 50, 1, 100);
  const [rows, total] = await Promise.all([
    all<Row>(env, `
      SELECT i."id",i."type",i."status",i."startedAt",i."detectedAt",i."maxDistanceM",
        s."id" AS "serviceId",s."title",s."status" AS "serviceStatus",
        s."originAddress",s."destAddress",c."name" AS "clientName",d."name" AS "providerName"
      FROM "RideIncident" i
      JOIN "ServiceRequest" s ON s."id"=i."serviceRequestId"
      JOIN "User" c ON c."id"=s."clientId"
      LEFT JOIN "Provider" p ON p."id"=s."providerId"
      LEFT JOIN "User" d ON d."id"=p."userId"
      WHERE i."type"='ROUTE_DEVIATION' AND i."status"='NEEDS_REVIEW'
      ORDER BY i."startedAt" ASC LIMIT ?
    `, take),
    first<{ count: number }>(env, `SELECT COUNT(*) AS count FROM "RideIncident" WHERE "type"='ROUTE_DEVIATION' AND "status"='NEEDS_REVIEW'`),
  ]);
  return json({
    data: rows.map((row) => ({
      id: row.id, type: row.type, status: row.status, startedAt: row.startedAt,
      detectedAt: row.detectedAt, maxDistanceM: row.maxDistanceM,
      serviceRequest: {
        id: row.serviceId, title: row.title, status: row.serviceStatus,
        originAddress: row.originAddress, destAddress: row.destAddress,
        client: { name: row.clientName },
        provider: row.providerName ? { user: { name: row.providerName } } : null,
      },
    })),
    total: Number(total?.count ?? 0),
  });
}

async function users(env: AdminEnv, url: URL): Promise<Response> {
  const paging = pageParams(url);
  if (!paging) return error('Parâmetros de paginação inválidos (page >= 1, take entre 1 e 100)', 400);
  const role = url.searchParams.get('role');
  const active = url.searchParams.get('active');
  const q = (url.searchParams.get('q') ?? '').trim();
  const where: string[] = [];
  const values: unknown[] = [];
  if (['CLIENT', 'PROVIDER', 'ADMIN', 'STORE_ADMIN'].includes(role ?? '')) { where.push('u."role"=?'); values.push(role); }
  if (active === 'true' || active === 'false') { where.push('u."active"=?'); values.push(active === 'true' ? 1 : 0); }
  if (q) {
    where.push('(lower(u."name") LIKE lower(?) OR lower(COALESCE(u."email",\'\')) LIKE lower(?) OR lower(COALESCE(u."phone",\'\')) LIKE lower(?))');
    values.push(`%${q}%`, `%${q}%`, `%${q}%`);
  }

  async function stores(env: AdminEnv, url: URL): Promise<Response> {
    const paging = pageParams(url);
    if (!paging) return error('Parâmetros de paginação inválidos (page >= 1, take entre 1 e 100)', 400);
    const q = (url.searchParams.get('q') ?? '').trim();
    const active = url.searchParams.get('active');
    const where: string[] = [];
    const values: unknown[] = [];
    if (active === 'true' || active === 'false') {
      where.push('"active"=?');
      values.push(active === 'true' ? 1 : 0);
    }

    async function storeDetailAdmin(env: AdminEnv, actor: AdminUser, storeId: string): Promise<Response> {
      const store = await first<Row>(env, `
        SELECT s.*,u."id" AS "adminId",u."name" AS "adminName",u."email" AS "adminEmail"
        FROM "ImportedPlace" s
        LEFT JOIN "StoreAdmin" sa ON sa."storeId"=s."id"
        LEFT JOIN "User" u ON u."id"=sa."userId"
        WHERE s."id"=?
      `, storeId);
      if (!store) return error('Loja não encontrada', 404);
      if (actor.role === 'STORE_ADMIN' && store.adminId !== actor.id) return error('Acesso negado', 403);
      const events = await all<Row>(env, 'SELECT "eventType",COUNT(*) AS count FROM "StoreAnalyticsEvent" WHERE "storeId"=? GROUP BY "eventType"', storeId);
      return json({ ...store, active: asBool(store.active), openNow: store.openNow == null ? null : asBool(store.openNow), storeAdmin: store.adminId ? { id: store.adminId, name: store.adminName, email: store.adminEmail } : null, metrics: Object.fromEntries(events.map((row) => [row.eventType, Number(row.count)])) });
    }

    async function storeMetricsAdmin(env: AdminEnv, actor: AdminUser, storeId: string, url: URL): Promise<Response> {
      const store = await first<Row>(env, 'SELECT s."id",sa."userId" AS "adminId" FROM "ImportedPlace" s LEFT JOIN "StoreAdmin" sa ON sa."storeId"=s."id" WHERE s."id"=?', storeId);
      if (!store) return error('Loja não encontrada', 404);
      if (actor.role === 'STORE_ADMIN' && store.adminId !== actor.id) return error('Acesso negado', 403);
      const days = boundedInt(url.searchParams.get('days'), 30, 1, 365);
      const since = new Date(Date.now() - days * 86_400_000).toISOString();
      const rows = await all<Row>(env, 'SELECT substr("createdAt",1,10) AS day,"eventType",COUNT(*) AS count FROM "StoreAnalyticsEvent" WHERE "storeId"=? AND "createdAt">=? GROUP BY substr("createdAt",1,10),"eventType" ORDER BY day ASC', storeId, since);
      const totals = await all<Row>(env, 'SELECT "eventType",COUNT(*) AS count FROM "StoreAnalyticsEvent" WHERE "storeId"=? AND "createdAt">=? GROUP BY "eventType"', storeId, since);
      return json({ storeId, days, totals: Object.fromEntries(totals.map((row) => [row.eventType, Number(row.count)])), daily: rows.map((row) => ({ date: row.day, eventType: row.eventType, count: Number(row.count) })) });
    }

    async function assignStoreAdminAdmin(request: Request, env: AdminEnv, actor: AdminUser, storeId: string): Promise<Response> {
      if (actor.role !== 'ADMIN') return error('Somente o administrador da plataforma pode vincular administradores', 403);
      const input = await request.json().catch(() => null) as Record<string, unknown> | null;
      const userId = String(input?.userId ?? '').trim();
      if (!userId) return error('userId é obrigatório', 400);
      const store = await first<Row>(env, 'SELECT "id" FROM "ImportedPlace" WHERE "id"=?', storeId);
      const user = await first<Row>(env, 'SELECT "id","active" FROM "User" WHERE "id"=?', userId);
      if (!store) return error('Loja não encontrada', 404);
      if (!user || !asBool(user.active)) return error('Usuário não encontrado ou inativo', 404);
      await env.DB.prepare('INSERT INTO "StoreAdmin" ("id","storeId","userId") VALUES (?,?,?) ON CONFLICT("storeId") DO UPDATE SET "userId"=excluded."userId"').bind(crypto.randomUUID(), storeId, userId).run();
      await audit(env, actor.id, 'STORE_ADMIN_ASSIGNED', 'ImportedPlace', storeId, { userId }, requestIp(request));
      return json({ storeId, userId });
    }

    async function storeDetail(env: AdminEnv, actor: AdminUser, storeId: string): Promise<Response> {
      const store = await first<Row>(env, `
        SELECT s.*,u."id" AS "adminId",u."name" AS "adminName",u."email" AS "adminEmail"
        FROM "ImportedPlace" s
        LEFT JOIN "StoreAdmin" sa ON sa."storeId"=s."id"
        LEFT JOIN "User" u ON u."id"=sa."userId"
        WHERE s."id"=?
      `, storeId);
      if (!store) return error('Loja não encontrada', 404);
      if (actor.role === 'STORE_ADMIN' && store.adminId !== actor.id) return error('Acesso negado', 403);
      const [events, menu] = await Promise.all([
        all<Row>(env, `
          SELECT "eventType",COUNT(*) AS count FROM "StoreAnalyticsEvent"
          WHERE "storeId"=? GROUP BY "eventType" ORDER BY count DESC
        `, storeId),
        all<Row>(env, `SELECT "placeKey","name","lat","lng","source","active" FROM "PlaceMenuCatalog" WHERE "placeKey" LIKE ? LIMIT 1`, `%${storeId}%`),
      ]);
      return json({
        ...store,
        active: asBool(store.active),
        openNow: store.openNow == null ? null : asBool(store.openNow),
        storeAdmin: store.adminId ? { id: store.adminId, name: store.adminName, email: store.adminEmail } : null,
        menu: menu[0] ?? null,
        metrics: Object.fromEntries(events.map((row) => [row.eventType, Number(row.count)])),
      });
    }

    async function storeMetrics(env: AdminEnv, actor: AdminUser, storeId: string, url: URL): Promise<Response> {
      const store = await first<Row>(env, `
        SELECT s."id",sa."userId" AS "adminId" FROM "ImportedPlace" s
        LEFT JOIN "StoreAdmin" sa ON sa."storeId"=s."id" WHERE s."id"=?
      `, storeId);
      if (!store) return error('Loja não encontrada', 404);
      if (actor.role === 'STORE_ADMIN' && store.adminId !== actor.id) return error('Acesso negado', 403);
      const days = boundedInt(url.searchParams.get('days'), 30, 1, 365);
      const since = new Date(Date.now() - days * 86_400_000).toISOString();
      const rows = await all<Row>(env, `
        SELECT substr("createdAt",1,10) AS day,"eventType",COUNT(*) AS count
        FROM "StoreAnalyticsEvent" WHERE "storeId"=? AND "createdAt">=?
        GROUP BY substr("createdAt",1,10),"eventType" ORDER BY day ASC
      `, storeId, since);
      const totals = await all<Row>(env, `
        SELECT "eventType",COUNT(*) AS count FROM "StoreAnalyticsEvent"
        WHERE "storeId"=? AND "createdAt">=? GROUP BY "eventType"
      `, storeId, since);
      return json({ storeId, days, totals: Object.fromEntries(totals.map((row) => [row.eventType, Number(row.count)])), daily: rows.map((row) => ({ date: row.day, eventType: row.eventType, count: Number(row.count) })) });
    }

    async function assignStoreAdmin(request: Request, env: AdminEnv, actor: AdminUser, storeId: string): Promise<Response> {
      if (actor.role !== 'ADMIN') return error('Somente o administrador da plataforma pode vincular administradores', 403);
      const input = await request.json().catch(() => null) as Record<string, unknown> | null;
      const userId = String(input?.userId ?? '').trim();
      if (!userId) return error('userId é obrigatório', 400);
      const [store, user] = await Promise.all([
        first<Row>(env, 'SELECT "id" FROM "ImportedPlace" WHERE "id"=?', storeId),
        first<Row>(env, 'SELECT "id","role","active" FROM "User" WHERE "id"=?', userId),
      ]);
      if (!store) return error('Loja não encontrada', 404);
      if (!user || !asBool(user.active)) return error('Usuário não encontrado ou inativo', 404);
      await env.DB.prepare('INSERT INTO "StoreAdmin" ("id","storeId","userId") VALUES (?,?,?) ON CONFLICT("storeId") DO UPDATE SET "userId"=excluded."userId"')
        .bind(crypto.randomUUID(), storeId, userId).run();
      await audit(env, actor.id, 'STORE_ADMIN_ASSIGNED', 'ImportedPlace', storeId, { userId }, requestIp(request));
      return json({ storeId, userId });
    }
    if (q) {
      where.push('(lower("name") LIKE lower(?) OR lower("address") LIKE lower(?) OR lower(COALESCE("category",\'\')) LIKE lower(?) OR lower(COALESCE("phone",\'\')) LIKE lower(?))');
      values.push(...Array(4).fill(`%${q}%`));
    }
    const clause = where.length ? `WHERE ${where.join(' AND ')}` : '';
    const [rows, total] = await Promise.all([
      all<Row>(env, `
        SELECT "id","googlePlaceId","name","address","neighborhood","city","state","postcode",
          "lat","lng","category","phone","website","openingHours","openNow","source","cityContext",
          "active","email","instagram","facebook","whatsapp","social","enrichedAt","googleEnrichedAt",
          "googleLookupStatus","createdAt","updatedAt"
        FROM "ImportedPlace" ${clause}
        ORDER BY "updatedAt" DESC,"name" ASC LIMIT ? OFFSET ?
      `, ...values, paging.take, paging.skip),
      first<{ count: number }>(env, `SELECT COUNT(*) AS count FROM "ImportedPlace" ${clause}`, ...values),
    ]);
    return json({ data: rows.map((row) => ({
      ...row,
      active: asBool(row.active),
      openNow: row.openNow == null ? null : asBool(row.openNow),
    })), pagination: pagination(paging.page, paging.take, Number(total?.count ?? 0)) });
  }

  function storeInput(input: Record<string, unknown> | null, partial: boolean): { updates: string[]; values: unknown[]; data: Record<string, unknown> } | { error: string } {
    if (!input || typeof input !== 'object') return { error: 'Corpo da solicitação inválido' };
    const fields: Array<[string, string, (value: unknown) => unknown]> = [
      ['name', 'name', (value) => String(value ?? '').trim()],
      ['address', 'address', (value) => String(value ?? '').trim()],
      ['neighborhood', 'neighborhood', (value) => String(value ?? '').trim() || null],
      ['city', 'city', (value) => String(value ?? '').trim()],
      ['state', 'state', (value) => String(value ?? '').trim().toUpperCase()],
      ['postcode', 'postcode', (value) => String(value ?? '').trim() || null],
      ['category', 'category', (value) => String(value ?? '').trim()],
      ['phone', 'phone', (value) => String(value ?? '').trim() || null],
      ['website', 'website', (value) => String(value ?? '').trim() || null],
      ['openingHours', 'openingHours', (value) => String(value ?? '').trim() || null],
      ['email', 'email', (value) => String(value ?? '').trim().toLowerCase() || null],
      ['instagram', 'instagram', (value) => String(value ?? '').trim() || null],
      ['facebook', 'facebook', (value) => String(value ?? '').trim() || null],
      ['whatsapp', 'whatsapp', (value) => String(value ?? '').trim() || null],
      ['social', 'social', (value) => String(value ?? '').trim() || null],
    ];
    const updates: string[] = [];
    const values: unknown[] = [];
    const data: Record<string, unknown> = {};
    for (const [inputName, column, normalize] of fields) {
      if (partial && input[inputName] === undefined) continue;
      const value = normalize(input[inputName]);
      if (['name', 'address', 'city', 'state', 'category'].includes(inputName) && String(value).length < 2) {
        return { error: `${inputName} deve ter ao menos 2 caracteres` };
      }
      updates.push(`"${column}"=?`);
      values.push(value);
      data[inputName] = value;
    }
    for (const [inputName, column] of [['lat', 'lat'], ['lng', 'lng']] as const) {
      if (partial && input[inputName] === undefined) continue;
      const value = Number(input[inputName]);
      if (!Number.isFinite(value) || (inputName === 'lat' && Math.abs(value) > 90) || (inputName === 'lng' && Math.abs(value) > 180)) {
        return { error: `${inputName} inválida` };
      }
      updates.push(`"${column}"=?`);
      values.push(value);
      data[inputName] = value;
    }
    if (input.active !== undefined) {
      if (typeof input.active !== 'boolean') return { error: 'active deve ser booleano' };
      updates.push('"active"=?'); values.push(input.active ? 1 : 0); data.active = input.active;
    }
    return { updates, values, data };
  }

  async function createStore(request: Request, env: AdminEnv, actor: AdminUser): Promise<Response> {
    const input = await request.json().catch(() => null) as Record<string, unknown> | null;
    const parsed = storeInput(input, false);
    if ('error' in parsed) return error(parsed.error ?? 'Dados da loja inválidos', 400);
    const id = crypto.randomUUID();
    const now = new Date().toISOString();
    await env.DB.prepare(`
      INSERT INTO "ImportedPlace" ("id","name","address","neighborhood","city","state","postcode","lat","lng",
        "category","phone","website","openingHours","active","email","instagram","facebook","whatsapp","social",
        "source","cityContext","createdAt","updatedAt")
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
    `).bind(
      id, parsed.data.name, parsed.data.address, parsed.data.neighborhood, parsed.data.city, parsed.data.state,
      parsed.data.postcode, parsed.data.lat, parsed.data.lng, parsed.data.category, parsed.data.phone,
      parsed.data.website, parsed.data.openingHours, parsed.data.active === false ? 0 : 1, parsed.data.email,
      parsed.data.instagram, parsed.data.facebook, parsed.data.whatsapp, parsed.data.social,
      'admin', `${String(input?.city ?? parsed.data.city)}-${String(input?.state ?? parsed.data.state)}`, now, now,
    ).run();
    await audit(env, actor.id, 'STORE_CREATED', 'ImportedPlace', id, parsed.data, requestIp(request));
    return json(await first<Row>(env, 'SELECT * FROM "ImportedPlace" WHERE "id"=?', id), 201);
  }

  async function updateStore(request: Request, env: AdminEnv, actor: AdminUser, storeId: string): Promise<Response> {
    const input = await request.json().catch(() => null) as Record<string, unknown> | null;
    const parsed = storeInput(input, true);
    if ('error' in parsed) return error(parsed.error ?? 'Dados da loja inválidos', 400);
    if (parsed.updates.length === 0) return error('Nenhum campo editável foi enviado', 400);
    const target = await first<Row>(env, 'SELECT * FROM "ImportedPlace" WHERE "id"=?', storeId);
    if (!target) return error('Loja não encontrada', 404);
    parsed.updates.push('"updatedAt"=?');
    parsed.values.push(new Date().toISOString(), storeId);
    await env.DB.prepare(`UPDATE "ImportedPlace" SET ${parsed.updates.join(',')} WHERE "id"=?`).bind(...parsed.values).run();
    await audit(env, actor.id, 'STORE_UPDATED', 'ImportedPlace', storeId, { before: target, after: parsed.data }, requestIp(request));
    return json(await first<Row>(env, 'SELECT * FROM "ImportedPlace" WHERE "id"=?', storeId));
  }
  const clause = where.length ? `WHERE ${where.join(' AND ')}` : '';
  const [rows, total] = await Promise.all([
    all<Row>(env, `
      SELECT u."id",u."name",u."email",u."phone",u."role",u."active",u."createdAt",
        p."available" AS "providerAvailable",p."ratingAvg" AS "providerRatingAvg"
      FROM "User" u LEFT JOIN "Provider" p ON p."userId"=u."id"
      ${clause} ORDER BY u."createdAt" DESC LIMIT ? OFFSET ?
    `, ...values, paging.take, paging.skip),
    first<{ count: number }>(env, `SELECT COUNT(*) AS count FROM "User" u ${clause}`, ...values),
  ]);
  return json({
    data: rows.map((row) => ({
      id: row.id, name: row.name, email: row.email, phone: row.phone,
      role: row.role, active: asBool(row.active), createdAt: row.createdAt,
      provider: row.providerAvailable == null ? null : {
        available: asBool(row.providerAvailable),
        ratingAvg: row.providerRatingAvg == null ? null : Number(row.providerRatingAvg),
      },
    })),
    pagination: pagination(paging.page, paging.take, Number(total?.count ?? 0)),
  });
}

async function stores(env: AdminEnv, url: URL, actor: AdminUser): Promise<Response> {
  const paging = pageParams(url);
  if (!paging) return error('Parâmetros de paginação inválidos', 400);
  const q = (url.searchParams.get('q') ?? '').trim();
  const active = url.searchParams.get('active');
  const where: string[] = [];
  const values: unknown[] = [];
  if (actor.role === 'STORE_ADMIN') {
    where.push('EXISTS (SELECT 1 FROM "StoreAdmin" sa WHERE sa."storeId"="ImportedPlace"."id" AND sa."userId"=?)');
    values.push(actor.id);
  }
  if (active === 'true' || active === 'false') { where.push('"active"=?'); values.push(active === 'true' ? 1 : 0); }
  if (q) {
    where.push('(lower("name") LIKE lower(?) OR lower("address") LIKE lower(?) OR lower("category") LIKE lower(?) OR lower(COALESCE("phone",\'\')) LIKE lower(?))');
    values.push(...Array(4).fill(`%${q}%`));
  }
  const clause = where.length ? `WHERE ${where.join(' AND ')}` : '';
  const [rows, total] = await Promise.all([
    all<Row>(env, `SELECT * FROM "ImportedPlace" ${clause} ORDER BY "updatedAt" DESC,"name" ASC LIMIT ? OFFSET ?`, ...values, paging.take, paging.skip),
    first<{ count: number }>(env, `SELECT COUNT(*) AS count FROM "ImportedPlace" ${clause}`, ...values),
  ]);
  return json({ data: rows.map((row) => ({ ...row, active: asBool(row.active), openNow: row.openNow == null ? null : asBool(row.openNow) })), pagination: pagination(paging.page, paging.take, Number(total?.count ?? 0)) });
}

function normalizeStoreInput(input: Record<string, unknown> | null, partial: boolean) {
  if (!input) return { error: 'Corpo da solicitação inválido' } as const;
  const data: Record<string, unknown> = {};
  const required = ['name', 'address', 'city', 'state', 'category'];
  const textFields = ['name', 'address', 'neighborhood', 'city', 'state', 'postcode', 'category', 'phone', 'website', 'openingHours', 'email', 'instagram', 'facebook', 'whatsapp', 'social'];
  for (const key of textFields) {
    if (partial && input[key] === undefined) continue;
    const value = String(input[key] ?? '').trim();
    if (required.includes(key) && value.length < 2) return { error: `${key} deve ter ao menos 2 caracteres` } as const;
    data[key] = value || null;
  }
  for (const key of ['lat', 'lng']) {
    if (partial && input[key] === undefined) continue;
    const value = Number(input[key]);
    if (!Number.isFinite(value) || (key === 'lat' && Math.abs(value) > 90) || (key === 'lng' && Math.abs(value) > 180)) return { error: `${key} inválida` } as const;
    data[key] = value;
  }
  if (input.active !== undefined) {
    if (typeof input.active !== 'boolean') return { error: 'active deve ser booleano' } as const;
    data.active = input.active ? 1 : 0;
  }
  return { data } as const;
}

async function createStore(request: Request, env: AdminEnv, actor: AdminUser): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  const parsed = normalizeStoreInput(input, false);
  if ('error' in parsed) return error(parsed.error ?? 'Dados da loja inválidos', 400);
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const d = parsed.data;
  await env.DB.prepare(`INSERT INTO "ImportedPlace" ("id","name","address","neighborhood","city","state","postcode","lat","lng","category","phone","website","openingHours","active","email","instagram","facebook","whatsapp","social","source","cityContext","createdAt","updatedAt") VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`)
    .bind(id, d.name, d.address, d.neighborhood, d.city, d.state, d.postcode, d.lat, d.lng, d.category, d.phone, d.website, d.openingHours, d.active ?? 1, d.email, d.instagram, d.facebook, d.whatsapp, d.social, 'admin', `${d.city}-${d.state}`, now, now).run();
  await audit(env, actor.id, 'STORE_CREATED', 'ImportedPlace', id, d, requestIp(request));
  return json(await first<Row>(env, 'SELECT * FROM "ImportedPlace" WHERE "id"=?', id), 201);
}

async function updateStore(request: Request, env: AdminEnv, actor: AdminUser, storeId: string): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  const parsed = normalizeStoreInput(input, true);
  if ('error' in parsed) return error(parsed.error ?? 'Dados da loja inválidos', 400);
  const target = await first<Row>(env, 'SELECT * FROM "ImportedPlace" WHERE "id"=?', storeId);
  if (!target) return error('Loja não encontrada', 404);
  const entries = Object.entries(parsed.data);
  if (!entries.length) return error('Nenhum campo editável foi enviado', 400);
  const now = new Date().toISOString();
  await env.DB.prepare(`UPDATE "ImportedPlace" SET ${entries.map(([key]) => `"${key}"=?`).join(',')}, "updatedAt"=? WHERE "id"=?`)
    .bind(...entries.map(([, value]) => value), now, storeId).run();
  await audit(env, actor.id, 'STORE_UPDATED', 'ImportedPlace', storeId, { before: target, after: parsed.data }, requestIp(request));
  return json(await first<Row>(env, 'SELECT * FROM "ImportedPlace" WHERE "id"=?', storeId));
}

async function updateUser(request: Request, env: AdminEnv, actor: AdminUser, userId: string): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  if (!input || typeof input !== 'object') return error('Corpo da solicitação inválido', 400);
  const target = await first<Row>(env, `SELECT "id","name","email","phone","role","active","createdAt" FROM "User" WHERE "id"=?`, userId);
  if (!target) return error('Usuário não encontrado', 404);
  const updates: string[] = [];
  const values: unknown[] = [];
  const data: Record<string, unknown> = {};
  if (input.name !== undefined) {
    const name = String(input.name).trim();
    if (name.length < 2) return error('Nome deve ter ao menos 2 caracteres', 400);
    updates.push('"name"=?'); values.push(name); data.name = name;
  }
  if (input.email !== undefined) {
    const email = String(input.email ?? '').trim().toLowerCase();
    if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return error('E-mail inválido', 400);
    updates.push('"email"=?'); values.push(email || null); data.email = email || null;
  }
  if (input.phone !== undefined) {
    const phone = String(input.phone ?? '').replace(/\s+/g, '');
    if (phone && !/^\+?\d{8,15}$/.test(phone)) return error('Telefone inválido. Use de 8 a 15 dígitos.', 400);
    updates.push('"phone"=?'); values.push(phone || null); data.phone = phone || null;
  }
  if (input.role !== undefined) {
    const role = String(input.role);
    if (!['CLIENT', 'PROVIDER', 'ADMIN', 'STORE_ADMIN'].includes(role)) return error('Papel inválido', 400);
    if (role !== 'ADMIN' && userId === actor.id) return error('Você não pode rebaixar o próprio acesso de administrador', 400);
    updates.push('"role"=?'); values.push(role); data.role = role;
  }
  if (updates.length === 0) return error('Nenhum campo editável foi enviado', 400);
  const conflict = await first<Row>(env, `
    SELECT "id" FROM "User" WHERE "id"<>? AND
      (("email" IS NOT NULL AND "email"=?) OR ("phone" IS NOT NULL AND "phone"=?)) LIMIT 1
  `, userId, data.email ?? target.email, data.phone ?? target.phone);
  if (conflict) return error('E-mail ou telefone já usado por outro usuário', 409);
  updates.push('"updatedAt"=?');
  values.push(new Date().toISOString(), userId);
  try {
    await env.DB.prepare(`UPDATE "User" SET ${updates.join(',')} WHERE "id"=?`).bind(...values).run();
  } catch (cause) {
    if (cause instanceof Error && /UNIQUE constraint failed/i.test(cause.message)) {
      return error('E-mail ou telefone já usado por outro usuário', 409);
    }
    throw cause;
  }
  const updated = await first<Row>(env, `SELECT "id","name","email","phone","role","active","createdAt" FROM "User" WHERE "id"=?`, userId);
  await audit(env, actor.id, 'USER_UPDATED', 'User', userId, {
    before: { name: target.name, email: target.email, phone: target.phone, role: target.role },
    after: data,
  }, requestIp(request));
  return json(updated);
}

async function updateUserStatus(request: Request, env: AdminEnv, actor: AdminUser, userId: string): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  if (typeof input?.active !== 'boolean') return error('Campo active é obrigatório', 400);
  if (!input.active && actor.id === userId) return error('Você não pode suspender a própria conta', 400);
  const now = new Date().toISOString();
  const result = await env.DB.prepare(input.active
    ? `UPDATE "User" SET "active"=1,"updatedAt"=? WHERE "id"=?`
    : `UPDATE "User" SET "active"=0,"sessionVersion"="sessionVersion"+1,"updatedAt"=? WHERE "id"=?`,
  ).bind(now, userId).run();
  if (result.meta.changes !== 1) return error('Usuário não encontrado', 404);
  await audit(env, actor.id, input.active ? 'USER_ACTIVATED' : 'USER_DEACTIVATED', 'User', userId, { active: input.active }, requestIp(request));
  return json({ id: userId, active: input.active });
}

async function providers(env: AdminEnv, url: URL): Promise<Response> {
  const paging = pageParams(url);
  if (!paging) return error('Parâmetros de paginação inválidos (page >= 1, take entre 1 e 100)', 400);
  const q = (url.searchParams.get('q') ?? '').trim();
  const available = url.searchParams.get('available');
  const where: string[] = [];
  const values: unknown[] = [];
  if (available === 'true' || available === 'false') {
    where.push('p."available"=?'); values.push(available === 'true' ? 1 : 0);
  }
  if (q) {
    where.push('(lower(u."name") LIKE lower(?) OR lower(COALESCE(u."email",\'\')) LIKE lower(?) OR lower(COALESCE(u."phone",\'\')) LIKE lower(?))');
    values.push(`%${q}%`, `%${q}%`, `%${q}%`);
  }
  const clause = where.length ? `WHERE ${where.join(' AND ')}` : '';
  const [rows, total] = await Promise.all([
    all<Row>(env, `
      SELECT p."id",p."available",p."stripeAccountId",p."ratingAvg",p."ratingCount",
        p."vehicleType",p."vehicleBrand",p."vehicleModel",p."vehicleColor",p."vehicleYear",p."vehiclePlate",
        u."id" AS "userId",u."name",u."email",u."phone",u."active" AS "userActive",
        pl."lat",pl."lng",
        (SELECT COUNT(*) FROM "ServiceRequest" r WHERE r."providerId"=p."id") AS "requestsCount",
        (SELECT COUNT(*) FROM "Review" rv WHERE rv."providerId"=p."id") AS "reviewsCount",
        (SELECT COUNT(*) FROM "DemoPayout" dp WHERE dp."providerId"=p."id") AS "demoPayoutsCount"
      FROM "Provider" p JOIN "User" u ON u."id"=p."userId"
      LEFT JOIN "ProviderLocation" pl ON pl."providerId"=p."id"
      ${clause} ORDER BY p."createdAt" DESC LIMIT ? OFFSET ?
    `, ...values, paging.take, paging.skip),
    first<{ count: number }>(env, `
      SELECT COUNT(*) AS count FROM "Provider" p JOIN "User" u ON u."id"=p."userId" ${clause}
    `, ...values),
  ]);
  return json({
    data: rows.map((row) => ({
      id: row.id, available: asBool(row.available), stripeAccountId: row.stripeAccountId ?? null,
      ratingAvg: Number(row.ratingAvg ?? 0), ratingCount: Number(row.ratingCount ?? 0),
      vehicleType: row.vehicleType, vehicleBrand: row.vehicleBrand, vehicleModel: row.vehicleModel,
      vehicleColor: row.vehicleColor, vehicleYear: row.vehicleYear, vehiclePlate: row.vehiclePlate,
      lat: row.lat ?? null, lng: row.lng ?? null,
      user: { id: row.userId, name: row.name, email: row.email, phone: row.phone, active: asBool(row.userActive) },
      _count: {
        requests: Number(row.requestsCount ?? 0),
        reviews: Number(row.reviewsCount ?? 0),
        demoPayouts: Number(row.demoPayoutsCount ?? 0),
      },
    })),
    pagination: pagination(paging.page, paging.take, Number(total?.count ?? 0)),
  });
}

async function providerStatus(request: Request, env: AdminEnv, actor: AdminUser, providerId: string): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  if (typeof input?.active !== 'boolean') return error('Campo active é obrigatório', 400);
  const provider = await first<{ id: string; userId: string }>(env, `SELECT "id","userId" FROM "Provider" WHERE "id"=?`, providerId);
  if (!provider) return error('Prestador não encontrado', 404);
  const now = new Date().toISOString();
  const statements = [
    env.DB.prepare(`UPDATE "Provider" SET "active"=?,"updatedAt"=? WHERE "id"=?`).bind(input.active ? 1 : 0, now, providerId),
    input.active
      ? env.DB.prepare(`UPDATE "User" SET "active"=1,"updatedAt"=? WHERE "id"=?`).bind(now, provider.userId)
      : env.DB.prepare(`UPDATE "User" SET "active"=0,"sessionVersion"="sessionVersion"+1,"updatedAt"=? WHERE "id"=?`).bind(now, provider.userId),
  ];
  await env.DB.batch(statements);
  await audit(env, actor.id, input.active ? 'PROVIDER_ACTIVATED' : 'PROVIDER_SUSPENDED', 'Provider', providerId, { active: input.active, userId: provider.userId }, requestIp(request));
  return json({ id: providerId, active: input.active, userId: provider.userId });
}

async function providerConnectStatus(env: AdminEnv, providerId: string): Promise<Response> {
  const provider = await first<Row>(env, `
    SELECT "id","stripeAccountId","stripeConnectLastErrorCode","stripeConnectLastErrorType",
      "stripeConnectLastErrorParam","stripeConnectLastErrorStatus","stripeConnectLastErrorRequestId",
      "stripeConnectLastErrorMessage","stripeConnectLastErrorAt"
    FROM "Provider" WHERE "id"=?
  `, providerId);
  if (!provider) return error('Prestador não encontrado', 404);
  if (provider.stripeAccountId) {
    return error('A consulta de status da Stripe não está configurada neste Worker de staging', 503);
  }
  const stripeStatus = {
    connected: Boolean(provider.stripeAccountId),
    detailsSubmitted: false, transfersEnabled: false, payoutsEnabled: false,
    requirementsDue: [], requirementsPastDue: [], requirementsPendingVerification: [],
    requirementsEventuallyDue: [], requirementErrors: [], disabledReason: null,
  };
  return json({
    stripeStatus,
    stripeAccountId: provider.stripeAccountId ?? null,
    lastError: provider.stripeConnectLastErrorCode ? {
      code: provider.stripeConnectLastErrorCode,
      type: provider.stripeConnectLastErrorType,
      param: provider.stripeConnectLastErrorParam,
      status: provider.stripeConnectLastErrorStatus,
      requestId: provider.stripeConnectLastErrorRequestId,
      message: provider.stripeConnectLastErrorMessage,
      occurredAt: provider.stripeConnectLastErrorAt,
    } : null,
  });
}

async function demoPayouts(env: AdminEnv, providerId: string): Promise<Response> {
  const provider = await first<{ id: string }>(env, `SELECT "id" FROM "Provider" WHERE "id"=?`, providerId);
  if (!provider) return error('Prestador não encontrado', 404);
  const rows = await all<Row>(env, `
    SELECT "id","amountCents","currency","createdAt" FROM "DemoPayout"
    WHERE "providerId"=? ORDER BY "createdAt" DESC,"id" DESC LIMIT 100
  `, providerId);
  return json({ data: rows.map((row) => ({
    id: row.id, amountCents: row.amountCents, currency: row.currency, createdAt: row.createdAt,
    simulated: true, label: 'Repasse simulado — sem movimentação financeira',
  })) });
}

async function services(env: AdminEnv, url: URL): Promise<Response> {
  const paging = pageParams(url);
  if (!paging) return error('Parâmetros de paginação inválidos (page >= 1, take entre 1 e 100)', 400);
  const status = url.searchParams.get('status');
  const paymentStatus = url.searchParams.get('paymentStatus');
  const q = (url.searchParams.get('q') ?? '').trim();
  const where: string[] = [];
  const values: unknown[] = [];
  if (SERVICE_STATUSES.includes(status ?? '')) { where.push('s."status"=?'); values.push(status); }
  if (PAYMENT_STATUSES.includes(paymentStatus ?? '')) { where.push('s."paymentStatus"=?'); values.push(paymentStatus); }
  if (q) {
    where.push(`(lower(s."title") LIKE lower(?) OR lower(s."originAddress") LIKE lower(?) OR
      lower(COALESCE(s."destAddress",'')) LIKE lower(?) OR lower(c."name") LIKE lower(?) OR lower(COALESCE(d."name",'')) LIKE lower(?))`);
    values.push(...Array(5).fill(`%${q}%`));
  }
  const clause = where.length ? `WHERE ${where.join(' AND ')}` : '';
  const [rows, total] = await Promise.all([
    all<Row>(env, `
      SELECT s."id",s."title",s."status",s."suggestedPrice",s."originAddress",s."destAddress",s."createdAt",
        c."id" AS "clientId",c."name" AS "clientName",c."phone" AS "clientPhone",
        p."id" AS "providerId",p."available",p."ratingAvg",p."ratingCount",p."vehiclePlate",p."vehicleModel",
        d."id" AS "providerUserId",d."name" AS "providerName",d."phone" AS "providerPhone"
      FROM "ServiceRequest" s JOIN "User" c ON c."id"=s."clientId"
      LEFT JOIN "Provider" p ON p."id"=s."providerId"
      LEFT JOIN "User" d ON d."id"=p."userId"
      ${clause} ORDER BY s."createdAt" DESC LIMIT ? OFFSET ?
    `, ...values, paging.take, paging.skip),
    first<{ count: number }>(env, `
      SELECT COUNT(*) AS count FROM "ServiceRequest" s
      JOIN "User" c ON c."id"=s."clientId"
      LEFT JOIN "Provider" p ON p."id"=s."providerId"
      LEFT JOIN "User" d ON d."id"=p."userId" ${clause}
    `, ...values),
  ]);
  return json({
    data: rows.map((row) => ({
      id: row.id, title: row.title, status: row.status, suggestedPrice: row.suggestedPrice,
      originAddress: row.originAddress, destAddress: row.destAddress, createdAt: row.createdAt,
      client: { id: row.clientId, name: row.clientName, phone: row.clientPhone },
      provider: row.providerId ? {
        id: row.providerId, available: asBool(row.available), ratingAvg: Number(row.ratingAvg ?? 0),
        ratingCount: Number(row.ratingCount ?? 0), vehiclePlate: row.vehiclePlate, vehicleModel: row.vehicleModel,
        user: { id: row.providerUserId, name: row.providerName, phone: row.providerPhone },
      } : null,
    })),
    pagination: pagination(paging.page, paging.take, Number(total?.count ?? 0)),
  });
}

async function serviceDetail(env: AdminEnv, serviceId: string): Promise<Response> {
  const service = await first<Row>(env, `
    SELECT s.*,c."id" AS "client_id",c."name" AS "client_name",c."phone" AS "client_phone",
      c."email" AS "client_email",c."active" AS "client_active",
      p."id" AS "provider_id",p."available" AS "provider_available",p."ratingAvg" AS "provider_ratingAvg",
      p."ratingCount" AS "provider_ratingCount",p."vehiclePlate" AS "provider_vehiclePlate",
      p."vehicleModel" AS "provider_vehicleModel",d."id" AS "provider_userId",
      d."name" AS "provider_name",d."phone" AS "provider_phone",d."active" AS "provider_userActive"
    FROM "ServiceRequest" s JOIN "User" c ON c."id"=s."clientId"
    LEFT JOIN "Provider" p ON p."id"=s."providerId"
    LEFT JOIN "User" d ON d."id"=p."userId" WHERE s."id"=?
  `, serviceId);
  if (!service) return error('Viagem não encontrada', 404);
  const [reviews, offers, stops, adjustments, transactions, incidents, rideLocations, events] = await Promise.all([
    all<Row>(env, `SELECT "id","rating","comment","createdAt" FROM "Review" WHERE "serviceRequestId"=? ORDER BY "createdAt" ASC`, serviceId),
    all<Row>(env, `
      SELECT o."id",o."status",o."createdAt",o."respondedAt",o."price",p."id" AS "providerId",u."name" AS "providerName"
      FROM "ServiceOffer" o JOIN "Provider" p ON p."id"=o."providerId"
      JOIN "User" u ON u."id"=p."userId" WHERE o."serviceRequestId"=? ORDER BY o."createdAt" ASC LIMIT 100
    `, serviceId),
    all<Row>(env, `SELECT "id","address","routeFee","requestedAt","arrivedAt","completedAt" FROM "RideStop" WHERE "serviceRequestId"=? ORDER BY "requestedAt" ASC`, serviceId),
    all<Row>(env, `SELECT "id","type","amount","reason","createdAt" FROM "FareAdjustment" WHERE "serviceRequestId"=? ORDER BY "createdAt" ASC`, serviceId),
    all<Row>(env, `
      SELECT "id","method","status","amount","idempotencyKey","externalId","createdAt","updatedAt"
      FROM "PaymentTransaction" WHERE "serviceRequestId"=? ORDER BY "createdAt" ASC
    `, serviceId),
    all<Row>(env, `
      SELECT "id","type","status","startedAt","detectedAt","endedAt","reviewedAt","reviewedById","reviewNote","maxDistanceM"
      FROM "RideIncident" WHERE "serviceRequestId"=? ORDER BY "createdAt" ASC
    `, serviceId),
    all<Row>(env, `
      SELECT "id","lat","lng","capturedAt" FROM "RideLocation"
      WHERE "serviceRequestId"=? AND "role"='PROVIDER' ORDER BY "capturedAt" ASC LIMIT 2000
    `, serviceId),
    all<Row>(env, `
      SELECT "id","actorId","action","metadata","createdAt" FROM "AuditLog"
      WHERE "entityType"='ServiceRequest' AND "entityId"=? ORDER BY "createdAt" ASC LIMIT 500
    `, serviceId),
  ]);
  const actorIds = [...new Set(events.flatMap((event) => event.actorId ? [String(event.actorId)] : []))];
  const actors = actorIds.length
    ? await all<Row>(env, `SELECT "id","name","role" FROM "User" WHERE "id" IN (${actorIds.map(() => '?').join(',')})`, ...actorIds)
    : [];
  const actorMap = new Map(actors.map((actor) => [actor.id, actor]));
  const completedAt = events.find((event) => event.action === 'RIDE_STATUS_COMPLETED')?.createdAt ?? null;
  const pinAttempts = events.filter((event) => event.action === 'RIDE_PIN_ATTEMPT');
  const routeLocations = rideLocations.map((point) => ({
    id: point.id, lat: Number(point.lat), lng: Number(point.lng), capturedAt: point.capturedAt,
  }));
  const tripLocations = service.pinVerifiedAt && completedAt
    ? routeLocations.filter((point) => point.capturedAt >= service.pinVerifiedAt && point.capturedAt <= completedAt)
    : service.pinVerifiedAt
      ? routeLocations.filter((point) => point.capturedAt >= service.pinVerifiedAt)
      : [];
  const actualDistanceM = tripLocations.length >= 2
    ? tripLocations.slice(1).reduce((distance, point, index) => distance + distanceBetweenCoordinatesMeters(
      tripLocations[index]!, point,
    ), 0)
    : null;
  const tripDurationSeconds = secondsBetween(service.pinVerifiedAt, completedAt);
  const nextRide = service.providerId && completedAt
    ? await first<{ driverMovedAt: string }>(env, `
      SELECT "driverMovedAt" FROM "ServiceRequest"
      WHERE "providerId"=? AND "driverMovedAt">? AND "status" IN ('ACCEPTED','MISSED_PICKUP','ARRIVED','IN_PROGRESS','COMPLETED')
      ORDER BY "driverMovedAt" ASC LIMIT 1
    `, service.providerId, completedAt)
    : null;
  const plannedRoute = service.plannedRoutePolyline
    ? decodePolylineCoordinates(String(service.plannedRoutePolyline))
    : null;
  const safeService = { ...service };
  delete safeService.startPin;
  delete safeService.plannedRoutePolyline;
  const { client_id, client_name, client_phone, client_email, client_active,
    provider_id, provider_available, provider_ratingAvg, provider_ratingCount,
    provider_vehiclePlate, provider_vehicleModel, provider_userId, provider_name,
    provider_phone, provider_userActive, ...serviceFields } = safeService;
  return json({
    ...serviceFields,
    client: {
      id: client_id, name: client_name, phone: client_phone, email: client_email, active: asBool(client_active),
    },
    provider: provider_id ? {
      id: provider_id, available: asBool(provider_available),
      ratingAvg: Number(provider_ratingAvg ?? 0), ratingCount: Number(provider_ratingCount ?? 0),
      vehiclePlate: provider_vehiclePlate, vehicleModel: provider_vehicleModel,
      user: { id: provider_userId, name: provider_name, phone: provider_phone, active: asBool(provider_userActive) },
    } : null,
    reviews,
    offers: offers.map((offer) => ({
      id: offer.id, status: offer.status, createdAt: offer.createdAt,
      respondedAt: offer.respondedAt, price: offer.price,
      provider: { id: offer.providerId, name: offer.providerName },
    })),
    stops,
    fareAdjustments: adjustments,
    paymentTransactions: transactions,
    incidents,
    rideLocations: routeLocations,
    tripLocations,
    plannedRoute,
    events: events.map((event) => ({
      ...event, metadata: parseJson(event.metadata),
      actor: event.actorId ? actorMap.get(event.actorId) ?? null : null,
    })),
    calculated: {
      secondsFromRequestToAcceptance: secondsBetween(service.createdAt, service.driverAcceptedAt),
      secondsFromDriverDepartureToPickup: secondsBetween(service.driverMovedAt, service.arrivedAt),
      secondsFromArrivalToBoarding: secondsBetween(service.arrivedAt, service.pinVerifiedAt),
      tripDurationSeconds,
      secondsFromDropoffToPayment: secondsBetween(completedAt, service.paidAt),
      secondsFromDropoffToNextMovement: secondsBetween(completedAt, nextRide?.driverMovedAt),
      actualDistanceM: actualDistanceM == null ? null : Math.round(actualDistanceM),
      plannedDistanceM: service.routeDistanceM,
      distanceOverPlanRatio: actualDistanceM != null && service.routeDistanceM
        ? Math.round(actualDistanceM / service.routeDistanceM * 100) / 100
        : null,
      averageTripSpeedKmh: actualDistanceM != null && tripDurationSeconds
        ? Math.round(actualDistanceM / tripDurationSeconds * 3.6 * 10) / 10
        : null,
      pinAttempts: pinAttempts.length ? {
        total: pinAttempts.length,
        incorrect: pinAttempts.filter((event) => {
          const metadata = parseJson(event.metadata);
          return typeof metadata === 'object' && metadata !== null
            && 'valid' in metadata && metadata.valid === false;
        }).length,
      } : null,
      routeDeviationMonitoringAvailable: plannedRoute != null && stops.length === 0,
      providerLocationSamples: routeLocations.length,
    },
  });
}

async function updateService(request: Request, env: AdminEnv, actor: AdminUser, serviceId: string): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  if (!input || typeof input !== 'object') return error('Corpo da solicitação inválido', 400);
  const service = await first<Row>(env, `SELECT "id","status","finalAmount","title" FROM "ServiceRequest" WHERE "id"=?`, serviceId);
  if (!service) return error('Viagem não encontrada', 404);
  const updates: string[] = [];
  const values: unknown[] = [];
  let nextStatus: string | null = null;
  if (input.status !== undefined) {
    const status = String(input.status);
    if (!SERVICE_STATUSES.includes(status)) return error('Status inválido', 400);
    if (status === 'COMPLETED' && service.status !== 'IN_PROGRESS') return error('Só é possível concluir uma viagem em andamento', 400);
    if (status === 'CANCELLED') {
      if (service.status === 'COMPLETED') return error('Uma viagem concluída não pode ser cancelada', 400);
      const reason = typeof input.cancellationReason === 'string' ? input.cancellationReason.trim() : '';
      if (reason.length < 3) return error('Informe o motivo do cancelamento', 400);
      updates.push('"cancelledBy"=?', '"cancellationReason"=?');
      values.push(actor.id, reason);
    }
    updates.push('"status"=?'); values.push(status); nextStatus = status;
  }
  if (input.finalAmount !== undefined) {
    const amount = Number(input.finalAmount);
    if (!Number.isFinite(amount) || amount < 0 || amount > 1_000_000) return error('Valor final inválido', 400);
    updates.push('"finalAmount"=?'); values.push(amount.toFixed(2));
  }
  if (input.title !== undefined) {
    const title = String(input.title).trim();
    if (title.length < 2) return error('Título inválido', 400);
    updates.push('"title"=?'); values.push(title);
  }
  if (!updates.length) return error('Nenhum campo editável foi enviado', 400);
  updates.push('"updatedAt"=?');
  values.push(new Date().toISOString(), serviceId);
  await env.DB.prepare(`UPDATE "ServiceRequest" SET ${updates.join(',')} WHERE "id"=?`).bind(...values).run();
  await audit(env, actor.id, nextStatus ? 'SERVICE_UPDATED_STATUS' : 'SERVICE_UPDATED', 'ServiceRequest', serviceId, {
    before: { status: service.status, finalAmount: service.finalAmount },
    after: input,
  }, requestIp(request));
  return serviceDetail(env, serviceId);
}

async function reviewIncident(request: Request, env: AdminEnv, actor: AdminUser, serviceId: string, incidentId: string): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  const status = input?.status;
  const note = typeof input?.note === 'string' ? input.note.trim() : '';
  if (!['CONFIRMED', 'DISMISSED'].includes(String(status)) || note.length < 3 || note.length > 500) {
    return error('Informe se o alerta foi confirmado ou descartado e o motivo (3 a 500 caracteres).', 400);
  }
  const incident = await first<Row>(env, `
    SELECT * FROM "RideIncident" WHERE "id"=? AND "serviceRequestId"=? AND "type"='ROUTE_DEVIATION' AND "status"='NEEDS_REVIEW'
  `, incidentId, serviceId);
  if (!incident) return error('Alerta não encontrado ou já revisado', 404);
  const now = new Date().toISOString();
  const updated = await env.DB.prepare(`
    UPDATE "RideIncident" SET "status"=?,"reviewedAt"=?,"reviewedById"=?,"reviewNote"=?,"updatedAt"=?
    WHERE "id"=? AND "status"='NEEDS_REVIEW' AND "reviewedAt" IS NULL
  `).bind(status, now, actor.id, note, now, incidentId).run();
  if (updated.meta.changes !== 1) return error('Este alerta já foi revisado por outro operador', 409);
  await audit(env, actor.id, 'RIDE_INCIDENT_REVIEWED', 'ServiceRequest', serviceId, { incidentId, status, note }, requestIp(request));
  return json({ ...incident, status, reviewedAt: now, reviewedById: actor.id, reviewNote: note });
}

async function deleteService(env: AdminEnv, actor: AdminUser, serviceId: string): Promise<Response> {
  const service = await first<{ id: string; clientId: string; providerId: string | null }>(
    env, `SELECT "id","clientId","providerId" FROM "ServiceRequest" WHERE "id"=?`, serviceId,
  );
  if (!service) return error('Viagem não encontrada', 404);
  const offers = await all<{ id: string }>(env, `SELECT "id" FROM "ServiceOffer" WHERE "serviceRequestId"=?`, serviceId);
  const statements = [
    env.DB.prepare(`DELETE FROM "Notification" WHERE "serviceId"=?`).bind(serviceId),
    env.DB.prepare(`
      DELETE FROM "AuditLog" WHERE ("entityType"='ServiceRequest' AND "entityId"=?)
        OR ("entityType"='ServiceOffer' AND "entityId" IN (${offers.length ? offers.map(() => '?').join(',') : "''"}))
    `).bind(serviceId, ...offers.map((offer) => offer.id)),
    env.DB.prepare(`UPDATE "User" SET "pendingCancellationFee"=0,"pendingCardFareBalance"=0 WHERE "id"=?`).bind(service.clientId),
    env.DB.prepare(`DELETE FROM "ServiceRequest" WHERE "id"=?`).bind(serviceId),
  ];
  if (service.providerId) {
    statements.push(env.DB.prepare(`
      UPDATE "Provider" SET "ratingAvg"=COALESCE((
        SELECT ROUND(AVG("rating"),1) FROM "Review" WHERE "providerId"=?
      ),0),"ratingCount"=(
        SELECT COUNT(*) FROM "Review" WHERE "providerId"=?
      ) WHERE "id"=?
    `).bind(service.providerId, service.providerId, service.providerId));
  }
  await env.DB.batch(statements);
  return json({ deleted: true });
}

async function verificationCases(env: AdminEnv, url: URL): Promise<Response> {
  const status = url.searchParams.get('status');
  const statuses = status === 'REVIEWABLE' ? ['PENDING', 'IN_REVIEW']
    : status && ['PENDING', 'IN_REVIEW', 'APPROVED', 'REJECTED'].includes(status) ? [status]
      : null;
  if (status && !statuses) return error('Status de verificação inválido', 400);
  const where = statuses
    ? `AND (v."status" IN (${statuses.map(() => '?').join(',')})
         OR p."vehicleVerificationStatus" IN (${statuses.map(() => '?').join(',')})
         OR d."vehicleVerificationStatus" IN (${statuses.map(() => '?').join(',')}))`
    : '';
  const params = statuses ? [...statuses, ...statuses, ...statuses] : [];
  const cases = await all<Row>(env, `
    SELECT v."id",v."userId",v."status",v."rejectionReason",v."reviewedAt",v."createdAt",
      u."name",u."email",u."phone",u."role",
      p."id" AS "providerId",p."vehicleType",p."vehicleBrand",p."vehicleModel",p."vehicleColor",
      p."vehicleYear",p."vehiclePlate",p."vehicleVerificationStatus",
      p."vehicleVerificationRejectionReason",p."vehicleVerificationReviewedAt",
      d."userId" AS "courierProfileId",d."vehicleType" AS "courierVehicleType",
      d."vehicleBrand" AS "courierVehicleBrand",d."vehicleModel" AS "courierVehicleModel",
      d."vehicleColor" AS "courierVehicleColor",d."vehicleYear" AS "courierVehicleYear",
      d."vehiclePlate" AS "courierVehiclePlate",
      d."vehicleVerificationStatus" AS "courierVehicleVerificationStatus",
      d."vehicleVerificationRejectionReason" AS "courierVehicleVerificationRejectionReason",
      d."vehicleVerificationReviewedAt" AS "courierVehicleVerificationReviewedAt"
    FROM "VerificationCase" v JOIN "User" u ON u."id"=v."userId"
    LEFT JOIN "Provider" p ON p."userId"=u."id"
    LEFT JOIN "StoreDeliveryCourier" d ON d."userId"=u."id"
    WHERE u."role" IN ('PROVIDER','DELIVERY_DRIVER') ${where}
    ORDER BY v."createdAt" DESC LIMIT 100
  `, ...params);
  if (!cases.length) return json([]);
  const ids = cases.map((row) => String(row.id));
  const assets = await all<Row>(env, `
    SELECT "caseId","type","contentType","sizeBytes","createdAt" FROM "VerificationAsset"
    WHERE "caseId" IN (${ids.map(() => '?').join(',')})
  `, ...ids);
  const byCase = new Map<string, Row[]>();
  for (const asset of assets) {
    const group = byCase.get(asset.caseId) ?? [];
    group.push({
      type: asset.type, contentType: asset.contentType,
      sizeBytes: asset.sizeBytes, createdAt: asset.createdAt,
    });
    byCase.set(asset.caseId, group);
  }
  return json(cases.map((row) => ({
    id: row.id, status: row.status, rejectionReason: row.rejectionReason,
    reviewedAt: row.reviewedAt, createdAt: row.createdAt,
    user: {
      name: row.name, email: row.email, phone: row.phone, role: row.role,
      provider: row.providerId ? {
        id: row.providerId, vehicleType: row.vehicleType, vehicleBrand: row.vehicleBrand,
        vehicleModel: row.vehicleModel, vehicleColor: row.vehicleColor, vehicleYear: row.vehicleYear,
        vehiclePlate: row.vehiclePlate, vehicleVerificationStatus: row.vehicleVerificationStatus,
        vehicleVerificationRejectionReason: row.vehicleVerificationRejectionReason,
        vehicleVerificationReviewedAt: row.vehicleVerificationReviewedAt,
      } : null,
      deliveryCourier: row.courierProfileId ? {
        id: row.courierProfileId, vehicleType: row.courierVehicleType,
        vehicleBrand: row.courierVehicleBrand, vehicleModel: row.courierVehicleModel,
        vehicleColor: row.courierVehicleColor, vehicleYear: row.courierVehicleYear,
        vehiclePlate: row.courierVehiclePlate,
        vehicleVerificationStatus: row.courierVehicleVerificationStatus,
        vehicleVerificationRejectionReason: row.courierVehicleVerificationRejectionReason,
        vehicleVerificationReviewedAt: row.courierVehicleVerificationReviewedAt,
      } : null,
    },
    assets: byCase.get(String(row.id)) ?? [],
  })));
}

async function signedToken(env: AdminEnv, actor: AdminUser): Promise<string> {
  const base64url = (value: string | Uint8Array) => {
    const bytes = typeof value === 'string' ? new TextEncoder().encode(value) : value;
    let binary = '';
    for (const byte of bytes) binary += String.fromCharCode(byte);
    return btoa(binary).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
  };
  const header = base64url(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const payload = base64url(JSON.stringify({
    sub: actor.id, sv: actor.sessionVersion, exp: Math.floor(Date.now() / 1000) + 60,
  }));
  const key = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode(env.JWT_SECRET),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'],
  );
  const signature = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(`${header}.${payload}`));
  return `${header}.${payload}.${base64url(new Uint8Array(signature))}`;
}

async function verificationAssetUrl(request: Request, env: AdminEnv, actor: AdminUser, caseId: string, type: string): Promise<Response> {
  const asset = await first<{ s3Key: string }>(env, `
    SELECT "s3Key" FROM "VerificationAsset" WHERE "caseId"=? AND "type"=?
  `, caseId, type);
  if (!asset) return error('Arquivo de verificação não encontrado', 404);
  const object = await env.ASSETS_BUCKET.head(asset.s3Key);
  if (!object) return error('Arquivo ainda não está disponível no armazenamento', 404);
  const url = new URL(request.url);
  url.pathname = `/api/v1/admin/verification/assets/${encodeURIComponent(caseId)}/${encodeURIComponent(type)}/download`;
  url.search = new URLSearchParams({ token: await signedToken(env, actor) }).toString();
  return json({ url: url.toString(), expiresIn: 60 });
}

async function downloadVerificationAsset(env: AdminEnv, caseId: string, type: string): Promise<Response> {
  const asset = await first<{ s3Key: string; contentType: string }>(env, `
    SELECT "s3Key","contentType" FROM "VerificationAsset" WHERE "caseId"=? AND "type"=?
  `, caseId, type);
  if (!asset) return error('Arquivo de verificação não encontrado', 404);
  const object = await env.ASSETS_BUCKET.get(asset.s3Key);
  if (!object) return error('Arquivo ainda não está disponível no armazenamento', 404);
  return new Response(object.body, {
    headers: {
      'Content-Type': asset.contentType,
      'Content-Length': String(object.size),
      'Content-Disposition': 'inline',
      'Cache-Control': 'private, no-store',
      'X-Content-Type-Options': 'nosniff',
    },
  });
}

async function reviewVerification(
  request: Request,
  env: AdminEnv,
  actor: AdminUser,
  caseId: string,
  approve: boolean,
): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  const scope = input?.scope;
  if (scope !== 'identity' && scope !== 'vehicle') {
    return error(approve ? 'Informe se a aprovação é de identidade ou veículo' : 'Informe se a recusa é de identidade ou veículo', 400);
  }
  const reason = typeof input?.reason === 'string' ? input.reason.trim() : '';
  if (!approve && reason.length < 3) return error('Motivo da rejeição é obrigatório', 400);
  const verification = await first<Row>(env, `
    SELECT v."id",v."status",u."role",
      p."id" AS "providerId",p."vehicleVerificationStatus",
      d."userId" AS "courierProfileId",
      d."vehicleVerificationStatus" AS "courierVehicleVerificationStatus"
    FROM "VerificationCase" v JOIN "User" u ON u."id"=v."userId"
    LEFT JOIN "Provider" p ON p."userId"=u."id"
    LEFT JOIN "StoreDeliveryCourier" d ON d."userId"=u."id"
    WHERE v."id"=?
  `, caseId);
  if (!verification) return error('Caso de verificação não encontrado', 404);
  const isCourier = verification.role === 'DELIVERY_DRIVER';
  const profileId = isCourier ? verification.courierProfileId : verification.providerId;
  if (!profileId) return error('O caso não pertence a um prestador ou entregador', 409);
  const currentStatus = scope === 'identity'
    ? verification.status
    : isCourier
      ? verification.courierVehicleVerificationStatus
      : verification.vehicleVerificationStatus;
  if (!['PENDING', 'IN_REVIEW'].includes(String(currentStatus))) {
    return error(approve ? 'Envie os documentos para análise antes de aprovar' : 'Envie os documentos para análise antes de recusar', 409);
  }
  const requiredTypes = scope === 'identity' ? ['ID_FRONT', 'ID_BACK'] : ['VEHICLE_PHOTO', 'VEHICLE_VIDEO'];
  const assets = await all<{ type: string; s3Key: string }>(env, `
    SELECT "type","s3Key" FROM "VerificationAsset"
    WHERE "caseId"=? AND "type" IN (${requiredTypes.map(() => '?').join(',')})
  `, caseId, ...requiredTypes);
  if (requiredTypes.some((type) => !assets.some((asset) => asset.type === type))) {
    return error(approve ? 'Faltam arquivos obrigatórios para esta aprovação' : 'Faltam arquivos obrigatórios para revisar esta documentação', 409);
  }
  if (approve) {
    const available = await Promise.all(assets.map((asset) => env.ASSETS_BUCKET.head(asset.s3Key)));
    if (available.some((object) => !object)) return error('Um ou mais arquivos não estão disponíveis no armazenamento privado', 409);
  }
  const now = new Date().toISOString();
  const status = approve ? 'APPROVED' : 'REJECTED';
  const statements = scope === 'identity'
    ? [env.DB.prepare(`
        UPDATE "VerificationCase" SET "status"=?,"reviewedAt"=?,"rejectionReason"=?,"updatedAt"=? WHERE "id"=?
      `).bind(status, now, approve ? null : reason, now, caseId)]
    : isCourier
      ? [env.DB.prepare(`
          UPDATE "StoreDeliveryCourier" SET "available"=CASE WHEN ?='REJECTED' THEN 0 ELSE "available" END,
            "vehicleVerificationStatus"=?,"vehicleVerificationReviewedAt"=?,
            "vehicleVerificationRejectionReason"=? WHERE "userId"=?
        `).bind(status, status, now, approve ? null : reason, profileId)]
      : [env.DB.prepare(`
        UPDATE "Provider" SET "available"=CASE WHEN ?='REJECTED' THEN 0 ELSE "available" END,
          "vehicleVerificationStatus"=?,"vehicleVerificationReviewedAt"=?,
          "vehicleVerificationRejectionReason"=?,"updatedAt"=? WHERE "id"=?
      `).bind(status, status, now, approve ? null : reason, now, profileId)];
  if (scope === 'identity' && !approve) {
    statements.push(isCourier
      ? env.DB.prepare(`
          UPDATE "StoreDeliveryCourier" SET "available"=0 WHERE "userId"=?
        `).bind(profileId)
      : env.DB.prepare(`
          UPDATE "Provider" SET "available"=0,"updatedAt"=? WHERE "id"=?
        `).bind(now, profileId));
  }
  const action = `VERIFICATION_${scope.toUpperCase()}_${status}`;
  statements.push(env.DB.prepare(`
    INSERT INTO "AuditLog" ("id","actorId","action","entityType","entityId","metadata","ip","createdAt")
    VALUES (?,?,?,?,?,?,?,?)
  `).bind(
    crypto.randomUUID(), actor.id, action,
    scope === 'identity' ? 'VerificationCase' : isCourier ? 'StoreDeliveryCourier' : 'Provider',
    scope === 'identity' ? caseId : profileId,
    JSON.stringify({ scope, ...(approve ? {} : { reason }) }),
    requestIp(request), now,
  ));
  await env.DB.batch(statements);
  return json({
    id: scope === 'identity' ? caseId : profileId,
    scope, status, reviewedAt: now,
  });
}

async function storeDetailRoute(env: AdminEnv, actor: AdminUser, storeId: string): Promise<Response> {
  const store = await first<Row>(env, 'SELECT s.*,sa."userId" AS "adminId" FROM "ImportedPlace" s LEFT JOIN "StoreAdmin" sa ON sa."storeId"=s."id" WHERE s."id"=?', storeId);
  if (!store) return error('Loja não encontrada', 404);
  if (actor.role === 'STORE_ADMIN' && store.adminId !== actor.id) return error('Acesso negado', 403);
  const events = await all<Row>(env, 'SELECT "eventType",COUNT(*) AS count FROM "StoreAnalyticsEvent" WHERE "storeId"=? GROUP BY "eventType"', storeId);
  return json({ ...store, active: asBool(store.active), openNow: store.openNow == null ? null : asBool(store.openNow), metrics: Object.fromEntries(events.map((row) => [row.eventType, Number(row.count)])) });
}

async function storeMetricsRoute(env: AdminEnv, actor: AdminUser, storeId: string, url: URL): Promise<Response> {
  const store = await first<Row>(env, 'SELECT s."id",sa."userId" AS "adminId" FROM "ImportedPlace" s LEFT JOIN "StoreAdmin" sa ON sa."storeId"=s."id" WHERE s."id"=?', storeId);
  if (!store) return error('Loja não encontrada', 404);
  if (actor.role === 'STORE_ADMIN' && store.adminId !== actor.id) return error('Acesso negado', 403);
  const days = boundedInt(url.searchParams.get('days'), 30, 1, 365);
  const since = new Date(Date.now() - days * 86_400_000).toISOString();
  const rows = await all<Row>(env, 'SELECT substr("createdAt",1,10) AS day,"eventType",COUNT(*) AS count FROM "StoreAnalyticsEvent" WHERE "storeId"=? AND "createdAt">=? GROUP BY substr("createdAt",1,10),"eventType" ORDER BY day ASC', storeId, since);
  const totals = await all<Row>(env, 'SELECT "eventType",COUNT(*) AS count FROM "StoreAnalyticsEvent" WHERE "storeId"=? AND "createdAt">=? GROUP BY "eventType"', storeId, since);
  return json({ storeId, days, totals: Object.fromEntries(totals.map((row) => [row.eventType, Number(row.count)])), daily: rows });
}

async function assignStoreAdminRoute(request: Request, env: AdminEnv, actor: AdminUser, storeId: string): Promise<Response> {
  if (actor.role !== 'ADMIN') return error('Somente o administrador da plataforma pode vincular administradores', 403);
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  const userId = String(input?.userId ?? '').trim();
  if (!userId) return error('userId é obrigatório', 400);
  const store = await first<Row>(env, 'SELECT "id" FROM "ImportedPlace" WHERE "id"=?', storeId);
  const user = await first<Row>(env, 'SELECT "id","active" FROM "User" WHERE "id"=?', userId);
  if (!store) return error('Loja não encontrada', 404);
  if (!user || !asBool(user.active)) return error('Usuário não encontrado ou inativo', 404);
  await env.DB.prepare('INSERT INTO "StoreAdmin" ("id","storeId","userId") VALUES (?,?,?) ON CONFLICT("storeId") DO UPDATE SET "userId"=excluded."userId"').bind(crypto.randomUUID(), storeId, userId).run();
  await audit(env, actor.id, 'STORE_ADMIN_ASSIGNED', 'ImportedPlace', storeId, { userId }, requestIp(request));
  return json({ storeId, userId });
}

async function auditLogs(env: AdminEnv, url: URL): Promise<Response> {
  const requested = Number.parseInt(url.searchParams.get('take') ?? '100', 10);
  if (!Number.isInteger(requested) || requested < 1 || requested > 500) return error('Quantidade inválida. Use um número entre 1 e 500.', 400);
  const filters: string[] = [];
  const values: unknown[] = [];
  const action = url.searchParams.get('action');
  const entityType = url.searchParams.get('entityType');
  if (action) { filters.push('"action"=?'); values.push(action); }
  if (entityType) { filters.push('"entityType"=?'); values.push(entityType); }
  const clause = filters.length ? `WHERE ${filters.join(' AND ')}` : '';
  const rows = await all<Row>(env, `
    SELECT "id","actorId","action","entityType","entityId","metadata","ip","createdAt"
    FROM "AuditLog" ${clause} ORDER BY "createdAt" DESC LIMIT ?
  `, ...values, requested);
  return json(rows.map((row) => ({ ...row, metadata: parseJson(row.metadata) })));
}

export async function handleAdminRequest(
  request: Request,
  env: AdminEnv,
  actor: AdminUser,
  path: string,
): Promise<Response | null> {
  if (!path.startsWith('/admin/')) return null;
  if (actor.role !== 'ADMIN' && actor.role !== 'STORE_ADMIN') return error('Acesso negado', 403);
  const url = new URL(request.url);
  const method = request.method.toUpperCase();
  if (path === '/admin/dashboard' && method === 'GET') return dashboard(env);
  if (path === '/admin/metrics' && method === 'GET') return metrics(env, url);
  if (path === '/admin/ride-operations' && method === 'GET') return rideOperations(env, url);
  if (path === '/admin/ride-operations/incidents' && method === 'GET') return incidentQueue(env, url);
  if (path === '/admin/users' && method === 'GET') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return users(env, url);
  }
  if (path === '/admin/stores' && method === 'GET') {
    return stores(env, url, actor);
  }
  if (path === '/admin/stores' && method === 'POST') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return createStore(request, env, actor);
  }
  if (path === '/admin/providers' && method === 'GET') return providers(env, url);
  if (path === '/admin/services' && method === 'GET') return services(env, url);
  if (path === '/admin/audit-logs' && method === 'GET') return auditLogs(env, url);

  let match = path.match(/^\/admin\/users\/([^/]+)$/);
  if (match && method === 'PATCH') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return updateUser(request, env, actor, decodeURIComponent(match[1]!));
  }
  match = path.match(/^\/admin\/users\/([^/]+)\/status$/);
  if (match && method === 'PATCH') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return updateUserStatus(request, env, actor, decodeURIComponent(match[1]!));
  }
  match = path.match(/^\/admin\/stores\/([^/]+)$/);
  if (match && method === 'PATCH') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return updateStore(request, env, actor, decodeURIComponent(match[1]!));
  }
  match = path.match(/^\/admin\/stores\/([^/]+)$/);
  if (match && method === 'GET')   return storeDetailRoute(env, actor, decodeURIComponent(match[1]!));
  match = path.match(/^\/admin\/stores\/([^/]+)\/metrics$/);
  if (match && method === 'GET') return storeMetricsRoute(env, actor, decodeURIComponent(match[1]!), url);
  match = path.match(/^\/admin\/stores\/([^/]+)\/admin$/);
  if (match && method === 'PUT') return assignStoreAdminRoute(request, env, actor, decodeURIComponent(match[1]!));
  match = path.match(/^\/admin\/providers\/([^/]+)\/status$/);
  if (match && method === 'PATCH') return providerStatus(request, env, actor, decodeURIComponent(match[1]!));
  match = path.match(/^\/admin\/providers\/([^/]+)\/connect-status$/);
  if (match && method === 'GET') return providerConnectStatus(env, decodeURIComponent(match[1]!));
  match = path.match(/^\/admin\/providers\/([^/]+)\/demo-payouts$/);
  if (match && method === 'GET') return demoPayouts(env, decodeURIComponent(match[1]!));
  match = path.match(/^\/admin\/services\/([^/]+)$/);
  if (match) {
    const id = decodeURIComponent(match[1]!);
    if (method === 'GET') return serviceDetail(env, id);
    if (method === 'PATCH') return updateService(request, env, actor, id);
    if (method === 'DELETE') return deleteService(env, actor, id);
  }
  match = path.match(/^\/admin\/services\/([^/]+)\/incidents\/([^/]+)$/);
  if (match && method === 'PATCH') {
    return reviewIncident(request, env, actor, decodeURIComponent(match[1]!), decodeURIComponent(match[2]!));
  }
  if (path === '/admin/verification/cases' && method === 'GET') return verificationCases(env, url);
  match = path.match(/^\/admin\/verification\/cases\/([^/]+)\/assets\/([^/]+)\/url$/);
  if (match && method === 'GET') {
    return verificationAssetUrl(request, env, actor, decodeURIComponent(match[1]!), decodeURIComponent(match[2]!));
  }
  match = path.match(/^\/admin\/verification\/assets\/([^/]+)\/([^/]+)\/download$/);
  if (match && method === 'GET') {
    return downloadVerificationAsset(env, decodeURIComponent(match[1]!), decodeURIComponent(match[2]!));
  }
  match = path.match(/^\/admin\/verification\/cases\/([^/]+)\/(approve|reject)$/);
  if (match && method === 'POST') {
    return reviewVerification(request, env, actor, decodeURIComponent(match[1]!), match[2] === 'approve');
  }
  return null;
}
