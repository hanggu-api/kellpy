import type { D1Database, D1Result } from '@cloudflare/workers-types';

type ServiceRequestEnvironment = { DB: D1Database };
type ServiceRequestUser = { id: string; role: string };
type JsonResponse = (body: unknown, status?: number) => Response;
type ServiceRequestNotification = {
  type: string;
  title: string;
  body: string;
  serviceId: string;
  dedupeKey: string;
  metadata: Record<string, unknown>;
  extraData: Record<string, string>;
};
type NotifyUser = (
  userId: string,
  notification: ServiceRequestNotification,
) => Promise<void>;
type ProviderCandidate = {
  storeId: string;
  placeId: string;
  name: string;
  profileJson: string | null;
  latitude: number;
  longitude: number;
  city?: string | null;
};

function response(
  json: JsonResponse,
  body: unknown,
  status = 200,
): Response {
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
  latitudeA: number,
  longitudeA: number,
  latitudeB: number,
  longitudeB: number,
): number {
  const radians = (degrees: number) => (degrees * Math.PI) / 180;
  const latitudeDelta = radians(latitudeB - latitudeA);
  const longitudeDelta = radians(longitudeB - longitudeA);
  const value =
    Math.sin(latitudeDelta / 2) ** 2 +
    Math.cos(radians(latitudeA)) *
      Math.cos(radians(latitudeB)) *
      Math.sin(longitudeDelta / 2) ** 2;
  return 6_371_000 * 2 * Math.atan2(Math.sqrt(value), Math.sqrt(1 - value));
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

function readInput(request: Request): Promise<Record<string, unknown> | null> {
  return request.json()
    .then(objectValue)
    .catch(() => null);
}

function decodePathPart(value: string): string | null {
  try {
    return decodeURIComponent(value);
  } catch {
    return null;
  }
}

async function notifySafely(
  notifyUser: NotifyUser | undefined,
  userId: string,
  notification: ServiceRequestNotification,
): Promise<void> {
  if (!notifyUser) return;
  try {
    await notifyUser(userId, notification);
  } catch (error) {
    console.error('Falha ao enviar notificação de solicitação de serviço.', {
      userId,
      serviceRequestId: notification.serviceId,
      error,
    });
  }
}

async function createCustomerRequest(
  request: Request,
  env: ServiceRequestEnvironment,
  user: ServiceRequestUser,
  json: JsonResponse,
  notifyUser?: NotifyUser,
): Promise<Response> {
  if (user.role !== 'CLIENT' || !user.id) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  const input = await readInput(request);
  const requestType = input?.requestType;
  const description =
    typeof input?.description === 'string' ? input.description.trim() : '';
  const serviceAddress =
    typeof input?.serviceAddress === 'string'
      ? input.serviceAddress.trim()
      : '';
  const latitude =
    typeof input?.latitude === 'number' ? input.latitude : Number.NaN;
  const longitude =
    typeof input?.longitude === 'number' ? input.longitude : Number.NaN;
  const categoryId =
    typeof input?.businessCategoryId === 'string'
      ? input.businessCategoryId.trim()
      : '';
  const professionCode =
    typeof input?.professionCode === 'string'
      ? input.professionCode.trim()
      : '';
  const serviceCity =
    typeof input?.serviceCity === 'string' ? input.serviceCity.trim() : '';
  const serviceNeighborhood =
    typeof input?.serviceNeighborhood === 'string'
      ? input.serviceNeighborhood.trim()
      : '';
  const storeId =
    typeof input?.storeId === 'string' ? input.storeId.trim() : '';
  const serviceId =
    typeof input?.serviceId === 'string' ? input.serviceId.trim() : '';
  const serviceOfferingId =
    typeof input?.serviceOfferingId === 'string'
      ? input.serviceOfferingId.trim()
      : '';
  if (
    (requestType !== 'QUOTE' && requestType !== 'EMERGENCY') ||
    description.length < 10 ||
    description.length > 2000 ||
    serviceAddress.length < 5 ||
    serviceAddress.length > 240 ||
    (professionCode !== '' && !/^\d{6}$/.test(professionCode)) ||
    serviceCity.length < 2 ||
    serviceCity.length > 120 ||
    serviceNeighborhood.length > 120 ||
    !Number.isFinite(latitude) ||
    latitude < -90 ||
    latitude > 90 ||
    !Number.isFinite(longitude) ||
    longitude < -180 ||
    longitude > 180 ||
    !categoryId ||
    categoryId.length > 120 ||
    serviceId.length > 120 ||
    serviceOfferingId.length > 120 ||
    (serviceId !== '' && storeId === '') ||
    (serviceOfferingId !== '' && professionCode === '') ||
    (requestType === 'QUOTE' && !storeId && !professionCode) ||
    (requestType === 'EMERGENCY' && serviceId !== '') ||
    (requestType === 'EMERGENCY' && storeId !== '') ||
    (professionCode !== '' && storeId !== '')
  ) {
    return response(json, { error: 'Confira os dados da solicitação.' }, 400);
  }

  const category = await env.DB.prepare(`
    SELECT "id" FROM "StoreBusinessCategory" WHERE "id"=? AND "active"=1
  `)
    .bind(categoryId)
    .first<{ id: string }>();
  if (!category) {
    return response(json, { error: 'Selecione um ramo de serviço válido.' }, 400);
  }

  let candidates: ProviderCandidate[] = [];
  if (professionCode) {
    const profession = await env.DB.prepare(`
      SELECT "cboCode" FROM "ServiceProfession"
      WHERE "cboCode"=? AND "active"=1
    `)
      .bind(professionCode)
      .first();
    if (!profession) {
      return response(json, { error: 'Selecione uma profissão válida.' }, 400);
    }
    if (serviceOfferingId) {
      const serviceOffering = await env.DB.prepare(`
        SELECT "id","professionCode" FROM "ServiceOffering"
        WHERE "id"=? AND "active"=1
      `)
        .bind(serviceOfferingId)
        .first<{ id: string; professionCode: string }>();
      if (!serviceOffering || serviceOffering.professionCode !== professionCode) {
        return response(
          json,
          { error: 'Selecione um serviço válido para esta profissão.' },
          400,
        );
      }
    }
    const { results = [] } = await env.DB.prepare(`
      SELECT s."id" AS "storeId",s."placeId",s."name",
             s."businessProfileJson" AS "profileJson",
             p."city" AS "city",0 AS "latitude",0 AS "longitude"
      FROM "StoreProfession" sp
      JOIN "Store" s ON s."id"=sp."storeId"
      JOIN "ImportedPlace" p ON p."id"=s."placeId"
      JOIN "StoreCapability" sc ON sc."storeId"=s."id"
      WHERE sp."cboCode"=? AND s."status"='active' AND p."active"=1
        AND sc."capabilityKey"=?
        AND lower(trim(p."city"))=lower(trim(?))
      ORDER BY s."name" COLLATE NOCASE
      LIMIT 250
    `)
      .bind(
        professionCode,
        requestType === 'EMERGENCY' ? 'emergency' : 'quotes',
        serviceCity,
      )
      .all<ProviderCandidate>();
    candidates = results.filter(
      (candidate) =>
        requestType !== 'EMERGENCY' ||
        objectValue(
          candidate.profileJson
            ? (() => {
                try {
                  return JSON.parse(candidate.profileJson);
                } catch {
                  return null;
                }
              })()
            : null,
        )?.emergency_available !== false,
    );
  } else if (requestType === 'QUOTE') {
    const store = await env.DB.prepare(`
      SELECT s."id" AS "storeId",s."placeId",s."name",
             s."businessProfileJson" AS "profileJson",
             p."lat" AS "latitude",p."lng" AS "longitude",p."city"
      FROM "Store" s
      JOIN "ImportedPlace" p ON p."id"=s."placeId"
      JOIN "StoreCapability" sc ON sc."storeId"=s."id"
      WHERE s."id"=? AND s."businessCategoryId"=?
        AND s."status"='active' AND p."active"=1
        AND p."lat" IS NOT NULL AND p."lng" IS NOT NULL
        AND sc."capabilityKey"='quotes'
    `)
      .bind(storeId, categoryId)
      .first<ProviderCandidate>();
    if (!store) {
      return response(
        json,
        { error: 'Este estabelecimento não está aceitando pedidos de orçamento.' },
        409,
      );
    }
    if (serviceId) {
      const service = await env.DB.prepare(`
        SELECT "id" FROM "StoreService"
        WHERE "id"=? AND "storeId"=? AND "active"=1
      `)
        .bind(serviceId, storeId)
        .first();
      if (!service) {
        return response(json, { error: 'O serviço selecionado não está disponível.' }, 404);
      }
    }
    if (store.city && store.city.toLocaleLowerCase() !== serviceCity.toLocaleLowerCase()) {
      return response(json, { error: 'O endereço precisa estar na cidade do prestador.' }, 400);
    }
    candidates = [store];
  } else {
    const { results = [] } = await env.DB.prepare(`
      SELECT s."id" AS "storeId",s."placeId",s."name",
             s."businessProfileJson" AS "profileJson",
             p."lat" AS "latitude",p."lng" AS "longitude",p."city"
      FROM "Store" s
      JOIN "ImportedPlace" p ON p."id"=s."placeId"
      JOIN "StoreCapability" sc ON sc."storeId"=s."id"
      WHERE s."businessCategoryId"=? AND s."status"='active'
        AND p."active"=1 AND p."lat" IS NOT NULL AND p."lng" IS NOT NULL
        AND sc."capabilityKey"='emergency'
        AND lower(trim(p."city"))=lower(trim(?))
    `)
      .bind(categoryId, serviceCity)
      .all<ProviderCandidate>();
    candidates = results
      .filter((store) => {
        const profile = objectValue(
          store.profileJson
            ? (() => {
                try {
                  return JSON.parse(store.profileJson);
                } catch {
                  return null;
                }
              })()
            : null,
        );
        if (profile?.emergency_available === false) return false;
        const radiusKm = serviceRadiusKm(store.profileJson);
        return (
          radiusKm !== null &&
          distanceMeters(
            latitude,
            longitude,
            Number(store.latitude),
            Number(store.longitude),
          ) <= radiusKm * 1000
        );
      })
      .sort(
        (a, b) =>
          distanceMeters(
            latitude,
            longitude,
            Number(a.latitude),
            Number(a.longitude),
          ) -
          distanceMeters(
            latitude,
            longitude,
            Number(b.latitude),
            Number(b.longitude),
          ),
      )
      .slice(0, 250);
  }

  if (candidates.length === 0) {
    return response(
      json,
      {
        error:
          'Não encontramos prestadores disponíveis dentro do raio de atendimento.',
      },
      404,
    );
  }

  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const statements = [
    env.DB.prepare(`
      INSERT INTO "StoreServiceRequest"
        ("id","customerId","businessCategoryId","requestType","storeId",
         "serviceId","description","serviceAddress","latitude","longitude",
         "professionCode","serviceOfferingId","serviceCity","serviceNeighborhood",
         "status","createdAt","updatedAt")
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,'OPEN',?,?)
    `).bind(
      id,
      user.id,
      categoryId,
      requestType,
      requestType === 'QUOTE' ? storeId : null,
      serviceId || null,
      description,
      serviceAddress,
      latitude,
      longitude,
      professionCode || null,
      serviceOfferingId || null,
      serviceCity,
      serviceNeighborhood || null,
      now,
      now,
    ),
    ...candidates.map((store) =>
      env.DB.prepare(`
        INSERT INTO "StoreServiceRequestOffer"
          ("requestId","storeId","status","createdAt")
        VALUES (?,?,'SENT',?)
      `).bind(id, store.storeId, now),
    ),
  ];
  await env.DB.batch(statements);

  for (const store of candidates) {
    const { results = [] } = await env.DB.prepare(`
      SELECT "userId" FROM "StoreAdmin" WHERE "storeId"=?
    `)
      .bind(store.placeId)
      .all<{ userId: string }>();
    for (const owner of results) {
      await notifySafely(notifyUser, owner.userId, {
        type: requestType === 'EMERGENCY'
          ? 'STORE_SERVICE_EMERGENCY'
          : 'STORE_SERVICE_QUOTE',
        title: requestType === 'EMERGENCY'
          ? 'Chamado urgente próximo'
          : 'Novo pedido de orçamento',
        body: `${description.slice(0, 140)} · ${serviceNeighborhood || serviceCity}`,
        serviceId: id,
        dedupeKey: `STORE_SERVICE_REQUEST:${id}:${store.storeId}`,
        metadata: { requestId: id, storeId: store.storeId, requestType },
        extraData: {
          type: 'STORE_SERVICE_REQUEST',
          requestId: id,
          requestType,
          storeId: store.storeId,
        },
      });
    }
  }

  return response(
    json,
    {
      id,
      requestType,
      status: 'OPEN',
      providerCount: candidates.length,
      paymentRequired: false,
      createdAt: now,
    },
    201,
  );
}

async function listCustomerRequests(
  env: ServiceRequestEnvironment,
  user: ServiceRequestUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'CLIENT' || !user.id) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  const { results = [] } = await env.DB.prepare(`
    SELECT r."id",r."businessCategoryId",c."name" AS "businessCategoryName",
           r."requestType",r."storeId",s."name" AS "storeName",
           r."assignedStoreId",assigned."name" AS "assignedStoreName",
           r."serviceId",service."name" AS "serviceName",
           r."serviceOfferingId",offering."title" AS "serviceOfferingTitle",
           r."description",r."serviceAddress",r."status",
           r."professionCode",p."title" AS "professionTitle",
           r."serviceCity",r."serviceNeighborhood",
           r."quotedAmountCents",r."merchantNote",r."createdAt"
    FROM "StoreServiceRequest" r
    LEFT JOIN "StoreBusinessCategory" c ON c."id"=r."businessCategoryId"
    LEFT JOIN "ServiceProfession" p ON p."cboCode"=r."professionCode"
    LEFT JOIN "Store" s ON s."id"=r."storeId"
    LEFT JOIN "Store" assigned ON assigned."id"=r."assignedStoreId"
    LEFT JOIN "StoreService" service ON service."id"=r."serviceId"
    LEFT JOIN "ServiceOffering" offering
      ON offering."id"=r."serviceOfferingId"
    WHERE r."customerId"=?
    ORDER BY r."createdAt" DESC LIMIT 100
  `)
    .bind(user.id)
    .all<Record<string, unknown>>();
  const requestIds = results.map((item) => String(item.id));
  const offersByRequest = new Map<string, Array<Record<string, unknown>>>();
  if (requestIds.length > 0) {
    const placeholders = requestIds.map(() => '?').join(',');
    const { results: offers = [] } = await env.DB.prepare(`
      SELECT o."requestId",o."storeId",s."name" AS "storeName",o."status",
             o."quotedAmountCents",o."providerMessage",o."createdAt",
             o."respondedAt"
      FROM "StoreServiceRequestOffer" o
      JOIN "Store" s ON s."id"=o."storeId"
      WHERE o."requestId" IN (${placeholders})
      ORDER BY o."createdAt",s."name" COLLATE NOCASE
    `)
      .bind(...requestIds)
      .all<Record<string, unknown>>();
    for (const offer of offers) {
      const requestId = String(offer.requestId);
      const requestOffers = offersByRequest.get(requestId) ?? [];
      requestOffers.push(offer);
      offersByRequest.set(requestId, requestOffers);
    }
  }
  return response(json, results.map((item) => ({
    ...item,
    offers: offersByRequest.get(String(item.id)) ?? [],
  })));
}

