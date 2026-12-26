type ServiceEnv = { DB: D1Database; ASSETS_BUCKET?: R2Bucket };
type ServiceUser = { id: string; role: string };
type JsonResponse = (body: unknown, status?: number) => Response;
type ServiceNotification = {
  type: string;
  title: string;
  body: string;
  serviceId?: string;
  dedupeKey?: string;
  metadata?: Record<string, unknown>;
  extraData?: Record<string, string>;
};
type NotifyServiceUser = (
  userId: string,
  notification: ServiceNotification,
) => Promise<void>;

type ServiceRequestForQuote = {
  clientId: string;
  selectedProviderId: string | null;
  status: string;
  serviceOfferingId: string;
  propertyState: string;
  propertyCity: string;
  propertyDetailsJson: string | null;
};

type ServiceQuote = {
  id: string;
  providerId: string;
  status: string;
  laborCents: number;
  materialCents: number;
  platformFeeCents: number;
  totalCents: number;
};

interface ProviderCandidate {
  userId: string;
  name: string;
  profileJson: string | null;
  latitude: number;
  longitude: number;
  city?: string | null;
  serviceRadiusKm: number;
}

function response(json: JsonResponse, body: unknown, status = 200): Response {
  const result = json(body, status);
  result.headers.set('Cache-Control', 'private, no-store');
  return result;
}

function objectValue(value: unknown): Record<string, unknown> | null {
  return value !== null && typeof value === 'object' && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : null;
}

function distanceMeters(
  latA: number,
  lngA: number,
  latB: number,
  lngB: number,
): number {
  const radians = (deg: number) => (deg * Math.PI) / 180;
  const dLat = radians(latB - latA);
  const dLng = radians(lngB - lngA);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(radians(latA)) * Math.cos(radians(latB)) * Math.sin(dLng / 2) ** 2;
  return 6_371_000 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function serviceRadiusKm(profileJson: string | null): number | null {
  if (!profileJson) return null;
  let profile: unknown;
  try {
    profile = JSON.parse(profileJson);
  } catch {
    return null;
  }
  const radius = objectValue(profile)?.service_radius_km;
  return typeof radius === 'number' && Number.isFinite(radius) && radius > 0
    ? Math.min(radius, 150)
    : null;
}

async function readInput(request: Request): Promise<Record<string, unknown> | null> {
  return request.json().then(objectValue).catch(() => null);
}

function generateId(): string {
  return crypto.randomUUID();
}

function nowISO(): string {
  return new Date().toISOString();
}

async function getRegionalPrice(
  env: ServiceEnv,
  serviceOfferingId: string,
  state: string,
  city?: string,
): Promise<{ basePriceCents: number; multiplier: number } | null> {
  let query = `
    SELECT "basePriceCents", "multiplier"
    FROM "RegionalPrice"
    WHERE "serviceOfferingId" = ? AND "state" = ? AND "active" = 1
  `;
  const params: (string | number)[] = [serviceOfferingId, state];
  
  if (city) {
    query += ` AND (lower(trim("city")) = lower(trim(?)) OR "city" IS NULL)`;
    params.push(city);
    query += ` ORDER BY CASE WHEN "city" IS NULL THEN 1 ELSE 0 END LIMIT 1`;
  } else {
    query += ` AND "city" IS NULL LIMIT 1`;
  }
  
  const result = await env.DB.prepare(query).bind(...params).first<{ basePriceCents: number; multiplier: number }>();
  return result || null;
}

async function calculateQuote(
  env: ServiceEnv,
  providerId: string,
  serviceOfferingId: string,
  propertyState: string,
  propertyCity: string,
  propertyDetails: Record<string, unknown>,
): Promise<{
  laborCents: number;
  materialCents: number;
  platformFeeCents: number;
  totalCents: number;
  regionalMultiplier: number;
  materialBreakdown: Array<{ item: string; quantity: number; unitPrice: number; total: number }>;
} | null> {
  const regionalPrice = await getRegionalPrice(env, serviceOfferingId, propertyState, propertyCity);
  if (!regionalPrice) return null;
  
  const { basePriceCents, multiplier } = regionalPrice;
  const laborCents = Math.round(basePriceCents * multiplier);
  
  const materials = await env.DB.prepare(`
    SELECT "name", "unit", "basePriceCents", "defaultQuantity", "category"
    FROM "ServiceMaterialItem"
    WHERE "serviceOfferingId" = ? AND "active" = 1
  `).bind(serviceOfferingId).all<{ name: string; unit: string; basePriceCents: number; defaultQuantity: number; category: string | null }>();
  
  let materialCents = 0;
  const materialBreakdown: Array<{ item: string; quantity: number; unitPrice: number; total: number }> = [];
  
  for (const material of materials.results || []) {
    const quantity = (propertyDetails[material.name] as number) || material.defaultQuantity;
    const unitPrice = Math.round(material.basePriceCents * multiplier);
    const total = Math.round(unitPrice * quantity);
    materialCents += total;
    materialBreakdown.push({
      item: material.name,
      quantity,
      unitPrice,
      total,
    });
  }
  
  const platformFeeRate = 0.15; // 15% platform fee
  const platformFeeCents = Math.round((laborCents + materialCents) * platformFeeRate);
  const totalCents = laborCents + materialCents + platformFeeCents;
  
  return {
    laborCents,
    materialCents,
    platformFeeCents,
    totalCents,
    regionalMultiplier: multiplier,
    materialBreakdown,
  };
}

export async function handleServiceMarketplaceRequest(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  notifyUser?: NotifyServiceUser,
): Promise<Response | null> {
  const url = new URL(request.url);
  const routeMatch = url.pathname.match(
    /^\/api\/v1\/service-marketplace(\/.*)?$/,
  );
  if (!routeMatch) return null;
  const subPath = routeMatch[1] || '/';
  const method = request.method;

  if (method === 'POST' && subPath === '/pharmacy-prescriptions') {
    return createPharmacyPrescription(request, env, user, json);
  }
  if (method === 'GET' && subPath === '/pharmacy-prescriptions') {
    return listCustomerPharmacyPrescriptions(env, user, json);
  }
  const pharmacyRequestsMatch = subPath.match(
    /^\/provider\/stores\/([^/]+)\/pharmacy-prescriptions(?:\/([^/]+)\/(file|review))?$/,
  );
  if (pharmacyRequestsMatch) {
    const storeId = decodeRouteSegment(pharmacyRequestsMatch[1]!);
    const requestId = pharmacyRequestsMatch[2]
      ? decodeRouteSegment(pharmacyRequestsMatch[2])
      : null;
    if (!storeId || (pharmacyRequestsMatch[2] && !requestId)) {
      return response(json, { error: 'Identificador inválido.' }, 400);
    }
    const action = pharmacyRequestsMatch[3];
    if (method === 'GET' && requestId && action === 'file') {
      return getPharmacyPrescriptionFile(
        env,
        user,
        json,
        storeId,
        requestId,
      );
    }
    if (method === 'POST' && requestId && action === 'review') {
      return reviewPharmacyPrescription(
        request,
        env,
        user,
        json,
        storeId,
        requestId,
      );
    }
    if (method === 'GET' && !requestId && !action) {
      return listStorePharmacyPrescriptions(env, user, json, storeId);
    }
  }
  
  // CLIENT: Create service request
  if (method === 'POST' && subPath === '/requests') {
    return createServiceRequest(request, env, user, json, notifyUser);
  }
  
  // CLIENT: Get my requests
  if (method === 'GET' && subPath === '/requests') {
    return getMyRequests(request, env, user, json);
  }
  
  // CLIENT: Get request details
  if (method === 'GET' && subPath.startsWith('/requests/') && !subPath.includes('/quotes') && !subPath.includes('/milestones') && !subPath.includes('/chat')) {
    const requestId = subPath.split('/')[2];
    return getRequestDetails(request, env, user, json, requestId);
  }
  
  // CLIENT: Accept quote
  if (method === 'POST' && subPath.startsWith('/requests/') && subPath.endsWith('/accept-quote')) {
    const requestId = subPath.split('/')[2];
    return acceptQuote(request, env, user, json, requestId, notifyUser);
  }
  
  // CLIENT: Get quotes for request
  if (method === 'GET' && subPath.startsWith('/requests/') && subPath.endsWith('/quotes')) {
    const requestId = subPath.split('/')[2];
    return getQuotesForRequest(request, env, user, json, requestId);
  }
  
  // CLIENT: Create guarantee claim
  if (method === 'POST' && subPath.startsWith('/requests/') && subPath.endsWith('/guarantee')) {
    const requestId = subPath.split('/')[2];
    return createGuaranteeClaim(request, env, user, json, requestId);
  }
  
  // CLIENT/PROVIDER: Chat messages
  if (method === 'GET' && subPath.startsWith('/requests/') && subPath.endsWith('/chat')) {
    const requestId = subPath.split('/')[2];
    return getChatMessages(request, env, user, json, requestId);
  }
  if (method === 'POST' && subPath.startsWith('/requests/') && subPath.endsWith('/chat')) {
    const requestId = subPath.split('/')[2];
    return sendChatMessage(request, env, user, json, requestId, notifyUser);
  }

  // CLIENT/PROVIDER: upload media attached to a service request
  if (method === 'POST' && subPath.startsWith('/requests/') && subPath.endsWith('/media')) {
    const requestId = subPath.split('/')[2];
    return uploadRequestMedia(request, env, user, json, requestId);
  }
  
  // PROVIDER: Get available requests (for quoting)
  if (method === 'GET' && subPath === '/provider/requests') {
    return getProviderAvailableRequests(request, env, user, json);
  }
  
  // PROVIDER: Submit quote
  if (method === 'POST' && subPath.startsWith('/provider/requests/') && subPath.endsWith('/quote')) {
    const requestId = subPath.split('/')[3];
    return submitProviderQuote(request, env, user, json, requestId, notifyUser);
  }
  
  // PROVIDER: Get my quotes
  if (method === 'GET' && subPath === '/provider/quotes') {
    return getMyQuotes(request, env, user, json);
  }
  
  // PROVIDER: Get my services
  if (method === 'GET' && subPath === '/provider/services') {
    return getMyServices(request, env, user, json);
  }
  
  // PROVIDER: Create/update my service
  if (method === 'POST' && subPath === '/provider/services') {
    return upsertMyService(request, env, user, json);
  }
  
  // PROVIDER: Get my booking slots
  if (method === 'GET' && subPath === '/provider/booking-slots') {
    return getMyBookingSlots(request, env, user, json);
  }
  
  // PROVIDER: Create booking slots
  if (method === 'POST' && subPath === '/provider/booking-slots') {
    return createBookingSlots(request, env, user, json);
  }
  
  // PROVIDER: Get my onboarding status
  if (method === 'GET' && subPath === '/provider/onboarding') {
    return getMyOnboarding(request, env, user, json);
  }
  
  // PROVIDER: Submit onboarding step
  if (method === 'POST' && subPath === '/provider/onboarding/step') {
    return submitOnboardingStep(request, env, user, json);
  }
  
  // PROVIDER: Get my skill validations
  if (method === 'GET' && subPath === '/provider/skills') {
    return getMySkills(request, env, user, json);
  }
  
  // PROVIDER: Add skill validation
  if (method === 'POST' && subPath === '/provider/skills') {
    return addSkillValidation(request, env, user, json);
  }
  
  // PROVIDER: Get my payouts
  if (method === 'GET' && subPath === '/provider/payouts') {
    return getMyPayouts(request, env, user, json);
  }
  
  // PROVIDER: Add bank account
  if (method === 'POST' && subPath === '/provider/bank-account') {
    return addBankAccount(request, env, user, json);
  }
  
  // ADMIN: Get guarantee claims for review
  if (method === 'GET' && subPath === '/admin/guarantee-claims') {
    return getGuaranteeClaimsForReview(request, env, user, json);
  }
  
  // ADMIN: Review guarantee claim
  if (method === 'POST' && subPath.startsWith('/admin/guarantee-claims/') && subPath.endsWith('/review')) {
    const claimId = subPath.split('/')[3];
    return reviewGuaranteeClaim(request, env, user, json, claimId);
  }
  
  // PUBLIC: Get service offerings by profession
  if (method === 'GET' && subPath === '/offerings') {
    return getServiceOfferings(request, env, user, json);
  }
  
  // PUBLIC: Get regional price for offering
  if (method === 'GET' && subPath === '/price') {
    return getRegionalPricePublic(request, env, user, json);
  }
  
  // PUBLIC: Get professions
  if (method === 'GET' && subPath === '/professions') {
    return getProfessions(request, env, user, json);
  }

  // PUBLIC: Discover nearby professionals
  if (method === 'GET' && subPath === '/professionals') {
    return getNearbyProfessionals(request, env, user, json);
  }
  
  return null;
}

function decodeRouteSegment(value: string): string | null {
  try {
    const decoded = decodeURIComponent(value);
    return decoded.trim().length === 0 ? null : decoded;
  } catch {
    return null;
  }
}

const pharmacyPrescriptionMaxBytes = 10 * 1024 * 1024;
const pharmacyPrescriptionTypes = new Set([
  'application/pdf',
  'image/jpeg',
  'image/png',
  'image/webp',
]);

type PharmacyPrescriptionRow = {
  id: string;
  storeId: string;
  storeName?: string;
  contentType: string;
  sizeBytes: number;
  status: string;
  reviewNote: string | null;
  reviewedAt: string | null;
  createdAt: string;
};

async function readBoundedBody(
  request: Request,
  maxBytes: number,
): Promise<Uint8Array | null> {
  const reader = request.body?.getReader();
  if (!reader) return null;

  const chunks: Uint8Array[] = [];
  let totalBytes = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    if (!value) continue;
    totalBytes += value.byteLength;
    if (totalBytes > maxBytes) {
      await reader.cancel();
      return null;
    }
    chunks.push(value);
  }
  if (totalBytes === 0) return null;

  const bytes = new Uint8Array(totalBytes);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return bytes;
}

