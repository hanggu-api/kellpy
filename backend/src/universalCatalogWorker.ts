import type { Env } from './worker';

type CatalogActor = { id: string; role: string };
type JsonRecord = Record<string, unknown>;
type Pagination = { limit: number; offset: number };

const CATALOG_LIST_DEFAULT_LIMIT = 50;
const CATALOG_OFFERS_DEFAULT_LIMIT = 100;
const CATALOG_MAX_LIMIT = 200;
const CATALOG_MAX_OFFSET = 100_000;

const allowedValueTypes = new Set([
  'TEXT', 'LONG_TEXT', 'INTEGER', 'DECIMAL', 'MONEY', 'BOOLEAN',
  'DATE', 'ENUM', 'MULTI_ENUM', 'MEASURE', 'WEIGHT', 'DIMENSION', 'JSON',
]);

function json(request: Request, body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
  });
}

function id(prefix: string): string {
  return `${prefix}_${crypto.randomUUID()}`;
}

async function readJson(request: Request): Promise<JsonRecord> {
  const input = await request.json();
  if (input == null || typeof input !== 'object' || Array.isArray(input)) throw new Error('JSON_INVALID');
  return input as JsonRecord;
}

async function canManageStore(env: Env, actor: CatalogActor, storeId: string | null): Promise<boolean> {
  if (actor.role === 'ADMIN') return true;
  if (actor.role !== 'STORE_ADMIN' || !storeId) return false;
  const row = await env.DB.prepare(
    `SELECT 1 FROM "Store" s JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
     WHERE s."id"=? AND sa."userId"=? LIMIT 1`,
  ).bind(storeId, actor.id).first();
  return Boolean(row);
}

export async function handleUniversalCatalogPublicRequest(request: Request, env: Env): Promise<Response | null> {
  const url = new URL(request.url);
  const path = url.pathname.replace(/^\/api\/v1/, '').replace(/^\/functions\/v1\/api/, '');

  // Vehicle listings (unchanged)
  const publicVehicleDetail = path.match(/^\/catalog\/vehicle-listings\/([^/]+)$/);
  if (publicVehicleDetail && request.method === 'GET' && !request.headers.has('Authorization')) {
    const listing = await env.DB.prepare(
      `SELECT "id","storeId","category","condition","status","title","description","brand","model","version","manufactureYear","modelYear","fuelType","powerValue","powerUnit","engineDisplacement","electric","batteryCapacity","rangeKm","color","mileageKm","transmission","doors","priceCents","city","state","imageUrl","createdAt","updatedAt"
       FROM "VehicleListing" WHERE "id"=? AND "status"='ACTIVE' LIMIT 1`,
    ).bind(decodeURIComponent(publicVehicleDetail[1]!)).first();
    if (!listing) return json(request, { error: 'Anúncio não encontrado.' }, 404);
    return json(request, { listing });
  }
  if (path === '/catalog/vehicle-listings' && request.method === 'GET' && !request.headers.has('Authorization')) {
    const category = url.searchParams.get('category');
    const city = url.searchParams.get('city');
    const state = url.searchParams.get('state');
    const rows = await env.DB.prepare(
      `SELECT "id","storeId","category","condition","title","description","brand","model","version","manufactureYear","modelYear","fuelType","powerValue","powerUnit","engineDisplacement","electric","batteryCapacity","rangeKm","color","mileageKm","transmission","doors","priceCents","city","state","imageUrl"
       FROM "VehicleListing" WHERE "status"='ACTIVE' AND (? IS NULL OR "category"=?) AND (? IS NULL OR "city"=?) AND (? IS NULL OR "state"=?) ORDER BY "createdAt" DESC LIMIT 200`,
    ).bind(category, category, city, city, state, state).all();
    return json(request, { items: rows.results });
  }

  // ============================================================
  // MULTI-SELLER CATALOG PUBLIC ENDPOINTS
  // ============================================================

  let pagination: Pagination | null = null;
  if ((path === '/catalog/public' || path === '/catalog/offers') && request.method === 'GET') {
    pagination = parsePagination(url, path === '/catalog/public'
      ? CATALOG_LIST_DEFAULT_LIMIT
      : CATALOG_OFFERS_DEFAULT_LIMIT);
    if (!pagination) return json(request, { error: 'Invalid pagination parameters' }, 400);
  }

  // Resolve sellerId from subdomain, handle path, or explicit query param
  const sellerId = await resolveSellerIdFromRequest(request, env);
  
  // GET /catalog/public - Main public catalog endpoint (now seller-aware)
  if (path === '/catalog/public' && request.method === 'GET') {
    if (!sellerId) {
      return json(request, { error: 'Loja não encontrada. Acesse via subdomínio (loja.seuapp.com) ou forneça sellerId.' }, 404);
    }
    return getPublicCatalogBySeller(request, env, sellerId, url, pagination!);
  }

  // GET /catalog/offers - List active offers for seller
  if (path === '/catalog/offers' && request.method === 'GET') {
    if (!sellerId) {
      return json(request, { error: 'Loja não encontrada.' }, 404);
    }
    return getPublicOffersBySeller(request, env, sellerId, url, pagination!);
  }

  // GET /catalog/categories - List categories for seller
  if (path === '/catalog/categories' && request.method === 'GET') {
    if (!sellerId) {
      return json(request, { error: 'Loja não encontrada.' }, 404);
    }
    return getPublicCategoriesBySeller(request, env, sellerId);
  }

  // GET /catalog/products/:id - Product detail
  const productMatch = path.match(/^\/catalog\/products\/([^/]+)$/);
  if (productMatch && request.method === 'GET') {
    if (!sellerId) {
      return json(request, { error: 'Loja não encontrada.' }, 404);
    }
    const productId = decodeURIComponent(productMatch[1]);
    return getPublicProductDetail(request, env, sellerId, productId);
  }

  return null;
}

// ============================================================================
// SELLER RESOLUTION HELPERS
// ============================================================================

async function resolveSellerIdFromRequest(request: Request, env: Env): Promise<string | null> {
  const url = new URL(request.url);
  
  // 1. Explicit sellerId query param (highest priority for API calls)
  const explicitSellerId = url.searchParams.get('sellerId');
  if (explicitSellerId) {
    const row = await env.DB.prepare('SELECT id FROM Seller WHERE id = ? AND status = ?')
      .bind(explicitSellerId, 'active').first<{ id: string }>();
    return row?.id ?? null;
  }

  // 2. Subdomain resolution (e.g., academia-joao.seuapp.com)
  const hostname = url.hostname;
  const mainDomain = env.MAIN_DOMAIN || 'seuapp.com';
  if (hostname.endsWith(`.${mainDomain}`) && hostname !== mainDomain) {
    const handle = hostname.replace(`.${mainDomain}`, '');
    const row = await env.DB.prepare('SELECT id FROM Seller WHERE handle = ? AND status = ?')
      .bind(handle, 'active').first<{ id: string }>();
    if (row) return row.id;
  }

  // 3. Path-based handle (e.g., /loja/academia-joao)
  const pathHandleMatch = url.pathname.match(/^\/loja\/([^/]+)/);
  if (pathHandleMatch) {
    const row = await env.DB.prepare('SELECT id FROM Seller WHERE handle = ? AND status = ?')
      .bind(pathHandleMatch[1], 'active').first<{ id: string }>();
    if (row) return row.id;
  }

  // 4. Referer header fallback (for embedded widgets)
  const referer = request.headers.get('Referer');
  if (referer) {
    try {
      const refererUrl = new URL(referer);
      const refHostname = refererUrl.hostname;
      if (refHostname.endsWith(`.${mainDomain}`) && refHostname !== mainDomain) {
        const handle = refHostname.replace(`.${mainDomain}`, '');
        const row = await env.DB.prepare('SELECT id FROM Seller WHERE handle = ? AND status = ?')
          .bind(handle, 'active').first<{ id: string }>();
        if (row) return row.id;
      }
    } catch {
      // Ignore referer parse errors
    }
  }

  return null;
}

function parsePagination(url: URL, defaultLimit: number): Pagination | null {
  const limit = parseBoundedInteger(url.searchParams.getAll('limit'), defaultLimit, 1, CATALOG_MAX_LIMIT);
  const offset = parseBoundedInteger(url.searchParams.getAll('offset'), 0, 0, CATALOG_MAX_OFFSET);
  if (limit === null || offset === null) return null;
  return { limit, offset };
}

function parseBoundedInteger(values: string[], defaultValue: number, min: number, max: number): number | null {
  if (values.length === 0) return defaultValue;
  if (values.length !== 1 || !/^\d+$/.test(values[0]!)) return null;
  const value = Number(values[0]);
  return Number.isSafeInteger(value) && value >= min && value <= max ? value : null;
}

