import type { D1Database } from "@cloudflare/workers-types";

type DiningEnvironment = { DB: D1Database };
type DiningUser = { id: string; role: string };
type JsonResponse = (body: unknown, status?: number) => Response;

const SESSION_DURATION_MS = 6 * 60 * 60 * 1000;
const INVITE_DURATION_MS = 24 * 60 * 60 * 1000;
const MAX_TABLES_PER_STORE = 100;

function respond(json: JsonResponse, body: unknown, status = 200): Response {
  const response = json(body, status);
  response.headers.set("Cache-Control", "private, no-store");
  return response;
}

function decodePathPart(value: string): string | null {
  try {
    const decoded = decodeURIComponent(value).trim();
    return decoded.length > 0 && decoded.length <= 200 ? decoded : null;
  } catch {
    return null;
  }
}

async function readJson(request: Request): Promise<Record<string, unknown> | null> {
  try {
    const value: unknown = await request.json();
    return value !== null && typeof value === "object" && !Array.isArray(value)
      ? (value as Record<string, unknown>)
      : null;
  } catch {
    return null;
  }
}

async function findManagedStore(
  env: DiningEnvironment,
  user: DiningUser,
  storeId: string,
): Promise<{ id: string; slug: string; name: string } | null> {
  if (
    user.role !== "PROVIDER" &&
    user.role !== "STORE_OWNER" &&
    user.role !== "ADMIN"
  ) {
    return null;
  }
  return env.DB.prepare(
    `SELECT s."id",s."slug",s."name"
     FROM "Store" s
     JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
     WHERE s."id"=? AND sa."userId"=?
     LIMIT 1`,
  )
    .bind(storeId, user.id)
    .first<{ id: string; slug: string; name: string }>();
}

async function canManageDining(
  env: DiningEnvironment,
  user: DiningUser,
  storeId: string,
): Promise<boolean> {
  return (await findManagedStore(env, user, storeId)) !== null;
}

async function hasWaiterAccess(
  env: DiningEnvironment,
  user: DiningUser,
  storeId: string,
): Promise<boolean> {
  if (user.role !== "CLIENT") return false;
  const membership = await env.DB.prepare(
    `SELECT 1 AS "allowed" FROM "StoreStaff"
     WHERE "storeId"=? AND "userId"=? AND "role"='WAITER' AND "status"='ACTIVE'
     LIMIT 1`,
  )
    .bind(storeId, user.id)
    .first<{ allowed: number }>();
  return membership !== null;
}

async function requireDiningAccess(
  env: DiningEnvironment,
  user: DiningUser,
  storeId: string,
): Promise<"MANAGER" | "WAITER" | null> {
  if (await canManageDining(env, user, storeId)) return "MANAGER";
  if (await hasWaiterAccess(env, user, storeId)) return "WAITER";
  return null;
}

function makeInviteCode(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function hashInviteCode(code: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(code),
  );
  return Array.from(new Uint8Array(digest), (byte) =>
    byte.toString(16).padStart(2, "0"),
  ).join("");
}

async function listTables(
  env: DiningEnvironment,
  storeId: string,
  now: string,
): Promise<Array<Record<string, unknown>>> {
  const result = await env.DB.prepare(
    `SELECT t."id",t."label",t."publicId",t."active",
            s."id" AS "sessionId",s."openedAt",s."expiresAt"
     FROM "StoreDiningTable" t
     LEFT JOIN "StoreDiningSession" s
       ON s."tableId"=t."id" AND s."closedAt" IS NULL AND s."expiresAt">?
     WHERE t."storeId"=? AND t."active"=1
     ORDER BY t."label"`,
  )
    .bind(now, storeId)
    .all<{
      id: string;
      label: string;
      publicId: string;
      active: number;
      sessionId: string | null;
      openedAt: string | null;
      expiresAt: string | null;
    }>();
  return (result.results ?? []).map((table) => ({
    ...table,
    active: Number(table.active) === 1,
    sessionOpen: table.sessionId !== null,
  }));
}