function hasPrescriptionFileSignature(
  contentType: string,
  bytes: Uint8Array,
): boolean {
  if (contentType === 'application/pdf') {
    return new TextDecoder().decode(bytes.subarray(0, 5)) === '%PDF-';
  }
  if (contentType === 'image/jpeg') {
    return bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
  }
  if (contentType === 'image/png') {
    return (
      bytes[0] === 0x89 &&
      bytes[1] === 0x50 &&
      bytes[2] === 0x4e &&
      bytes[3] === 0x47 &&
      bytes[4] === 0x0d &&
      bytes[5] === 0x0a &&
      bytes[6] === 0x1a &&
      bytes[7] === 0x0a
    );
  }
  if (contentType === 'image/webp') {
    return (
      new TextDecoder().decode(bytes.subarray(0, 4)) === 'RIFF' &&
      new TextDecoder().decode(bytes.subarray(8, 12)) === 'WEBP'
    );
  }
  return false;
}

async function isPharmacyStore(
  env: ServiceEnv,
  storeId: string,
): Promise<boolean> {
  const store = await env.DB.prepare(`
    SELECT "id" FROM "Store"
    WHERE "id"=? AND (
      lower("type") LIKE '%pharmac%' OR
      lower("type") LIKE '%drugstore%' OR
      lower("type") LIKE '%health%' OR
      lower("type") LIKE '%farmac%' OR
      lower("type") LIKE '%saúde%' OR
      lower("type") LIKE '%saude%' OR
      lower("type") LIKE '%drogaria%'
    )
    LIMIT 1
  `)
    .bind(storeId)
    .first<{ id: string }>();
  return store !== null;
}

async function isManagedPharmacyStore(
  env: ServiceEnv,
  storeId: string,
  user: ServiceUser,
): Promise<boolean> {
  if (
    !user.id ||
    (user.role !== 'PROVIDER' && user.role !== 'STORE_OWNER')
  ) {
    return false;
  }
  const store = await env.DB.prepare(`
    SELECT s."id" FROM "Store" s
    JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
    WHERE s."id"=? AND sa."userId"=? AND (
      lower(s."type") LIKE '%pharmac%' OR
      lower(s."type") LIKE '%drugstore%' OR
      lower(s."type") LIKE '%health%' OR
      lower(s."type") LIKE '%farmac%' OR
      lower(s."type") LIKE '%saúde%' OR
      lower(s."type") LIKE '%saude%' OR
      lower(s."type") LIKE '%drogaria%'
    )
    LIMIT 1
  `)
    .bind(storeId, user.id)
    .first<{ id: string }>();
  return store !== null;
}

async function createPharmacyPrescription(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'CLIENT' || !user.id) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  if (!env.ASSETS_BUCKET) {
    return response(json, { error: 'Armazenamento indisponível.' }, 503);
  }

  const storeId = new URL(request.url).searchParams.get('storeId')?.trim() ?? '';
  const contentType =
    request.headers.get('content-type')?.split(';')[0].trim().toLowerCase() ??
    '';
  const declaredLength = request.headers.get('content-length');
  if (
    !storeId ||
    !pharmacyPrescriptionTypes.has(contentType) ||
    (declaredLength !== null &&
      (!/^\d+$/.test(declaredLength) ||
        Number(declaredLength) <= 0 ||
        Number(declaredLength) > pharmacyPrescriptionMaxBytes))
  ) {
    return response(
      json,
      { error: 'Envie uma foto ou PDF válido de até 10 MB.' },
      400,
    );
  }
  if (!(await isPharmacyStore(env, storeId))) {
    return response(json, { error: 'Farmácia não encontrada.' }, 404);
  }

  const bytes = await readBoundedBody(request, pharmacyPrescriptionMaxBytes);
  if (
    !bytes ||
    !hasPrescriptionFileSignature(contentType, bytes)
  ) {
    return response(
      json,
      { error: 'O arquivo está vazio ou não corresponde ao formato informado.' },
      400,
    );
  }

  const id = generateId();
  const objectKey = `pharmacy-prescriptions/${id}`;
  const now = nowISO();
  await env.ASSETS_BUCKET.put(objectKey, bytes, {
    httpMetadata: {
      contentType,
      cacheControl: 'private, no-store',
    },
    customMetadata: { requestId: id, storeId, customerId: user.id },
  });
  try {
    await env.DB.prepare(`
      INSERT INTO "PharmacyPrescriptionRequest"
        ("id","storeId","customerId","objectKey","contentType","sizeBytes",
         "status","createdAt","updatedAt")
      VALUES (?,?,?,?,?,?,'PENDING',?,?)
    `)
      .bind(id, storeId, user.id, objectKey, contentType, bytes.byteLength, now, now)
      .run();
  } catch (error) {
    try {
      await env.ASSETS_BUCKET.delete(objectKey);
    } catch (cleanupError) {
      console.error(
        'Failed to remove orphaned prescription file from R2.',
        cleanupError,
      );
    }
    throw error;
  }

  return response(
    json,
    { id, storeId, contentType, sizeBytes: bytes.byteLength, status: 'PENDING', createdAt: now },
    201,
  );
}