async function cancelCustomerRequest(
  env: ServiceRequestEnvironment,
  user: ServiceRequestUser,
  json: JsonResponse,
  requestId: string,
): Promise<Response> {
  if (user.role !== 'CLIENT' || !user.id) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  const now = new Date().toISOString();
  const results = await env.DB.batch([
    env.DB.prepare(`
      UPDATE "StoreServiceRequest"
      SET "status"='CANCELLED',"updatedAt"=?
      WHERE "id"=? AND "customerId"=? AND "status" IN ('OPEN','PENDING')
    `).bind(now, requestId, user.id),
    env.DB.prepare(`
      UPDATE "StoreServiceRequestOffer"
      SET "status"='CLOSED',"respondedAt"=?
      WHERE "requestId"=? AND "status"='SENT'
        AND EXISTS (
          SELECT 1 FROM "StoreServiceRequest"
          WHERE "id"=? AND "customerId"=? AND "status"='CANCELLED'
        )
    `).bind(now, requestId, requestId, user.id),
  ]);
  if (!results[0]?.meta.changes) {
    return response(
      json,
      { error: 'A solicitação não existe ou já foi encaminhada.' },
      409,
    );
  }
  return response(json, { id: requestId, status: 'CANCELLED' });
}

async function selectRequestOffer(
  env: ServiceRequestEnvironment,
  user: ServiceRequestUser,
  json: JsonResponse,
  requestId: string,
  storeId: string,
  notifyUser?: NotifyUser,
): Promise<Response> {
  if (user.role !== 'CLIENT' || !user.id) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  const now = new Date().toISOString();
  const results = await env.DB.batch([
    env.DB.prepare(`
      UPDATE "StoreServiceRequest"
      SET "status"='ASSIGNED',"assignedStoreId"=?,
          "quotedAmountCents"=(
            SELECT "quotedAmountCents" FROM "StoreServiceRequestOffer"
            WHERE "requestId"=? AND "storeId"=? AND "status"='SENT'
          ),
          "merchantNote"=(
            SELECT "providerMessage" FROM "StoreServiceRequestOffer"
            WHERE "requestId"=? AND "storeId"=? AND "status"='SENT'
          ),
          "updatedAt"=?
      WHERE "id"=? AND "customerId"=? AND "requestType"='QUOTE'
        AND "status"='OPEN'
        AND EXISTS (
          SELECT 1 FROM "StoreServiceRequestOffer"
          WHERE "requestId"=? AND "storeId"=? AND "status"='SENT'
            AND "quotedAmountCents" IS NOT NULL
        )
    `).bind(
      storeId,
      requestId,
      storeId,
      requestId,
      storeId,
      now,
      requestId,
      user.id,
      requestId,
      storeId,
    ),
    env.DB.prepare(`
      UPDATE "StoreServiceRequestOffer"
      SET "status"='ACCEPTED',"respondedAt"=?
      WHERE "requestId"=? AND "storeId"=? AND "status"='SENT'
        AND EXISTS (
          SELECT 1 FROM "StoreServiceRequest"
          WHERE "id"=? AND "assignedStoreId"=? AND "status"='ASSIGNED'
        )
    `).bind(now, requestId, storeId, requestId, storeId),
    env.DB.prepare(`
      UPDATE "StoreServiceRequestOffer"
      SET "status"='CLOSED',"respondedAt"=?
      WHERE "requestId"=? AND "storeId"<>? AND "status"='SENT'
        AND EXISTS (
          SELECT 1 FROM "StoreServiceRequest"
          WHERE "id"=? AND "assignedStoreId"=? AND "status"='ASSIGNED'
        )
    `).bind(now, requestId, storeId, requestId, storeId),
  ]);
  if (!results[0]?.meta.changes) {
    return response(
      json,
      { error: 'A proposta não está mais disponível para seleção.' },
      409,
    );
  }
  const { results: owners = [] } = await env.DB.prepare(`
    SELECT sa."userId" FROM "Store" s
    JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
    WHERE s."id"=?
  `)
    .bind(storeId)
    .all<{ userId: string }>();
  for (const owner of owners) {
    await notifySafely(notifyUser, owner.userId, {
      type: 'STORE_SERVICE_REQUEST_SELECTED',
      title: 'Cliente escolheu sua proposta',
      body: 'A solicitação foi conectada a você. Confira os detalhes do atendimento.',
      serviceId: requestId,
      dedupeKey: `STORE_SERVICE_SELECTED:${requestId}:${storeId}`,
      metadata: { requestId, storeId },
      extraData: {
        type: 'STORE_SERVICE_REQUEST_SELECTED',
        requestId,
        storeId,
      },
    });
  }
  return response(json, { id: requestId, storeId, status: 'ASSIGNED' });
}

