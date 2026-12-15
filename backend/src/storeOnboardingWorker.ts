import type { D1Database } from '@cloudflare/workers-types';

type StoreOnboardingEnvironment = {
  DB: D1Database;
  MAPBOX_ACCESS_TOKEN?: string;
};
type StoreOnboardingUser = { id: string; role: string };
type JsonResponse = (body: unknown, status?: number) => Response;
type OnboardingQuestion = {
  key: string;
  label: string;
  type: 'choice' | 'multi_choice' | 'boolean' | 'number' | 'text';
  required?: boolean;
  capability?: string;
  capabilities?: string[];
  min?: number;
  max?: number;
  options?: Array<{ value: string; label: string }>;
};

const CAPABILITIES = new Set([
  'products',
  'orders',
  'pickup',
  'delivery',
  'appointments',
  'quotes',
  'at_home',
  'emergency',
]);

function response(json: JsonResponse, body: unknown, status = 200): Response {
  const result = json(body, status);
  result.headers.set('Cache-Control', 'private, no-store');
  return result;
}

function isProvider(user: StoreOnboardingUser): boolean {
  return user.role === 'PROVIDER' || user.role === 'STORE_OWNER';
}

function objectValue(value: unknown): Record<string, unknown> | null {
  return value !== null && typeof value === 'object' && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : null;
}

function jsonValue<T>(value: string, label: string): T {
  try {
    return JSON.parse(value) as T;
  } catch {
    throw new Error(`Configuração inválida para ${label}.`);
  }
}

function validSessionToken(value: string | null): value is string {
  return value !== null && /^[a-zA-Z0-9-]{16,64}$/.test(value);
}

function distanceMeters(
  lat1: number,
  lng1: number,
  lat2: number,
  lng2: number,
): number {
  const radians = (degrees: number) => (degrees * Math.PI) / 180;
  const latitudeDelta = radians(lat2 - lat1);
  const longitudeDelta = radians(lng2 - lng1);
  const value =
    Math.sin(latitudeDelta / 2) ** 2 +
    Math.cos(radians(lat1)) *
      Math.cos(radians(lat2)) *
      Math.sin(longitudeDelta / 2) ** 2;
  return 6_371_000 * 2 * Math.atan2(Math.sqrt(value), Math.sqrt(1 - value));
}

function normalizedText(value: string): string {
  return value
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .trim();
}

async function getBusinessCatalog(
  env: StoreOnboardingEnvironment,
  json: JsonResponse,
): Promise<Response> {
  const { results = [] } = await env.DB.prepare(`
    SELECT c."id",c."name",c."groupName",c."searchTerms",c."sortOrder",
           t."id" AS "templateId",t."name" AS "templateName",
           t."capabilitiesJson",t."questionsJson"
    FROM "StoreBusinessCategory" c
    JOIN "StoreBusinessTemplate" t ON t."id"=c."templateId"
    WHERE c."active"=1 AND t."active"=1
    ORDER BY c."sortOrder",c."name"
  `).all<Record<string, unknown>>();

  return response(
    json,
    {
      categories: results.map((row) => ({
        id: row.id,
        name: row.name,
        groupName: row.groupName,
        searchTerms: row.searchTerms,
        template: {
          id: row.templateId,
          name: row.templateName,
          capabilities: jsonValue<string[]>(
            String(row.capabilitiesJson),
            String(row.templateId),
          ),
          questions: jsonValue<OnboardingQuestion[]>(
            String(row.questionsJson),
            String(row.templateId),
          ),
        },
      })),
    },
  );
}

async function getServiceProfessions(
  request: Request,
  env: StoreOnboardingEnvironment,
  json: JsonResponse,
): Promise<Response> {
  const query = normalizedText(
    new URL(request.url).searchParams.get('q')?.trim() ?? '',
  );
  if (query.length < 2 || query.length > 80) {
    return response(json, { professions: [] });
  }
  const escapedQuery = query.replace(/[\\%_]/g, '\\$&');
  const { results = [] } = await env.DB.prepare(`
    SELECT "cboCode","title","familyCode","familyName"
    FROM "ServiceProfession"
    WHERE "active"=1 AND "searchText" LIKE ? ESCAPE '\\'
    ORDER BY CASE WHEN lower("title")=lower(?) THEN 0 ELSE 1 END,
             "title" COLLATE NOCASE
    LIMIT 25
  `)
    .bind(`%${escapedQuery}%`, query)
    .all<Record<string, unknown>>();
  return response(json, {
    professions: results.map((row) => ({
      code: row.cboCode,
      title: row.title,
      familyCode: row.familyCode,
      familyName: row.familyName,
    })),
  });
}