async function createTable(
  request: Request,
  env: DiningEnvironment,
  user: DiningUser,
  storeId: string,
  json: JsonResponse,
): Promise<Response> {
  const store = await findManagedStore(env, user, storeId);
  if (!store) return respond(json, { error: "Acesso à loja não autorizado." }, 403);

  const body = await readJson(request);
  const label = typeof body?.label === "string" ? body.label.trim() : "";
  if (label.length < 1 || label.length > 40) {
    return respond(json, { error: "Informe um nome de mesa com até 40 caracteres." }, 400);
  }

  const count = await env.DB.prepare(
    `SELECT COUNT(*) AS "count" FROM "StoreDiningTable"
     WHERE "storeId"=? AND "active"=1`,
  )
    .bind(storeId)
    .first<{ count: number }>();
  if (Number(count?.count ?? 0) >= MAX_TABLES_PER_STORE) {
    return respond(json, { error: "Esta loja atingiu o limite de mesas ativas." }, 409);
  }

  const now = new Date().toISOString();
  const table = {
    id: crypto.randomUUID(),
    label,
    publicId: crypto.randomUUID(),
  };
  try {
    const result = await env.DB.prepare(
      `INSERT INTO "StoreDiningTable"
         ("id","storeId","label","publicId","active","createdByUserId","createdAt","updatedAt")
       SELECT ?,?,?,?,1,?,?,?
       WHERE (
         SELECT COUNT(*) FROM "StoreDiningTable"
         WHERE "storeId"=? AND "active"=1
       )<?`,
    )
      .bind(
        table.id,
        storeId,
        table.label,
        table.publicId,
        user.id,
        now,
        now,
        storeId,
        MAX_TABLES_PER_STORE,
      )
      .run();
    if (Number(result.meta.changes ?? 0) !== 1) {
      return respond(json, { error: "Esta loja atingiu o limite de mesas ativas." }, 409);
    }
  } catch (error) {
    if (
      error instanceof Error &&
      error.message.toLowerCase().includes("unique constraint")
    ) {
      return respond(json, { error: "Já existe uma mesa com esse nome." }, 409);
    }
    throw error;
  }
  return respond(json, { ...table, active: true, sessionOpen: false }, 201);
}

async function openSession(
  env: DiningEnvironment,
  user: DiningUser,
  storeId: string,
  tableId: string,
  json: JsonResponse,
): Promise<Response> {
  const access = await requireDiningAccess(env, user, storeId);
  if (!access) return respond(json, { error: "Acesso à mesa não autorizado." }, 403);

  const now = new Date();
  const openedAt = now.toISOString();
  const expiresAt = new Date(now.getTime() + SESSION_DURATION_MS).toISOString();
  const sessionId = crypto.randomUUID();
  let results: Awaited<ReturnType<D1Database["batch"]>>;
  try {
    results = await env.DB.batch([
      env.DB.prepare(
        `UPDATE "StoreDiningSession" SET "closedAt"=?
         WHERE "tableId"=? AND "closedAt" IS NULL AND "expiresAt"<=?`,
      ).bind(openedAt, tableId, openedAt),
      env.DB.prepare(
        `INSERT INTO "StoreDiningSession"
           ("id","tableId","openedByUserId","openedAt","expiresAt","createdAt")
         SELECT ?,t."id",?,?,?,?
         FROM "StoreDiningTable" t
         WHERE t."id"=? AND t."storeId"=? AND t."active"=1
           AND NOT EXISTS (
             SELECT 1 FROM "StoreDiningSession" active
             WHERE active."tableId"=t."id" AND active."closedAt" IS NULL
           )`,
      ).bind(sessionId, user.id, openedAt, expiresAt, openedAt, tableId, storeId),
    ]);
  } catch (error) {
    if (
      error instanceof Error &&
      error.message.includes('UNIQUE constraint failed: StoreDiningSession.tableId')
    ) {
      return respond(
        json,
        { error: "A mesa já possui uma sessão ativa." },
        409,
      );
    }
    throw error;
  }
  if (Number(results[1]?.meta.changes ?? 0) !== 1) {
    return respond(
      json,
      { error: "A mesa não existe ou já possui uma sessão ativa." },
      409,
    );
  }
  return respond(json, { id: sessionId, openedAt, expiresAt }, 201);
}

