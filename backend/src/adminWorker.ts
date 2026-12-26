import { decodePolylineCoordinates, distanceBetweenCoordinatesMeters, secondsBetween } from './lib/rideTelemetry';
import {
  parseRideCancellationGeofence,
  parseRideCancellationPolicy,
  validateRideCancellationPolicyValues,
  type RideCancellationGeofence,
  type RideCancellationPolicy,
  type RideCancellationPolicyValues,
} from './lib/rideCancellationPolicy';
import type { RidePointCompletionSettlement } from './lib/ridePointCompletion';

type AdminUser = { id: string; role: string; sessionVersion: number };
type Row = Record<string, any>;
type RegionalPriceInput = {
  serviceOfferingId: string;
  state: string;
  city: string | null;
  multiplier: number;
  basePriceCents: number;
  active: boolean;
};
type AdminStatement = {
  bind(...values: unknown[]): AdminStatement;
  first<T extends Row>(): Promise<T | null>;
  all<T extends Row>(): Promise<{ results?: T[] }>;
  run(): Promise<{ meta: { changes: number } }>;
};
type AdminEnv = {
  DB: {
    prepare(sql: string): AdminStatement;
    batch(
      statements: AdminStatement[],
    ): Promise<Array<{ meta: { changes: number } }>>;
  };
  ASSETS_BUCKET: {
    head(key: string): Promise<unknown>;
    get(key: string): Promise<{ body: ReadableStream<Uint8Array>; size: number } | null>;
  };
  JWT_SECRET: string;
};
export type AdminCompletionDependencies = {
  settlePointRideCompletion?: (
    serviceId: string,
    finalAmount: number | null,
  ) => Promise<RidePointCompletionSettlement | Response>;
  afterRideCompleted?: (
    serviceId: string,
    settlement: RidePointCompletionSettlement | null,
  ) => Promise<void>;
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

async function rideCancellationPolicy(env: AdminEnv): Promise<Response> {
  const row = await first<Record<string, unknown>>(env, 'SELECT * FROM "RideCancellationPolicy" WHERE "id"=1');
  if (!row) return error('A política de cancelamento ainda não foi inicializada.', 503);
  const policy = parseRideCancellationPolicy(row);
  if (!policy) {
    console.error('Configuração administrativa da política de cancelamento inválida');
    return error('A configuração da política está inválida. Revise-a antes de editar.', 503);
  }
  const versions = await all<{ version: number; snapshot: string; updatedById: string | null; createdAt: string }>(
    env,
    'SELECT "version","snapshot","updatedById","createdAt" FROM "RideCancellationPolicyVersion" ORDER BY "version" DESC LIMIT 20',
  );
  return json({
    policy,
    versions: versions.map((item) => ({
      version: Number(item.version),
      snapshot: parseJson(item.snapshot),
      updatedById: item.updatedById,
      createdAt: item.createdAt,
    })),
  });
}

async function updateRideCancellationPolicy(
  request: Request,
  env: AdminEnv,
  actor: AdminUser,
): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  if (!input || Array.isArray(input) || typeof input !== 'object') return error('Envie uma política válida.', 400);
  const expectedVersion = input.expectedVersion;
  const values = validateRideCancellationPolicyValues(input);
  if (!Number.isSafeInteger(expectedVersion) || Number(expectedVersion) < 1 || !values) {
    return error('A política contém campos inválidos ou fora dos limites permitidos.', 400);
  }
  const currentRow = await first<Record<string, unknown>>(env, 'SELECT * FROM "RideCancellationPolicy" WHERE "id"=1');
  if (!currentRow) return error('A política de cancelamento ainda não foi inicializada.', 503);
  const current = parseRideCancellationPolicy(currentRow);
  if (!current) {
    console.error('Configuração administrativa da política de cancelamento inválida');
    return error('A configuração da política está inválida. Revise-a antes de editar.', 503);
  }
  if (current.version !== expectedVersion) {
    return json({ error: 'A política foi atualizada por outra pessoa. Recarregue antes de salvar.', currentVersion: current.version }, 409);
  }

  const version = current.version + 1;
  const updatedAt = new Date().toISOString();
  const snapshot: RideCancellationPolicy = { version, ...values };
  const snapshotJson = JSON.stringify(snapshot);
  const result = await env.DB.batch([
    env.DB.prepare(`
      UPDATE "RideCancellationPolicy" SET
        "version"=?,"movementThresholdM"=?,"movementFeeCents"=?,"movementFeePercent"=?,"passengerAbsenceRadiusM"=?,
        "stationaryWaitSeconds"=?,"movingWaitSeconds"=?,"passengerMovementThresholdM"=?,
        "driverArrivalRadiusM"=?,"gpsFreshnessSeconds"=?,"arrivalFeePercent"=?,
        "noShowFeePercent"=?,"platformFeeCents"=?,"updatedById"=?,"updatedAt"=?
      WHERE "id"=1 AND "version"=?
    `).bind(
      version,
      values.movementThresholdM,
      values.movementFeeCents,
      values.movementFeePercent,
      values.passengerAbsenceRadiusM,
      values.stationaryWaitSeconds,
      values.movingWaitSeconds,
      values.passengerMovementThresholdM,
      values.driverArrivalRadiusM,
      values.gpsFreshnessSeconds,
      values.arrivalFeePercent,
      values.noShowFeePercent,
      values.platformFeeCents,
      actor.id,
      updatedAt,
      expectedVersion,
    ),
    env.DB.prepare(`
      INSERT INTO "RideCancellationPolicyVersion" ("version","snapshot","updatedById","createdAt")
      SELECT ?,?,?,? WHERE EXISTS (
        SELECT 1 FROM "RideCancellationPolicy"
        WHERE "id"=1 AND "version"=? AND "updatedById"=? AND "updatedAt"=?
      )
    `).bind(version, snapshotJson, actor.id, updatedAt, version, actor.id, updatedAt),
  ]);
  if (result[0]?.meta.changes !== 1 || result[1]?.meta.changes !== 1) {
    return json({ error: 'A política foi atualizada por outra pessoa. Recarregue antes de salvar.' }, 409);
  }
  await audit(env, actor.id, 'RIDE_CANCELLATION_POLICY_UPDATED', 'RideCancellationPolicy', String(version), {
    previousVersion: current.version,
    snapshot,
  }, requestIp(request));
  return json({ policy: snapshot });
}

type RideCancellationPolicyScopeRow = {
  id: string;
  name: string;
  priority: number;
  geofenceJson: string;
  version: number;
  policySnapshot: string;
  active: number;
  updatedById: string | null;
  createdAt: string;
  updatedAt: string;
};

function serializedRideCancellationScope(row: RideCancellationPolicyScopeRow): {
  id: string;
  name: string;
  priority: number;
  geofence: RideCancellationGeofence;
  version: number;
  policy: RideCancellationPolicy;
  active: boolean;
  updatedById: string | null;
  createdAt: string;
  updatedAt: string;
} | null {
  const geofence = parseRideCancellationGeofence(parseJson(row.geofenceJson));
  const snapshot = parseJson(row.policySnapshot);
  const policy = snapshot && typeof snapshot === 'object' && !Array.isArray(snapshot)
    ? parseRideCancellationPolicy(snapshot as Record<string, unknown>)
    : null;
  if (
    !geofence ||
    !policy ||
    policy.version !== Number(row.version) ||
    !Number.isSafeInteger(Number(row.priority))
  ) {
    return null;
  }
  return {
    id: row.id,
    name: row.name,
    priority: Number(row.priority),
    geofence,
    version: policy.version,
    policy,
    active: Number(row.active) === 1,
    updatedById: row.updatedById,
    createdAt: row.createdAt,
    updatedAt: row.updatedAt,
  };
}

async function rideCancellationPolicyScopes(env: AdminEnv): Promise<Response> {
  const rows = await all<RideCancellationPolicyScopeRow>(
    env,
    `SELECT "id","name","priority","geofenceJson","version","policySnapshot","active","updatedById","createdAt","updatedAt"
     FROM "RideCancellationPolicyScope" ORDER BY "active" DESC,"priority" DESC,"id" ASC`,
  );
  const scopes = rows.map(serializedRideCancellationScope);
  if (scopes.some((scope) => scope === null)) {
    console.error('Configuração de um escopo da política de cancelamento inválida');
    return error('A configuração de uma área está inválida. Revise-a antes de editar.', 503);
  }
  return json({ scopes });
}

function parseScopePolicy(input: Record<string, unknown>): {
  name: string;
  priority: number;
  geofence: RideCancellationGeofence;
  values: RideCancellationPolicyValues;
} | null {
  const name = typeof input.name === 'string' ? input.name.trim() : '';
  const priority = input.priority;
  const geofence = parseRideCancellationGeofence(input.geofence);
  const policy = input.policy;
  const values = policy && typeof policy === 'object' && !Array.isArray(policy)
    ? validateRideCancellationPolicyValues(policy as Record<string, unknown>)
    : null;
  if (
    !name ||
    name.length > 100 ||
    typeof priority !== 'number' ||
    !Number.isSafeInteger(priority) ||
    priority < -100_000 ||
    priority > 100_000 ||
    !geofence ||
    !values
  ) {
    return null;
  }
  return { name, priority, geofence, values };
}