async function getServiceOfferings(
  request: Request,
  env: StoreOnboardingEnvironment,
  json: JsonResponse,
): Promise<Response> {
  const query = normalizedText(
    new URL(request.url).searchParams.get('q')?.trim() ?? '',
  );
  if (query.length < 2 || query.length > 80) {
    return response(json, { services: [] });
  }
  const escapedQuery = query.replace(/[\\%_]/g, '\\$&');
  const { results = [] } = await env.DB.prepare(`
    SELECT o."id",o."title",o."professionCode",
           p."title" AS "professionTitle"
    FROM "ServiceOffering" o
    JOIN "ServiceProfession" p ON p."cboCode"=o."professionCode"
    WHERE o."active"=1 AND p."active"=1
      AND o."searchText" LIKE ? ESCAPE '\\'
    ORDER BY o."sortOrder",o."title" COLLATE NOCASE
    LIMIT 20
  `)
    .bind(`%${escapedQuery}%`)
    .all<Record<string, unknown>>();
  return response(json, {
    services: results.map((row) => ({
      id: row.id,
      title: row.title,
      professionCode: row.professionCode,
      professionTitle: row.professionTitle,
    })),
  });
}

function mapboxApiError(message: string): Error {
  return new Error(message);
}

async function mapboxJson(
  url: URL,
  token: string,
): Promise<Record<string, unknown>> {
  url.searchParams.set('access_token', token);
  const result = await fetch(url, {
    headers: { Accept: 'application/json' },
  });
  if (!result.ok) {
    throw mapboxApiError(
      `A busca de endereços falhou (HTTP ${result.status}).`,
    );
  }
  const body: unknown = await result.json();
  const parsed = objectValue(body);
  if (!parsed) throw mapboxApiError('Resposta inválida da busca de endereços.');
  return parsed;
}

async function suggestPlaces(
  request: Request,
  env: StoreOnboardingEnvironment,
  json: JsonResponse,
): Promise<Response> {
  const token = env.MAPBOX_ACCESS_TOKEN?.trim();
  if (!token) {
    return response(json, { error: 'A busca Mapbox não está configurada.' }, 503);
  }
  const url = new URL(request.url);
  const query = url.searchParams.get('q')?.trim() ?? '';
  const sessionToken = url.searchParams.get('sessionToken');
  if (query.length < 3 || query.length > 120 || !validSessionToken(sessionToken)) {
    return response(
      json,
      { error: 'Informe um endereço com pelo menos 3 caracteres.' },
      400,
    );
  }

  const mapboxUrl = new URL(
    'https://api.mapbox.com/search/searchbox/v1/suggest',
  );
  mapboxUrl.searchParams.set('q', query);
  mapboxUrl.searchParams.set('language', 'pt');
  mapboxUrl.searchParams.set('country', 'BR');
  mapboxUrl.searchParams.set('limit', '6');
  mapboxUrl.searchParams.set('types', 'poi,address');
  mapboxUrl.searchParams.set('session_token', sessionToken);
  const body = await mapboxJson(mapboxUrl, token);
  const suggestions = Array.isArray(body.suggestions) ? body.suggestions : [];
  return response(json, {
    suggestions: suggestions.flatMap((item) => {
      const suggestion = objectValue(item);
      if (!suggestion || typeof suggestion.mapbox_id !== 'string') return [];
      return [{
        mapboxPlaceId: suggestion.mapbox_id,
        name:
          (typeof suggestion.name_preferred === 'string' &&
            suggestion.name_preferred) ||
          (typeof suggestion.name === 'string' && suggestion.name) ||
          '',
        address:
          (typeof suggestion.full_address === 'string' &&
            suggestion.full_address) ||
          (typeof suggestion.place_formatted === 'string' &&
            suggestion.place_formatted) ||
          '',
        featureType: suggestion.feature_type ?? 'address',
      }];
    }),
  });
}