async function getPublicCatalogBySeller(
  request: Request,
  env: Env,
  sellerId: string,
  url: URL,
  pagination: Pagination,
): Promise<Response> {
  const category = url.searchParams.get('category');
  const { limit, offset } = pagination;
  const sort = url.searchParams.get('sort') || 'name_asc'; // name_asc|price_asc|price_desc|newest

  let orderBy = 'p."name" ASC, o."priceCents" ASC';
  if (sort === 'price_asc') orderBy = 'o."priceCents" ASC, p."name" ASC';
  else if (sort === 'price_desc') orderBy = 'o."priceCents" DESC, p."name" ASC';
  else if (sort === 'newest') orderBy = 'p."createdAt" DESC';

  const rows = await env.DB.prepare(`
    SELECT 
      o.id as offerId, o.priceCents, o.compareAtPriceCents, o.status,
      p.id as productId, p.name, p.slug, p.description, p.brand, p.imageUrl,
      p.categoryId, c.name as categoryName, c.slug as categorySlug,
      COALESCE(SUM(i.quantity - i.reservedQuantity), 0) as availableQuantity,
      sol.commission_bps as sellerCommissionBps,
      v.id as variantId, v.name as variantName, v.sku
    FROM CatalogOffer o
    JOIN SellerOfferLink sol ON sol.offer_id = o.id AND sol.seller_id = ?
    JOIN CatalogProduct p ON p.id = o.productId AND p.status = 'ACTIVE'
    LEFT JOIN CatalogCategory c ON c.id = p.categoryId
    LEFT JOIN CatalogProductVariant v ON v.id = o.variantId AND v.active = 1
    LEFT JOIN CatalogInventoryBalance i ON i.offerId = o.id
    WHERE o.status = 'ACTIVE' AND o.storeId = p.storeId
      AND (? IS NULL OR c.id = ?)
    GROUP BY o.id
    HAVING COALESCE(SUM(i.quantity - i.reservedQuantity), 0) > 0
    ORDER BY ${orderBy}
    LIMIT ? OFFSET ?
  `).bind(sellerId, category, category, limit, offset).all();

  return json(request, { items: rows.results, limit, offset, sort, generatedAt: new Date().toISOString() });
}

async function getPublicOffersBySeller(
  request: Request,
  env: Env,
  sellerId: string,
  url: URL,
  pagination: Pagination,
): Promise<Response> {
  const { limit, offset } = pagination;
  const productId = url.searchParams.get('productId');

  let query = `
    SELECT 
      o.id as offerId, o.productId, o.variantId, o.sku, o.priceCents, o.compareAtPriceCents,
      o.status, p.name as productName, p.slug as productSlug, p.imageUrl,
      v.name as variantName, v.sku as variantSku,
      sol.commission_bps as sellerCommissionBps,
      COALESCE(SUM(i.quantity - i.reservedQuantity), 0) as availableQuantity
    FROM CatalogOffer o
    JOIN SellerOfferLink sol ON sol.offer_id = o.id AND sol.seller_id = ?
    JOIN CatalogProduct p ON p.id = o.productId AND p.status = 'ACTIVE'
    LEFT JOIN CatalogProductVariant v ON v.id = o.variantId AND v.active = 1
    LEFT JOIN CatalogInventoryBalance i ON i.offerId = o.id
    WHERE o.status = 'ACTIVE'
  `;
  const params: (string | number)[] = [sellerId];

  if (productId) {
    query += ' AND o.productId = ?';
    params.push(productId);
  }

  query += ' GROUP BY o.id ORDER BY p.name ASC, o.priceCents ASC LIMIT ? OFFSET ?';
  params.push(limit, offset);

  const rows = await env.DB.prepare(query).bind(...params).all();
  return json(request, { items: rows.results, limit, offset, generatedAt: new Date().toISOString() });
}

async function getPublicCategoriesBySeller(request: Request, env: Env, sellerId: string): Promise<Response> {
  const rows = await env.DB.prepare(`
    SELECT DISTINCT c.id, c.parentId, c.storeId, c.name, c.slug, c.path, c.status, c.source
    FROM CatalogCategory c
    JOIN CatalogProduct p ON p.categoryId = c.id AND p.status = 'ACTIVE'
    JOIN SellerCatalogProductLink scl ON scl.product_id = p.id AND scl.seller_id = ? AND scl.status = 'active'
    WHERE c.status = 'ACTIVE'
    ORDER BY c.path ASC
  `).bind(sellerId).all();

  return json(request, { categories: rows.results });
}

async function getPublicProductDetail(request: Request, env: Env, sellerId: string, productId: string): Promise<Response> {
  const product = await env.DB.prepare(`
    SELECT 
      p.*, c.name as categoryName, c.slug as categorySlug,
      scl.seller_sku, scl.status as linkStatus
    FROM CatalogProduct p
    JOIN SellerCatalogProductLink scl ON scl.product_id = p.id AND scl.seller_id = ?
    LEFT JOIN CatalogCategory c ON c.id = p.categoryId
    WHERE p.id = ? AND p.status = 'ACTIVE'
  `).bind(sellerId, productId).first();

  if (!product) return json(request, { error: 'Produto não encontrado' }, 404);

  // Get variants/offers
  const variants = await env.DB.prepare(`
    SELECT 
      v.*, o.id as offerId, o.priceCents, o.compareAtPriceCents, o.status as offerStatus, o.sku,
      sol.commission_bps as sellerCommissionBps,
      COALESCE(SUM(i.quantity - i.reservedQuantity), 0) as availableQuantity
    FROM CatalogProductVariant v
    LEFT JOIN CatalogOffer o ON o.variantId = v.id AND o.storeId = (SELECT storeId FROM CatalogProduct WHERE id = ?)
    LEFT JOIN SellerOfferLink sol ON sol.offer_id = o.id AND sol.seller_id = ?
    LEFT JOIN CatalogInventoryBalance i ON i.offerId = o.id
    WHERE v.productId = ? AND v.active = 1
    GROUP BY v.id
    ORDER BY v.name ASC
  `).bind(productId, sellerId, productId).all();

  return json(request, { product, variants: variants.results });
}

function validVehicleInput(input: JsonRecord): string | null {
  const required = ['storeId', 'category', 'title', 'city', 'state'];
  if (required.some((key) => typeof input[key] !== 'string' || !String(input[key]).trim())) return 'Campos obrigatórios ausentes.';
  if (String(input.title).length > 180 || String(input.description ?? '').length > 5000) return 'Título ou descrição muito longos.';
  if (!['CAR', 'MOTORCYCLE', 'ELECTRIC', 'OTHER'].includes(String(input.category))) return 'Categoria de veículo inválida.';
  if (input.priceCents !== undefined && (!Number.isInteger(input.priceCents) || Number(input.priceCents) < 0)) return 'Preço inválido.';
  for (const key of ['manufactureYear', 'modelYear', 'mileageKm', 'engineDisplacement', 'doors']) {
    if (input[key] !== undefined && input[key] !== null && (!Number.isInteger(input[key]) || Number(input[key]) < 0)) return `Campo inválido: ${key}.`;
  }
  return null;
}

export async function expireUniversalCatalogReservations(env: Env): Promise<number> {
  const rows = await env.DB.prepare(
    `SELECT "id","offerId","locationKey","quantity" FROM "CatalogInventoryReservation"
     WHERE "status"='ACTIVE' AND julianday("expiresAt")<=julianday('now') LIMIT 200`,
  ).all<{ id: string; offerId: string; locationKey: string; quantity: number }>();
  for (const reservation of rows.results) {
    const balance = await env.DB.prepare('SELECT "quantity","reservedQuantity" FROM "CatalogInventoryBalance" WHERE "offerId"=? AND "locationKey"=?').bind(reservation.offerId, reservation.locationKey).first<{ quantity: number; reservedQuantity: number }>();
    const reservedBefore = Number(balance?.reservedQuantity ?? 0);
    const reservedAfter = Math.max(0, reservedBefore - reservation.quantity);
    await env.DB.batch([
      env.DB.prepare('UPDATE "CatalogInventoryReservation" SET "status"=\'EXPIRED\',"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=? AND "status"=\'ACTIVE\'').bind(reservation.id),
      env.DB.prepare('UPDATE "CatalogInventoryBalance" SET "reservedQuantity"=?,"updatedAt"=CURRENT_TIMESTAMP WHERE "offerId"=? AND "locationKey"=?').bind(reservedAfter, reservation.offerId, reservation.locationKey),
      env.DB.prepare(`INSERT INTO "CatalogInventoryMovement" ("id","offerId","locationKey","movementType","quantityDelta","quantityBefore","quantityAfter","reservedBefore","reservedAfter","reason","referenceType","referenceId") SELECT ?,?,?,?,0,?, ?,?,?,?, ?,?`).bind(
        id('move'), reservation.offerId, reservation.locationKey, 'RELEASE_RESERVATION', balance?.quantity ?? 0, balance?.quantity ?? 0, reservedBefore, reservedAfter, 'Reserva expirada automaticamente', 'RESERVATION', reservation.id,
      ),
    ]);
  }
  return rows.results.length;
}