async function createRideCancellationPolicyScope(
  request: Request,
  env: AdminEnv,
  actor: AdminUser,
): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  const parsed = input && !Array.isArray(input) ? parseScopePolicy(input) : null;
  if (!parsed) return error('A área ou a política contém campos inválidos.', 400);

  const id = crypto.randomUUID();
  const version = 1;
  const updatedAt = new Date().toISOString();
  const policy: RideCancellationPolicy = { version, ...parsed.values };
  const result = await env.DB.batch([
    env.DB.prepare(`
      INSERT INTO "RideCancellationPolicyScope"
        ("id","name","priority","geofenceJson","version","policySnapshot","active","updatedById","createdAt","updatedAt")
      VALUES (?,?,?,?,?,?,1,?,?,?)
    `).bind(
      id,
      parsed.name,
      parsed.priority,
      JSON.stringify(parsed.geofence),
      version,
      JSON.stringify(policy),
      actor.id,
      updatedAt,
      updatedAt,
    ),
    env.DB.prepare(`
      INSERT INTO "RideCancellationPolicyScopeVersion" ("scopeId","version","snapshot","updatedById","createdAt")
      SELECT ?,?,?,?,? WHERE EXISTS (
        SELECT 1 FROM "RideCancellationPolicyScope"
        WHERE "id"=? AND "version"=? AND "updatedById"=? AND "updatedAt"=?
      )
    `).bind(id, version, JSON.stringify(policy), actor.id, updatedAt, id, version, actor.id, updatedAt),
  ]);
  if (result[0]?.meta.changes !== 1 || result[1]?.meta.changes !== 1) {
    return error('Não foi possível salvar a área de cancelamento.', 409);
  }
  await audit(env, actor.id, 'RIDE_CANCELLATION_SCOPE_CREATED', 'RideCancellationPolicyScope', id, {
    name: parsed.name,
    priority: parsed.priority,
    geofence: parsed.geofence,
    policy,
  }, requestIp(request));
  return json({
    scope: {
      id,
      name: parsed.name,
      priority: parsed.priority,
      geofence: parsed.geofence,
      version,
      policy,
      active: true,
      updatedById: actor.id,
      createdAt: updatedAt,
      updatedAt,
    },
  }, 201);
}

async function updateRideCancellationPolicyScope(
  request: Request,
  env: AdminEnv,
  actor: AdminUser,
  id: string,
): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  const parsed = input && !Array.isArray(input) ? parseScopePolicy(input) : null;
  const expectedVersion = input?.expectedVersion;
  if (
    !parsed ||
    !Number.isSafeInteger(expectedVersion) ||
    Number(expectedVersion) < 1
  ) {
    return error('A área, a política ou a versão contém campos inválidos.', 400);
  }
  const row = await first<RideCancellationPolicyScopeRow>(
    env,
    'SELECT * FROM "RideCancellationPolicyScope" WHERE "id"=?',
    id,
  );
  const current = row ? serializedRideCancellationScope(row) : null;
  if (!current) return error('Área de cancelamento não encontrada ou inválida.', row ? 503 : 404);
  if (!current.active || current.version !== Number(expectedVersion)) {
    return json({
      error: 'A área foi atualizada ou desativada por outra pessoa. Recarregue antes de salvar.',
      currentVersion: current.version,
    }, 409);
  }

  const version = current.version + 1;
  const updatedAt = new Date().toISOString();
  const policy: RideCancellationPolicy = { version, ...parsed.values };
  const result = await env.DB.batch([
    env.DB.prepare(`
      UPDATE "RideCancellationPolicyScope" SET
        "name"=?,"priority"=?,"geofenceJson"=?,"version"=?,"policySnapshot"=?,"updatedById"=?,"updatedAt"=?
      WHERE "id"=? AND "version"=? AND "active"=1
    `).bind(
      parsed.name,
      parsed.priority,
      JSON.stringify(parsed.geofence),
      version,
      JSON.stringify(policy),
      actor.id,
      updatedAt,
      id,
      expectedVersion,
    ),
    env.DB.prepare(`
      INSERT INTO "RideCancellationPolicyScopeVersion" ("scopeId","version","snapshot","updatedById","createdAt")
      SELECT ?,?,?,?,? WHERE EXISTS (
        SELECT 1 FROM "RideCancellationPolicyScope"
        WHERE "id"=? AND "version"=? AND "updatedById"=? AND "updatedAt"=? AND "active"=1
      )
    `).bind(id, version, JSON.stringify(policy), actor.id, updatedAt, id, version, actor.id, updatedAt),
  ]);
  if (result[0]?.meta.changes !== 1 || result[1]?.meta.changes !== 1) {
    return json({ error: 'A área foi atualizada por outra pessoa. Recarregue antes de salvar.' }, 409);
  }
  await audit(env, actor.id, 'RIDE_CANCELLATION_SCOPE_UPDATED', 'RideCancellationPolicyScope', id, {
    previousVersion: current.version,
    policy,
  }, requestIp(request));
  return json({
    scope: {
      id,
      name: parsed.name,
      priority: parsed.priority,
      geofence: parsed.geofence,
      version,
      policy,
      active: true,
      updatedById: actor.id,
      createdAt: current.createdAt,
      updatedAt,
    },
  });
}