async function findNearbyPlaces(
  env: StoreOnboardingEnvironment,
  latitude: number,
  longitude: number,
  selectedName: string,
): Promise<Array<Record<string, unknown>>> {
  const latitudeDelta = 0.003;
  const longitudeDelta =
    0.003 / Math.max(Math.cos((latitude * Math.PI) / 180), 0.2);
  const { results = [] } = await env.DB.prepare(`
    SELECT p."id" AS "placeId",p."name",p."address",p."category",
           p."phone",p."website",p."lat",p."lng",
           s."id" AS "storeId",s."type" AS "storeType",
           s."description",s."bookingEnabled",s."deliveryEnabled",
           EXISTS (
             SELECT 1 FROM "StoreAdmin" sa WHERE sa."storeId"=p."id"
           ) AS "alreadyManaged"
    FROM "ImportedPlace" p
    LEFT JOIN "Store" s ON s."placeId"=p."id"
    WHERE p."active"=1
      AND p."lat" BETWEEN ? AND ?
      AND p."lng" BETWEEN ? AND ?
    LIMIT 40
  `)
    .bind(
      latitude - latitudeDelta,
      latitude + latitudeDelta,
      longitude - longitudeDelta,
      longitude + longitudeDelta,
    )
    .all<Record<string, unknown>>();

  const selected = normalizedText(selectedName);
  return results
    .map((place) => {
      const lat = Number(place.lat);
      const lng = Number(place.lng);
      const distance = distanceMeters(latitude, longitude, lat, lng);
      const candidateName = normalizedText(String(place.name ?? ''));
      const nameMatch =
        selected.length > 2 &&
        (selected.includes(candidateName) || candidateName.includes(selected));
      const safePlace = { ...place };
      delete safePlace.lat;
      delete safePlace.lng;
      return {
        ...safePlace,
        distanceMeters: Math.round(distance),
        nameMatch,
      };
    })
    .filter((place) => place.distanceMeters <= 350)
    .sort(
      (a, b) =>
        Number(b.nameMatch) - Number(a.nameMatch) ||
        Number(a.distanceMeters) - Number(b.distanceMeters),
    )
    .slice(0, 8);
}

async function retrievePlace(
  request: Request,
  env: StoreOnboardingEnvironment,
  json: JsonResponse,
  mapboxPlaceId: string,
): Promise<Response> {
  const token = env.MAPBOX_ACCESS_TOKEN?.trim();
  if (!token) {
    return response(json, { error: 'A busca Mapbox não está configurada.' }, 503);
  }
  const url = new URL(request.url);
  const sessionToken = url.searchParams.get('sessionToken');
  if (!validSessionToken(sessionToken) || mapboxPlaceId.length > 300) {
    return response(json, { error: 'Seleção de endereço inválida.' }, 400);
  }
  const mapboxUrl = new URL(
    `https://api.mapbox.com/search/searchbox/v1/retrieve/${encodeURIComponent(mapboxPlaceId)}`,
  );
  mapboxUrl.searchParams.set('language', 'pt');
  mapboxUrl.searchParams.set('session_token', sessionToken);
  const body = await mapboxJson(mapboxUrl, token);
  const features = Array.isArray(body.features) ? body.features : [];
  const feature = objectValue(features[0]);
  const properties = objectValue(feature?.properties);
  const geometry = objectValue(feature?.geometry);
  const context = objectValue(properties?.context);
  const coordinates = Array.isArray(geometry?.coordinates)
    ? geometry.coordinates
    : [];
  const longitude = Number(coordinates[0]);
  const latitude = Number(coordinates[1]);
  const name =
    (typeof properties?.name_preferred === 'string' &&
      properties.name_preferred) ||
    (typeof properties?.name === 'string' && properties.name) ||
    '';
  const address =
    (typeof properties?.full_address === 'string' &&
      properties.full_address) ||
    (typeof properties?.place_formatted === 'string' &&
      properties.place_formatted) ||
    '';
  if (
    !name ||
    !address ||
    !Number.isFinite(latitude) ||
    !Number.isFinite(longitude) ||
    latitude < -90 ||
    latitude > 90 ||
    longitude < -180 ||
    longitude > 180
  ) {
    return response(json, { error: 'O Mapbox não retornou um endereço válido.' }, 502);
  }

  const contextName = (key: string) => {
    const item = objectValue(context?.[key]);
    return typeof item?.name === 'string' ? item.name : null;
  };
  const matches = await findNearbyPlaces(env, latitude, longitude, name);
  return response(json, {
    place: {
      mapboxPlaceId,
      name,
      address,
      latitude,
      longitude,
      category:
        Array.isArray(properties?.poi_category) &&
        typeof properties.poi_category[0] === 'string'
          ? properties.poi_category[0]
          : null,
      city: contextName('place') ?? contextName('locality'),
      state: contextName('region'),
      neighborhood: contextName('neighborhood') ?? contextName('district'),
      postcode: contextName('postcode'),
    },
    matches,
  });
}