export async function handleUniversalCatalogRequest(
  request: Request,
  env: Env,
  actor: CatalogActor,
): Promise<Response | null> {
  const url = new URL(request.url);
  const path = url.pathname.replace(/^\/api\/v1/, '').replace(/^\/functions\/v1\/api/, '');
  if (!path.startsWith('/catalog/')) return null;

  const isReservationPath = /^\/catalog\/offers\/[^/]+\/reservations$/.test(path);
  if (actor.role !== 'ADMIN' && actor.role !== 'STORE_ADMIN' && !isReservationPath) return json(request, { error: 'Acesso negado.' }, 403);

  if (path === '/catalog/vehicle-listings' && request.method === 'GET') {
    const storeId = url.searchParams.get('storeId');
    if (!storeId || !(await canManageStore(env, actor, storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    const rows = await env.DB.prepare('SELECT * FROM "VehicleListing" WHERE "storeId"=? ORDER BY "updatedAt" DESC LIMIT 200').bind(storeId).all();
    return json(request, { items: rows.results });
  }

  if (path === '/catalog/vehicle-listings' && request.method === 'POST') {
    let input: JsonRecord; try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const validationError = validVehicleInput(input);
    const storeId = typeof input.storeId === 'string' ? input.storeId : '';
    if (validationError) return json(request, { error: validationError }, 400);
    if (!(await canManageStore(env, actor, storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    const listingId = id('vehicle');
    await env.DB.prepare(
      `INSERT INTO "VehicleListing" ("id","storeId","sellerUserId","category","condition","title","description","brand","model","version","manufactureYear","modelYear","fuelType","powerValue","powerUnit","engineDisplacement","electric","batteryCapacity","rangeKm","color","mileageKm","transmission","doors","priceCents","city","state","metadata") VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
    ).bind(
      listingId, storeId, actor.id, input.category, input.condition ?? 'USED', input.title, input.description ?? null, input.brand ?? null, input.model ?? null, input.version ?? null,
      input.manufactureYear ?? null, input.modelYear ?? null, input.fuelType ?? null, input.powerValue ?? null, input.powerUnit ?? null, input.engineDisplacement ?? null, input.electric === true ? 1 : 0, input.batteryCapacity ?? null, input.rangeKm ?? null, input.color ?? null, input.mileageKm ?? null, input.transmission ?? null, input.doors ?? null, input.priceCents ?? 0, input.city, input.state, input.metadata == null ? null : JSON.stringify(input.metadata),
    ).run();
    return json(request, { id: listingId, status: 'DRAFT' }, 201);
  }

  const vehicleUpdate = path.match(/^\/catalog\/vehicle-listings\/([^/]+)$/);
  if (vehicleUpdate && (request.method === 'PATCH' || request.method === 'GET')) {
    const listingId = decodeURIComponent(vehicleUpdate[1]!);
    const listing = await env.DB.prepare('SELECT * FROM "VehicleListing" WHERE "id"=?').bind(listingId).first<JsonRecord & { storeId: string }>();
    if (!listing) return json(request, { error: 'Anúncio não encontrado.' }, 404);
    if (!(await canManageStore(env, actor, listing.storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    if (request.method === 'GET') return json(request, { listing });
    let input: JsonRecord; try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    if (input.status !== undefined && !['DRAFT', 'ACTIVE', 'SOLD', 'ARCHIVED'].includes(String(input.status))) return json(request, { error: 'Status inválido.' }, 400);
    await env.DB.prepare(
      `UPDATE "VehicleListing" SET "title"=COALESCE(?,"title"),"description"=COALESCE(?,"description"),"brand"=COALESCE(?,"brand"),"model"=COALESCE(?,"model"),"version"=COALESCE(?,"version"),
       "manufactureYear"=COALESCE(?,"manufactureYear"),"modelYear"=COALESCE(?,"modelYear"),"fuelType"=COALESCE(?,"fuelType"),"powerValue"=COALESCE(?,"powerValue"),"powerUnit"=COALESCE(?,"powerUnit"),
       "engineDisplacement"=COALESCE(?,"engineDisplacement"),"electric"=COALESCE(?,"electric"),"batteryCapacity"=COALESCE(?,"batteryCapacity"),"rangeKm"=COALESCE(?,"rangeKm"),"color"=COALESCE(?,"color"),
       "mileageKm"=COALESCE(?,"mileageKm"),"transmission"=COALESCE(?,"transmission"),"doors"=COALESCE(?,"doors"),"priceCents"=COALESCE(?,"priceCents"),"city"=COALESCE(?,"city"),"state"=COALESCE(?,"state"),
       "status"=COALESCE(?,"status"),"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=?`,
    ).bind(
      input.title ?? null, input.description ?? null, input.brand ?? null, input.model ?? null, input.version ?? null,
      input.manufactureYear ?? null, input.modelYear ?? null, input.fuelType ?? null, input.powerValue ?? null, input.powerUnit ?? null,
      input.engineDisplacement ?? null, input.electric === undefined ? null : (input.electric === true ? 1 : 0), input.batteryCapacity ?? null, input.rangeKm ?? null, input.color ?? null,
      input.mileageKm ?? null, input.transmission ?? null, input.doors ?? null, input.priceCents ?? null, input.city ?? null, input.state ?? null, input.status ?? null, listingId,
    ).run();
    return json(request, { id: listingId, status: input.status ?? listing.status });
  }

  if (path === '/catalog/categories' && request.method === 'GET') {
    const storeId = url.searchParams.get('storeId');
    const rows = await env.DB.prepare(
      `SELECT "id","parentId","storeId","name","slug","path","status","source"
       FROM "CatalogCategory"
       WHERE (? IS NULL OR "storeId"=? OR "storeId" IS NULL)
       ORDER BY "path" ASC`,
    ).bind(storeId, storeId).all();
    return json(request, { items: rows.results });
  }

  if (path === '/catalog/categories' && request.method === 'POST') {
    let input: JsonRecord;
    try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const name = typeof input.name === 'string' ? input.name.trim() : '';
    const slug = typeof input.slug === 'string' ? input.slug.trim().toLowerCase() : '';
    const parentId = input.parentId == null ? null : String(input.parentId);
    const storeId = input.storeId == null ? null : String(input.storeId);
    if (!(await canManageStore(env, actor, storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    if (!name || name.length > 120 || !/^[a-z0-9][a-z0-9-]{1,79}$/.test(slug)) {
      return json(request, { error: 'Nome ou slug inválido.' }, 400);
    }
    let parentPath = '';
    if (parentId) {
      const parent = await env.DB.prepare('SELECT "path" FROM "CatalogCategory" WHERE "id"=?').bind(parentId).first<{ path: string }>();
      if (!parent) return json(request, { error: 'Categoria pai não encontrada.' }, 400);
      parentPath = parent.path;
    }
    const categoryId = id('cat');
    const pathValue = parentPath ? `${parentPath}.${slug}` : slug;
    await env.DB.prepare(
      `INSERT INTO "CatalogCategory" ("id","parentId","storeId","name","slug","path","source")
       VALUES (?,?,?,?,?,?,?)`,
    ).bind(categoryId, parentId, storeId, name, slug, pathValue, storeId ? 'CUSTOM' : 'SYSTEM').run();
    return json(request, { id: categoryId, parentId, storeId, name, slug, path: pathValue }, 201);
  }

  const attributeMatch = path.match(/^\/catalog\/categories\/([^/]+)\/attributes$/);
  if (attributeMatch && (request.method === 'GET' || request.method === 'POST')) {
    const categoryId = decodeURIComponent(attributeMatch[1]!);
    const category = await env.DB.prepare('SELECT "id" FROM "CatalogCategory" WHERE "id"=?').bind(categoryId).first();
    if (!category) return json(request, { error: 'Categoria não encontrada.' }, 404);
    if (request.method === 'GET') {
      const rows = await env.DB.prepare(
        `SELECT "id","categoryId","key","name","valueType","unit","required","multiple","variant","filterable","searchable","position","validation"
         FROM "CatalogAttributeDefinition" WHERE "categoryId"=? ORDER BY "position","name"`,
      ).bind(categoryId).all();
      return json(request, { items: rows.results });
    }
    let input: JsonRecord;
    try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const key = typeof input.key === 'string' ? input.key.trim().toLowerCase() : '';
    const name = typeof input.name === 'string' ? input.name.trim() : '';
    const valueType = typeof input.valueType === 'string' ? input.valueType : '';
    if (!/^[a-z][a-z0-9_]{1,79}$/.test(key) || !name || name.length > 120 || !allowedValueTypes.has(valueType)) {
      return json(request, { error: 'Definição de atributo inválida.' }, 400);
    }
    const attributeId = id('attr');
    await env.DB.prepare(
      `INSERT INTO "CatalogAttributeDefinition" ("id","categoryId","key","name","valueType","unit","required","multiple","variant","filterable","searchable","position","validation")
       VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)`,
    ).bind(
      attributeId, categoryId, key, name, valueType, input.unit == null ? null : String(input.unit),
      input.required === true ? 1 : 0, input.multiple === true ? 1 : 0, input.variant === true ? 1 : 0,
      input.filterable === true ? 1 : 0, input.searchable === true ? 1 : 0,
      Number.isInteger(input.position) ? input.position : 0,
      input.validation == null ? null : JSON.stringify(input.validation),
    ).run();
    return json(request, { id: attributeId, categoryId, key, name, valueType }, 201);
  }

  if (path === '/catalog/products' && request.method === 'GET') {
    const storeId = url.searchParams.get('storeId');
    if (!storeId) return json(request, { error: 'storeId é obrigatório.' }, 400);
    if (!(await canManageStore(env, actor, storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    const rows = await env.DB.prepare(
      `SELECT "id","storeId","categoryId","name","slug","description","brand","manufacturer","condition","status"
       FROM "CatalogProduct" WHERE "storeId"=? ORDER BY "updatedAt" DESC LIMIT 200`,
    ).bind(storeId).all();
    return json(request, { items: rows.results });
  }

  const productUpdateMatch = path.match(/^\/catalog\/products\/([^/]+)$/);
  if (productUpdateMatch && request.method === 'GET') {
    const productId = decodeURIComponent(productUpdateMatch[1]!);
    const product = await env.DB.prepare('SELECT * FROM "CatalogProduct" WHERE "id"=?').bind(productId).first<{ storeId: string }>();
    if (!product) return json(request, { error: 'Produto não encontrado.' }, 404);
    if (!(await canManageStore(env, actor, product.storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    const [variants, offers] = await Promise.all([
      env.DB.prepare('SELECT * FROM "CatalogProductVariant" WHERE "productId"=? ORDER BY "createdAt"').bind(productId).all(),
      env.DB.prepare(
        `SELECT o.*, COALESCE(SUM(i."quantity"),0) AS "quantity", COALESCE(SUM(i."reservedQuantity"),0) AS "reservedQuantity"
         FROM "CatalogOffer" o LEFT JOIN "CatalogInventoryBalance" i ON i."offerId"=o."id"
         WHERE o."productId"=? GROUP BY o."id" ORDER BY o."createdAt"`,
      ).bind(productId).all(),
    ]);
    return json(request, { product, variants: variants.results, offers: offers.results });
  }
  if (productUpdateMatch && request.method === 'PATCH') {
    const productId = decodeURIComponent(productUpdateMatch[1]!);
    const product = await env.DB.prepare('SELECT "id","storeId" FROM "CatalogProduct" WHERE "id"=?').bind(productId).first<{ id: string; storeId: string }>();
    if (!product) return json(request, { error: 'Produto não encontrado.' }, 404);
    if (!(await canManageStore(env, actor, product.storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    let input: JsonRecord;
    try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const name = typeof input.name === 'string' ? input.name.trim() : '';
    const description = input.description == null ? null : String(input.description);
    const brand = input.brand == null ? null : String(input.brand);
    const manufacturer = input.manufacturer == null ? null : String(input.manufacturer);
    const status = typeof input.status === 'string' ? input.status : 'DRAFT';
    if (!name || name.length > 240 || !['DRAFT', 'ACTIVE', 'ARCHIVED'].includes(status)) {
      return json(request, { error: 'Dados do produto inválidos.' }, 400);
    }
    await env.DB.prepare(
      `UPDATE "CatalogProduct" SET "name"=?,"description"=?,"brand"=?,"manufacturer"=?,"status"=?,"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=?`,
    ).bind(name, description, brand, manufacturer, status, productId).run();
    return json(request, { id: productId, name, description, brand, manufacturer, status });
  }

  if (path === '/catalog/products' && request.method === 'POST') {
    let input: JsonRecord;
    try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const storeId = typeof input.storeId === 'string' ? input.storeId : '';
    const categoryId = typeof input.categoryId === 'string' ? input.categoryId : '';
    const name = typeof input.name === 'string' ? input.name.trim() : '';
    const slug = typeof input.slug === 'string' ? input.slug.trim().toLowerCase() : '';
    if (!storeId || !categoryId || !name || name.length > 240 || !/^[a-z0-9][a-z0-9-]{1,119}$/.test(slug)) {
      return json(request, { error: 'Produto inválido.' }, 400);
    }
    if (!(await canManageStore(env, actor, storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    const [store, category] = await Promise.all([
      env.DB.prepare('SELECT "id" FROM "Store" WHERE "id"=?').bind(storeId).first(),
      env.DB.prepare('SELECT "id" FROM "CatalogCategory" WHERE "id"=?').bind(categoryId).first(),
    ]);
    if (!store) return json(request, { error: 'Loja não encontrada.' }, 404);
    if (!category) return json(request, { error: 'Categoria não encontrada.' }, 404);
    const productId = id('prod');
    await env.DB.prepare(
      `INSERT INTO "CatalogProduct" ("id","storeId","categoryId","name","slug","description","brand","manufacturer","condition","status","metadata")
       VALUES (?,?,?,?,?,?,?,?,?,?,?)`,
    ).bind(
      productId, storeId, categoryId, name, slug,
      input.description == null ? null : String(input.description),
      input.brand == null ? null : String(input.brand),
      input.manufacturer == null ? null : String(input.manufacturer),
      typeof input.condition === 'string' ? input.condition : 'NEW',
      typeof input.status === 'string' ? input.status : 'DRAFT',
      input.metadata == null ? null : JSON.stringify(input.metadata),
    ).run();
    return json(request, { id: productId, storeId, categoryId, name, slug, status: 'DRAFT' }, 201);
  }

  const productAction = path.match(/^\/catalog\/products\/([^/]+)\/(variants|identifiers|offers)$/);
  if (productAction && request.method === 'POST') {
    const productId = decodeURIComponent(productAction[1]!);
    const action = productAction[2]!;
    const product = await env.DB.prepare(
      'SELECT "id","storeId","categoryId" FROM "CatalogProduct" WHERE "id"=?',
    ).bind(productId).first<{ id: string; storeId: string; categoryId: string }>();
    if (!product) return json(request, { error: 'Produto não encontrado.' }, 404);
    if (!(await canManageStore(env, actor, product.storeId))) return json(request, { error: 'Acesso negado.' }, 403);

    let input: JsonRecord;
    try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }

    if (action === 'variants') {
      const name = typeof input.name === 'string' ? input.name.trim() : '';
      if (!name || name.length > 180) return json(request, { error: 'Nome da variante inválido.' }, 400);
      const variantId = id('var');
      await env.DB.prepare(
        `INSERT INTO "CatalogProductVariant" ("id","productId","sku","name","priceCents","weightGrams","dimensions")
         VALUES (?,?,?,?,?,?,?)`,
      ).bind(
        variantId, productId,
        input.sku == null ? null : String(input.sku).trim() || null,
        name,
        Number.isInteger(input.priceCents) ? input.priceCents : null,
        Number.isInteger(input.weightGrams) ? input.weightGrams : null,
        input.dimensions == null ? null : JSON.stringify(input.dimensions),
      ).run();
      return json(request, { id: variantId, productId, name }, 201);
    }

    if (action === 'identifiers') {
      const type = typeof input.type === 'string' ? input.type.trim().toUpperCase() : '';
      const value = typeof input.value === 'string' ? input.value.trim() : '';
      const variantId = input.variantId == null ? null : String(input.variantId);
      if (!/^[A-Z][A-Z0-9_]{1,39}$/.test(type) || !value || value.length > 120) {
        return json(request, { error: 'Identificador inválido.' }, 400);
      }
      if (variantId) {
        const variant = await env.DB.prepare(
          'SELECT "id" FROM "CatalogProductVariant" WHERE "id"=? AND "productId"=?',
        ).bind(variantId, productId).first();
        if (!variant) return json(request, { error: 'Variante não pertence ao produto.' }, 400);
      }
      const identifierId = id('ident');
      await env.DB.prepare(
        `INSERT INTO "CatalogProductIdentifier" ("id","productId","variantId","type","value")
         VALUES (?,?,?,?,?)`,
      ).bind(identifierId, productId, variantId, type, value).run();
      return json(request, { id: identifierId, productId, variantId, type, value }, 201);
    }

    const storeId = typeof input.storeId === 'string' ? input.storeId : product.storeId;
    const variantId = input.variantId == null ? null : String(input.variantId);
    const priceCents = input.priceCents;
    if (!Number.isInteger(priceCents) || Number(priceCents) < 0) {
      return json(request, { error: 'Preço inválido.' }, 400);
    }
    if (variantId) {
      const variant = await env.DB.prepare(
        'SELECT "id" FROM "CatalogProductVariant" WHERE "id"=? AND "productId"=?',
      ).bind(variantId, productId).first();
      if (!variant) return json(request, { error: 'Variante não pertence ao produto.' }, 400);
    }
    const offerId = id('offer');
    await env.DB.prepare(
      `INSERT INTO "CatalogOffer" ("id","productId","variantId","storeId","sku","priceCents","compareAtPriceCents")
       VALUES (?,?,?,?,?,?,?)`,
    ).bind(
      offerId, productId, variantId, storeId,
      input.sku == null ? null : String(input.sku).trim() || null,
      priceCents,
      Number.isInteger(input.compareAtPriceCents) ? input.compareAtPriceCents : null,
    ).run();
    return json(request, { id: offerId, productId, variantId, storeId, priceCents }, 201);
  }

  const variantUpdateMatch = path.match(/^\/catalog\/variants\/([^/]+)$/);
  if (variantUpdateMatch && request.method === 'PATCH') {
    const variantId = decodeURIComponent(variantUpdateMatch[1]!);
    const row = await env.DB.prepare(
      `SELECT v."id",p."storeId" FROM "CatalogProductVariant" v JOIN "CatalogProduct" p ON p."id"=v."productId" WHERE v."id"=?`,
    ).bind(variantId).first<{ id: string; storeId: string }>();
    if (!row) return json(request, { error: 'Variante não encontrada.' }, 404);
    if (!(await canManageStore(env, actor, row.storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    let input: JsonRecord; try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const name = typeof input.name === 'string' ? input.name.trim() : '';
    if (!name) return json(request, { error: 'Nome da variante inválido.' }, 400);
    await env.DB.prepare('UPDATE "CatalogProductVariant" SET "name"=?,"sku"=?,"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=?')
      .bind(name, input.sku == null ? null : String(input.sku).trim() || null, variantId).run();
    return json(request, { id: variantId, name });
  }

  const offerUpdateMatch = path.match(/^\/catalog\/offers\/([^/]+)$/);
  if (offerUpdateMatch && request.method === 'PATCH') {
    const offerId = decodeURIComponent(offerUpdateMatch[1]!);
    const row = await env.DB.prepare('SELECT "id","storeId" FROM "CatalogOffer" WHERE "id"=?').bind(offerId).first<{ id: string; storeId: string }>();
    if (!row) return json(request, { error: 'Oferta não encontrada.' }, 404);
    if (!(await canManageStore(env, actor, row.storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    let input: JsonRecord; try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const priceCents = input.priceCents;
    const status = typeof input.status === 'string' ? input.status : 'ACTIVE';
    if (!Number.isInteger(priceCents) || Number(priceCents) < 0 || !['ACTIVE', 'INACTIVE', 'SUSPENDED'].includes(status)) return json(request, { error: 'Oferta inválida.' }, 400);
    await env.DB.prepare('UPDATE "CatalogOffer" SET "priceCents"=?,"status"=?,"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=?').bind(priceCents, status, offerId).run();
    return json(request, { id: offerId, priceCents, status });
  }

  const inventoryMatch = path.match(/^\/catalog\/offers\/([^/]+)\/inventory$/);
  if (inventoryMatch && request.method === 'PUT') {
    const offerId = decodeURIComponent(inventoryMatch[1]!);
    let input: JsonRecord;
    try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const locationKey = typeof input.locationKey === 'string' && input.locationKey.trim()
      ? input.locationKey.trim().slice(0, 120)
      : 'default';
    const quantity = input.quantity;
    const reservedQuantity = input.reservedQuantity ?? 0;
    if (!Number.isInteger(quantity) || Number(quantity) < 0 || !Number.isInteger(reservedQuantity) || Number(reservedQuantity) < 0 || Number(reservedQuantity) > Number(quantity)) {
      return json(request, { error: 'Quantidade de estoque inválida.' }, 400);
    }
    const offer = await env.DB.prepare('SELECT "id","storeId" FROM "CatalogOffer" WHERE "id"=?').bind(offerId).first<{ id: string; storeId: string }>();
    if (!offer) return json(request, { error: 'Oferta não encontrada.' }, 404);
    if (!(await canManageStore(env, actor, offer.storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    const existing = await env.DB.prepare(
      'SELECT "quantity","reservedQuantity" FROM "CatalogInventoryBalance" WHERE "offerId"=? AND "locationKey"=?',
    ).bind(offerId, locationKey).first<{ quantity: number; reservedQuantity: number }>();
    await env.DB.prepare(
      `INSERT INTO "CatalogInventoryBalance" ("offerId","locationKey","quantity","reservedQuantity","updatedAt")
       VALUES (?,?,?,?,CURRENT_TIMESTAMP)
       ON CONFLICT ("offerId","locationKey") DO UPDATE SET
         "quantity"=excluded."quantity",
         "reservedQuantity"=excluded."reservedQuantity",
         "updatedAt"=CURRENT_TIMESTAMP`,
    ).bind(offerId, locationKey, quantity, reservedQuantity).run();
    await env.DB.prepare(
      `INSERT INTO "CatalogInventoryMovement"
       ("id","offerId","locationKey","movementType","quantityDelta","quantityBefore","quantityAfter","reservedBefore","reservedAfter","reason","actorId")
       VALUES (?,?,?,?,?,?,?,?,?,?,?)`,
    ).bind(
      id('move'), offerId, locationKey, 'ADJUSTMENT', Number(quantity) - Number(existing?.quantity ?? 0),
      existing?.quantity ?? 0, quantity, existing?.reservedQuantity ?? 0, reservedQuantity,
      input.reason == null ? 'Atualização manual do estoque' : String(input.reason).slice(0, 240), actor.id,
    ).run();
    return json(request, { offerId, locationKey, quantity, reservedQuantity });
  }

  const movementMatch = path.match(/^\/catalog\/offers\/([^/]+)\/inventory\/movements$/);
  if (movementMatch && request.method === 'POST') {
    const offerId = decodeURIComponent(movementMatch[1]!);
    const offer = await env.DB.prepare('SELECT "storeId" FROM "CatalogOffer" WHERE "id"=?').bind(offerId).first<{ storeId: string }>();
    if (!offer) return json(request, { error: 'Oferta não encontrada.' }, 404);
    if (!(await canManageStore(env, actor, offer.storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    let input: JsonRecord; try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const types = new Set(['RECEIPT', 'SALE', 'RETURN', 'LOSS', 'TRANSFER_IN', 'TRANSFER_OUT', 'RESERVE', 'RELEASE_RESERVATION']);
    const movementType = typeof input.movementType === 'string' ? input.movementType : '';
    const amount = input.quantity;
    const locationKey = typeof input.locationKey === 'string' && input.locationKey.trim() ? input.locationKey.trim().slice(0, 120) : 'default';
    if (!types.has(movementType) || !Number.isInteger(amount) || Number(amount) <= 0) return json(request, { error: 'Tipo ou quantidade inválida.' }, 400);
    const current = await env.DB.prepare('SELECT "quantity","reservedQuantity" FROM "CatalogInventoryBalance" WHERE "offerId"=? AND "locationKey"=?').bind(offerId, locationKey).first<{ quantity: number; reservedQuantity: number }>();
    const before = Number(current?.quantity ?? 0);
    const reservedBefore = Number(current?.reservedQuantity ?? 0);
    let quantityAfter = before;
    let reservedAfter = reservedBefore;
    let quantityDelta = 0;
    if (['RECEIPT', 'RETURN', 'TRANSFER_IN'].includes(movementType)) quantityDelta = Number(amount);
    if (['SALE', 'LOSS', 'TRANSFER_OUT'].includes(movementType)) quantityDelta = -Number(amount);
    if (movementType === 'RESERVE') reservedAfter += Number(amount);
    if (movementType === 'RELEASE_RESERVATION') reservedAfter -= Number(amount);
    quantityAfter += quantityDelta;
    if (quantityAfter < 0 || reservedAfter < 0 || reservedAfter > quantityAfter) return json(request, { error: 'Movimentação excede o saldo disponível.' }, 409);
    await env.DB.batch([
      env.DB.prepare(
        `INSERT INTO "CatalogInventoryBalance" ("offerId","locationKey","quantity","reservedQuantity","updatedAt") VALUES (?,?,?,?,CURRENT_TIMESTAMP)
         ON CONFLICT ("offerId","locationKey") DO UPDATE SET "quantity"=excluded."quantity","reservedQuantity"=excluded."reservedQuantity","updatedAt"=CURRENT_TIMESTAMP`,
      ).bind(offerId, locationKey, quantityAfter, reservedAfter),
      env.DB.prepare(
        `INSERT INTO "CatalogInventoryMovement" ("id","offerId","locationKey","movementType","quantityDelta","quantityBefore","quantityAfter","reservedBefore","reservedAfter","reason","actorId","referenceType","referenceId") VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)`,
      ).bind(
        id('move'), offerId, locationKey, movementType, quantityDelta, before, quantityAfter, reservedBefore, reservedAfter,
        input.reason == null ? null : String(input.reason).slice(0, 240), actor.id,
        input.referenceType == null ? null : String(input.referenceType).slice(0, 60),
        input.referenceId == null ? null : String(input.referenceId).slice(0, 120),
      ),
    ]);
    return json(request, { offerId, locationKey, movementType, quantity: quantityAfter, reservedQuantity: reservedAfter }, 201);
  }
  if (movementMatch && request.method === 'GET') {
    const offerId = decodeURIComponent(movementMatch[1]!);
    const offer = await env.DB.prepare('SELECT "storeId" FROM "CatalogOffer" WHERE "id"=?').bind(offerId).first<{ storeId: string }>();
    if (!offer) return json(request, { error: 'Oferta não encontrada.' }, 404);
    if (!(await canManageStore(env, actor, offer.storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    const rows = await env.DB.prepare(
      `SELECT "id","locationKey","movementType","quantityDelta","quantityBefore","quantityAfter","reservedBefore","reservedAfter","reason","actorId","createdAt"
       FROM "CatalogInventoryMovement" WHERE "offerId"=? ORDER BY "createdAt" DESC LIMIT 200`,
    ).bind(offerId).all();
    return json(request, { items: rows.results });
  }

  const reservationMatch = path.match(/^\/catalog\/offers\/([^/]+)\/reservations$/);
  if (reservationMatch && request.method === 'POST') {
    const offerId = decodeURIComponent(reservationMatch[1]!);
    const offer = await env.DB.prepare(
      `SELECT "storeId" FROM "CatalogOffer" WHERE "id"=? AND "status"='ACTIVE'`,
    ).bind(offerId).first<{ storeId: string }>();
    if (!offer) return json(request, { error: 'Oferta indisponível.' }, 404);
    if (actor.role !== 'CLIENT') return json(request, { error: 'Somente clientes podem reservar estoque.' }, 403);
    let input: JsonRecord; try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const quantity = input.quantity;
    if (!Number.isInteger(quantity) || Number(quantity) <= 0 || Number(quantity) > 100) return json(request, { error: 'Quantidade inválida.' }, 400);
    const locationKey = typeof input.locationKey === 'string' && input.locationKey.trim() ? input.locationKey.trim().slice(0, 120) : 'default';
    const current = await env.DB.prepare(
      `SELECT "quantity","reservedQuantity" FROM "CatalogInventoryBalance" WHERE "offerId"=? AND "locationKey"=?`,
    ).bind(offerId, locationKey).first<{ quantity: number; reservedQuantity: number }>();
    const available = Number(current?.quantity ?? 0) - Number(current?.reservedQuantity ?? 0);
    if (available < Number(quantity)) return json(request, { error: 'Estoque insuficiente.', availableQuantity: Math.max(0, available) }, 409);
    const reservationId = id('reservation');
    const expiresAt = new Date(Date.now() + 15 * 60 * 1000).toISOString();
    await env.DB.batch([
      env.DB.prepare(`UPDATE "CatalogInventoryBalance" SET "reservedQuantity"="reservedQuantity"+?,"updatedAt"=CURRENT_TIMESTAMP WHERE "offerId"=? AND "locationKey"=?`).bind(quantity, offerId, locationKey),
      env.DB.prepare(`INSERT INTO "CatalogInventoryReservation" ("id","offerId","locationKey","userId","quantity","expiresAt") VALUES (?,?,?,?,?,?)`).bind(reservationId, offerId, locationKey, actor.id, quantity, expiresAt),
    ]);
    return json(request, { id: reservationId, offerId, quantity, status: 'ACTIVE', expiresAt }, 201);
  }

  const reservationActionMatch = path.match(/^\/catalog\/reservations\/([^/]+)\/(confirm|cancel)$/);
  if (reservationActionMatch && request.method === 'POST') {
    if (actor.role !== 'CLIENT') return json(request, { error: 'Somente clientes podem operar reservas.' }, 403);
    const reservationId = decodeURIComponent(reservationActionMatch[1]!);
    const action = reservationActionMatch[2]!;
    const reservation = await env.DB.prepare(
      `SELECT r."id",r."offerId",r."locationKey",r."userId",r."quantity",r."status",r."expiresAt",o."storeId"
       FROM "CatalogInventoryReservation" r JOIN "CatalogOffer" o ON o."id"=r."offerId" WHERE r."id"=?`,
    ).bind(reservationId).first<{ id: string; offerId: string; locationKey: string; userId: string; quantity: number; status: string; expiresAt: string; storeId: string }>();
    if (!reservation || reservation.userId !== actor.id) return json(request, { error: 'Reserva não encontrada.' }, 404);
    if (reservation.status !== 'ACTIVE') return json(request, { error: 'Reserva já foi encerrada.' }, 409);
    if (new Date(reservation.expiresAt).getTime() <= Date.now()) {
      await env.DB.prepare('UPDATE "CatalogInventoryReservation" SET "status"="EXPIRED","updatedAt"=CURRENT_TIMESTAMP WHERE "id"=?').bind(reservationId).run();
      return json(request, { error: 'Reserva expirada.' }, 409);
    }
    const current = await env.DB.prepare('SELECT "quantity","reservedQuantity" FROM "CatalogInventoryBalance" WHERE "offerId"=? AND "locationKey"=?').bind(reservation.offerId, reservation.locationKey).first<{ quantity: number; reservedQuantity: number }>();
    const quantityBefore = Number(current?.quantity ?? 0);
    const reservedBefore = Number(current?.reservedQuantity ?? 0);
    const confirmed = action === 'confirm';
    const quantityAfter = confirmed ? quantityBefore - reservation.quantity : quantityBefore;
    const reservedAfter = reservedBefore - reservation.quantity;
    if (quantityAfter < 0 || reservedAfter < 0) return json(request, { error: 'Saldo reservado inconsistente.' }, 409);
    const movementType = confirmed ? 'SALE' : 'RELEASE_RESERVATION';
    await env.DB.batch([
      env.DB.prepare(`UPDATE "CatalogInventoryBalance" SET "quantity"=?,"reservedQuantity"=?,"updatedAt"=CURRENT_TIMESTAMP WHERE "offerId"=? AND "locationKey"=?`).bind(quantityAfter, reservedAfter, reservation.offerId, reservation.locationKey),
      env.DB.prepare(`UPDATE "CatalogInventoryReservation" SET "status"=?,"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=?`).bind(confirmed ? 'CONFIRMED' : 'CANCELLED', reservationId),
      env.DB.prepare(`INSERT INTO "CatalogInventoryMovement" ("id","offerId","locationKey","movementType","quantityDelta","quantityBefore","quantityAfter","reservedBefore","reservedAfter","reason","actorId","referenceType","referenceId") VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)`).bind(
        id('move'), reservation.offerId, reservation.locationKey, movementType,
        confirmed ? -reservation.quantity : 0, quantityBefore, quantityAfter, reservedBefore, reservedAfter,
        confirmed ? 'Reserva confirmada no checkout' : 'Reserva cancelada pelo cliente', actor.id, 'RESERVATION', reservationId,
      ),
    ]);
    return json(request, { id: reservationId, status: confirmed ? 'CONFIRMED' : 'CANCELLED', quantity: reservation.quantity });
  }

  if (path === '/catalog/orders' && request.method === 'POST') {
    if (actor.role !== 'CLIENT') return json(request, { error: 'Somente clientes podem finalizar pedidos.' }, 403);
    const idempotencyKey = request.headers.get('Idempotency-Key')?.trim() ?? '';
    if (!/^[A-Za-z0-9._:-]{8,128}$/.test(idempotencyKey)) return json(request, { error: 'Idempotency-Key inválida.' }, 400);
    const previous = await env.DB.prepare('SELECT "id","status","totalCents","storeId" FROM "CatalogOrder" WHERE "userId"=? AND "idempotencyKey"=? LIMIT 1').bind(actor.id, idempotencyKey).first<{ id: string; status: string; totalCents: number; storeId: string }>();
    if (previous) return json(request, previous, 200);
    let input: JsonRecord; try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const reservationIds = Array.isArray(input.reservationIds) ? input.reservationIds.filter((value): value is string => typeof value === 'string') : [];
    const deliveryMethod = input.deliveryMethod == null ? 'DELIVERY' : String(input.deliveryMethod);
    const deliveryAddress = typeof input.deliveryAddress === 'string' ? input.deliveryAddress.trim() : '';
    if (deliveryMethod !== 'DELIVERY' || !deliveryAddress || deliveryAddress.length > 300) return json(request, { error: 'Informe um endereço válido para entrega.' }, 400);
    if (!reservationIds.length || reservationIds.length > 50 || new Set(reservationIds).size !== reservationIds.length) return json(request, { error: 'Informe as reservas do pedido.' }, 400);
    const placeholders = reservationIds.map(() => '?').join(',');
    const reservations = await env.DB.prepare(
      `SELECT r."id",r."offerId",r."locationKey",r."quantity",r."status",r."expiresAt",r."userId",o."storeId",o."priceCents",o."variantId",p."name" AS "productName",v."name" AS "variantName"
       FROM "CatalogInventoryReservation" r JOIN "CatalogOffer" o ON o."id"=r."offerId" JOIN "CatalogProduct" p ON p."id"=o."productId" LEFT JOIN "CatalogProductVariant" v ON v."id"=o."variantId"
       WHERE r."id" IN (${placeholders})`,
    ).bind(...reservationIds).all<{ id: string; offerId: string; locationKey: string; quantity: number; status: string; expiresAt: string; userId: string; storeId: string; priceCents: number; variantId: string | null; productName: string; variantName: string | null }>();
    if (reservations.results.length !== reservationIds.length || reservations.results.some((row) => row.userId !== actor.id || row.status !== 'ACTIVE' || new Date(row.expiresAt).getTime() <= Date.now())) return json(request, { error: 'Uma ou mais reservas expiraram ou não pertencem ao cliente.' }, 409);
    const stores = new Set(reservations.results.map((row) => row.storeId));
    if (stores.size !== 1) return json(request, { error: 'Um pedido deve conter itens da mesma loja.' }, 400);
    const totalCents = reservations.results.reduce((total, row) => total + row.priceCents * row.quantity, 0);
    const orderId = id('order');
    const statements = [env.DB.prepare(`INSERT INTO "CatalogOrder" ("id","storeId","userId","status","totalCents","notes","idempotencyKey","deliveryMethod","deliveryAddress","deliveryStatus","paymentStatus") VALUES (?,?,?,?,?,?,?,?,?,?,?)`).bind(orderId, reservations.results[0]!.storeId, actor.id, 'PENDING_PAYMENT', totalCents, input.notes == null ? null : String(input.notes).slice(0, 240), idempotencyKey, 'DELIVERY', deliveryAddress, 'PENDING_ASSIGNMENT', 'PENDING')];
    for (const row of reservations.results) {
      statements.push(env.DB.prepare(`INSERT INTO "CatalogOrderItem" ("id","orderId","offerId","variantId","productName","variantName","quantity","unitPriceCents") VALUES (?,?,?,?,?,?,?,?)`).bind(id('item'), orderId, row.offerId, row.variantId, row.productName, row.variantName, row.quantity, row.priceCents));
      statements.push(env.DB.prepare(`UPDATE "CatalogInventoryBalance" SET "quantity"="quantity"-?,"reservedQuantity"="reservedQuantity"-?,"updatedAt"=CURRENT_TIMESTAMP WHERE "offerId"=? AND "locationKey"=?`).bind(row.quantity, row.quantity, row.offerId, row.locationKey));
      statements.push(env.DB.prepare(`UPDATE "CatalogInventoryReservation" SET "status"='CONFIRMED',"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=? AND "status"='ACTIVE'`).bind(row.id));
      statements.push(env.DB.prepare(`INSERT INTO "CatalogInventoryMovement" ("id","offerId","locationKey","movementType","quantityDelta","quantityBefore","quantityAfter","reservedBefore","reservedAfter","reason","actorId","referenceType","referenceId") SELECT ?,?,?,'SALE',-?,"quantity","quantity"-?,"reservedQuantity","reservedQuantity"-?,'Pedido do catálogo',?,'CATALOG_ORDER',? FROM "CatalogInventoryBalance" WHERE "offerId"=? AND "locationKey"=?`).bind(id('move'), row.offerId, row.locationKey, row.quantity, row.quantity, row.quantity, actor.id, orderId, row.offerId, row.locationKey));
    }
    await env.DB.batch(statements);
    return json(request, { id: orderId, status: 'PENDING_PAYMENT', totalCents, storeId: reservations.results[0]!.storeId }, 201);
  }

  const orderMatch = path.match(/^\/catalog\/orders\/([^/]+)(?:\/(cancel|status))?$/);
  if (orderMatch && request.method === 'GET') {
    const orderId = decodeURIComponent(orderMatch[1]!);
    const order = await env.DB.prepare('SELECT * FROM "CatalogOrder" WHERE "id"=?').bind(orderId).first<{ userId: string; storeId: string }>();
    if (!order) return json(request, { error: 'Pedido não encontrado.' }, 404);
    if (actor.role === 'CLIENT' && order.userId !== actor.id) return json(request, { error: 'Acesso negado.' }, 403);
    if (!(await canManageStore(env, actor, order.storeId)) && actor.role !== 'CLIENT') return json(request, { error: 'Acesso negado.' }, 403);
    const items = await env.DB.prepare('SELECT * FROM "CatalogOrderItem" WHERE "orderId"=? ORDER BY "createdAt"').bind(orderId).all();
    return json(request, { order, items: items.results });
  }

  if (orderMatch && orderMatch[2] === 'cancel' && request.method === 'POST') {
    const orderId = decodeURIComponent(orderMatch[1]!);
    const order = await env.DB.prepare('SELECT "id","userId","storeId","status" FROM "CatalogOrder" WHERE "id"=?').bind(orderId).first<{ id: string; userId: string; storeId: string; status: string }>();
    if (!order) return json(request, { error: 'Pedido não encontrado.' }, 404);
    if (actor.role === 'CLIENT' && order.userId !== actor.id) return json(request, { error: 'Acesso negado.' }, 403);
    if (actor.role !== 'CLIENT' && !(await canManageStore(env, actor, order.storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    if (!['PENDING_PAYMENT', 'CONFIRMED', 'PROCESSING'].includes(order.status)) return json(request, { error: 'Pedido não pode mais ser cancelado.' }, 409);
    const items = await env.DB.prepare('SELECT "offerId","quantity" FROM "CatalogOrderItem" WHERE "orderId"=?').bind(orderId).all<{ offerId: string; quantity: number }>();
    const statements = [env.DB.prepare('UPDATE "CatalogOrder" SET "status"=\'CANCELLED\',"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=?').bind(orderId)];
    for (const item of items.results) {
      statements.push(env.DB.prepare(`UPDATE "CatalogInventoryBalance" SET "quantity"="quantity"+?,"updatedAt"=CURRENT_TIMESTAMP WHERE "offerId"=? AND "locationKey"='default'`).bind(item.quantity, item.offerId));
      statements.push(env.DB.prepare(`INSERT INTO "CatalogInventoryMovement" ("id","offerId","locationKey","movementType","quantityDelta","quantityBefore","quantityAfter","reservedBefore","reservedAfter","reason","actorId","referenceType","referenceId") SELECT ?,?,'default','RETURN',?,"quantity"-?,"quantity","reservedQuantity","reservedQuantity",'Cancelamento de pedido',?,'CATALOG_ORDER',? FROM "CatalogInventoryBalance" WHERE "offerId"=? AND "locationKey"='default'`).bind(id('move'), item.offerId, item.quantity, item.quantity, actor.id, orderId, item.offerId));
    }
    await env.DB.batch(statements);
    return json(request, { id: orderId, status: 'CANCELLED' });
  }

  if (orderMatch && orderMatch[2] === 'status' && request.method === 'PATCH') {
    const orderId = decodeURIComponent(orderMatch[1]!);
    const order = await env.DB.prepare('SELECT "storeId" FROM "CatalogOrder" WHERE "id"=?').bind(orderId).first<{ storeId: string }>();
    if (!order || !(await canManageStore(env, actor, order.storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    let input: JsonRecord; try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const status = typeof input.status === 'string' ? input.status : '';
    if (!['PENDING_PAYMENT', 'PAID', 'PROCESSING', 'READY', 'SHIPPED', 'DELIVERED', 'CANCELLED', 'REFUNDED'].includes(status)) return json(request, { error: 'Status inválido.' }, 400);
    await env.DB.prepare('UPDATE "CatalogOrder" SET "status"=?,"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=?').bind(status, orderId).run();
    return json(request, { id: orderId, status });
  }

  const paymentMatch = path.match(/^\/catalog\/orders\/([^/]+)\/payment$/);
  if (paymentMatch && request.method === 'POST') {
    const orderId = decodeURIComponent(paymentMatch[1]!);
    const order = await env.DB.prepare('SELECT "id","userId","storeId","status","totalCents" FROM "CatalogOrder" WHERE "id"=?').bind(orderId).first<{ id: string; userId: string; storeId: string; status: string; totalCents: number }>();
    if (!order) return json(request, { error: 'Pedido não encontrado.' }, 404);
    if (actor.role === 'CLIENT' && order.userId !== actor.id) return json(request, { error: 'Acesso negado.' }, 403);
    if (actor.role !== 'CLIENT' && !(await canManageStore(env, actor, order.storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    if (order.status !== 'PENDING_PAYMENT') return json(request, { error: 'Pedido não está aguardando pagamento.' }, 409);
    let input: JsonRecord; try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const method = typeof input.method === 'string' ? input.method : '';
    const provider = typeof input.provider === 'string' ? input.provider : 'MERCADOPAGO';
    const externalId = input.externalId == null ? null : String(input.externalId).slice(0, 160);
    if (!['PIX', 'CARD_ON_DELIVERY', 'CASH_ON_DELIVERY'].includes(method)) return json(request, { error: 'Use Pix antecipado, cartão na entrega ou dinheiro na entrega.' }, 400);
    if ((method === 'PIX' && provider !== 'MERCADOPAGO') || (method !== 'PIX' && provider !== 'MANUAL')) return json(request, { error: 'Provedor incompatível com o método de pagamento.' }, 400);
    const paymentId = id('payment');
    const confirmed = false;
    await env.DB.batch([
      env.DB.prepare(`INSERT INTO "CatalogOrderPayment" ("id","orderId","userId","provider","method","status","amountCents","externalId","providerPayload") VALUES (?,?,?,?,?,?,?,?,?)`).bind(paymentId, orderId, order.userId, provider, method, confirmed ? 'CONFIRMED' : 'PENDING', order.totalCents, externalId, input.providerPayload == null ? null : JSON.stringify(input.providerPayload)),
      ...(confirmed ? [env.DB.prepare(`UPDATE "CatalogOrder" SET "status"='PAID',"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=? AND "status"='PENDING_PAYMENT'`).bind(orderId)] : []),
    ]);
    return json(request, { id: paymentId, orderId, status: confirmed ? 'CONFIRMED' : 'PENDING', orderStatus: confirmed ? 'PAID' : 'PENDING_PAYMENT', amountCents: order.totalCents }, 201);
  }

  const deliveryPaymentMatch = path.match(/^\/catalog\/orders\/([^/]+)\/delivery-payment$/);
  if (deliveryPaymentMatch && request.method === 'POST') {
    const orderId = decodeURIComponent(deliveryPaymentMatch[1]!);
    const order = await env.DB.prepare('SELECT "id","storeId","userId","status","totalCents" FROM "CatalogOrder" WHERE "id"=?').bind(orderId).first<{ id: string; storeId: string; userId: string; status: string; totalCents: number }>();
    if (!order || !(await canManageStore(env, actor, order.storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    let input: JsonRecord; try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const method = typeof input.method === 'string' ? input.method : '';
    if (!['CARD_ON_DELIVERY', 'CASH_ON_DELIVERY'].includes(method)) return json(request, { error: 'Pagamento inválido para entrega.' }, 400);
    if (['CANCELLED', 'REFUNDED', 'DELIVERED'].includes(order.status)) return json(request, { error: 'Pedido não aceita pagamento.' }, 409);
    const paymentId = id('payment');
    await env.DB.batch([
      env.DB.prepare(`INSERT INTO "CatalogOrderPayment" ("id","orderId","userId","provider","method","status","amountCents","providerPayload") VALUES (?,?,?,?,?,?,?,?)`).bind(paymentId, orderId, order.userId, 'MANUAL', method, 'CONFIRMED', order.totalCents, input.providerPayload == null ? null : JSON.stringify(input.providerPayload)),
      env.DB.prepare(`UPDATE "CatalogOrder" SET "paymentStatus"='PAID',"status"='DELIVERED',"deliveryStatus"='DELIVERED',"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=?`).bind(orderId),
    ]);
    return json(request, { id: paymentId, orderId, paymentStatus: 'PAID', orderStatus: 'DELIVERED' }, 201);
  }

  const deliveryAssignMatch = path.match(/^\/catalog\/orders\/([^/]+)\/delivery$/);
  if (deliveryAssignMatch && request.method === 'POST') {
    const orderId = decodeURIComponent(deliveryAssignMatch[1]!);
    const order = await env.DB.prepare('SELECT "id","storeId","status" FROM "CatalogOrder" WHERE "id"=?').bind(orderId).first<{ id: string; storeId: string; status: string }>();
    if (!order || !(await canManageStore(env, actor, order.storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    let input: JsonRecord; try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const courierId = typeof input.courierId === 'string' ? input.courierId : '';
    if (!courierId) return json(request, { error: 'courierId é obrigatório.' }, 400);
    const courier = await env.DB.prepare(`SELECT c."userId" FROM "StoreDeliveryCourier" c WHERE c."userId"=? AND c."available"=1`).bind(courierId).first();
    if (!courier) return json(request, { error: 'Entregador indisponível.' }, 409);
    const assignmentId = id('delivery');
    const expiresAt = new Date(Date.now() + 10 * 60 * 1000).toISOString();
    await env.DB.prepare(`INSERT INTO "CatalogDeliveryAssignment" ("id","orderId","storeId","courierId","status","offerExpiresAt") VALUES (?,?,?,?,?,?)`).bind(assignmentId, orderId, order.storeId, courierId, 'OFFERED', expiresAt).run();
    await env.DB.prepare(`UPDATE "CatalogOrder" SET "deliveryStatus"='OFFERED',"deliveryDriverId"=?,"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=?`).bind(courierId, orderId).run();
    return json(request, { id: assignmentId, orderId, courierId, status: 'OFFERED', offerExpiresAt: expiresAt }, 201);
  }

  const assignmentActionMatch = path.match(/^\/catalog\/delivery\/assignments\/([^/]+)\/(accept|pickup)$/);
  if (assignmentActionMatch && request.method === 'POST') {
    const assignmentId = decodeURIComponent(assignmentActionMatch[1]!);
    const action = assignmentActionMatch[2]!;
    if (actor.role !== 'PROVIDER' && actor.role !== 'DELIVERY_DRIVER') return json(request, { error: 'Apenas entregadores podem operar a entrega.' }, 403);
    const assignment = await env.DB.prepare(`SELECT "id","orderId","courierId","status","offerExpiresAt" FROM "CatalogDeliveryAssignment" WHERE "id"=?`).bind(assignmentId).first<{ id: string; orderId: string; courierId: string; status: string; offerExpiresAt: string }>();
    if (!assignment || assignment.courierId !== actor.id) return json(request, { error: 'Entrega não encontrada.' }, 404);
    if (action === 'accept') {
      if (assignment.status !== 'OFFERED' || new Date(assignment.offerExpiresAt).getTime() <= Date.now()) return json(request, { error: 'Oferta expirada.' }, 409);
      const result = await env.DB.prepare(`UPDATE "CatalogDeliveryAssignment" SET "status"='ASSIGNED',"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=? AND "courierId"=? AND "status"='OFFERED' AND "offerExpiresAt">?`).bind(assignmentId, actor.id, new Date().toISOString()).run();
      if (!result.meta.changes) return json(request, { error: 'Oferta já aceita ou expirada.' }, 409);
      await env.DB.prepare(`UPDATE "CatalogOrder" SET "deliveryStatus"='ASSIGNED',"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=?`).bind(assignment.orderId).run();
      return json(request, { id: assignmentId, status: 'ASSIGNED' });
    }
    if (assignment.status !== 'ASSIGNED') return json(request, { error: 'Entrega ainda não foi aceita.' }, 409);
    await env.DB.batch([
      env.DB.prepare(`UPDATE "CatalogDeliveryAssignment" SET "status"='PICKED_UP',"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=? AND "courierId"=? AND "status"='ASSIGNED'`).bind(assignmentId, actor.id),
      env.DB.prepare(`UPDATE "CatalogOrder" SET "deliveryStatus"='OUT_FOR_DELIVERY',"status"='SHIPPED',"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=? AND "deliveryStatus"='ASSIGNED'`).bind(assignment.orderId),
    ]);
    return json(request, { id: assignmentId, status: 'PICKED_UP', orderStatus: 'SHIPPED' });
  }

  const deliveryCompleteMatch = path.match(/^\/catalog\/delivery\/assignments\/([^/]+)\/complete$/);
  if (deliveryCompleteMatch && request.method === 'POST') {
    if (actor.role !== 'PROVIDER' && actor.role !== 'DELIVERY_DRIVER') return json(request, { error: 'Apenas entregadores podem concluir a entrega.' }, 403);
    const assignmentId = decodeURIComponent(deliveryCompleteMatch[1]!);
    const assignment = await env.DB.prepare(
      `SELECT a."id",a."orderId",a."courierId",a."status",o."userId",o."status" AS "orderStatus",o."paymentStatus",o."totalCents",o."storeId"
       FROM "CatalogDeliveryAssignment" a JOIN "CatalogOrder" o ON o."id"=a."orderId" WHERE a."id"=?`,
    ).bind(assignmentId).first<{ id: string; orderId: string; courierId: string; status: string; userId: string; orderStatus: string; paymentStatus: string; totalCents: number; storeId: string }>();
    if (!assignment || assignment.courierId !== actor.id) return json(request, { error: 'Entrega não encontrada.' }, 404);
    if (assignment.status !== 'PICKED_UP' || assignment.orderStatus !== 'SHIPPED') return json(request, { error: 'Entrega ainda não está em rota.' }, 409);
    let input: JsonRecord; try { input = await readJson(request); } catch { return json(request, { error: 'JSON inválido.' }, 400); }
    const method = typeof input.paymentMethod === 'string' ? input.paymentMethod : '';
    if (!['PIX', 'CARD_ON_DELIVERY', 'CASH_ON_DELIVERY'].includes(method)) return json(request, { error: 'Forma de pagamento inválida.' }, 400);
    if (method === 'PIX' && assignment.paymentStatus !== 'PAID') return json(request, { error: 'O Pix ainda não foi confirmado.' }, 409);
    const paymentId = id('payment');
    const statements = [];
    if (method !== 'PIX') {
      statements.push(env.DB.prepare(`INSERT INTO "CatalogOrderPayment" ("id","orderId","userId","provider","method","status","amountCents","providerPayload") VALUES (?,?,?,?,?,?,?,?)`).bind(paymentId, assignment.orderId, assignment.userId, 'MANUAL', method, 'CONFIRMED', assignment.totalCents, input.providerPayload == null ? null : JSON.stringify(input.providerPayload)));
    }
    statements.push(env.DB.prepare(`UPDATE "CatalogDeliveryAssignment" SET "status"='DELIVERED',"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=? AND "courierId"=? AND "status"='PICKED_UP'`).bind(assignmentId, actor.id));
    statements.push(env.DB.prepare(`UPDATE "CatalogOrder" SET "status"='DELIVERED',"deliveryStatus"='DELIVERED',"paymentStatus"='PAID',"updatedAt"=CURRENT_TIMESTAMP WHERE "id"=? AND "status"='SHIPPED'`).bind(assignment.orderId));
    const results = await env.DB.batch(statements);
    if (!results[results.length - 2]?.meta.changes || !results[results.length - 1]?.meta.changes) return json(request, { error: 'A entrega já foi concluída.' }, 409);
    return json(request, { id: assignmentId, orderId: assignment.orderId, status: 'DELIVERED', paymentStatus: 'PAID' });
  }

  if (path === '/catalog/delivery/assignments' && request.method === 'GET') {
    if (actor.role !== 'PROVIDER' && actor.role !== 'DELIVERY_DRIVER') return json(request, { error: 'Acesso negado.' }, 403);
    const rows = await env.DB.prepare(
      `SELECT a."id",a."orderId",a."storeId",a."status",a."offerExpiresAt",a."createdAt",
              o."deliveryAddress",o."totalCents",o."paymentStatus",s."name" AS "storeName"
       FROM "CatalogDeliveryAssignment" a
       JOIN "CatalogOrder" o ON o."id"=a."orderId"
       JOIN "Store" s ON s."id"=a."storeId"
       WHERE a."courierId"=? AND a."status" IN ('OFFERED','ASSIGNED','PICKED_UP')
       ORDER BY a."createdAt" DESC LIMIT 100`,
    ).bind(actor.id).all();
    return json(request, { items: rows.results });
  }

  const deliveryTrackingMatch = path.match(/^\/catalog\/orders\/([^/]+)\/delivery$/);
  if (deliveryTrackingMatch && request.method === 'GET') {
    const orderId = decodeURIComponent(deliveryTrackingMatch[1]!);
    const row = await env.DB.prepare(
      `SELECT o."id",o."userId",o."storeId",o."status",o."deliveryAddress",o."deliveryStatus",o."paymentStatus",o."deliveryDriverId",
              a."id" AS "assignmentId",a."status" AS "assignmentStatus",a."courierId"
       FROM "CatalogOrder" o LEFT JOIN "CatalogDeliveryAssignment" a ON a."orderId"=o."id" AND a."status" NOT IN ('RELEASED','EXPIRED')
       WHERE o."id"=? LIMIT 1`,
    ).bind(orderId).first<{ userId: string; storeId: string; [key: string]: unknown }>();
    if (!row) return json(request, { error: 'Pedido não encontrado.' }, 404);
    const allowed = actor.role === 'CLIENT' && row.userId === actor.id;
    const managed = actor.role === 'ADMIN' || await canManageStore(env, actor, row.storeId);
    if (!allowed && !managed && row.courierId !== actor.id) return json(request, { error: 'Acesso negado.' }, 403);
    return json(request, { delivery: row });
  }

  if (path === '/catalog/offers' && request.method === 'GET') {
    const storeId = url.searchParams.get('storeId');
    if (!storeId) return json(request, { error: 'storeId é obrigatório.' }, 400);
    if (!(await canManageStore(env, actor, storeId))) return json(request, { error: 'Acesso negado.' }, 403);
    const rows = await env.DB.prepare(
      `SELECT o."id",o."productId",o."variantId",o."storeId",o."sku",o."priceCents",o."compareAtPriceCents",o."status",
              p."name" AS "productName", v."name" AS "variantName"
       FROM "CatalogOffer" o
       JOIN "CatalogProduct" p ON p."id"=o."productId"
       LEFT JOIN "CatalogProductVariant" v ON v."id"=o."variantId"
       WHERE o."storeId"=? ORDER BY o."updatedAt" DESC LIMIT 200`,
    ).bind(storeId).all();
    return json(request, { items: rows.results });
  }

  return json(request, { error: 'Rota de catálogo não encontrada.' }, 404);
}