async function closeSession(
  env: DiningEnvironment,
  user: DiningUser,
  storeId: string,
  sessionId: string,
  json: JsonResponse,
): Promise<Response> {
  if (!(await requireDiningAccess(env, user, storeId))) {
    return respond(json, { error: "Acesso à mesa não autorizado." }, 403);
  }
  const now = new Date().toISOString();
  const result = await env.DB.prepare(
    `UPDATE "StoreDiningSession" SET "closedAt"=?,"closedByUserId"=?
     WHERE "id"=? AND "closedAt" IS NULL
       AND EXISTS (
         SELECT 1 FROM "StoreDiningTable" t
         WHERE t."id"="StoreDiningSession"."tableId" AND t."storeId"=?
       )`,
  )
    .bind(now, user.id, sessionId, storeId)
    .run();
  if (Number(result.meta.changes ?? 0) !== 1) {
    return respond(json, { error: "A sessão não está ativa nesta loja." }, 409);
  }
  return respond(json, { id: sessionId, closedAt: now });
}

async function createStaffInvite(
  env: DiningEnvironment,
  user: DiningUser,
  storeId: string,
  json: JsonResponse,
): Promise<Response> {
  if (!(await findManagedStore(env, user, storeId))) {
    return respond(json, { error: "Acesso à loja não autorizado." }, 403);
  }
  const now = new Date();
  const timestamp = now.toISOString();
  const recent = await env.DB.prepare(
    `SELECT COUNT(*) AS "count" FROM "StoreStaffInvite"
     WHERE "storeId"=? AND "createdAt">? AND "revokedAt" IS NULL`,
  )
    .bind(storeId, new Date(now.getTime() - 60 * 60 * 1000).toISOString())
    .first<{ count: number }>();
  if (Number(recent?.count ?? 0) >= 20) {
    return respond(json, { error: "Limite de convites por hora atingido." }, 429);
  }

  const code = makeInviteCode();
  const inviteId = crypto.randomUUID();
  const expiresAt = new Date(now.getTime() + INVITE_DURATION_MS).toISOString();
  await env.DB.prepare(
    `INSERT INTO "StoreStaffInvite"
       ("id","storeId","codeHash","createdByUserId","createdAt","expiresAt")
     VALUES (?,?,?,?,?,?)`,
  )
    .bind(inviteId, storeId, await hashInviteCode(code), user.id, timestamp, expiresAt)
    .run();
  return respond(json, { id: inviteId, code, expiresAt }, 201);
}

async function acceptStaffInvite(
  request: Request,
  env: DiningEnvironment,
  user: DiningUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return respond(json, { error: "Somente contas de cliente podem aceitar convites." }, 403);
  }
  const body = await readJson(request);
  const code = typeof body?.code === "string" ? body.code.trim().toLowerCase() : "";
  if (!/^[a-f0-9]{32}$/.test(code)) {
    return respond(json, { error: "Código de convite inválido." }, 400);
  }
  const now = new Date().toISOString();
  const invite = await env.DB.prepare(
    `SELECT "id","storeId" FROM "StoreStaffInvite"
     WHERE "codeHash"=? AND "acceptedAt" IS NULL AND "revokedAt" IS NULL
       AND "expiresAt">?
     LIMIT 1`,
  )
    .bind(await hashInviteCode(code), now)
    .first<{ id: string; storeId: string }>();
  if (!invite) return respond(json, { error: "Convite inválido ou expirado." }, 404);

  const results = await env.DB.batch([
    env.DB.prepare(
      `UPDATE "StoreStaffInvite"
       SET "acceptedUserId"=?,"acceptedAt"=?
       WHERE "id"=? AND "acceptedAt" IS NULL AND "revokedAt" IS NULL
         AND "expiresAt">?`,
    ).bind(user.id, now, invite.id, now),
    env.DB.prepare(
      `INSERT INTO "StoreStaff"
         ("id","storeId","userId","role","status","createdAt","updatedAt","revokedAt")
       SELECT ?,? ,?,'WAITER','ACTIVE',?,?,NULL
       WHERE EXISTS (
         SELECT 1 FROM "StoreStaffInvite"
         WHERE "id"=? AND "acceptedUserId"=? AND "acceptedAt"=?
       )
       ON CONFLICT("storeId","userId") DO UPDATE SET
         "role"='WAITER',"status"='ACTIVE',"updatedAt"=excluded."updatedAt",
         "revokedAt"=NULL`,
    ).bind(
      crypto.randomUUID(),
      invite.storeId,
      user.id,
      now,
      now,
      invite.id,
      user.id,
      now,
    ),
  ]);
  if (Number(results[0]?.meta.changes ?? 0) !== 1) {
    return respond(json, { error: "Este convite já foi utilizado." }, 409);
  }
  return respond(json, { storeId: invite.storeId, role: "WAITER" }, 201);
}