function validateProfile(
  value: unknown,
  questions: OnboardingQuestion[],
  selectedCapabilities: Set<string>,
): Record<string, unknown> | null {
  const profile = objectValue(value);
  if (!profile) return null;
  const allowedFields = new Set(questions.map((question) => question.key));
  if (Object.keys(profile).some((key) => !allowedFields.has(key))) return null;

  for (const question of questions) {
    const answer = profile[question.key];
    const requiredByCapability = question.capabilities?.some((capability) =>
      selectedCapabilities.has(capability),
    );
    const isRequired =
      question.required &&
      (requiredByCapability ||
        (!question.capabilities &&
          (!question.capability ||
            selectedCapabilities.has(question.capability))));
    if (answer === undefined || answer === null || answer === '') {
      if (isRequired) return null;
      continue;
    }
    if (question.type === 'boolean' && typeof answer !== 'boolean') return null;
    if (question.type === 'number') {
      if (
        typeof answer !== 'number' ||
        !Number.isFinite(answer) ||
        (question.min !== undefined && answer < question.min) ||
        (question.max !== undefined && answer > question.max)
      ) {
        return null;
      }
    }
    if (question.type === 'text' && (typeof answer !== 'string' || answer.length > 500)) {
      return null;
    }
    if (question.type === 'choice' || question.type === 'multi_choice') {
      const options = new Set((question.options ?? []).map((option) => option.value));
      const answers = question.type === 'choice' ? [answer] : answer;
      if (
        !Array.isArray(answers) ||
        answers.length === 0 ||
        answers.some((item) => typeof item !== 'string' || !options.has(item))
      ) {
        return null;
      }
    }
  }
  if (
    selectedCapabilities.has('emergency') &&
    Object.hasOwn(profile, 'emergency_available') &&
    profile.emergency_available !== true
  ) {
    return null;
  }
  const attendanceModes = profile.attendance_modes;
  if (
    selectedCapabilities.has('at_home') &&
    Array.isArray(attendanceModes) &&
    !attendanceModes.some((mode) => mode === 'at_home' || mode === 'at_customer')
  ) {
    return null;
  }
  return profile;
}