async function handleServiceRequestMessages(
  request: Request,
  env: ServiceRequestEnvironment,
  user: ServiceRequestUser,
  json: JsonResponse,
  requestId: string,
  storeId: string,
): Promise<Response> {
  if (!['CLIENT', 'PROVIDER', 'STORE_OWNER'].includes(user.role) || !user.id) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  const thread = await env.DB.prepare(`
    SELECT r."customerId",r."status",o."status" AS "offerStatus",
           EXISTS (
             SELECT 1 FROM "Store" s
             JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
             WHERE s."id"=o."storeId" AND sa."userId"=?
           ) AS "isProvider"
    FROM "StoreServiceRequestOffer" o
    JOIN "StoreServiceRequest" r ON r."id"=o."requestId"
    WHERE o."requestId"=? AND o."storeId"=?
  `)
    .bind(user.id, requestId, storeId)
    .first<{
      customerId: string;
      status: string;
      offerStatus: string;
      isProvider: number | boolean;
    }>();
  if (!thread) return response(json, { error: 'Conversa não encontrada.' }, 404);
  const isCustomer = user.role === 'CLIENT' && thread.customerId === user.id;
  const isProvider =
    (user.role === 'PROVIDER' || user.role === 'STORE_OWNER') &&
    Number(thread.isProvider) === 1;
  if (!isCustomer && !isProvider) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  if (
    !['SENT', 'ACCEPTED'].includes(thread.offerStatus) ||
    ['CANCELLED', 'COMPLETED', 'EXPIRED'].includes(thread.status)
  ) {
    return response(json, { error: 'Esta conversa foi encerrada.' }, 409);
  }
  if (request.method === 'GET') {
    const { results = [] } = await env.DB.prepare(`
      SELECT "id","senderUserId","message","createdAt"
      FROM "StoreServiceRequestMessage"
      WHERE "requestId"=? AND "storeId"=?
      ORDER BY "createdAt" DESC LIMIT 200
    `)
      .bind(requestId, storeId)
      .all<Record<string, unknown>>();
    return response(json, results.reverse());
  }
  if (request.method !== 'POST') return response(json, { error: 'Método não permitido.' }, 405);
  const input = await readInput(request);
  const message =
    typeof input?.message === 'string' ? input.message.trim() : '';
  if (message.length < 1 || message.length > 2000) {
    return response(json, { error: 'A mensagem deve ter até 2.000 caracteres.' }, 400);
  }
  const id = crypto.randomUUID();
  const createdAt = new Date().toISOString();
  await env.DB.prepare(`
    INSERT INTO "StoreServiceRequestMessage"
      ("id","requestId","storeId","senderUserId","message","createdAt")
    VALUES (?,?,?,?,?,?)
  `)
    .bind(id, requestId, storeId, user.id, message, createdAt)
    .run();
  return response(json, { id, senderUserId: user.id, message, createdAt }, 201);
}