async function listCustomerPharmacyPrescriptions(
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'CLIENT' || !user.id) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  const { results = [] } = await env.DB.prepare(`
    SELECT p."id",p."storeId",s."name" AS "storeName",p."contentType",
           p."sizeBytes",p."status",p."reviewNote",p."reviewedAt",p."createdAt"
    FROM "PharmacyPrescriptionRequest" p
    JOIN "Store" s ON s."id"=p."storeId"
    WHERE p."customerId"=?
    ORDER BY p."createdAt" DESC
    LIMIT 50
  `)
    .bind(user.id)
    .all<PharmacyPrescriptionRow>();
  return response(json, results);
}

async function listStorePharmacyPrescriptions(
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  storeId: string,
): Promise<Response> {
  if (!(await isManagedPharmacyStore(env, storeId, user))) {
    return response(json, { error: 'Farmácia não encontrada.' }, 404);
  }
  const { results = [] } = await env.DB.prepare(`
    SELECT "id","storeId","contentType","sizeBytes","status",
           "reviewNote","reviewedAt","fileDeletedAt","createdAt"
    FROM "PharmacyPrescriptionRequest"
    WHERE "storeId"=?
    ORDER BY CASE "status" WHEN 'PENDING' THEN 0 ELSE 1 END,"createdAt" DESC
    LIMIT 100
  `)
    .bind(storeId)
    .all<PharmacyPrescriptionRow>();
  return response(json, results);
}

async function getPharmacyPrescriptionFile(
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  storeId: string,
  requestId: string,
): Promise<Response> {
  if (!env.ASSETS_BUCKET) {
    return response(json, { error: 'Armazenamento indisponível.' }, 503);
  }
  if (!(await isManagedPharmacyStore(env, storeId, user))) {
    return response(json, { error: 'Arquivo não encontrado.' }, 404);
  }
  const record = await env.DB.prepare(`
    SELECT "objectKey","contentType","fileDeletedAt"
    FROM "PharmacyPrescriptionRequest"
    WHERE "id"=? AND "storeId"=?
    LIMIT 1
  `)
    .bind(requestId, storeId)
    .first<{
      objectKey: string;
      contentType: string;
      fileDeletedAt: string | null;
    }>();
  if (!record) {
    return response(json, { error: 'Arquivo não encontrado.' }, 404);
  }
  if (record.fileDeletedAt) {
    return response(json, { error: 'Arquivo excluído após a revisão.' }, 410);
  }
  const object = await env.ASSETS_BUCKET.get(record.objectKey);
  if (!object) {
    return response(json, { error: 'Arquivo não encontrado.' }, 404);
  }
  const extension =
    record.contentType === 'application/pdf'
      ? 'pdf'
      : record.contentType === 'image/png'
        ? 'png'
        : record.contentType === 'image/webp'
          ? 'webp'
          : 'jpg';
  return new Response(object.body, {
    headers: {
      'Cache-Control': 'private, no-store',
      'Content-Disposition': `inline; filename="receita.${extension}"`,
      'Content-Type': record.contentType,
      'X-Content-Type-Options': 'nosniff',
    },
  });
}

async function reviewPharmacyPrescription(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  storeId: string,
  requestId: string,
): Promise<Response> {
  if (!env.ASSETS_BUCKET) {
    return response(json, { error: 'Armazenamento indisponível.' }, 503);
  }
  if (!(await isManagedPharmacyStore(env, storeId, user))) {
    return response(json, { error: 'Solicitação não encontrada.' }, 404);
  }
  const input = await readInput(request);
  const reviewNote = input?.note;
  if (
    !input ||
    (reviewNote !== undefined &&
      (typeof reviewNote !== 'string' || reviewNote.trim().length > 1000))
  ) {
    return response(json, { error: 'Confira a observação da farmácia.' }, 400);
  }
  const existing = await env.DB.prepare(`
    SELECT "id","objectKey","fileDeletedAt"
    FROM "PharmacyPrescriptionRequest"
    WHERE "id"=? AND "storeId"=?
    LIMIT 1
  `)
    .bind(requestId, storeId)
    .first<{
      id: string;
      objectKey: string;
      fileDeletedAt: string | null;
    }>();
  if (!existing) {
    return response(json, { error: 'Solicitação não encontrada.' }, 404);
  }
  const reviewedAt = nowISO();
  await env.DB.prepare(`
    UPDATE "PharmacyPrescriptionRequest"
    SET "status"='REVIEWED',"reviewNote"=?,"reviewedAt"=?,"updatedAt"=?
    WHERE "id"=? AND "storeId"=?
  `)
    .bind(
      typeof reviewNote === 'string' && reviewNote.trim()
        ? reviewNote.trim()
        : null,
      reviewedAt,
      reviewedAt,
      requestId,
      storeId,
    )
    .run();
  if (!existing.fileDeletedAt) {
    try {
      await env.ASSETS_BUCKET.delete(existing.objectKey);
    } catch (error) {
      console.error('Failed to delete reviewed prescription file from R2.', error);
      return response(
        json,
        {
          error:
            'Receita revisada, mas não foi possível excluir o arquivo. Atualize para tentar novamente.',
        },
        503,
      );
    }
    await env.DB.prepare(`
      UPDATE "PharmacyPrescriptionRequest"
      SET "fileDeletedAt"=?,"updatedAt"=?
      WHERE "id"=? AND "storeId"=?
    `)
      .bind(reviewedAt, reviewedAt, requestId, storeId)
      .run();
  }
  return response(json, { id: requestId, status: 'REVIEWED', reviewedAt });
}

async function uploadRequestMedia(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  requestId: string,
): Promise<Response> {
  if (!env.ASSETS_BUCKET) return response(json, { error: 'Armazenamento indisponível.' }, 503);
  const serviceRequest = await env.DB.prepare(
    'SELECT "clientId", "selectedProviderId" FROM "ServiceRequest" WHERE "id"=?',
  ).bind(requestId).first<{ clientId: string; selectedProviderId: string | null }>();
  const storeRequest = serviceRequest
    ? null
    : await env.DB.prepare(
        'SELECT "customerId" as "clientId", "assignedStoreId" as "selectedProviderId" FROM "StoreServiceRequest" WHERE "id"=?',
      ).bind(requestId).first<{ clientId: string; selectedProviderId: string | null }>();
  const owner = serviceRequest || storeRequest;
  if (!owner) return response(json, { error: 'Pedido não encontrado.' }, 404);
  if (owner.clientId !== user.id && owner.selectedProviderId !== user.id) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  const contentType = request.headers.get('content-type')?.split(';')[0].toLowerCase() || '';
  const mediaType = contentType.startsWith('image/')
    ? 'IMAGE'
    : contentType.startsWith('video/')
    ? 'VIDEO'
    : contentType.startsWith('audio/')
    ? 'AUDIO'
    : null;
  const maxBytes = mediaType === 'VIDEO' ? 50 * 1024 * 1024 : 10 * 1024 * 1024;
  const declaredSize = Number(request.headers.get('content-length') || 0);
  if (!mediaType || !Number.isFinite(declaredSize) || declaredSize <= 0 || declaredSize > maxBytes) {
    return response(json, { error: 'Mídia inválida ou acima do limite permitido.' }, 400);
  }
  const id = crypto.randomUUID();
  const objectKey = `service-requests/${requestId}/${user.id}/${id}`;
  const body = await request.arrayBuffer();
  if (body.byteLength <= 0 || body.byteLength > maxBytes) {
    return response(json, { error: 'Arquivo ausente ou acima do limite permitido.' }, 400);
  }
  await env.ASSETS_BUCKET.put(objectKey, body, {
    httpMetadata: { contentType, cacheControl: 'private, max-age=300' },
    customMetadata: { requestId, uploaderId: user.id, mediaType },
  });
  try {
    const mediaTable = serviceRequest ? 'ServiceRequestMedia' : 'StoreServiceRequestMedia';
    await env.DB.prepare(`
      INSERT INTO "${mediaTable}"
        ("id","requestId","uploaderId","mediaType","contentType","objectKey","sizeBytes")
      VALUES (?,?,?,?,?,?,?)
  `).bind(id, requestId, user.id, mediaType, contentType, objectKey, body.byteLength).run();
  } catch (error) {
    await env.ASSETS_BUCKET.delete(objectKey);
    throw error;
  }
  return response(json, { id, requestId, mediaType, contentType, sizeBytes: body.byteLength }, 201);
}