async function submitOnboardingRequest(
  request: Request,
  env: StoreOnboardingEnvironment,
  user: StoreOnboardingUser,
  json: JsonResponse,
): Promise<Response> {
  let input: Record<string, unknown> | null;
  try {
    input = objectValue(await request.json());
  } catch {
    input = null;
  }
  const storeName =
    typeof input?.storeName === 'string' ? input.storeName.trim() : '';
  const storeAddress =
    typeof input?.storeAddress === 'string' ? input.storeAddress.trim() : '';
  const storePhone =
    typeof input?.storePhone === 'string' ? input.storePhone.trim() : '';
  const phoneDigits = storePhone.replace(/\D/g, '');
  const categoryId =
    typeof input?.businessCategoryId === 'string'
      ? input.businessCategoryId.trim()
      : '';
  const mapboxPlaceId =
    typeof input?.mapboxPlaceId === 'string'
      ? input.mapboxPlaceId.trim()
      : '';
  const latitude = Number(input?.latitude);
  const longitude = Number(input?.longitude);
  const placeCity =
    typeof input?.placeCity === 'string' ? input.placeCity.trim() : '';
  const placeState =
    typeof input?.placeState === 'string' ? input.placeState.trim() : '';
  const placeNeighborhood =
    typeof input?.placeNeighborhood === 'string'
      ? input.placeNeighborhood.trim()
      : '';
  const placePostcode =
    typeof input?.placePostcode === 'string' ? input.placePostcode.trim() : '';
  const placeCategory =
    typeof input?.placeCategory === 'string'
      ? input.placeCategory.trim()
      : '';
  const rawProfessionCodes = input?.professionCodes;
  const professionCodes =
    rawProfessionCodes === undefined ? [] : rawProfessionCodes;
  const sourcePlaceId =
    typeof input?.sourcePlaceId === 'string' && input.sourcePlaceId.trim()
      ? input.sourcePlaceId.trim()
      : null;
  const capabilities = input?.capabilities;
  if (
    storeName.length < 2 ||
    storeName.length > 120 ||
    storeAddress.length < 5 ||
    storeAddress.length > 240 ||
    phoneDigits.length < 8 ||
    phoneDigits.length > 20 ||
    !categoryId ||
    mapboxPlaceId.length < 3 ||
    mapboxPlaceId.length > 300 ||
    !Number.isFinite(latitude) ||
    latitude < -90 ||
    latitude > 90 ||
    !Number.isFinite(longitude) ||
    longitude < -180 ||
    longitude > 180 ||
    !Array.isArray(capabilities) ||
    capabilities.length === 0 ||
    capabilities.some(
      (capability) =>
        typeof capability !== 'string' || !CAPABILITIES.has(capability),
    ) ||
    new Set(capabilities).size !== capabilities.length ||
    !Array.isArray(professionCodes) ||
    professionCodes.length > 5 ||
    professionCodes.some(
      (code) => typeof code !== 'string' || !/^\d{6}$/.test(code),
    ) ||
    new Set(professionCodes).size !== professionCodes.length
  ) {
    return response(json, { error: 'Confira os dados do cadastro da loja.' }, 400);
  }

  const category = await env.DB.prepare(`
    SELECT c."id",c."groupName",t."capabilitiesJson",t."questionsJson"
    FROM "StoreBusinessCategory" c
    JOIN "StoreBusinessTemplate" t ON t."id"=c."templateId"
    WHERE c."id"=? AND c."active"=1 AND t."active"=1
  `)
    .bind(categoryId)
    .first<{
      id: string;
      groupName: string;
      capabilitiesJson: string;
      questionsJson: string;
    }>();
  if (!category) {
    return response(json, { error: 'Selecione um ramo de negócio válido.' }, 400);
  }
  if (categoryId === 'service_professional' && professionCodes.length === 0) {
    return response(
      json,
      { error: 'Selecione pelo menos uma profissão para o seu cadastro.' },
      400,
    );
  }
  if (professionCodes.length > 0) {
    const placeholders = professionCodes.map(() => '?').join(',');
    const { results = [] } = await env.DB.prepare(`
      SELECT "cboCode" FROM "ServiceProfession"
      WHERE "active"=1 AND "cboCode" IN (${placeholders})
    `)
      .bind(...professionCodes)
      .all<{ cboCode: string }>();
    if (results.length !== professionCodes.length) {
      return response(
        json,
        { error: 'Uma ou mais profissões selecionadas não estão disponíveis.' },
        400,
      );
    }
  }
  const allowedCapabilities = new Set(
    jsonValue<string[]>(category.capabilitiesJson, categoryId),
  );
  if (capabilities.some((capability) => !allowedCapabilities.has(capability))) {
    return response(json, { error: 'As opções de atendimento do ramo são inválidas.' }, 400);
  }
  if (
    categoryId === 'service_professional' &&
    !capabilities.includes('quotes')
  ) {
    return response(
      json,
      { error: 'Ative o recebimento de pedidos de orçamento.' },
      400,
    );
  }
  const profile = validateProfile(
    input?.businessProfile,
    jsonValue<OnboardingQuestion[]>(category.questionsJson, categoryId),
    new Set(capabilities),
  );
  if (!profile) {
    return response(
      json,
      { error: 'Responda às perguntas obrigatórias para este tipo de negócio.' },
      400,
    );
  }

  const managedStore = await env.DB.prepare(
    'SELECT "storeId" FROM "StoreAdmin" WHERE "userId"=? LIMIT 1',
  )
    .bind(user.id)
    .first();
  if (managedStore) {
    return response(json, { error: 'Este perfil já tem uma loja vinculada.' }, 409);
  }
  const pendingRequest = await env.DB.prepare(`
    SELECT "id" FROM "StoreLinkRequest"
    WHERE "userId"=? AND "status"='PENDING' LIMIT 1
  `)
    .bind(user.id)
    .first();
  if (pendingRequest) {
    return response(
      json,
      { error: 'Você já tem uma solicitação em análise.' },
      409,
    );
  }

  let requestType: 'LINK' | 'CREATE' = sourcePlaceId ? 'LINK' : 'CREATE';
  if (sourcePlaceId) {
    const existingPlace = await env.DB.prepare(`
      SELECT p."id",p."lat",p."lng",
             EXISTS(SELECT 1 FROM "Store" s WHERE s."placeId"=p."id") AS "hasStore",
             EXISTS(SELECT 1 FROM "StoreAdmin" sa WHERE sa."storeId"=p."id") AS "alreadyManaged"
      FROM "ImportedPlace" p
      WHERE p."id"=? AND p."active"=1
    `)
      .bind(sourcePlaceId)
      .first<{
        id: string;
        lat: number;
        lng: number;
        hasStore: number;
        alreadyManaged: number;
      }>();
    if (
      !existingPlace ||
      existingPlace.alreadyManaged ||
      distanceMeters(
        latitude,
        longitude,
        Number(existingPlace.lat),
        Number(existingPlace.lng),
      ) > 350
    ) {
      return response(
        json,
        { error: 'O estabelecimento encontrado não está disponível para vínculo.' },
        409,
      );
    }
    requestType = existingPlace.hasStore ? 'LINK' : 'CREATE';
  }

  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const result = await env.DB.prepare(`
    INSERT OR IGNORE INTO "StoreLinkRequest"
      ("id","userId","storeName","storeAddress","storePhone","status",
       "requestType","sourcePlaceId","mapboxPlaceId","latitude","longitude",
       "businessCategoryId","businessProfileJson","capabilitiesJson",
       "professionCodesJson",
       "placeCity","placeState","placeNeighborhood","placePostcode","placeCategory",
       "createdAt","updatedAt")
    VALUES (?,?,?,?,?,'PENDING',?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
  `)
    .bind(
      id,
      user.id,
      storeName,
      storeAddress,
      storePhone,
      requestType,
      sourcePlaceId,
      mapboxPlaceId,
      latitude,
      longitude,
      categoryId,
      JSON.stringify(profile),
      JSON.stringify(capabilities),
      JSON.stringify(professionCodes),
      placeCity || null,
      placeState || null,
      placeNeighborhood || null,
      placePostcode || null,
      placeCategory || category.groupName,
      now,
      now,
    )
    .run();
  if (!result.meta.changes) {
    return response(json, { error: 'Você já tem uma solicitação em análise.' }, 409);
  }
  return response(
    json,
    {
      id,
      storeName,
      storeAddress,
      storePhone,
      status: 'PENDING',
      requestType,
      businessCategoryId: categoryId,
      capabilities,
      professionCodes,
      reviewReason: null,
      createdAt: now,
      reviewedAt: null,
    },
    201,
  );
}