async function listProviderRequests(
  env: ServiceRequestEnvironment,
  user: ServiceRequestUser,
  json: JsonResponse,
  storeId: string,
): Promise<Response> {
  if (!['PROVIDER', 'STORE_OWNER'].includes(user.role)) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  const managedStore = await env.DB.prepare(`
    SELECT s."id" FROM "Store" s
    JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
    WHERE s."id"=? AND sa."userId"=? LIMIT 1
  `)
    .bind(storeId, user.id)
    .first();
  if (!managedStore) {
    return response(json, { error: 'Loja não encontrada.' }, 404);
  }
  const { results = [] } = await env.DB.prepare(`
    SELECT r."id",r."requestType",r."businessCategoryId",
           c."name" AS "businessCategoryName",r."description",
           CASE WHEN r."assignedStoreId"=? THEN r."serviceAddress"
             ELSE COALESCE(r."serviceCity",'Cidade não informada') || CASE
               WHEN r."serviceNeighborhood" IS NULL THEN ''
               ELSE ' · ' || r."serviceNeighborhood" END
           END AS "serviceAddress",
           r."serviceCity",r."serviceNeighborhood",r."status",
           r."createdAt",o."quotedAmountCents",
           o."providerMessage" AS "merchantNote",o."storeId",
           r."professionCode",p."title" AS "professionTitle",
           r."serviceId",service."name" AS "serviceName",
           r."serviceOfferingId",offering."title" AS "serviceOfferingTitle",
           o."status" AS "offerStatus",u."name" AS "customerName"
    FROM "StoreServiceRequestOffer" o
    JOIN "StoreServiceRequest" r ON r."id"=o."requestId"
    JOIN "User" u ON u."id"=r."customerId"
    LEFT JOIN "StoreBusinessCategory" c ON c."id"=r."businessCategoryId"
    LEFT JOIN "ServiceProfession" p ON p."cboCode"=r."professionCode"
    LEFT JOIN "StoreService" service ON service."id"=r."serviceId"
    LEFT JOIN "ServiceOffering" offering
      ON offering."id"=r."serviceOfferingId"
    WHERE o."storeId"=? AND o."status" IN ('SENT','ACCEPTED')
      AND r."status" IN ('OPEN','PENDING','ASSIGNED','QUOTED','ACCEPTED')
    ORDER BY CASE WHEN o."status"='SENT' THEN 0 ELSE 1 END,r."createdAt" DESC
    LIMIT 100
  `)
    .bind(storeId, storeId)
    .all<Record<string, unknown>>();
  return response(json, results);
}