async function getNearbyProfessionals(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  const url = new URL(request.url);
  const latitude = Number(url.searchParams.get('lat'));
  const longitude = Number(url.searchParams.get('lng'));
  const professionCode = url.searchParams.get('professionCode')?.trim() || null;
  const radiusKm = Math.min(Math.max(Number(url.searchParams.get('radiusKm') || '50'), 1), 150);
  const limit = Math.min(Math.max(Number(url.searchParams.get('limit') || '30'), 1), 50);

  if (!Number.isFinite(latitude) || latitude < -90 || latitude > 90 ||
      !Number.isFinite(longitude) || longitude < -180 || longitude > 180) {
    return response(json, { error: 'Localização inválida.' }, 400);
  }

  const filters = [
    'ps."active" = 1',
    'u."role" = \'PROVIDER\'',
    'u."active" = 1',
    'pr."active" = 1',
    'pl."lat" IS NOT NULL',
    'pl."lng" IS NOT NULL',
  ];
  const params: (string | number)[] = [];
  if (professionCode) {
    filters.push('(lower(ps."category") = lower(?) OR lower(ps."title") LIKE lower(?))');
    params.push(professionCode, `%${professionCode}%`);
  }
  const result = await env.DB.prepare(`
    SELECT DISTINCT u."id" as "id",
      COALESCE(NULLIF(pr."displayName",''),u."name") AS "name", u."avatarUrl",
      pr."bio", pr."ratingAvg", pr."ratingCount",
      pl."lat" as "latitude", pl."lng" as "longitude",
      ps."title" as "professionName", ps."category" as "professionCode",
      pr."serviceAreaRadiusKm"
    FROM "ProviderService" ps
    JOIN "Provider" pr ON pr."id" = ps."providerId"
    JOIN "User" u ON u."id" = pr."userId"
    JOIN "ProviderLocation" pl ON pl."providerId" = pr."id"
    WHERE ${filters.join(' AND ')}
    LIMIT 250
  `).bind(...params).all<Record<string, unknown>>();

  const professionals = (result.results || []).map((item) => {
    const itemLat = Number(item.latitude);
    const itemLng = Number(item.longitude);
    const distanceKm = distanceMeters(latitude, longitude, itemLat, itemLng) / 1000;
    let profile: Record<string, unknown> = {};
    if (typeof item.profileJson === 'string') {
      try { profile = objectValue(JSON.parse(item.profileJson)) || {}; } catch { /* ignore malformed profile */ }
    }
    return {
      id: item.id,
      name: item.name,
      professionName: item.professionName,
      professionCode: item.professionCode,
      distanceKm: Math.round(distanceKm * 10) / 10,
      verificationStatus: String(item.id).startsWith('fake-service-')
        ? 'VERIFIED'
        : 'PENDING',
      avatarUrl: item.avatarUrl ?? null,
      bio: item.bio ?? null,
      ratingAvg: Number(item.ratingAvg || 0),
      ratingCount: Number(item.ratingCount || 0),
      serviceRadiusKm: Number(item.serviceAreaRadiusKm || 20),
    };
  }).filter((item) => item.distanceKm <= radiusKm)
    .sort((a, b) => a.distanceKm - b.distanceKm)
    .slice(0, limit);

  return response(json, { professionals, hasMore: professionals.length === limit });
}