export async function handleStoreOnboardingRequest(
  request: Request,
  env: StoreOnboardingEnvironment,
  path: string,
  user: StoreOnboardingUser,
  json: JsonResponse,
): Promise<Response | null> {
  if (path === '/client/service-professions' && request.method === 'GET') {
    if (user.role !== 'CLIENT') {
      return response(json, { error: 'Acesso negado.' }, 403);
    }
    return getServiceProfessions(request, env, json);
  }
  if (path === '/client/service-offerings' && request.method === 'GET') {
    if (user.role !== 'CLIENT') {
      return response(json, { error: 'Acesso negado.' }, 403);
    }
    return getServiceOfferings(request, env, json);
  }
  if (!path.startsWith('/provider/store-onboarding')) return null;
  if (!isProvider(user)) return response(json, { error: 'Acesso negado.' }, 403);

  if (path === '/provider/store-onboarding/catalog' && request.method === 'GET') {
    return getBusinessCatalog(env, json);
  }
  if (
    path === '/provider/store-onboarding/professions' &&
    request.method === 'GET'
  ) {
    return getServiceProfessions(request, env, json);
  }
  if (path === '/provider/store-onboarding/places' && request.method === 'GET') {
    return suggestPlaces(request, env, json);
  }
  const retrieveMatch = path.match(
    /^\/provider\/store-onboarding\/places\/([^/]+)$/,
  );
  if (retrieveMatch && request.method === 'GET') {
    let mapboxPlaceId: string;
    try {
      mapboxPlaceId = decodeURIComponent(retrieveMatch[1]!);
    } catch {
      return response(json, { error: 'Seleção de endereço inválida.' }, 400);
    }
    return retrievePlace(request, env, json, mapboxPlaceId);
  }
  if (
    path === '/provider/store-onboarding/requests' &&
    request.method === 'POST'
  ) {
    return submitOnboardingRequest(request, env, user, json);
  }
  return response(json, { error: 'Rota de cadastro não encontrada.' }, 404);
}