async function respondToProviderRequest(
  request: Request,
  env: ServiceRequestEnvironment,
  user: ServiceRequestUser,
  json: JsonResponse,
  storeId: string,
  requestId: string,
  notifyUser?: NotifyUser,
): Promise<Response> {
  if (!['PROVIDER', 'STORE_OWNER'].includes(user.role)) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  const input = await readInput(request);
  const decision = input?.decision;
  const note =
    typeof input?.note === 'string' ? input.note.trim() : '';
  const quotedAmountCents =
    typeof input?.quotedAmountCents === 'number'
      ? input.quotedAmountCents
      : Number.NaN;
  if (
    !['QUOTE', 'ACCEPT', 'DECLINE'].includes(String(decision)) ||
    note.length > 500 ||
    (decision === 'QUOTE' &&
      (!Number.isSafeInteger(quotedAmountCents) ||
        quotedAmountCents < 0 ||
        quotedAmountCents > 100_000_000))
  ) {
    return response(json, { error: 'Confira a resposta à solicitação.' }, 400);
  }
  const managedStore = await env.DB.prepare(`
    SELECT s."id" FROM "Store" s
    JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
    WHERE s."id"=? AND sa."userId"=? LIMIT 1
  `)
    .bind(storeId, user.id)
    .first();
  if (!managedStore) {
    return response(json, { error: 'Loja não encontrada.' }, 404);
  }
  const offer = await env.DB.prepare(`
    SELECT o."status" AS "offerStatus",r."status",r."requestType",r."customerId"
    FROM "StoreServiceRequestOffer" o
    JOIN "StoreServiceRequest" r ON r."id"=o."requestId"
    WHERE o."requestId"=? AND o."storeId"=?
  `)
    .bind(requestId, storeId)
    .first<{
      offerStatus: string;
      status: string;
      requestType: 'QUOTE' | 'EMERGENCY';
      customerId: string;
    }>();
  if (!offer || offer.offerStatus !== 'SENT' || offer.status !== 'OPEN') {
    return response(
      json,
      { error: 'Esta solicitação já foi respondida ou não está mais disponível.' },
      409,
    );
  }
  if (
    (decision === 'QUOTE' && offer.requestType !== 'QUOTE') ||
    (decision === 'ACCEPT' && offer.requestType !== 'EMERGENCY') ||
    (decision === 'DECLINE' && !['QUOTE', 'EMERGENCY'].includes(offer.requestType))
  ) {
    return response(json, { error: 'A resposta não corresponde ao tipo de solicitação.' }, 400);
  }

  const now = new Date().toISOString();
  let results: D1Result[];
  if (decision === 'QUOTE') {
    results = await env.DB.batch([
      env.DB.prepare(`
        UPDATE "StoreServiceRequestOffer"
        SET "quotedAmountCents"=?,"providerMessage"=?,"respondedAt"=?,
            "updatedAt"=?
        WHERE "requestId"=? AND "storeId"=? AND "status"='SENT'
          AND EXISTS (
            SELECT 1 FROM "StoreServiceRequest"
            WHERE "id"=? AND "requestType"='QUOTE' AND "status"='OPEN'
          )
      `).bind(
        quotedAmountCents,
        note || null,
        now,
        now,
        requestId,
        storeId,
        requestId,
      ),
    ]);
  } else if (decision === 'ACCEPT') {
    results = await env.DB.batch([
      env.DB.prepare(`
        UPDATE "StoreServiceRequest"
        SET "status"='ASSIGNED',"assignedStoreId"=?,"merchantNote"=?,"updatedAt"=?
        WHERE "id"=? AND "requestType"='EMERGENCY' AND "status"='OPEN'
          AND "assignedStoreId" IS NULL
          AND EXISTS (
            SELECT 1 FROM "StoreServiceRequestOffer"
            WHERE "requestId"=? AND "storeId"=? AND "status"='SENT'
          )
      `).bind(storeId, note || null, now, requestId, requestId, storeId),
      env.DB.prepare(`
        UPDATE "StoreServiceRequestOffer"
        SET "status"='ACCEPTED',"respondedAt"=?
        WHERE "requestId"=? AND "storeId"=? AND "status"='SENT'
          AND EXISTS (
            SELECT 1 FROM "StoreServiceRequest"
            WHERE "id"=? AND "assignedStoreId"=? AND "status"='ASSIGNED'
          )
      `).bind(now, requestId, storeId, requestId, storeId),
      env.DB.prepare(`
        UPDATE "StoreServiceRequestOffer"
        SET "status"='CLOSED',"respondedAt"=?
        WHERE "requestId"=? AND "storeId"<>? AND "status"='SENT'
          AND EXISTS (
            SELECT 1 FROM "StoreServiceRequest"
            WHERE "id"=? AND "assignedStoreId"=? AND "status"='ASSIGNED'
          )
      `).bind(now, requestId, storeId, requestId, storeId),
    ]);
  } else {
    results = await env.DB.batch([
      env.DB.prepare(`
        UPDATE "StoreServiceRequestOffer"
        SET "status"='DECLINED',"respondedAt"=?
        WHERE "requestId"=? AND "storeId"=? AND "status"='SENT'
      `).bind(now, requestId, storeId),
      env.DB.prepare(`
        UPDATE "StoreServiceRequest"
        SET "status"='DECLINED',"updatedAt"=?
        WHERE "id"=? AND "status"='OPEN'
          AND NOT EXISTS (
            SELECT 1 FROM "StoreServiceRequestOffer"
            WHERE "requestId"=? AND "status"='SENT'
          )
      `).bind(now, requestId, requestId),
    ]);
  }
  if (!results[0]?.meta.changes) {
    return response(json, { error: 'Esta solicitação já foi atendida.' }, 409);
  }
  const status =
    decision === 'QUOTE'
      ? 'QUOTED'
      : decision === 'ACCEPT'
        ? 'ASSIGNED'
        : 'DECLINED';
  await notifySafely(notifyUser, offer.customerId, {
    type: 'STORE_SERVICE_REQUEST_UPDATED',
    title:
      decision === 'QUOTE'
        ? 'Você recebeu uma proposta'
        : decision === 'ACCEPT'
          ? 'Um prestador aceitou o chamado'
          : 'Prestador indisponível',
    body:
      decision === 'QUOTE'
        ? `Orçamento: R$ ${(quotedAmountCents / 100).toFixed(2)}`
        : decision === 'ACCEPT'
          ? 'Um prestador próximo vai atender seu chamado urgente.'
          : 'Um prestador não pode atender no momento.',
    serviceId: requestId,
    dedupeKey: `STORE_SERVICE_RESPONSE:${requestId}:${storeId}`,
    metadata: {
      requestId,
      storeId,
      status,
      quotedAmountCents:
        decision === 'QUOTE' ? quotedAmountCents : null,
    },
    extraData: {
      type: 'STORE_SERVICE_REQUEST_UPDATED',
      requestId,
      status,
    },
  });
  return response(json, {
    id: requestId,
    status,
    ...(decision === 'QUOTE' ? { quotedAmountCents } : {}),
  });
}