async function deactivateRideCancellationPolicyScope(
  request: Request,
  env: AdminEnv,
  actor: AdminUser,
  id: string,
): Promise<Response> {
  const expectedVersion = new URL(request.url).searchParams.get('expectedVersion');
  if (!expectedVersion || !/^[1-9]\d*$/.test(expectedVersion)) {
    return error('Informe expectedVersion para desativar a área.', 400);
  }
  const row = await first<RideCancellationPolicyScopeRow>(
    env,
    'SELECT * FROM "RideCancellationPolicyScope" WHERE "id"=?',
    id,
  );
  const current = row ? serializedRideCancellationScope(row) : null;
  if (!current) return error('Área de cancelamento não encontrada ou inválida.', row ? 503 : 404);
  if (!current.active || current.version !== Number(expectedVersion)) {
    return json({
      error: 'A área foi atualizada ou desativada por outra pessoa. Recarregue antes de desativar.',
      currentVersion: current.version,
    }, 409);
  }
  const version = current.version + 1;
  const updatedAt = new Date().toISOString();
  const policy: RideCancellationPolicy = { ...current.policy, version };
  const result = await env.DB.batch([
    env.DB.prepare(`
      UPDATE "RideCancellationPolicyScope" SET
        "active"=0,"version"=?,"policySnapshot"=?,"updatedById"=?,"updatedAt"=?
      WHERE "id"=? AND "version"=? AND "active"=1
    `).bind(version, JSON.stringify(policy), actor.id, updatedAt, id, expectedVersion),
    env.DB.prepare(`
      INSERT INTO "RideCancellationPolicyScopeVersion" ("scopeId","version","snapshot","updatedById","createdAt")
      SELECT ?,?,?,?,? WHERE EXISTS (
        SELECT 1 FROM "RideCancellationPolicyScope"
        WHERE "id"=? AND "version"=? AND "updatedById"=? AND "updatedAt"=? AND "active"=0
      )
    `).bind(id, version, JSON.stringify(policy), actor.id, updatedAt, id, version, actor.id, updatedAt),
  ]);
  if (result[0]?.meta.changes !== 1 || result[1]?.meta.changes !== 1) {
    return json({ error: 'A área foi atualizada por outra pessoa. Recarregue antes de desativar.' }, 409);
  }
  await audit(env, actor.id, 'RIDE_CANCELLATION_SCOPE_DEACTIVATED', 'RideCancellationPolicyScope', id, {
    previousVersion: current.version,
    version,
  }, requestIp(request));
  return json({ scope: { id, version, active: false } });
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
  const [activeRows, incidents, failedPayments, completedUnpaid, rides, cancellations] = await Promise.all([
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
    all<Row>(env, `
      SELECT s."id",s."title",s."status" AS "serviceStatus",s."clientId",s."cancelledBy",
        s."cancellationReason",s."createdAt",s."updatedAt",s."driverAcceptedAt",s."driverMovedAt",
        s."arrivedAt",s."pinVerifiedAt",c."name" AS "clientName",d."id" AS "driverUserId",
        d."name" AS "providerName",cp."id" AS "proposalId",cp."status" AS "proposalStatus",
        cp."reason" AS "proposalReason",cp."requestType" AS "proposalType",
        cp."updatedAt" AS "proposalUpdatedAt"
      FROM "ServiceRequest" s
      JOIN "User" c ON c."id"=s."clientId"
      LEFT JOIN "Provider" p ON p."id"=s."providerId"
      LEFT JOIN "User" d ON d."id"=p."userId"
      LEFT JOIN "RideCancellationProposal" cp ON cp."id"=(
        SELECT p2."id" FROM "RideCancellationProposal" p2
        WHERE p2."serviceRequestId"=s."id"
        ORDER BY p2."createdAt" DESC,p2."id" DESC LIMIT 1
      )
      WHERE s."createdAt">=? AND (s."status"='CANCELLED' OR cp."id" IS NOT NULL)
      ORDER BY COALESCE(cp."updatedAt",s."updatedAt") DESC LIMIT 50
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
  const cancellationActivities = cancellations.map((row) => ({
    id: row.proposalId ?? row.id,
    serviceId: row.id,
    title: row.title,
    type: row.proposalId ? 'PROPOSAL' : 'CANCELLATION',
    status: row.proposalStatus ?? row.serviceStatus,
    serviceStatus: row.serviceStatus,
    initiator: row.proposalId
      ? row.proposalType === 'EARLY_DROPOFF' ? 'PASSENGER' : 'DRIVER'
      : row.cancelledBy === row.clientId
        ? 'PASSENGER'
        : row.cancelledBy === row.driverUserId
          ? 'DRIVER'
          : row.cancelledBy
            ? 'OPERATOR'
            : 'UNKNOWN',
    reason: row.proposalReason ?? row.cancellationReason,
    stage: row.serviceStatus === 'CANCELLED'
      ? row.pinVerifiedAt
        ? 'IN_PROGRESS'
        : row.arrivedAt
          ? 'ARRIVED'
          : row.driverMovedAt
            ? 'DRIVER_EN_ROUTE'
            : row.driverAcceptedAt
              ? 'ACCEPTED'
              : 'DISPATCH'
      : row.serviceStatus,
    activityAt: row.proposalUpdatedAt ?? row.updatedAt,
    clientName: row.clientName,
    providerName: row.providerName,
  }));
  return json({
    days,
    since: since.toISOString(),
    activeByStatus,
    incidentsToReview: Number(incidents?.count ?? 0),
    failedPayments: Number(failedPayments?.count ?? 0),
    completedUnpaid: Number(completedUnpaid?.count ?? 0),
    cancellations: cancellationActivities,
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
  if (['CLIENT', 'PROVIDER', 'ADMIN', 'STORE_ADMIN', 'DELIVERY_DRIVER'].includes(role ?? '')) { where.push('u."role"=?'); values.push(role); }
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
        p."available" AS "providerAvailable",p."ratingAvg" AS "providerRatingAvg",
        d."userId" AS "deliveryCourierId",d."available" AS "deliveryCourierAvailable",
        d."vehicleType" AS "deliveryVehicleType",d."vehicleBrand" AS "deliveryVehicleBrand",
        d."vehicleModel" AS "deliveryVehicleModel",d."vehicleYear" AS "deliveryVehicleYear",
        d."vehiclePlate" AS "deliveryVehiclePlate",
        d."vehicleVerificationStatus" AS "deliveryVehicleVerificationStatus",
        d."vehicleVerificationRejectionReason" AS "deliveryVehicleVerificationRejectionReason"
      FROM "User" u LEFT JOIN "Provider" p ON p."userId"=u."id"
      LEFT JOIN "StoreDeliveryCourier" d ON d."userId"=u."id"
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
      deliveryCourier: row.deliveryCourierId == null ? null : {
        available: asBool(row.deliveryCourierAvailable),
        vehicleType: row.deliveryVehicleType ?? null,
        vehicleBrand: row.deliveryVehicleBrand ?? null,
        vehicleModel: row.deliveryVehicleModel ?? null,
        vehicleYear: row.deliveryVehicleYear ?? null,
        vehiclePlate: row.deliveryVehiclePlate ?? null,
        vehicleVerificationStatus: row.deliveryVehicleVerificationStatus ?? null,
        vehicleVerificationRejectionReason: row.deliveryVehicleVerificationRejectionReason ?? null,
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
  const unassigned = url.searchParams.get('unassigned') === 'true';
  if (unassigned && actor.role !== 'ADMIN') return error('Acesso negado', 403);
  const where: string[] = [];
  const values: unknown[] = [];
  if (actor.role === 'STORE_ADMIN') {
    where.push('EXISTS (SELECT 1 FROM "StoreAdmin" sa WHERE sa."storeId"="ImportedPlace"."id" AND sa."userId"=?)');
    values.push(actor.id);
  }
  if (unassigned) {
    where.push('NOT EXISTS (SELECT 1 FROM "StoreAdmin" sa WHERE sa."storeId"="ImportedPlace"."id")');
    where.push('EXISTS (SELECT 1 FROM "Store" s WHERE s."placeId"="ImportedPlace"."id")');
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

async function storeLinkRequests(env: AdminEnv, url: URL): Promise<Response> {
  const status = url.searchParams.get('status') ?? 'PENDING';
  if (!['PENDING', 'APPROVED', 'REJECTED'].includes(status)) {
    return error('Status de solicitação inválido', 400);
  }
  const take = boundedInt(url.searchParams.get('take'), 100, 1, 100);
  const rows = await all<Row>(env, `
    SELECT r."id",r."userId",u."name" AS "userName",u."email" AS "userEmail",
      u."phone" AS "userPhone",r."storeName",r."storeAddress",r."storePhone",
      r."status",r."reviewReason",r."approvedStoreId",r."createdAt",
      r."reviewedAt",r."reviewedBy",r."requestType",r."sourcePlaceId",
      r."mapboxPlaceId",r."latitude",r."longitude",r."businessCategoryId",
      c."name" AS "businessCategoryName",r."capabilitiesJson",
      t."questionsJson" AS "businessQuestionsJson",
      r."professionCodesJson",
      (SELECT group_concat(p."title", ', ')
       FROM json_each(r."professionCodesJson") selected
       JOIN "ServiceProfession" p ON p."cboCode"=selected.value
       WHERE p."active"=1) AS "professionNames",
      r."businessProfileJson",r."placeCity",r."placeState",
      r."placeNeighborhood",r."placePostcode",r."placeCategory"
    FROM "StoreLinkRequest" r
    JOIN "User" u ON u."id"=r."userId"
    LEFT JOIN "StoreBusinessCategory" c ON c."id"=r."businessCategoryId"
    LEFT JOIN "StoreBusinessTemplate" t ON t."id"=c."templateId"
    WHERE r."status"=?
    ORDER BY r."createdAt" ASC
    LIMIT ?
  `, status, take);
  return json({ data: rows });
}

async function approveStoreLinkRequest(
  request: Request,
  env: AdminEnv,
  actor: AdminUser,
  requestId: string,
): Promise<Response> {
  if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
  let input: Record<string, unknown> | null;
  try {
    const body: unknown = await request.json();
    input =
      body !== null && typeof body === 'object' && !Array.isArray(body)
        ? (body as Record<string, unknown>)
        : null;
  } catch {
    input = null;
  }
  let storeId =
    typeof input?.storeId === 'string' ? input.storeId.trim() : '';
  const linkRequest = await first<Row>(
    env,
    `SELECT "id","status","userId","requestType","sourcePlaceId",
            "mapboxPlaceId","latitude","longitude","businessCategoryId",
            "businessProfileJson","capabilitiesJson","professionCodesJson",
            "storeName","storeAddress",
            "storePhone","placeCity","placeState","placeNeighborhood",
            "placePostcode","placeCategory"
     FROM "StoreLinkRequest" WHERE "id"=?`,
    requestId,
  );
  if (!linkRequest) return error('Solicitação não encontrada', 404);
  if (linkRequest.status !== 'PENDING') {
    return error('Esta solicitação já foi analisada', 409);
  }

  const requestType = linkRequest.requestType === 'CREATE' ? 'CREATE' : 'LINK';
  const categoryId =
    typeof linkRequest.businessCategoryId === 'string'
      ? linkRequest.businessCategoryId
      : '';
  let professionCodes: string[] = [];
  try {
    const parsedProfessionCodes: unknown = JSON.parse(
      String(linkRequest.professionCodesJson ?? '[]'),
    );
    if (
      !Array.isArray(parsedProfessionCodes) ||
      parsedProfessionCodes.length > 5 ||
      parsedProfessionCodes.some(
        (code) => typeof code !== 'string' || !/^\d{6}$/.test(code),
      ) ||
      new Set(parsedProfessionCodes).size !== parsedProfessionCodes.length
    ) {
      return error('As profissões do cadastro estão inválidas', 409);
    }
    professionCodes = parsedProfessionCodes;
  } catch {
    return error('As profissões do cadastro estão inválidas', 409);
  }
  if (professionCodes.length > 0) {
    const placeholders = professionCodes.map(() => '?').join(',');
    const professionRows = await all<Row>(
      env,
      `SELECT "cboCode" FROM "ServiceProfession"
       WHERE "active"=1 AND "cboCode" IN (${placeholders})`,
      ...professionCodes,
    );
    if (professionRows.length !== professionCodes.length) {
      return error('Uma ou mais profissões não estão mais disponíveis', 409);
    }
  }
  const onboardingCapabilities: string[] = [];
  let businessCategory: Row | null = null;
  if (requestType === 'CREATE') {
    let parsedCapabilities: unknown;
    try {
      parsedCapabilities = JSON.parse(
        String(linkRequest.capabilitiesJson ?? '[]'),
      );
    } catch {
      return error('As capacidades da loja estão inválidas', 409);
    }
    if (
      !Array.isArray(parsedCapabilities) ||
      parsedCapabilities.length === 0 ||
      parsedCapabilities.some(
        (capability) =>
          typeof capability !== 'string' ||
          ![
            'products',
            'orders',
            'pickup',
            'delivery',
            'appointments',
            'quotes',
            'at_home',
            'emergency',
          ].includes(capability),
      ) ||
      new Set(parsedCapabilities).size !== parsedCapabilities.length
    ) {
      return error('As capacidades da loja estão inválidas', 409);
    }
    onboardingCapabilities.push(...parsedCapabilities);
    businessCategory = await first<Row>(
      env,
      'SELECT "id","groupName" FROM "StoreBusinessCategory" WHERE "id"=? AND "active"=1',
      categoryId,
    );
    if (!businessCategory) {
      return error('A categoria do estabelecimento não está disponível', 409);
    }
  }
  let placeId =
    typeof linkRequest.sourcePlaceId === 'string'
      ? linkRequest.sourcePlaceId
      : '';
  const storeExists = async (id: string) =>
    first<Row>(
      env,
      'SELECT "id" FROM "Store" WHERE "placeId"=?',
      id,
    );

  if (requestType === 'CREATE' && !placeId) {
    const latitude = Number(linkRequest.latitude);
    const longitude = Number(linkRequest.longitude);
    const mapboxPlaceId =
      typeof linkRequest.mapboxPlaceId === 'string'
        ? linkRequest.mapboxPlaceId
        : '';
    if (
      !mapboxPlaceId ||
      !Number.isFinite(latitude) ||
      latitude < -90 ||
      latitude > 90 ||
      !Number.isFinite(longitude) ||
      longitude < -180 ||
      longitude > 180
    ) {
      return error('Os dados do endereço não permitem criar a loja', 409);
    }

    const alreadyImported = await first<Row>(
      env,
      'SELECT "id","lat","lng","active" FROM "ImportedPlace" WHERE "mapboxPlaceId"=?',
      mapboxPlaceId,
    );
    if (alreadyImported) {
      if (
        alreadyImported.active !== 1 ||
        Math.abs(Number(alreadyImported.lat) - latitude) > 0.01 ||
        Math.abs(Number(alreadyImported.lng) - longitude) > 0.01
      ) {
        return error('O endereço Mapbox já está associado a outro local', 409);
      }
      placeId = String(alreadyImported.id);
    } else {
      placeId = crypto.randomUUID();
    }
  }

  if (requestType === 'LINK' && !storeId) {
    storeId = placeId;
  }
  if (requestType === 'LINK' && (!storeId || storeId.length > 200)) {
    return error('Selecione uma loja válida para aprovar o vínculo', 400);
  }
  if (requestType === 'CREATE' && !placeId) {
    return error('Não foi possível identificar o local da nova loja', 409);
  }

  const effectivePlaceId = requestType === 'CREATE' ? placeId : storeId;
  const existingPlace = effectivePlaceId
    ? await first<Row>(
        env,
        'SELECT "id","active" FROM "ImportedPlace" WHERE "id"=?',
        effectivePlaceId,
      )
    : null;
  if (requestType === 'LINK' && !existingPlace) {
    return error('O estabelecimento selecionado não foi encontrado', 404);
  }
  if (existingPlace && existingPlace.active !== 1) {
    return error('O estabelecimento está inativo', 409);
  }

  const existingStore = effectivePlaceId
    ? await storeExists(effectivePlaceId)
    : null;
  const statements = [];
  const now = new Date().toISOString();
  let createdStoreId: string | null = null;
  if (requestType === 'CREATE' && !existingPlace) {
    if (!businessCategory) {
      return error('A categoria do estabelecimento não está disponível', 409);
    }
    const city =
      typeof linkRequest.placeCity === 'string' && linkRequest.placeCity.trim()
        ? linkRequest.placeCity.trim()
        : 'Imperatriz';
    const state =
      typeof linkRequest.placeState === 'string' && linkRequest.placeState.trim()
        ? linkRequest.placeState.trim()
        : 'MA';
    const neighborhood =
      typeof linkRequest.placeNeighborhood === 'string'
        ? linkRequest.placeNeighborhood
        : null;
    const postcode =
      typeof linkRequest.placePostcode === 'string'
        ? linkRequest.placePostcode
        : null;
    const isProfessionalProvider = categoryId === 'service_professional';
    statements.push(
      env.DB.prepare(`
        INSERT OR IGNORE INTO "ImportedPlace"
          ("id","mapboxPlaceId","name","address","neighborhood","city","state",
           "postcode","lat","lng","category","phone","source","cityContext",
           "active","createdAt","updatedAt")
        VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,1,?,?)
      `).bind(
        placeId,
        linkRequest.mapboxPlaceId,
        linkRequest.storeName,
        isProfessionalProvider
          ? `${city}, ${state}`
          : linkRequest.storeAddress,
        isProfessionalProvider ? null : neighborhood,
        city,
        state,
        postcode,
        isProfessionalProvider ? 0 : Number(linkRequest.latitude),
        isProfessionalProvider ? 0 : Number(linkRequest.longitude),
        linkRequest.placeCategory ?? businessCategory.id,
        linkRequest.storePhone,
        'merchant_onboarding',
        `${city}-${state}`,
        now,
        now,
      ),
    );
  }

  if (requestType === 'CREATE' && !existingStore) {
    const storeIdForCreate = crypto.randomUUID();
    createdStoreId = storeIdForCreate;
    const slugBase = String(linkRequest.storeName ?? 'loja')
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/^-+|-+$/g, '') || 'loja';
    const slug = `${slugBase}-${storeIdForCreate.slice(0, 8)}`;
    const capabilitySet = new Set(onboardingCapabilities);
    statements.push(
      env.DB.prepare(`
        INSERT OR IGNORE INTO "Store"
          ("id","placeId","slug","type","status","name","whatsapp",
           "deliveryEnabled","pickupEnabled","bookingEnabled",
           "businessCategoryId","businessProfileJson","createdAt","updatedAt")
        VALUES (?,?,?,?,'active',?,?,?,?,?,?,?,?,?)
      `).bind(
        storeIdForCreate,
        placeId,
        slug,
        categoryId,
        linkRequest.storeName,
        linkRequest.storePhone,
        Number(capabilitySet.has('delivery')),
        Number(capabilitySet.has('pickup')),
        Number(capabilitySet.has('appointments')),
        categoryId,
        linkRequest.businessProfileJson,
        now,
        now,
      ),
    );
  }

  const onboardingStoreId =
    createdStoreId ??
    (existingStore ? String(existingStore.id) : null);
  if (onboardingStoreId) {
    if (categoryId === 'service_professional' && existingStore) {
      statements.push(
        env.DB.prepare(`
          UPDATE "Store"
          SET "businessCategoryId"=?,"updatedAt"=?
          WHERE "id"=?
        `).bind(categoryId, now, existingStore.id),
      );
    }
    for (const capability of onboardingCapabilities) {
      statements.push(
        env.DB.prepare(`
          INSERT OR IGNORE INTO "StoreCapability" ("storeId","capabilityKey")
          VALUES (?,?)
        `).bind(onboardingStoreId, capability),
      );
    }
    for (const professionCode of professionCodes) {
      statements.push(
        env.DB.prepare(`
          INSERT OR IGNORE INTO "StoreProfession" ("storeId","cboCode")
          VALUES (?,?)
        `).bind(onboardingStoreId, professionCode),
      );
    }
  } else if (professionCodes.length > 0) {
    return error('A loja precisa existir antes de vincular profissões', 409);
  }

  statements.push(
    env.DB.prepare(`
      INSERT OR IGNORE INTO "StoreAdmin" ("id","storeId","userId")
      SELECT ?,p."id",r."userId"
      FROM "StoreLinkRequest" r
      JOIN "ImportedPlace" p ON p."id"=?
      JOIN "Store" s ON s."placeId"=p."id"
      WHERE r."id"=? AND r."status"='PENDING' AND p."active"=1
        AND NOT EXISTS (
          SELECT 1 FROM "StoreAdmin" sa
          WHERE sa."storeId"=p."id" OR sa."userId"=r."userId"
        )
    `).bind(crypto.randomUUID(), effectivePlaceId, requestId),
  );
  statements.push(
    env.DB.prepare(`
      UPDATE "StoreLinkRequest"
      SET "status"='APPROVED',"approvedStoreId"=?,"reviewedBy"=?,
          "reviewedAt"=?,"updatedAt"=?
      WHERE "id"=? AND "status"='PENDING'
        AND EXISTS (
          SELECT 1 FROM "StoreAdmin" sa
          WHERE sa."storeId"=? AND sa."userId"="StoreLinkRequest"."userId"
        )
    `).bind(effectivePlaceId, actor.id, now, now, requestId, effectivePlaceId),
  );
  if (requestType === 'LINK' && !existingStore) {
    return error('A loja selecionada não possui cadastro público', 409);
  }

  const results = await env.DB.batch(statements);
  if (!results.at(-1)?.meta.changes) {
    return error(
      'A loja não está disponível para vínculo ou o perfil já administra outra loja.',
      409,
    );
  }

  await audit(
    env,
    actor.id,
    'STORE_LINK_REQUEST_APPROVED',
    'StoreLinkRequest',
    requestId,
    { storeId: effectivePlaceId, requestType },
    requestIp(request),
  );
  return json({
    id: requestId,
    status: 'APPROVED',
    storeId: effectivePlaceId,
    requestType,
  });
}

async function rejectStoreLinkRequest(
  request: Request,
  env: AdminEnv,
  actor: AdminUser,
  requestId: string,
): Promise<Response> {
  if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
  let input: Record<string, unknown> | null;
  try {
    const body: unknown = await request.json();
    input =
      body !== null && typeof body === 'object' && !Array.isArray(body)
        ? (body as Record<string, unknown>)
        : null;
  } catch {
    input = null;
  }
  const reason = typeof input?.reason === 'string' ? input.reason.trim() : '';
  if (reason.length < 3 || reason.length > 500) {
    return error('Informe um motivo de recusa entre 3 e 500 caracteres', 400);
  }

  const linkRequest = await first<Row>(
    env,
    'SELECT "id","status" FROM "StoreLinkRequest" WHERE "id"=?',
    requestId,
  );
  if (!linkRequest) return error('Solicitação não encontrada', 404);
  if (linkRequest.status !== 'PENDING') {
    return error('Esta solicitação já foi analisada', 409);
  }

  const now = new Date().toISOString();
  const result = await env.DB.prepare(`
    UPDATE "StoreLinkRequest"
    SET "status"='REJECTED',"reviewReason"=?,"reviewedBy"=?,
        "reviewedAt"=?,"updatedAt"=?
    WHERE "id"=? AND "status"='PENDING'
  `)
    .bind(reason, actor.id, now, now, requestId)
    .run();
  if (!result.meta.changes) {
    return error('Esta solicitação já foi analisada', 409);
  }

  await audit(
    env,
    actor.id,
    'STORE_LINK_REQUEST_REJECTED',
    'StoreLinkRequest',
    requestId,
    { reason },
    requestIp(request),
  );
  return json({ id: requestId, status: 'REJECTED', reviewReason: reason });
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
  const statements = [env.DB.prepare(input.active
    ? `UPDATE "User" SET "active"=1,"updatedAt"=? WHERE "id"=?`
    : `UPDATE "User" SET "active"=0,"sessionVersion"="sessionVersion"+1,"updatedAt"=? WHERE "id"=?`,
  ).bind(now, userId)];
  if (!input.active) {
    statements.push(env.DB.prepare('UPDATE "StoreDeliveryCourier" SET "available"=0 WHERE "userId"=?').bind(userId));
  }
  const results = await env.DB.batch(statements);
  if (results[0]?.meta.changes !== 1) return error('Usuário não encontrado', 404);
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

async function liveDeliveries(env: AdminEnv): Promise<Response> {
  const rows = await all<Row>(env, `
    SELECT a."id",a."orderId",a."storeId",s."name" AS "storeName",
      a."courierId",u."name" AS "courierName",a."status" AS "assignmentStatus",
      o."status" AS "orderStatus",a."updatedAt" AS "assignmentUpdatedAt",
      loc."lat",loc."lng",loc."updatedAt" AS "locationUpdatedAt",
      o."deliveryDestinationLat" AS "destinationLat",
      o."deliveryDestinationLng" AS "destinationLng"
    FROM "StoreDeliveryAssignment" a
    JOIN "StoreOrder" o ON o."id"=a."orderId" AND o."storeId"=a."storeId"
    JOIN "Store" s ON s."id"=a."storeId"
    JOIN "User" u ON u."id"=a."courierId"
    LEFT JOIN "StoreDeliveryCourierLocation" loc ON loc."courierId"=a."courierId"
    WHERE a."status" IN ('ASSIGNED','PICKED_UP')
    ORDER BY CASE a."status" WHEN 'PICKED_UP' THEN 0 ELSE 1 END,
      a."updatedAt" DESC
    LIMIT 100
  `);
  return json({
    data: rows.map((row) => ({
      id: row.id,
      orderId: row.orderId,
      storeId: row.storeId,
      storeName: row.storeName,
      courierId: row.courierId,
      courierName: row.courierName,
      assignmentStatus: row.assignmentStatus,
      orderStatus: row.orderStatus,
      assignmentUpdatedAt: row.assignmentUpdatedAt,
      lat: row.lat == null ? null : Number(row.lat),
      lng: row.lng == null ? null : Number(row.lng),
      locationUpdatedAt: row.locationUpdatedAt ?? null,
      destinationLat: row.destinationLat == null ? null : Number(row.destinationLat),
      destinationLng: row.destinationLng == null ? null : Number(row.destinationLng),
    })),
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
  if (url.searchParams.get('includeArchived') !== 'true') where.push('s."archivedAt" IS NULL');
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
      SELECT s."id",s."title",s."status",s."suggestedPrice",s."originAddress",s."destAddress",s."createdAt","archivedAt",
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
      archivedAt: row.archivedAt,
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

async function updateService(
  request: Request,
  env: AdminEnv,
  actor: AdminUser,
  serviceId: string,
  dependencies: AdminCompletionDependencies,
): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  if (!input || typeof input !== 'object') return error('Corpo da solicitação inválido', 400);
  const service = await first<Row>(
    env,
    `SELECT "id","status","finalAmount","title","paymentMethod","paymentStatus" FROM "ServiceRequest" WHERE "id"=?`,
    serviceId,
  );
  if (!service) return error('Viagem não encontrada', 404);
  const updates: string[] = [];
  const values: unknown[] = [];
  let nextStatus: string | null = null;
  let nextFinalAmount = service.finalAmount == null ? null : Number(service.finalAmount);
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
    nextFinalAmount = amount;
  }
  if (input.title !== undefined) {
    const title = String(input.title).trim();
    if (title.length < 2) return error('Título inválido', 400);
    updates.push('"title"=?'); values.push(title);
  }
  if (!updates.length) return error('Nenhum campo editável foi enviado', 400);
  let settlement: RidePointCompletionSettlement | null = null;
  if (
    nextStatus === 'COMPLETED' &&
    service.paymentMethod === 'MERCADOPAGO_POINT' &&
    service.paymentStatus !== 'PAID'
  ) {
    if (!dependencies.settlePointRideCompletion) {
      return error('Não foi possível processar a cobrança Point desta viagem.', 503);
    }
    const result = await dependencies.settlePointRideCompletion(serviceId, nextFinalAmount);
    if (result instanceof Response) return result;
    settlement = { ...result, amount: Number(nextFinalAmount ?? result.amount) };
    updates.push(
      '"paymentMethod"=?',
      '"paymentStatus"=?',
      '"paymentGateway"=?',
      '"paymentExternalId"=?',
      '"paidAt"=?',
    );
    values.push(
      settlement.kind,
      'PAID',
      settlement.kind === 'CASH' ? null : 'MERCADOPAGO',
      settlement.kind === 'CASH' ? null : settlement.pointExternalId,
      settlement.paidAt,
    );
  }
  const updatedAt = settlement?.paidAt ?? new Date().toISOString();
  updates.push('"updatedAt"=?');
  values.push(updatedAt, serviceId);
  const where = settlement
    ? `WHERE "id"=? AND "status"='IN_PROGRESS' AND "paymentMethod"='MERCADOPAGO_POINT'
       AND "paymentStatus" IN ('PENDING','AUTHORIZED','FAILED','REFUNDED')
       ${
         settlement.kind === 'CASH'
           ? `AND NOT EXISTS (
               SELECT 1 FROM "PaymentTransaction" pt
               WHERE pt."serviceRequestId"="ServiceRequest"."id"
                 AND pt."method"='MERCADOPAGO_POINT' AND pt."status"='PAID'
             )
             AND NOT EXISTS (
               SELECT 1 FROM "PointPayment" pp
               WHERE pp."id"=? AND pp."status"='PAID'
             )`
           : ''
       }`
    : 'WHERE "id"=?';
  if (settlement?.kind === 'CASH') values.push(settlement.pointTransactionId ?? '');
  const serviceUpdate = env.DB.prepare(
    `UPDATE "ServiceRequest" SET ${updates.join(',')} ${where}`,
  ).bind(...values);
  if (settlement) {
    const statements: AdminStatement[] = [];
    if (settlement.pointTransactionId) {
      const transactionGuard = settlement.kind === 'CASH'
        ? "('PENDING','AUTHORIZED','FAILED','REFUNDED')"
        : "('PENDING','AUTHORIZED','FAILED','REFUNDED','PAID')";
      const ledgerGuard = settlement.kind === 'CASH'
        ? "('PENDING','AUTHORIZED','FAILED')"
        : "('PENDING','AUTHORIZED','FAILED','REFUNDED','PAID')";
      statements.push(
        env.DB.prepare(
        `UPDATE "PaymentTransaction" SET "status"=?,"providerPayload"=COALESCE(?,"providerPayload"),"updatedAt"=?
         WHERE "id"=? AND "status" IN ${transactionGuard}`,
        ).bind(
          settlement.pointTransactionStatus,
          settlement.pointProviderPayload,
          settlement.paidAt,
          settlement.pointTransactionId,
        ),
        env.DB.prepare(
        `UPDATE "PointPayment" SET "status"=?,"paidAt"=COALESCE(?,"paidAt"),"updatedAt"=?
         WHERE "id"=? AND "status" IN ${ledgerGuard}`,
        ).bind(
          settlement.pointTransactionStatus,
          settlement.kind === 'MERCADOPAGO_POINT' ? settlement.paidAt : null,
          settlement.paidAt,
          settlement.pointTransactionId,
        ),
      );
    }
    const serviceUpdateIndex = statements.length;
    statements.push(serviceUpdate);
    if (settlement.kind === 'CASH') {
      statements.push(
        env.DB.prepare(
          `INSERT INTO "PaymentTransaction"
            ("id","serviceRequestId","method","status","amount","idempotencyKey","providerPayload","createdAt","updatedAt")
           SELECT ?,?,'CASH','PAID',?,?,?,?,?
           WHERE EXISTS (
             SELECT 1 FROM "ServiceRequest"
             WHERE "id"=? AND "status"='COMPLETED' AND "paymentMethod"='CASH'
               AND "paymentStatus"='PAID' AND "paidAt"=?
           )
           ON CONFLICT("idempotencyKey") DO UPDATE SET
             "status"='PAID',"amount"=excluded."amount",
             "providerPayload"=excluded."providerPayload","updatedAt"=excluded."updatedAt"`,
        ).bind(
          crypto.randomUUID(),
          serviceId,
          settlement.amount,
          `cash:${serviceId}`,
          JSON.stringify({
            source: 'ADMIN_SUPPORT_COMPLETION',
            settledDirectlyToProvider: true,
          }),
          settlement.paidAt,
          settlement.paidAt,
          serviceId,
          settlement.paidAt,
        ),
      );
    }
    const result = await env.DB.batch(statements);
    if (result[serviceUpdateIndex]?.meta.changes !== 1) {
      return error('O estado do pagamento mudou. Atualize a viagem antes de concluir.', 409);
    }
  } else {
    const result = await serviceUpdate.run();
    if (nextStatus === 'COMPLETED' && result.meta.changes !== 1) {
      return error('A viagem foi alterada por outra sessão. Atualize e tente novamente.', 409);
    }
  }
  await audit(env, actor.id, nextStatus ? 'SERVICE_UPDATED_STATUS' : 'SERVICE_UPDATED', 'ServiceRequest', serviceId, {
    before: { status: service.status, finalAmount: service.finalAmount },
    after: {
      ...input,
      ...(settlement
        ? {
            paymentSettlement: {
              method: settlement.kind,
              status: 'PAID',
              pointOrderId: settlement.pointExternalId,
            },
          }
        : {}),
    },
  }, requestIp(request));
  if (nextStatus === 'COMPLETED') {
    await dependencies.afterRideCompleted?.(serviceId, settlement);
  }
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

async function archiveService(
  request: Request,
  env: AdminEnv,
  actor: AdminUser,
  serviceId: string,
): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  const reason = typeof input?.reason === 'string' ? input.reason.trim() : '';
  if (reason.length < 3 || reason.length > 500) {
    return error('Informe o motivo do arquivamento (3 a 500 caracteres)', 400);
  }
  const service = await first<{ id: string; status: string; archivedAt: string | null }>(
    env, `SELECT "id","status","archivedAt" FROM "ServiceRequest" WHERE "id"=?`, serviceId,
  );
  if (!service) return error('Viagem não encontrada', 404);
  if (service.archivedAt) return error('A viagem já está arquivada', 409);
  if (!['COMPLETED', 'CANCELLED'].includes(service.status)) {
    return error('Conclua ou cancele a viagem antes de arquivá-la', 409);
  }
  const archivedAt = new Date().toISOString();
  const updated = await env.DB.prepare(`
    UPDATE "ServiceRequest"
    SET "archivedAt"=?,"archivedById"=?,"archiveReason"=?,"updatedAt"=?
    WHERE "id"=? AND "archivedAt" IS NULL AND "status" IN ('COMPLETED','CANCELLED')
  `).bind(archivedAt, actor.id, reason, archivedAt, serviceId).run();
  if (updated.meta.changes !== 1) return error('A viagem mudou de estado; atualize e tente novamente', 409);
  await audit(env, actor.id, 'SERVICE_ARCHIVED', 'ServiceRequest', serviceId, { reason }, requestIp(request));
  return json({ id: serviceId, archived: true, archivedAt });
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
    SELECT "id","caseId","type","contentType","sizeBytes","createdAt",
      "reviewStatus","reviewReason","reviewedAt"
    FROM "VerificationAsset"
    WHERE "caseId" IN (${ids.map(() => '?').join(',')})
      AND "replacesAssetId" IS NULL AND "supersededByAssetId" IS NULL
      AND "reviewStatus"<>'SUPERSEDED'
  `, ...ids);
  const byCase = new Map<string, Row[]>();
  for (const asset of assets) {
    const group = byCase.get(asset.caseId) ?? [];
    group.push({
      id: asset.id,
      type: asset.type, contentType: asset.contentType,
      sizeBytes: asset.sizeBytes, createdAt: asset.createdAt,
      reviewStatus: asset.reviewStatus, reviewReason: asset.reviewReason,
      reviewedAt: asset.reviewedAt,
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

async function verificationAssetUrl(request: Request, env: AdminEnv, actor: AdminUser, caseId: string, assetId: string): Promise<Response> {
  const asset = await first<{ s3Key: string }>(env, `
    SELECT "s3Key" FROM "VerificationAsset"
    WHERE "caseId"=? AND ("id"=? OR "type"=?)
      AND "replacesAssetId" IS NULL AND "supersededByAssetId" IS NULL
      AND "reviewStatus"<>'SUPERSEDED'
    ORDER BY "createdAt" DESC LIMIT 1
  `, caseId, assetId, assetId);
  if (!asset) return error('Arquivo de verificação não encontrado', 404);
  const object = await env.ASSETS_BUCKET.head(asset.s3Key);
  if (!object) return error('Arquivo ainda não está disponível no armazenamento', 404);
  const url = new URL(request.url);
  url.pathname = `/api/v1/admin/verification/assets/${encodeURIComponent(caseId)}/${encodeURIComponent(assetId)}/download`;
  url.search = new URLSearchParams({ token: await signedToken(env, actor) }).toString();
  return json({ url: url.toString(), expiresIn: 60 });
}

async function downloadVerificationAsset(env: AdminEnv, caseId: string, assetId: string): Promise<Response> {
  const asset = await first<{ s3Key: string; contentType: string }>(env, `
    SELECT "s3Key","contentType" FROM "VerificationAsset"
    WHERE "caseId"=? AND ("id"=? OR "type"=?)
      AND "replacesAssetId" IS NULL AND "supersededByAssetId" IS NULL
      AND "reviewStatus"<>'SUPERSEDED'
    ORDER BY "createdAt" DESC LIMIT 1
  `, caseId, assetId, assetId);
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

async function reviewVerificationAsset(
  request: Request,
  env: AdminEnv,
  actor: AdminUser,
  caseId: string,
  assetId: string,
  approve: boolean,
): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  const reason = typeof input?.reason === 'string' ? input.reason.trim() : '';
  if (!approve && (reason.length < 3 || reason.length > 500)) {
    return error('Informe um motivo da recusa entre 3 e 500 caracteres', 400);
  }
  const verification = await first<Row>(env, `
    SELECT v."id",u."role",p."id" AS "providerId",
      d."userId" AS "courierProfileId"
    FROM "VerificationCase" v JOIN "User" u ON u."id"=v."userId"
    LEFT JOIN "Provider" p ON p."userId"=u."id"
    LEFT JOIN "StoreDeliveryCourier" d ON d."userId"=u."id"
    WHERE v."id"=?
  `, caseId);
  if (!verification) return error('Caso de verificação não encontrado', 404);
  const profileId = verification.role === 'DELIVERY_DRIVER'
    ? verification.courierProfileId
    : verification.providerId;
  if (!profileId) return error('O caso não pertence a um prestador ou entregador', 409);

  const assets = await all<{
    id: string;
    type: string;
    reviewStatus: string;
    reviewReason: string | null;
    s3Key: string;
  }>(env, `
    SELECT "id","type","reviewStatus","reviewReason","s3Key"
    FROM "VerificationAsset"
    WHERE "caseId"=? AND "replacesAssetId" IS NULL AND "supersededByAssetId" IS NULL
      AND "reviewStatus"<>'SUPERSEDED'
  `, caseId);
  const currentAsset = assets.find((asset) => asset.id === assetId);
  if (!currentAsset) return error('Arquivo de verificação não encontrado', 404);
  if (!['ID_FRONT', 'ID_BACK', 'VEHICLE_DOCUMENT', 'VEHICLE_PHOTO', 'VEHICLE_VIDEO'].includes(currentAsset.type)) {
    return error('Tipo de arquivo não permitido para revisão', 409);
  }
  if (verification.role === 'DELIVERY_DRIVER' && currentAsset.type === 'VEHICLE_DOCUMENT') {
    return error('Este tipo de arquivo não é exigido para entregadores', 409);
  }
  if (!['PENDING', 'IN_REVIEW'].includes(currentAsset.reviewStatus)) {
    return error('Este arquivo já foi analisado', 409);
  }
  if (approve && !(await env.ASSETS_BUCKET.head(currentAsset.s3Key))) {
    return error('O arquivo não está disponível no armazenamento privado', 409);
  }

  const now = new Date().toISOString();
  const reviewStatus = approve ? 'APPROVED' : 'REJECTED';
  const updatedAssets = assets.map((asset) => asset.id === assetId
    ? { ...asset, reviewStatus, reviewReason: approve ? null : reason }
    : asset);
  const identity = currentAsset.type.startsWith('ID_');
  const requiredTypes = identity
    ? ['ID_FRONT', 'ID_BACK']
    : verification.role === 'DELIVERY_DRIVER'
      ? ['VEHICLE_PHOTO', 'VEHICLE_VIDEO']
      : ['VEHICLE_DOCUMENT', 'VEHICLE_PHOTO', 'VEHICLE_VIDEO'];
  const groupAssets = updatedAssets.filter((asset) => (
    identity ? asset.type.startsWith('ID_') : !asset.type.startsWith('ID_')
  ));
  const groupStatus = groupAssets.some((asset) => asset.reviewStatus === 'REJECTED')
    ? 'REJECTED'
    : requiredTypes.some((type) => !groupAssets.some((asset) => asset.type === type))
      ? 'PENDING'
      : groupAssets.every((asset) => asset.reviewStatus === 'APPROVED')
        ? 'APPROVED'
        : 'IN_REVIEW';
  const groupReason = groupStatus === 'REJECTED'
    ? groupAssets.find((asset) => asset.reviewStatus === 'REJECTED')?.reviewReason ?? reason
    : null;
  const reviewedAt = groupStatus === 'APPROVED' || groupStatus === 'REJECTED' ? now : null;
  const statements = [
    env.DB.prepare(`
      UPDATE "VerificationAsset" SET "reviewStatus"=?,"reviewReason"=?,"reviewedAt"=?,"updatedAt"=?
      WHERE "id"=? AND "caseId"=? AND "reviewStatus" IN ('PENDING','IN_REVIEW')
        AND "replacesAssetId" IS NULL AND "supersededByAssetId" IS NULL
    `).bind(reviewStatus, approve ? null : reason, now, now, assetId, caseId),
  ];
  if (identity) {
    statements.push(env.DB.prepare(`
      UPDATE "VerificationCase" SET "status"=?,"reviewedAt"=?,"rejectionReason"=?,"updatedAt"=?
      WHERE "id"=?
    `).bind(groupStatus, reviewedAt, groupReason, now, caseId));
    if (groupStatus === 'REJECTED') {
      statements.push(verification.role === 'DELIVERY_DRIVER'
        ? env.DB.prepare('UPDATE "StoreDeliveryCourier" SET "available"=0 WHERE "userId"=?').bind(profileId)
        : env.DB.prepare('UPDATE "Provider" SET "available"=0,"updatedAt"=? WHERE "id"=?').bind(now, profileId));
    }
  } else {
    statements.push(verification.role === 'DELIVERY_DRIVER'
      ? env.DB.prepare(`
          UPDATE "StoreDeliveryCourier" SET
            "available"=CASE WHEN ?='REJECTED' THEN 0 ELSE "available" END,
            "vehicleVerificationStatus"=?,"vehicleVerificationReviewedAt"=?,
            "vehicleVerificationRejectionReason"=? WHERE "userId"=?
        `).bind(groupStatus, groupStatus, reviewedAt, groupReason, profileId)
      : env.DB.prepare(`
          UPDATE "Provider" SET
            "available"=CASE WHEN ?='REJECTED' THEN 0 ELSE "available" END,
            "vehicleVerificationStatus"=?,"vehicleVerificationReviewedAt"=?,
            "vehicleVerificationRejectionReason"=?,"updatedAt"=? WHERE "id"=?
        `).bind(groupStatus, groupStatus, reviewedAt, groupReason, now, profileId));
  }
  statements.push(env.DB.prepare(`
    INSERT INTO "AuditLog" ("id","actorId","action","entityType","entityId","metadata","ip","createdAt")
    VALUES (?,?,?,?,?,?,?,?)
  `).bind(
    crypto.randomUUID(), actor.id, `VERIFICATION_ASSET_${reviewStatus}`,
    'VerificationAsset', assetId,
    JSON.stringify({ caseId, type: currentAsset.type, ...(approve ? {} : { reason }) }),
    requestIp(request), now,
  ));
  const results = await env.DB.batch(statements);
  if (results[0]?.meta.changes !== 1) {
    return error('O arquivo foi atualizado por outra pessoa. Recarregue a fila.', 409);
  }
  return json({ id: assetId, status: reviewStatus, reason: approve ? null : reason, reviewedAt: now });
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
  const requiredTypes = scope === 'identity'
    ? ['ID_FRONT', 'ID_BACK']
    : isCourier
      ? ['VEHICLE_PHOTO', 'VEHICLE_VIDEO']
      : ['VEHICLE_DOCUMENT', 'VEHICLE_PHOTO', 'VEHICLE_VIDEO'];
  const assets = await all<{ type: string; s3Key: string }>(env, `
    SELECT "type","s3Key" FROM "VerificationAsset"
    WHERE "caseId"=? AND "type" IN (${requiredTypes.map(() => '?').join(',')})
      AND "replacesAssetId" IS NULL AND "supersededByAssetId" IS NULL
      AND "reviewStatus"<>'SUPERSEDED'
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
  const statements = [
    env.DB.prepare(`
      UPDATE "VerificationAsset" SET "reviewStatus"=?,"reviewReason"=?,"reviewedAt"=?,"updatedAt"=?
      WHERE "caseId"=? AND "type" IN (${requiredTypes.map(() => '?').join(',')})
        AND "replacesAssetId" IS NULL AND "supersededByAssetId" IS NULL
    `).bind(status, approve ? null : reason, now, now, caseId, ...requiredTypes),
    ...(scope === 'identity'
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
          `).bind(status, status, now, approve ? null : reason, now, profileId)]),
  ];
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

function parseRegionalPriceInput(input: Record<string, unknown> | null): RegionalPriceInput | Response {
  if (!input) return error('Corpo da solicitação inválido', 400);
  const serviceOfferingId = typeof input.serviceOfferingId === 'string' ? input.serviceOfferingId.trim() : '';
  const state = typeof input.state === 'string' ? input.state.trim().toUpperCase() : '';
  const city = input.city == null ? null : typeof input.city === 'string' ? input.city.trim() || null : '';
  const multiplier = Number(input.multiplier);
  const basePriceCents = Number(input.basePriceCents);

  if (!serviceOfferingId || serviceOfferingId.length > 200) return error('Selecione um serviço válido', 400);
  if (!/^[A-Z]{2}$/.test(state)) return error('Informe a sigla do estado com duas letras', 400);
  if (city === '' || typeof city === 'string' && city.length > 120) return error('Cidade inválida', 400);
  if (!Number.isFinite(multiplier) || multiplier <= 0 || multiplier > 2) {
    return error('O multiplicador deve ser maior que zero e no máximo 2', 400);
  }
  if (!Number.isSafeInteger(basePriceCents) || basePriceCents < 0 || basePriceCents > 10_000_000) {
    return error('O preço base deve estar entre R$ 0,00 e R$ 100.000,00', 400);
  }
  if (typeof input.active !== 'boolean') return error('Informe se a regra regional está ativa', 400);
  return { serviceOfferingId, state, city, multiplier, basePriceCents, active: input.active };
}

async function regionalPrices(env: AdminEnv): Promise<Response> {
  const [offerings, rows] = await Promise.all([
    all<Row>(env, `
      SELECT "id","professionCode","title"
      FROM "ServiceOffering" WHERE "active"=1
      ORDER BY "professionCode","sortOrder","title"
    `),
    all<Row>(env, `
      SELECT rp."id",rp."serviceOfferingId",so."title" AS "serviceTitle",
        rp."state",rp."city",rp."multiplier",rp."basePriceCents",rp."active",rp."updatedAt"
      FROM "RegionalPrice" rp
      JOIN "ServiceOffering" so ON so."id"=rp."serviceOfferingId"
      ORDER BY rp."state",rp."city",so."title"
    `),
  ]);
  return json({
    offerings,
    data: rows.map((row) => ({
      ...row,
      multiplier: Number(row.multiplier),
      basePriceCents: Number(row.basePriceCents),
      active: asBool(row.active),
    })),
  });
}

async function createRegionalPrice(
  request: Request,
  env: AdminEnv,
  actor: AdminUser,
): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  const parsed = parseRegionalPriceInput(input);
  if (parsed instanceof Response) return parsed;
  const offering = await first<Row>(
    env,
    'SELECT "id" FROM "ServiceOffering" WHERE "id"=? AND "active"=1',
    parsed.serviceOfferingId,
  );
  if (!offering) return error('Serviço não encontrado ou inativo', 404);

  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const result = await env.DB.prepare(`
    INSERT INTO "RegionalPrice"
      ("id","serviceOfferingId","state","city","multiplier","basePriceCents","active","createdAt","updatedAt")
    SELECT ?,?,?,?,?,?,?,?,?
    WHERE NOT EXISTS (
      SELECT 1 FROM "RegionalPrice"
      WHERE "serviceOfferingId"=? AND "state"=?
        AND COALESCE(lower(trim("city")),'')=COALESCE(lower(trim(?)),'')
    )
  `).bind(
    id, parsed.serviceOfferingId, parsed.state, parsed.city, parsed.multiplier,
    parsed.basePriceCents, parsed.active ? 1 : 0, now, now,
    parsed.serviceOfferingId, parsed.state, parsed.city,
  ).run();
  if (result.meta.changes !== 1) return error('Já existe uma regra para esse serviço e essa região', 409);
  await audit(env, actor.id, 'REGIONAL_PRICE_CREATED', 'RegionalPrice', id, parsed, requestIp(request));
  return json({ id, ...parsed, createdAt: now, updatedAt: now }, 201);
}

async function updateRegionalPrice(
  request: Request,
  env: AdminEnv,
  actor: AdminUser,
  priceId: string,
): Promise<Response> {
  const input = await request.json().catch(() => null) as Record<string, unknown> | null;
  const parsed = parseRegionalPriceInput(input);
  if (parsed instanceof Response) return parsed;
  const current = await first<Row>(env, 'SELECT * FROM "RegionalPrice" WHERE "id"=?', priceId);
  if (!current) return error('Regra regional não encontrada', 404);
  const offering = await first<Row>(
    env,
    'SELECT "id" FROM "ServiceOffering" WHERE "id"=? AND "active"=1',
    parsed.serviceOfferingId,
  );
  if (!offering) return error('Serviço não encontrado ou inativo', 404);
  const now = new Date().toISOString();
  const updated = await env.DB.prepare(`
    UPDATE "RegionalPrice" SET
      "serviceOfferingId"=?,"state"=?,"city"=?,"multiplier"=?,
      "basePriceCents"=?,"active"=?,"updatedAt"=?
    WHERE "id"=? AND NOT EXISTS (
      SELECT 1 FROM "RegionalPrice" other
      WHERE other."id"<>? AND other."serviceOfferingId"=? AND other."state"=?
        AND COALESCE(lower(trim(other."city")),'')=COALESCE(lower(trim(?)),'')
    )
  `).bind(
    parsed.serviceOfferingId, parsed.state, parsed.city, parsed.multiplier,
    parsed.basePriceCents, parsed.active ? 1 : 0, now, priceId,
    priceId, parsed.serviceOfferingId, parsed.state, parsed.city,
  ).run();
  if (updated.meta.changes !== 1) return error('Já existe uma regra para esse serviço e essa região', 409);
  await audit(env, actor.id, 'REGIONAL_PRICE_UPDATED', 'RegionalPrice', priceId, {
    before: current,
    after: parsed,
  }, requestIp(request));
  return json({ id: priceId, ...parsed, updatedAt: now });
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
  dependencies: AdminCompletionDependencies = {},
): Promise<Response | null> {
  if (!path.startsWith('/admin/')) return null;
  if (actor.role !== 'ADMIN' && actor.role !== 'STORE_ADMIN') return error('Acesso negado', 403);
  const url = new URL(request.url);
  const method = request.method.toUpperCase();
  if (
    actor.role === 'STORE_ADMIN' &&
    !(method === 'GET' && (
      path === '/admin/stores' ||
      /^\/admin\/stores\/[^/]+(?:\/metrics)?$/.test(path)
    ))
  ) {
    return error('Acesso negado', 403);
  }
  if (path === '/admin/dashboard' && method === 'GET') return dashboard(env);
  if (path === '/admin/metrics' && method === 'GET') return metrics(env, url);
  if (path === '/admin/ride-cancellation-policy' && method === 'GET') return rideCancellationPolicy(env);
  if (path === '/admin/ride-cancellation-policy' && method === 'PUT') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return updateRideCancellationPolicy(request, env, actor);
  }
  if (path === '/admin/ride-cancellation-policy/scopes' && method === 'GET') {
    return rideCancellationPolicyScopes(env);
  }
  if (path === '/admin/ride-cancellation-policy/scopes' && method === 'POST') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return createRideCancellationPolicyScope(request, env, actor);
  }
  const cancellationScopeMatch = path.match(/^\/admin\/ride-cancellation-policy\/scopes\/([^/]+)$/);
  if (cancellationScopeMatch && method === 'PUT') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    let id: string;
    try {
      id = decodeURIComponent(cancellationScopeMatch[1]!);
    } catch {
      return error('Identificador de área inválido.', 400);
    }
    return updateRideCancellationPolicyScope(request, env, actor, id);
  }
  if (cancellationScopeMatch && method === 'DELETE') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    let id: string;
    try {
      id = decodeURIComponent(cancellationScopeMatch[1]!);
    } catch {
      return error('Identificador de área inválido.', 400);
    }
    return deactivateRideCancellationPolicyScope(request, env, actor, id);
  }
  if (path === '/admin/ride-operations' && method === 'GET') return rideOperations(env, url);
  if (path === '/admin/ride-operations/incidents' && method === 'GET') return incidentQueue(env, url);
  if (path === '/admin/users' && method === 'GET') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return users(env, url);
  }
  if (path === '/admin/stores' && method === 'GET') {
    return stores(env, url, actor);
  }
  if (path === '/admin/store-link-requests' && method === 'GET') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return storeLinkRequests(env, url);
  }
  if (path === '/admin/stores' && method === 'POST') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return createStore(request, env, actor);
  }
  if (path === '/admin/providers' && method === 'GET') return providers(env, url);
  if (path === '/admin/live-deliveries' && method === 'GET') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return liveDeliveries(env);
  }
  if (path === '/admin/services' && method === 'GET') return services(env, url);
  if (path === '/admin/audit-logs' && method === 'GET') return auditLogs(env, url);
  if (path === '/admin/regional-prices' && method === 'GET') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return regionalPrices(env);
  }
  if (path === '/admin/regional-prices' && method === 'POST') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return createRegionalPrice(request, env, actor);
  }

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
  match = path.match(/^\/admin\/regional-prices\/([^/]+)$/);
  if (match && method === 'PATCH') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    return updateRegionalPrice(request, env, actor, decodeURIComponent(match[1]!));
  }
  match = path.match(/^\/admin\/store-link-requests\/([^/]+)\/(approve|reject)$/);
  if (match && method === 'POST') {
    if (actor.role !== 'ADMIN') return error('Acesso negado', 403);
    const requestId = decodeURIComponent(match[1]!);
    return match[2] === 'approve'
      ? approveStoreLinkRequest(request, env, actor, requestId)
      : rejectStoreLinkRequest(request, env, actor, requestId);
  }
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
    if (method === 'PATCH') return updateService(request, env, actor, id, dependencies);
  }
  match = path.match(/^\/admin\/services\/([^/]+)\/archive$/);
  if (match && method === 'POST') {
    return archiveService(request, env, actor, decodeURIComponent(match[1]!));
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
  match = path.match(/^\/admin\/verification\/cases\/([^/]+)\/assets\/([^/]+)\/(approve|reject)$/);
  if (match && method === 'POST') {
    return reviewVerificationAsset(
      request, env, actor, decodeURIComponent(match[1]!), decodeURIComponent(match[2]!),
      match[3] === 'approve',
    );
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