async function resolvePublicTable(
  env: DiningEnvironment,
  user: DiningUser,
  publicId: string,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== "CLIENT" && user.role !== "PUBLIC") {
    return respond(json, { error: "Somente clientes podem acessar pedidos por QR." }, 403);
  }
  const now = new Date().toISOString();
  const table = await env.DB.prepare(
    `SELECT t."id" AS "tableId",t."label",t."publicId",
            s."id" AS "storeId",s."slug" AS "storeSlug",s."name" AS "storeName",
            session."id" AS "sessionId",session."expiresAt"
     FROM "StoreDiningTable" t
     JOIN "Store" s ON s."id"=t."storeId" AND s."status"='active'
     JOIN "ImportedPlace" p ON p."id"=s."placeId" AND p."active"=1
     JOIN "StoreDiningSession" session
       ON session."tableId"=t."id" AND session."closedAt" IS NULL
       AND session."expiresAt">?
     WHERE t."publicId"=? AND t."active"=1
     LIMIT 1`,
  )
    .bind(now, publicId)
    .first<{
      tableId: string;
      label: string;
      publicId: string;
      storeId: string;
      storeSlug: string;
      storeName: string;
      sessionId: string;
      expiresAt: string;
    }>();
  if (!table) {
    return respond(json, { error: "QR inválido ou sem sessão ativa. Peça ajuda à equipe." }, 404);
  }
  return respond(json, table);
}

async function listWaiterStores(
  env: DiningEnvironment,
  user: DiningUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return respond(json, { error: "Acesso de garçom disponível somente para clientes." }, 403);
  }
  const result = await env.DB.prepare(
    `SELECT s."id" AS "storeId",s."slug",s."name",staff."role"
     FROM "StoreStaff" staff
     JOIN "Store" s ON s."id"=staff."storeId" AND s."status"='active'
     WHERE staff."userId"=? AND staff."status"='ACTIVE'
       AND staff."role"='WAITER'
     ORDER BY s."name"`,
  )
    .bind(user.id)
    .all<{ storeId: string; slug: string; name: string; role: string }>();
  return respond(json, result.results ?? []);
}

async function listWaiterTables(
  env: DiningEnvironment,
  user: DiningUser,
  storeId: string,
  json: JsonResponse,
): Promise<Response> {
  if (!(await hasWaiterAccess(env, user, storeId))) {
    return respond(json, { error: "Acesso de garçom não autorizado nesta loja." }, 403);
  }
  return respond(json, await listTables(env, storeId, new Date().toISOString()));
}

export async function handleStoreDiningClientRequest(
  request: Request,
  env: DiningEnvironment,
  path: string,
  user: DiningUser,
  json: JsonResponse,
): Promise<Response | null> {
  if (path === "/client/store-staff" && request.method === "GET") {
    return listWaiterStores(env, user, json);
  }
  if (
    path === "/client/store-staff-invitations/accept" &&
    request.method === "POST"
  ) {
    return acceptStaffInvite(request, env, user, json);
  }
  const waiterTablesMatch = path.match(
    /^\/client\/store-staff\/([^/]+)\/dining-tables$/,
  );
  if (waiterTablesMatch && request.method === "GET") {
    const storeId = decodePathPart(waiterTablesMatch[1]!);
    return storeId
      ? listWaiterTables(env, user, storeId, json)
      : respond(json, { error: "Identificador de loja inválido." }, 400);
  }
  const tableMatch = path.match(/^\/client\/dining-tables\/([^/]+)$/);
  if (tableMatch && request.method === "GET") {
    const publicId = decodePathPart(tableMatch[1]!);
    return publicId
      ? resolvePublicTable(env, user, publicId, json)
      : respond(json, { error: "Identificador de mesa inválido." }, 400);
  }
  return null;
}