export async function handleStoreServiceRequest(
  request: Request,
  env: ServiceRequestEnvironment,
  path: string,
  user: ServiceRequestUser,
  json: JsonResponse,
  notifyUser?: NotifyUser,
): Promise<Response | null> {
  if (path === '/client/store-service-requests') {
    if (request.method === 'POST') {
      return createCustomerRequest(request, env, user, json, notifyUser);
    }
    if (request.method === 'GET') {
      return listCustomerRequests(env, user, json);
    }
  }
  const cancelMatch = path.match(
    /^\/client\/store-service-requests\/([^/]+)\/cancel$/,
  );
  if (cancelMatch && request.method === 'POST') {
    const requestId = decodePathPart(cancelMatch[1]!);
    if (!requestId) {
      return response(json, { error: 'Identificador inválido.' }, 400);
    }
    return cancelCustomerRequest(env, user, json, requestId);
  }
  const selectOfferMatch = path.match(
    /^\/client\/store-service-requests\/([^/]+)\/offers\/([^/]+)\/select$/,
  );
  if (selectOfferMatch && request.method === 'POST') {
    const requestId = decodePathPart(selectOfferMatch[1]!);
    const storeId = decodePathPart(selectOfferMatch[2]!);
    if (!requestId || !storeId) {
      return response(json, { error: 'Identificador inválido.' }, 400);
    }
    return selectRequestOffer(
      env,
      user,
      json,
      requestId,
      storeId,
      notifyUser,
    );
  }
  const customerMessagesMatch = path.match(
    /^\/client\/store-service-requests\/([^/]+)\/offers\/([^/]+)\/messages$/,
  );
  if (customerMessagesMatch && ['GET', 'POST'].includes(request.method)) {
    const requestId = decodePathPart(customerMessagesMatch[1]!);
    const storeId = decodePathPart(customerMessagesMatch[2]!);
    if (!requestId || !storeId) {
      return response(json, { error: 'Identificador inválido.' }, 400);
    }
    return handleServiceRequestMessages(
      request,
      env,
      user,
      json,
      requestId,
      storeId,
    );
  }
  const providerListMatch = path.match(
    /^\/provider\/stores\/([^/]+)\/service-requests$/,
  );
  if (providerListMatch && request.method === 'GET') {
    const storeId = decodePathPart(providerListMatch[1]!);
    if (!storeId) {
      return response(json, { error: 'Identificador inválido.' }, 400);
    }
    return listProviderRequests(
      env,
      user,
      json,
      storeId,
    );
  }
  const providerRespondMatch = path.match(
    /^\/provider\/stores\/([^/]+)\/service-requests\/([^/]+)\/respond$/,
  );
  if (providerRespondMatch && request.method === 'POST') {
    const storeId = decodePathPart(providerRespondMatch[1]!);
    const requestId = decodePathPart(providerRespondMatch[2]!);
    if (!storeId || !requestId) {
      return response(json, { error: 'Identificador inválido.' }, 400);
    }
    return respondToProviderRequest(
      request,
      env,
      user,
      json,
      storeId,
      requestId,
      notifyUser,
    );
  }
  const providerMessagesMatch = path.match(
    /^\/provider\/stores\/([^/]+)\/service-requests\/([^/]+)\/messages$/,
  );
  if (providerMessagesMatch && ['GET', 'POST'].includes(request.method)) {
    const storeId = decodePathPart(providerMessagesMatch[1]!);
    const requestId = decodePathPart(providerMessagesMatch[2]!);
    if (!storeId || !requestId) {
      return response(json, { error: 'Identificador inválido.' }, 400);
    }
    return handleServiceRequestMessages(
      request,
      env,
      user,
      json,
      requestId,
      storeId,
    );
  }
  return null;
}