async function createServiceRequest(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  notifyUser?: NotifyServiceUser,
): Promise<Response> {
  if (user.role !== 'CLIENT' && user.role !== 'USER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const input = await readInput(request);
  const serviceOfferingId = typeof input?.serviceOfferingId === 'string' ? input.serviceOfferingId.trim() : '';
  const propertyAddress = typeof input?.propertyAddress === 'string' ? input.propertyAddress.trim() : '';
  const propertyLatitude = typeof input?.propertyLatitude === 'number' ? input.propertyLatitude : Number.NaN;
  const propertyLongitude = typeof input?.propertyLongitude === 'number' ? input.propertyLongitude : Number.NaN;
  const propertyCity = typeof input?.propertyCity === 'string' ? input.propertyCity.trim() : '';
  const propertyState = typeof input?.propertyState === 'string' ? input.propertyState.trim().toUpperCase() : 'MA';
  const propertyNeighborhood = typeof input?.propertyNeighborhood === 'string' ? input.propertyNeighborhood.trim() : '';
  const propertyDetails = objectValue(input?.propertyDetails) || {};
  const requestType = typeof input?.requestType === 'string' ? input.requestType : 'SCHEDULED';
  const preferredDate = typeof input?.preferredDate === 'string' ? input.preferredDate : null;
  const preferredTimeSlot = typeof input?.preferredTimeSlot === 'string' ? input.preferredTimeSlot : null;
  const description = typeof input?.description === 'string' ? input.description.trim() : '';
  
  if (
    !serviceOfferingId ||
    propertyAddress.length < 5 ||
    propertyAddress.length > 240 ||
    !Number.isFinite(propertyLatitude) ||
    propertyLatitude < -90 ||
    propertyLatitude > 90 ||
    !Number.isFinite(propertyLongitude) ||
    propertyLongitude < -180 ||
    propertyLongitude > 180 ||
    propertyCity.length < 2 ||
    propertyCity.length > 120 ||
    !['SCHEDULED', 'EMERGENCY', 'FLEXIBLE'].includes(requestType) ||
    description.length < 10 ||
    description.length > 2000
  ) {
    return response(json, { error: 'Confira os dados da solicitação.' }, 400);
  }
  
  const offering = await env.DB.prepare(`
    SELECT o."id", o."professionCode", p."title" as professionName
    FROM "ServiceOffering" o
    JOIN "ServiceProfession" p ON p."cboCode" = o."professionCode"
    WHERE o."id" = ? AND o."active" = 1
  `).bind(serviceOfferingId).first<{ id: string; professionCode: string; professionName: string }>();
  
  if (!offering) {
    return response(json, { error: 'Serviço não encontrado.' }, 404);
  }
  
  const id = generateId();
  const now = nowISO();
  
  await env.DB.prepare(`
    INSERT INTO "ServiceRequest"
      ("id","clientId","serviceOfferingId","professionCode","propertyAddress",
       "propertyLatitude","propertyLongitude","propertyCity","propertyState",
       "propertyNeighborhood","propertyDetailsJson","requestType",
       "preferredDate","preferredTimeSlot","description","status","createdAt","updatedAt")
    VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,'OPEN',?,?)
  `).bind(
    id,
    user.id,
    serviceOfferingId,
    offering.professionCode,
    propertyAddress,
    propertyLatitude,
    propertyLongitude,
    propertyCity,
    propertyState,
    propertyNeighborhood || null,
    JSON.stringify(propertyDetails),
    requestType,
    preferredDate,
    preferredTimeSlot,
    description,
    now,
    now,
  ).run();
  
  // Find nearby providers who offer this service
  const candidates = await findNearbyProviders(env, {
    serviceOfferingId,
    latitude: propertyLatitude,
    longitude: propertyLongitude,
    city: propertyCity,
    state: propertyState,
    requestType,
  });
  
  // Notify providers
  for (const provider of candidates) {
    if (notifyUser) {
      await notifyUser(provider.userId, {
        type: 'SERVICE_REQUEST_NEW',
        title: 'Nova solicitação de serviço',
        body: `${offering.professionName}: ${description.substring(0, 50)}...`,
        serviceId: id,
        dedupeKey: `service_request_${id}_${provider.userId}`,
        metadata: { requestId: id, professionCode: offering.professionCode },
        extraData: { requestId: id },
      });
    }
  }
  
  return response(json, { 
    requestId: id, 
    status: 'OPEN',
    providersNotified: candidates.length,
  }, 201);
}

async function findNearbyProviders(
  env: ServiceEnv,
  params: {
    serviceOfferingId: string;
    latitude: number;
    longitude: number;
    city: string;
    state: string;
    requestType: string;
  },
): Promise<ProviderCandidate[]> {
  const capability = params.requestType === 'EMERGENCY' ? 'emergency' : 'quotes';
  
  const { results = [] } = await env.DB.prepare(`
    SELECT 
      u."id" as "userId",
      COALESCE(NULLIF(pr."displayName",''),u."name") AS "name",
      u."profileJson",
      p."lat" as "latitude",
      p."lng" as "longitude",
      p."city",
      ps."serviceRadiusKm"
    FROM "ProviderService" ps
    JOIN "User" u ON u."id" = ps."providerId"
    JOIN "Provider" pr ON pr."userId" = u."id"
    JOIN "ImportedPlace" p ON p."id" = u."placeId"
    WHERE ps."serviceOfferingId" = ? 
      AND ps."available" = 1
      AND u."role" = 'PROVIDER'
      AND pr."status" = 'active'
      AND p."active" = 1
      AND p."city" IS NOT NULL
      AND lower(trim(p."city")) = lower(trim(?))
      AND p."lat" IS NOT NULL
      AND p."lng" IS NOT NULL
    LIMIT 250
  `).bind(params.serviceOfferingId, params.city).all<ProviderCandidate>();
  
  return results
    .map(c => ({
      ...c,
      serviceRadiusKm: c.serviceRadiusKm || 50,
    }))
    .filter(c => {
      const radius = c.serviceRadiusKm;
      return distanceMeters(params.latitude, params.longitude, c.latitude, c.longitude) <= radius * 1000;
    })
    .sort((a, b) => 
      distanceMeters(params.latitude, params.longitude, a.latitude, a.longitude) -
      distanceMeters(params.latitude, params.longitude, b.latitude, b.longitude)
    )
    .slice(0, 50);
}

async function getMyRequests(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'CLIENT' && user.role !== 'USER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const url = new URL(request.url);
  const status = url.searchParams.get('status');
  const limit = Math.min(Number(url.searchParams.get('limit') || '20'), 50);
  const offset = Number(url.searchParams.get('offset') || '0');
  
  let query = `
    SELECT 
      r.*,
      o."title" as "serviceTitle",
      p."title" as "professionTitle",
      COALESCE(NULLIF(driver."displayName",''),u."name") as "providerName",
      q."totalCents" as "quotedTotal",
      q."status" as "quoteStatus"
    FROM "ServiceRequest" r
    JOIN "ServiceOffering" o ON o."id" = r."serviceOfferingId"
    JOIN "ServiceProfession" p ON p."cboCode" = r."professionCode"
    LEFT JOIN "User" u ON u."id" = r."selectedProviderId"
    LEFT JOIN "Provider" driver ON driver."userId" = u."id"
    LEFT JOIN "ServiceQuote" q ON q."id" = r."selectedQuoteId"
    WHERE r."clientId" = ?
  `;
  const params: (string | number)[] = [user.id];
  
  if (status) {
    query += ` AND r."status" = ?`;
    params.push(status);
  }
  
  query += ` ORDER BY r."createdAt" DESC LIMIT ? OFFSET ?`;
  params.push(limit, offset);
  
  const { results = [] } = await env.DB.prepare(query).bind(...params).all();
  return response(json, { requests: results });
}

async function getRequestDetails(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  requestId: string,
): Promise<Response> {
  const req = await env.DB.prepare(`
    SELECT 
      r.*,
      o."title" as "serviceTitle",
      p."title" as "professionTitle"
    FROM "ServiceRequest" r
    JOIN "ServiceOffering" o ON o."id" = r."serviceOfferingId"
    JOIN "ServiceProfession" p ON p."cboCode" = r."professionCode"
    WHERE r."id" = ?
  `).bind(requestId).first();
  
  if (!req) {
    return response(json, { error: 'Solicitação não encontrada.' }, 404);
  }
  
  // Check access: client or assigned provider
  if (req.clientId !== user.id && req.selectedProviderId !== user.id && user.role !== 'ADMIN') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  return response(json, { request: req });
}

async function getQuotesForRequest(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  requestId: string,
): Promise<Response> {
  const req = await env.DB.prepare(`SELECT "clientId" FROM "ServiceRequest" WHERE "id" = ?`).bind(requestId).first<{ clientId: string }>();
  
  if (!req || req.clientId !== user.id) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const { results = [] } = await env.DB.prepare(`
    SELECT 
      q.*,
      COALESCE(NULLIF(pr."displayName",''),u."name") as "providerName",
      u."avatarUrl" as "providerAvatar",
      ps."portfolioImagesJson",
      ps."description" as "providerServiceDescription"
    FROM "ServiceQuote" q
    JOIN "User" u ON u."id" = q."providerId"
    LEFT JOIN "Provider" pr ON pr."userId" = u."id"
    JOIN "ProviderService" ps ON ps."id" = q."providerServiceId"
    WHERE q."requestId" = ?
    ORDER BY q."totalCents" ASC
  `).bind(requestId).all();
  
  return response(json, { quotes: results });
}

async function acceptQuote(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  requestId: string,
  notifyUser?: NotifyServiceUser,
): Promise<Response> {
  if (user.role !== 'CLIENT' && user.role !== 'USER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const input = await readInput(request);
  const quoteId = typeof input?.quoteId === 'string' ? input.quoteId.trim() : '';
  
  if (!quoteId) {
    return response(json, { error: 'Informe o orçamento a aceitar.' }, 400);
  }
  
  const req = await env.DB.prepare(`SELECT * FROM "ServiceRequest" WHERE "id" = ?`).bind(requestId).first<ServiceRequestForQuote>();
  if (!req || req.clientId !== user.id) {
    return response(json, { error: 'Solicitação não encontrada.' }, 404);
  }
  
  if (req.status !== 'QUOTED' && req.status !== 'OPEN') {
    return response(json, { error: 'Solicitação não está aberta para aceite.' }, 400);
  }
  
  const quote = await env.DB.prepare(`SELECT * FROM "ServiceQuote" WHERE "id" = ? AND "requestId" = ?`).bind(quoteId, requestId).first<ServiceQuote>();
  if (!quote) {
    return response(json, { error: 'Orçamento não encontrado.' }, 404);
  }
  
  if (quote.status !== 'PENDING') {
    return response(json, { error: 'Orçamento não está mais disponível.' }, 400);
  }
  
  const now = nowISO();
  
  // Update quote status
  await env.DB.prepare(`UPDATE "ServiceQuote" SET "status" = 'ACCEPTED', "respondedAt" = ? WHERE "id" = ?`).bind(now, quoteId).run();
  
  // Decline other quotes
  await env.DB.prepare(`UPDATE "ServiceQuote" SET "status" = 'DECLINED', "respondedAt" = ? WHERE "requestId" = ? AND "id" != ?`).bind(now, requestId, quoteId).run();
  
  // Update request
  await env.DB.prepare(`
    UPDATE "ServiceRequest" 
    SET "status" = 'PROVIDER_SELECTED', 
        "selectedProviderId" = ?, 
        "selectedQuoteId" = ?, 
        "totalQuotedCents" = ?, 
        "platformFeeCents" = ?,
        "updatedAt" = ?
    WHERE "id" = ?
  `).bind(quote.providerId, quoteId, quote.totalCents, quote.platformFeeCents, now, requestId).run();
  
  // Create milestones
  await createMilestones(env, requestId, quoteId, quote);
  
  // Notify provider
  if (notifyUser) {
    await notifyUser(quote.providerId, {
      type: 'QUOTE_ACCEPTED',
      title: 'Orçamento aceito!',
      body: 'O cliente aceitou seu orçamento. Agende o serviço.',
      serviceId: requestId,
      dedupeKey: `quote_accepted_${quoteId}`,
      metadata: { requestId, quoteId },
      extraData: { requestId, quoteId },
    });
  }
  
  return response(json, { success: true, requestId, quoteId });
}

async function createMilestones(
  env: ServiceEnv,
  requestId: string,
  quoteId: string,
  quote: Pick<ServiceQuote, 'laborCents' | 'materialCents' | 'platformFeeCents' | 'totalCents'>,
): Promise<void> {
  const now = nowISO();
  const milestones = [
    {
      number: 1,
      title: 'Entrega de Materiais',
      description: 'Materiais entregues no local',
      amount: quote.materialCents,
      trigger: 'PROVIDER_COMPLETION' as const,
    },
    {
      number: 2,
      title: 'Início da Mão de Obra',
      description: 'Serviço iniciado',
      amount: Math.round(quote.laborCents * 0.5),
      trigger: 'PROVIDER_COMPLETION' as const,
    },
    {
      number: 3,
      title: 'Conclusão do Serviço',
      description: 'Serviço finalizado, aguardando aprovação',
      amount: Math.round(quote.laborCents * 0.5),
      trigger: 'CLIENT_APPROVAL' as const,
    },
    {
      number: 4,
      title: 'Garantia (60 dias)',
      description: 'Reserva de garantia',
      amount: Math.round(quote.totalCents * 0.1), // 10% holdback
      trigger: 'TIME_BASED' as const,
      scheduledRelease: new Date(Date.now() + 60 * 24 * 60 * 60 * 1000).toISOString(),
    },
  ];
  
  const statements = milestones.map(m => 
    env.DB.prepare(`
      INSERT INTO "ServiceMilestone"
        ("id","requestId","quoteId","milestoneNumber","title","description",
         "amountCents","status","releaseTrigger","scheduledReleaseAt","createdAt")
      VALUES (?,?,?,?,?,?,?,'PENDING',?,?,?)
    `).bind(
      generateId(),
      requestId,
      quoteId,
      m.number,
      m.title,
      m.description,
      m.amount,
      m.trigger,
      m.scheduledRelease || null,
      now,
    )
  );
  
  await env.DB.batch(statements);
}

async function createGuaranteeClaim(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  requestId: string,
): Promise<Response> {
  if (user.role !== 'CLIENT' && user.role !== 'USER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const req = await env.DB.prepare(`SELECT * FROM "ServiceRequest" WHERE "id" = ?`).bind(requestId).first<ServiceRequestForQuote>();
  if (!req || req.clientId !== user.id) {
    return response(json, { error: 'Solicitação não encontrada.' }, 404);
  }
  
  if (req.status !== 'COMPLETED' && req.status !== 'WARRANTY') {
    return response(json, { error: 'Garantia só disponível para serviços concluídos.' }, 400);
  }
  
  const input = await readInput(request);
  const claimType = typeof input?.claimType === 'string' ? input.claimType : '';
  const description = typeof input?.description === 'string' ? input.description.trim() : '';
  const evidenceUrls = Array.isArray(input?.evidenceUrls) ? input.evidenceUrls.filter((u: unknown) => typeof u === 'string') : [];
  
  const validTypes = ['DEFECTIVE_WORK', 'MATERIAL_DEFECT', 'INCOMPLETE_SERVICE', 'PROPERTY_DAMAGE', 'SAFETY_HAZARD'];
  if (!validTypes.includes(claimType) || description.length < 10) {
    return response(json, { error: 'Dados inválidos para a reclamação.' }, 400);
  }
  
  const id = generateId();
  const now = nowISO();
  
  await env.DB.prepare(`
    INSERT INTO "GuaranteeClaim"
      ("id","requestId","clientId","providerId","claimType","description",
       "evidenceUrlsJson","status","createdAt","updatedAt")
    VALUES (?,?,?,?,?,?,?,'OPEN',?,?)
  `).bind(
    id,
    requestId,
    user.id,
    req.selectedProviderId,
    claimType,
    description,
    JSON.stringify(evidenceUrls),
    now,
    now,
  ).run();
  
  // Update request status to WARRANTY
  await env.DB.prepare(`UPDATE "ServiceRequest" SET "status" = 'WARRANTY', "updatedAt" = ? WHERE "id" = ?`).bind(now, requestId).run();
  
  return response(json, { claimId: id }, 201);
}

async function getChatMessages(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  requestId: string,
): Promise<Response> {
  const req = await env.DB.prepare(`SELECT "clientId", "selectedProviderId" FROM "ServiceRequest" WHERE "id" = ?`).bind(requestId).first<Pick<ServiceRequestForQuote, 'clientId' | 'selectedProviderId'>>();
  if (!req || (req.clientId !== user.id && req.selectedProviderId !== user.id && user.role !== 'ADMIN')) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const url = new URL(request.url);
  const limit = Math.min(Number(url.searchParams.get('limit') || '50'), 100);
  const before = url.searchParams.get('before');
  
  let query = `SELECT m.*, u."name" as "senderName" FROM "ChatMessage" m JOIN "User" u ON u."id" = m."senderId" WHERE m."requestId" = ?`;
  const params: (string | number)[] = [requestId];
  
  if (before) {
    query += ` AND m."createdAt" < ?`;
    params.push(before);
  }
  
  query += ` ORDER BY m."createdAt" DESC LIMIT ?`;
  params.push(limit);
  
  const { results = [] } = await env.DB.prepare(query).bind(...params).all();
  return response(json, { messages: results.reverse() });
}

async function sendChatMessage(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  requestId: string,
  notifyUser?: NotifyServiceUser,
): Promise<Response> {
  const req = await env.DB.prepare(`SELECT "clientId", "selectedProviderId" FROM "ServiceRequest" WHERE "id" = ?`).bind(requestId).first<Pick<ServiceRequestForQuote, 'clientId' | 'selectedProviderId'>>();
  if (!req || (req.clientId !== user.id && req.selectedProviderId !== user.id)) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const input = await readInput(request);
  const message = typeof input?.message === 'string' ? input.message.trim() : '';
  const messageType = typeof input?.messageType === 'string' ? input.messageType : 'TEXT';
  
  if (message.length < 1 || message.length > 2000) {
    return response(json, { error: 'Mensagem inválida.' }, 400);
  }
  
  const id = generateId();
  const now = nowISO();
  
  await env.DB.prepare(`
    INSERT INTO "ChatMessage" ("id","requestId","senderId","message","messageType","createdAt")
    VALUES (?,?,?,?,?,?)
  `).bind(id, requestId, user.id, message, messageType, now).run();
  
  // Notify other party
  const otherPartyId = req.clientId === user.id ? req.selectedProviderId : req.clientId;
  if (otherPartyId && notifyUser) {
    await notifyUser(otherPartyId, {
      type: 'CHAT_MESSAGE',
      title: 'Nova mensagem',
      body: message.substring(0, 50),
      serviceId: requestId,
      dedupeKey: `chat_${id}`,
      metadata: { requestId, messageId: id },
      extraData: { requestId },
    });
  }
  
  return response(json, { messageId: id }, 201);
}

async function getProviderAvailableRequests(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'PROVIDER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  // Get provider's services
  const { results: services = [] } = await env.DB.prepare(`
    SELECT "serviceOfferingId" FROM "ProviderService" WHERE "providerId" = ? AND "available" = 1
  `).bind(user.id).all<{ serviceOfferingId: string }>();
  
  if (services.length === 0) {
    return response(json, { requests: [] });
  }
  
  const offeringIds = services.map(s => s.serviceOfferingId);
  const placeholders = offeringIds.map(() => '?').join(',');
  
  const { results = [] } = await env.DB.prepare(`
    SELECT 
      r.*,
      o."title" as "serviceTitle",
      p."title" as "professionTitle"
    FROM "ServiceRequest" r
    JOIN "ServiceOffering" o ON o."id" = r."serviceOfferingId"
    JOIN "ServiceProfession" p ON p."cboCode" = r."professionCode"
    WHERE r."serviceOfferingId" IN (${placeholders})
      AND r."status" IN ('OPEN', 'QUOTED')
      AND r."clientId" != ?
    ORDER BY r."createdAt" DESC
    LIMIT 50
  `).bind(...offeringIds, user.id).all();
  
  return response(json, { requests: results });
}

async function submitProviderQuote(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  requestId: string,
  notifyUser?: NotifyServiceUser,
): Promise<Response> {
  if (user.role !== 'PROVIDER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const req = await env.DB.prepare(`SELECT * FROM "ServiceRequest" WHERE "id" = ?`).bind(requestId).first<ServiceRequestForQuote>();
  if (!req || req.status !== 'OPEN' && req.status !== 'QUOTED') {
    return response(json, { error: 'Solicitação não está aberta para orçamentos.' }, 400);
  }
  
  // Check if provider offers this service
  const providerService = await env.DB.prepare(`
    SELECT * FROM "ProviderService" 
    WHERE "providerId" = ? AND "serviceOfferingId" = ? AND "available" = 1
  `).bind(user.id, req.serviceOfferingId).first();
  
  if (!providerService) {
    return response(json, { error: 'Você não oferece este serviço.' }, 403);
  }
  
  // Check if already quoted
  const existing = await env.DB.prepare(`SELECT "id" FROM "ServiceQuote" WHERE "requestId" = ? AND "providerId" = ?`).bind(requestId, user.id).first();
  if (existing) {
    return response(json, { error: 'Você já enviou um orçamento para esta solicitação.' }, 400);
  }
  
  const input = await readInput(request);
  const providerNote = typeof input?.providerNote === 'string' ? input.providerNote.trim() : '';
  const customLaborCents = typeof input?.laborCents === 'number' ? input.laborCents : null;
  
  // Calculate quote using regional pricing
  const propertyDetails = req.propertyDetailsJson ? JSON.parse(req.propertyDetailsJson) : {};
  const quoteCalc = await calculateQuote(
    env,
    user.id,
    req.serviceOfferingId,
    req.propertyState,
    req.propertyCity,
    propertyDetails,
  );
  
  if (!quoteCalc) {
    return response(json, { error: 'Preço regional não configurado para este serviço.' }, 400);
  }
  
  // Allow provider to adjust labor (within bounds)
  let laborCents = quoteCalc.laborCents;
  if (customLaborCents !== null) {
    const minLabor = Math.round(quoteCalc.laborCents * 0.7);
    const maxLabor = Math.round(quoteCalc.laborCents * 1.5);
    laborCents = Math.max(minLabor, Math.min(maxLabor, customLaborCents));
  }
  
  const totalCents = laborCents + quoteCalc.materialCents + quoteCalc.platformFeeCents;
  
  const id = generateId();
  const now = nowISO();
  const validUntil = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString(); // 7 days
  
  await env.DB.prepare(`
    INSERT INTO "ServiceQuote"
      ("id","requestId","providerId","providerServiceId",
       "laborCents","materialCents","platformFeeCents","totalCents",
       "regionalMultiplier","validUntil","status","providerNote",
       "materialBreakdownJson","createdAt")
    VALUES (?,?,?,?,?,?,?,?,?,?,'PENDING',?,?,?)
  `).bind(
    id,
    requestId,
    user.id,
    providerService.id,
    laborCents,
    quoteCalc.materialCents,
    quoteCalc.platformFeeCents,
    totalCents,
    quoteCalc.regionalMultiplier,
    validUntil,
    providerNote || null,
    JSON.stringify(quoteCalc.materialBreakdown),
    now,
  ).run();
  
  // Update request status
  await env.DB.prepare(`UPDATE "ServiceRequest" SET "status" = 'QUOTED', "updatedAt" = ? WHERE "id" = ?`).bind(now, requestId).run();
  
  // Notify client
  if (notifyUser) {
    await notifyUser(req.clientId, {
      type: 'QUOTE_RECEIVED',
      title: 'Novo orçamento recebido',
      body: `Orçamento de R$ ${(totalCents / 100).toFixed(2)}`,
      serviceId: requestId,
      dedupeKey: `quote_${id}`,
      metadata: { requestId, quoteId: id },
      extraData: { requestId },
    });
  }
  
  return response(json, { quoteId: id, totalCents }, 201);
}

async function getMyQuotes(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'PROVIDER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const url = new URL(request.url);
  const status = url.searchParams.get('status');
  const limit = Math.min(Number(url.searchParams.get('limit') || '20'), 50);
  
  let query = `
    SELECT q.*, r."description", r."propertyAddress", r."propertyCity", o."title" as "serviceTitle"
    FROM "ServiceQuote" q
    JOIN "ServiceRequest" r ON r."id" = q."requestId"
    JOIN "ServiceOffering" o ON o."id" = r."serviceOfferingId"
    WHERE q."providerId" = ?
  `;
  const params: (string | number)[] = [user.id];
  
  if (status) {
    query += ` AND q."status" = ?`;
    params.push(status);
  }
  
  query += ` ORDER BY q."createdAt" DESC LIMIT ?`;
  params.push(limit);
  
  const { results = [] } = await env.DB.prepare(query).bind(...params).all();
  return response(json, { quotes: results });
}

async function getMyServices(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'PROVIDER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const { results = [] } = await env.DB.prepare(`
    SELECT 
      ps.*,
      o."title" as "serviceTitle",
      o."searchText",
      p."title" as "professionTitle"
    FROM "ProviderService" ps
    JOIN "ServiceOffering" o ON o."id" = ps."serviceOfferingId"
    JOIN "ServiceProfession" p ON p."cboCode" = o."professionCode"
    WHERE ps."providerId" = ?
    ORDER BY ps."createdAt" DESC
  `).bind(user.id).all();
  
  return response(json, { services: results });
}

async function upsertMyService(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'PROVIDER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const input = await readInput(request);
  const serviceOfferingId = typeof input?.serviceOfferingId === 'string' ? input.serviceOfferingId.trim() : '';
  const customPriceCents = typeof input?.customPriceCents === 'number' ? input.customPriceCents : null;
  const available = typeof input?.available === 'number' ? input.available : 1;
  const serviceRadiusKm = typeof input?.serviceRadiusKm === 'number' ? input.serviceRadiusKm : 50;
  const portfolioImages = Array.isArray(input?.portfolioImages) ? input.portfolioImages.filter((u: unknown) => typeof u === 'string') : [];
  const description = typeof input?.description === 'string' ? input.description.trim() : '';
  
  if (!serviceOfferingId || serviceRadiusKm < 1 || serviceRadiusKm > 150) {
    return response(json, { error: 'Dados inválidos.' }, 400);
  }
  
  const offering = await env.DB.prepare(`SELECT "id" FROM "ServiceOffering" WHERE "id" = ? AND "active" = 1`).bind(serviceOfferingId).first();
  if (!offering) {
    return response(json, { error: 'Serviço não encontrado.' }, 404);
  }
  
  const now = nowISO();
  const id = generateId();
  
  await env.DB.prepare(`
    INSERT INTO "ProviderService" 
      ("id","providerId","serviceOfferingId","customPriceCents","available",
       "serviceRadiusKm","portfolioImagesJson","description","createdAt","updatedAt")
    VALUES (?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT("providerId","serviceOfferingId") DO UPDATE SET
      "customPriceCents" = excluded."customPriceCents",
      "available" = excluded."available",
      "serviceRadiusKm" = excluded."serviceRadiusKm",
      "portfolioImagesJson" = excluded."portfolioImagesJson",
      "description" = excluded."description",
      "updatedAt" = excluded."updatedAt"
  `).bind(
    id,
    user.id,
    serviceOfferingId,
    customPriceCents,
    available,
    serviceRadiusKm,
    JSON.stringify(portfolioImages),
    description || null,
    now,
    now,
  ).run();
  
  return response(json, { success: true });
}

async function getMyBookingSlots(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'PROVIDER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const url = new URL(request.url);
  const fromDate = url.searchParams.get('from');
  const toDate = url.searchParams.get('to');
  
  let query = `SELECT bs.*, o."title" as "serviceTitle" FROM "BookingSlot" bs JOIN "ProviderService" ps ON ps."id" = bs."providerServiceId" JOIN "ServiceOffering" o ON o."id" = ps."serviceOfferingId" WHERE bs."providerId" = ?`;
  const params: (string | number)[] = [user.id];
  
  if (fromDate) {
    query += ` AND bs."date" >= ?`;
    params.push(fromDate);
  }
  if (toDate) {
    query += ` AND bs."date" <= ?`;
    params.push(toDate);
  }
  
  query += ` ORDER BY bs."date", bs."startTime"`;
  
  const { results = [] } = await env.DB.prepare(query).bind(...params).all();
  return response(json, { slots: results });
}

async function createBookingSlots(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'PROVIDER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const input = await readInput(request);
  const providerServiceId = typeof input?.providerServiceId === 'string' ? input.providerServiceId.trim() : '';
  const slots = Array.isArray(input?.slots) ? input.slots : [];
  
  if (!providerServiceId || slots.length === 0) {
    return response(json, { error: 'Dados inválidos.' }, 400);
  }
  
  // Verify ownership
  const ps = await env.DB.prepare(`SELECT "id" FROM "ProviderService" WHERE "id" = ? AND "providerId" = ?`).bind(providerServiceId, user.id).first();
  if (!ps) {
    return response(json, { error: 'Serviço não encontrado.' }, 404);
  }
  
  const now = nowISO();
  const statements = slots.map((slot: Record<string, unknown>) => {
    const date = typeof slot.date === 'string' ? slot.date : '';
    const startTime = typeof slot.startTime === 'string' ? slot.startTime : '';
    const endTime = typeof slot.endTime === 'string' ? slot.endTime : '';
    const maxBookings = typeof slot.maxBookings === 'number' ? slot.maxBookings : 1;
    const isRecurring = typeof slot.isRecurring === 'number' ? slot.isRecurring : 0;
    const recurrenceRule = typeof slot.recurrenceRule === 'string' ? slot.recurrenceRule : null;
    
    if (!date || !startTime || !endTime) return null;
    
    return env.DB.prepare(`
      INSERT INTO "BookingSlot"
        ("id","providerId","providerServiceId","date","startTime","endTime",
         "timezone","isRecurring","recurrenceRule","maxBookings","status","createdAt","updatedAt")
      VALUES (?,?,?,?,?,?,?,?,?,?,'AVAILABLE',?,?)
      ON CONFLICT("providerServiceId","date","startTime","endTime") DO UPDATE SET
        "maxBookings" = excluded."maxBookings",
        "isRecurring" = excluded."isRecurring",
        "recurrenceRule" = excluded."recurrenceRule",
        "updatedAt" = excluded."updatedAt"
    `).bind(
      generateId(),
      user.id,
      providerServiceId,
      date,
      startTime,
      endTime,
      'America/Fortaleza',
      isRecurring,
      recurrenceRule,
      maxBookings,
      now,
      now,
    );
  }).filter((statement): statement is D1PreparedStatement => statement !== null);
  
  if (statements.length > 0) {
    await env.DB.batch(statements);
  }
  
  return response(json, { created: statements.length });
}

async function getMyOnboarding(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'PROVIDER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const onboarding = await env.DB.prepare(`SELECT * FROM "ProviderOnboarding" WHERE "providerId" = ?`).bind(user.id).first();
  
  if (!onboarding) {
    // Create initial onboarding record
    const id = generateId();
    const now = nowISO();
    await env.DB.prepare(`
      INSERT INTO "ProviderOnboarding" ("id","providerId","currentStep","status","createdAt","updatedAt")
      VALUES (?,?,1,'IN_PROGRESS',?,?)
    `).bind(id, user.id, now, now).run();
    
    return response(json, { onboarding: { id, providerId: user.id, currentStep: 1, status: 'IN_PROGRESS' } });
  }
  
  return response(json, { onboarding });
}

async function submitOnboardingStep(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'PROVIDER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const input = await readInput(request);
  const step = typeof input?.step === 'number' ? input.step : 0;
  const data = objectValue(input?.data) || {};
  
  if (step < 1 || step > 5) {
    return response(json, { error: 'Passo inválido.' }, 400);
  }
  
  const now = nowISO();
  const stepField = `step${step}IdentityJson`; // step1IdentityJson, step2BackgroundJson, etc.
  const stepFields = ['step1IdentityJson', 'step2BackgroundJson', 'step3TechnicalJson', 'step4BiometricJson', 'step5ContractJson'];
  
  await env.DB.prepare(`
    UPDATE "ProviderOnboarding" 
    SET "${stepFields[step - 1]}" = ?, "currentStep" = ?, "updatedAt" = ?
    WHERE "providerId" = ?
  `).bind(JSON.stringify({ ...data, submittedAt: now }), Math.min(step + 1, 5), now, user.id).run();
  
  return response(json, { success: true, nextStep: Math.min(step + 1, 5) });
}

async function getMySkills(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'PROVIDER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const { results = [] } = await env.DB.prepare(`
    SELECT 
      sv.*,
      o."title" as "serviceTitle"
    FROM "ProviderSkillValidation" sv
    JOIN "ServiceOffering" o ON o."id" = sv."serviceOfferingId"
    WHERE sv."providerId" = ?
    ORDER BY sv."createdAt" DESC
  `).bind(user.id).all();
  
  return response(json, { skills: results });
}

async function addSkillValidation(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'PROVIDER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const input = await readInput(request);
  const serviceOfferingId = typeof input?.serviceOfferingId === 'string' ? input.serviceOfferingId.trim() : '';
  const certificationType = typeof input?.certificationType === 'string' ? input.certificationType : '';
  const certificationNumber = typeof input?.certificationNumber === 'string' ? input.certificationNumber : '';
  const issuingBody = typeof input?.issuingBody === 'string' ? input.issuingBody : '';
  const issueDate = typeof input?.issueDate === 'string' ? input.issueDate : '';
  const expiryDate = typeof input?.expiryDate === 'string' ? input.expiryDate : '';
  const documentUrl = typeof input?.documentUrl === 'string' ? input.documentUrl : '';
  
  const validTypes = ['CREA', 'CAU', 'COREN', 'CRC', 'TRADE_LICENSE', 'MANUFACTURER', 'OTHER'];
  if (!serviceOfferingId || !validTypes.includes(certificationType)) {
    return response(json, { error: 'Dados inválidos.' }, 400);
  }
  
  const id = generateId();
  const now = nowISO();
  
  await env.DB.prepare(`
    INSERT INTO "ProviderSkillValidation"
      ("id","providerId","serviceOfferingId","certificationType",
       "certificationNumber","issuingBody","issueDate","expiryDate",
       "documentUrl","verified","createdAt","updatedAt")
    VALUES (?,?,?,?,?,?,?,?,?,0,?,?)
  `).bind(
    id,
    user.id,
    serviceOfferingId,
    certificationType,
    certificationNumber || null,
    issuingBody || null,
    issueDate || null,
    expiryDate || null,
    documentUrl || null,
    now,
    now,
  ).run();
  
  return response(json, { skillId: id }, 201);
}

async function getMyPayouts(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'PROVIDER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const url = new URL(request.url);
  const status = url.searchParams.get('status');
  const limit = Math.min(Number(url.searchParams.get('limit') || '20'), 50);
  
  let query = `
    SELECT p.*, r."propertyAddress", o."title" as "serviceTitle"
    FROM "ProviderPayout" p
    JOIN "ServiceRequest" r ON r."id" = p."requestId"
    JOIN "ServiceOffering" o ON o."id" = r."serviceOfferingId"
    WHERE p."providerId" = ?
  `;
  const params: (string | number)[] = [user.id];
  
  if (status) {
    query += ` AND p."status" = ?`;
    params.push(status);
  }
  
  query += ` ORDER BY p."createdAt" DESC LIMIT ?`;
  params.push(limit);
  
  const { results = [] } = await env.DB.prepare(query).bind(...params).all();
  return response(json, { payouts: results });
}

async function addBankAccount(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'PROVIDER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const input = await readInput(request);
  const bankCode = typeof input?.bankCode === 'string' ? input.bankCode.trim() : '';
  const bankName = typeof input?.bankName === 'string' ? input.bankName.trim() : '';
  const accountType = typeof input?.accountType === 'string' ? input.accountType : '';
  const accountNumber = typeof input?.accountNumber === 'string' ? input.accountNumber.trim() : '';
  const branchCode = typeof input?.branchCode === 'string' ? input.branchCode.trim() : '';
  const holderName = typeof input?.holderName === 'string' ? input.holderName.trim() : '';
  const holderDocument = typeof input?.holderDocument === 'string' ? input.holderDocument.trim() : '';
  const pixKey = typeof input?.pixKey === 'string' ? input.pixKey.trim() : '';
  
  if (!bankCode || !bankName || !['CHECKING', 'SAVINGS', 'PAYMENT'].includes(accountType) || !accountNumber || !branchCode || !holderName || !holderDocument) {
    return response(json, { error: 'Dados bancários incompletos.' }, 400);
  }
  
  const id = generateId();
  const now = nowISO();
  
  await env.DB.prepare(`
    INSERT INTO "ProviderBankAccount"
      ("id","providerId","bankCode","bankName","accountType",
       "accountNumber","branchCode","holderName","holderDocument","pixKey","createdAt","updatedAt")
    VALUES (?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT("providerId") DO UPDATE SET
      "bankCode" = excluded."bankCode",
      "bankName" = excluded."bankName",
      "accountType" = excluded."accountType",
      "accountNumber" = excluded."accountNumber",
      "branchCode" = excluded."branchCode",
      "holderName" = excluded."holderName",
      "holderDocument" = excluded."holderDocument",
      "pixKey" = excluded."pixKey",
      "updatedAt" = excluded."updatedAt"
  `).bind(
    id,
    user.id,
    bankCode,
    bankName,
    accountType,
    accountNumber, // Should be encrypted in production
    branchCode,
    holderName,
    holderDocument, // Should be encrypted in production
    pixKey || null,
    now,
    now,
  ).run();
  
  return response(json, { success: true }, 201);
}

async function getGuaranteeClaimsForReview(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'ADMIN') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const url = new URL(request.url);
  const status = url.searchParams.get('status') || 'OPEN';
  const limit = Math.min(Number(url.searchParams.get('limit') || '20'), 50);
  
  const { results = [] } = await env.DB.prepare(`
    SELECT 
      gc.*,
      r."propertyAddress",
      r."description" as "requestDescription",
      o."title" as "serviceTitle",
      u1."name" as "clientName",
      u2."name" as "providerName"
    FROM "GuaranteeClaim" gc
    JOIN "ServiceRequest" r ON r."id" = gc."requestId"
    JOIN "ServiceOffering" o ON o."id" = r."serviceOfferingId"
    JOIN "User" u1 ON u1."id" = gc."clientId"
    JOIN "User" u2 ON u2."id" = gc."providerId"
    WHERE gc."status" = ?
    ORDER BY gc."createdAt" DESC
    LIMIT ?
  `).bind(status, limit).all();
  
  return response(json, { claims: results });
}

async function reviewGuaranteeClaim(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
  claimId: string,
): Promise<Response> {
  if (user.role !== 'ADMIN') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  
  const input = await readInput(request);
  const status = typeof input?.status === 'string' ? input.status : '';
  const resolution = typeof input?.resolution === 'string' ? input.resolution : '';
  const refundAmountCents = typeof input?.refundAmountCents === 'number' ? input.refundAmountCents : 0;
  const reworkRequired = typeof input?.reworkRequired === 'number' ? input.reworkRequired : 0;
  const adminNotes = typeof input?.adminNotes === 'string' ? input.adminNotes : '';
  
  const validStatuses = ['UNDER_REVIEW', 'RESOLVED_CLIENT', 'RESOLVED_PROVIDER', 'ESCALATED', 'CLOSED'];
  if (!validStatuses.includes(status)) {
    return response(json, { error: 'Status inválido.' }, 400);
  }
  
  const now = nowISO();
  
  await env.DB.prepare(`
    UPDATE "GuaranteeClaim"
    SET "status" = ?, "resolution" = ?, "refundAmountCents" = ?,
        "reworkRequired" = ?, "adminNotes" = ?, "reviewedBy" = ?,
        "reviewedAt" = ?, "updatedAt" = ?
    WHERE "id" = ?
  `).bind(
    status,
    resolution || null,
    refundAmountCents,
    reworkRequired,
    adminNotes || null,
    user.id,
    now,
    now,
    claimId,
  ).run();
  
  return response(json, { success: true });
}

async function getServiceOfferings(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  const url = new URL(request.url);
  const professionCode = url.searchParams.get('professionCode');
  const activeOnly = url.searchParams.get('active') !== 'false';
  
  let query = `
    SELECT o.*, p."title" as "professionTitle", p."familyName"
    FROM "ServiceOffering" o
    JOIN "ServiceProfession" p ON p."cboCode" = o."professionCode"
    WHERE 1=1
  `;
  const params: (string | number)[] = [];
  
  if (professionCode) {
    query += ` AND o."professionCode" = ?`;
    params.push(professionCode);
  }
  if (activeOnly) {
    query += ` AND o."active" = 1 AND p."active" = 1`;
  }
  
  query += ` ORDER BY p."familyName", o."sortOrder", o."title"`;
  
  const { results = [] } = await env.DB.prepare(query).bind(...params).all();
  return response(json, { offerings: results });
}

async function getProfessions(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  const { results = [] } = await env.DB.prepare(`
    SELECT "cboCode", "title", "familyCode", "familyName"
    FROM "ServiceProfession"
    WHERE "active" = 1
    ORDER BY "familyName", "title"
  `).all();
  
  return response(json, { professions: results });
}

async function getRegionalPricePublic(
  request: Request,
  env: ServiceEnv,
  user: ServiceUser,
  json: JsonResponse,
): Promise<Response> {
  const url = new URL(request.url);
  const serviceOfferingId = url.searchParams.get('serviceOfferingId');
  const state = url.searchParams.get('state') || 'MA';
  const city = url.searchParams.get('city');
  
  if (!serviceOfferingId) {
    return response(json, { error: 'serviceOfferingId obrigatório.' }, 400);
  }
  
  const price = await getRegionalPrice(env, serviceOfferingId, state, city || undefined);
  
  if (!price) {
    return response(json, { error: 'Preço não encontrado.' }, 404);
  }
  
  return response(json, price);
}