export async function handleStoreDiningManagementRequest(
  request: Request,
  env: DiningEnvironment,
  path: string,
  user: DiningUser,
  json: JsonResponse,
): Promise<Response | null> {
  const tableCollection = path.match(
    /^\/provider\/stores\/([^/]+)\/dining-tables$/,
  );
  if (tableCollection && ["GET", "POST"].includes(request.method)) {
    const storeId = decodePathPart(tableCollection[1]!);
    if (!storeId) return respond(json, { error: "Identificador de loja inválido." }, 400);
    if (request.method === "POST") {
      return createTable(request, env, user, storeId, json);
    }
    if (!(await findManagedStore(env, user, storeId))) {
      return respond(json, { error: "Acesso à loja não autorizado." }, 403);
    }
    return respond(json, await listTables(env, storeId, new Date().toISOString()));
  }

  const openSessionMatch = path.match(
    /^\/(?:provider\/stores|client\/store-staff)\/([^/]+)\/dining-tables\/([^/]+)\/sessions$/,
  );
  if (openSessionMatch && request.method === "POST") {
    const storeId = decodePathPart(openSessionMatch[1]!);
    const tableId = decodePathPart(openSessionMatch[2]!);
    if (!storeId || !tableId) {
      return respond(json, { error: "Identificador de mesa inválido." }, 400);
    }
    return openSession(env, user, storeId, tableId, json);
  }

  const closeSessionMatch = path.match(
    /^\/(?:provider\/stores|client\/store-staff)\/([^/]+)\/dining-sessions\/([^/]+)\/close$/,
  );
  if (closeSessionMatch && request.method === "POST") {
    const storeId = decodePathPart(closeSessionMatch[1]!);
    const sessionId = decodePathPart(closeSessionMatch[2]!);
    if (!storeId || !sessionId) {
      return respond(json, { error: "Identificador de sessão inválido." }, 400);
    }
    return closeSession(env, user, storeId, sessionId, json);
  }

  const staffMatch = path.match(/^\/provider\/stores\/([^/]+)\/staff$/);
  if (staffMatch && request.method === "GET") {
    const storeId = decodePathPart(staffMatch[1]!);
    if (!storeId) return respond(json, { error: "Identificador de loja inválido." }, 400);
    if (!(await findManagedStore(env, user, storeId))) {
      return respond(json, { error: "Acesso à loja não autorizado." }, 403);
    }
    const staff = await env.DB.prepare(
      `SELECT staff."userId",staff."role",staff."createdAt",user."name"
       FROM "StoreStaff" staff
       JOIN "User" user ON user."id"=staff."userId"
       WHERE staff."storeId"=? AND staff."status"='ACTIVE'
       ORDER BY staff."createdAt"`,
    )
      .bind(storeId)
      .all<Record<string, unknown>>();
    return respond(json, staff.results ?? []);
  }

  const inviteMatch = path.match(
    /^\/provider\/stores\/([^/]+)\/staff-invitations$/,
  );
  if (inviteMatch && request.method === "POST") {
    const storeId = decodePathPart(inviteMatch[1]!);
    if (!storeId) return respond(json, { error: "Identificador de loja inválido." }, 400);
    return createStaffInvite(env, user, storeId, json);
  }

  const revokeMatch = path.match(
    /^\/provider\/stores\/([^/]+)\/staff\/([^/]+)$/,
  );
  if (revokeMatch && request.method === "DELETE") {
    const storeId = decodePathPart(revokeMatch[1]!);
    const userId = decodePathPart(revokeMatch[2]!);
    if (!storeId || !userId) {
      return respond(json, { error: "Identificador de colaborador inválido." }, 400);
    }
    if (!(await findManagedStore(env, user, storeId))) {
      return respond(json, { error: "Acesso à loja não autorizado." }, 403);
    }
    const now = new Date().toISOString();
    const result = await env.DB.prepare(
      `UPDATE "StoreStaff" SET "status"='REVOKED',"revokedAt"=?,"updatedAt"=?
       WHERE "storeId"=? AND "userId"=? AND "status"='ACTIVE'`,
    )
      .bind(now, now, storeId, userId)
      .run();
    if (Number(result.meta.changes ?? 0) !== 1) {
      return respond(json, { error: "Garçom ativo não encontrado nesta loja." }, 404);
    }
    return respond(json, { userId, status: "REVOKED" });
  }

  return null;
}
