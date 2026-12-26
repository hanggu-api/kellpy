export interface WorkerEnvironment {
  DB: D1Database;
  MENU_IMAGES: R2Bucket;
  PRIMARY_API: Fetcher;
  ALLOWED_ORIGINS: string;
}

const apiPrefix = '/api/v1';
const autocompletePath = `${apiPrefix}/geo/places/autocomplete`;
const allowedFoodCategories = new Set([
  'restaurant',
  'fast_food',
  'burger',
  'pizza',
  'cafe',
  'bakery',
  'ice_cream',
  'pub',
  'food_court',
  'acai',
  'espetinho',
]);
const forwardedAutocompleteKeys = [
  'input',
  'sessionToken',
  'language',
  'region',
  'lat',
  'lng',
  'radius',
  'placeOffset',
  'kind',
] as const;

type ContentRoute = {
  upstreamPath: string;
  queryKeys: readonly string[];
  requiresAuth: boolean;
  validate: (params: URLSearchParams) => string | null;
  publicAsset?: boolean;
  assetPath?: string;
};

interface PlaceMenuCatalog {
  placeKey: string;
  name: string;
  lat: number | null;
  lng: number | null;
  source: string;
  sourceLabel: string | null;
}

interface PlaceMenuCatalogChunk {
  payload: string;
}

interface PlaceMenuCatalogImage {
  imageFile: string;
  imageUrl: string;
  imageVariants: string;
}

interface ImportedPlace {
  id: string;
  name: string;
  address: string | null;
  category: string | null;
  lat: number;
  lng: number;
  phone: string | null;
  website: string | null;
  openNow: number | boolean | null;
  storeImageUrl: string | null;
}

interface PlaceMenuItem {
  productKey: string;
  name: string;
  description: string;
  price: string;
  priceCents: number | null;
  priceOriginal: string | null;
  imageUrl: string | null;
  imageVariants: Record<MenuImageVariant, string> | null;
  optionGroups: Array<{
    id: string;
    name: string;
    required: boolean;
    maxSelections: number;
    options: Array<{ id: string; name: string; priceCents: number }>;
  }>;
}

const menuImageVariantNames = [
  'thumb',
  'small',
  'medium',
  'large',
  'thumb_2x',
  'small_2x',
  'medium_2x',
  'large_2x',
] as const;
type MenuImageVariant = (typeof menuImageVariantNames)[number];
type MenuImageLinks = {
  imageUrl: string;
  variants: Record<MenuImageVariant, string>;
};

const menuImageUrlPrefix =
  'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/';
const menuImageFilePattern =
  /^[A-Za-z0-9][A-Za-z0-9_-]*\.(?:jpg|jpeg|png|webp)$/i;

const contentRoutes: Record<string, ContentRoute> = {
  [`${apiPrefix}/geo/places/menu`]: {
    upstreamPath: '/geo/places/menu',
    queryKeys: ['placeId', 'name', 'lat', 'lng'],
    requiresAuth: true,
    validate: validatePlaceQuery,
  },
  [`${apiPrefix}/geo/places/profile`]: {
    upstreamPath: '/geo/places/profile',
    queryKeys: ['placeId', 'name', 'address', 'lat', 'lng'],
    requiresAuth: true,
    validate: validatePlaceQuery,
  },
  [`${apiPrefix}/geo/places/details`]: {
    upstreamPath: '/geo/places/details',
    queryKeys: ['placeId', 'sessionToken'],
    requiresAuth: true,
    validate: validatePlaceDetailsQuery,
  },
  [`${apiPrefix}/food/nearby`]: {
    upstreamPath: '/food/nearby',
    queryKeys: ['lat', 'lng', 'radiusKm', 'q', 'category'],
    requiresAuth: true,
    validate: validateFoodQuery,
  },
  [`${apiPrefix}/pharmacies/nearby`]: {
    upstreamPath: '/pharmacies/nearby',
    queryKeys: ['lat', 'lng', 'radiusKm'],
    requiresAuth: true,
    validate: validatePharmacyQuery,
  },
  [`${apiPrefix}/pharmacies/medicines`]: {
    upstreamPath: '/pharmacies/medicines',
    queryKeys: ['q'],
    requiresAuth: true,
    validate: validateMedicineSearchQuery,
  },
};

function corsHeaders(request: Request, env: WorkerEnvironment): Headers | null {
  const headers = new Headers({
    'Access-Control-Allow-Headers': 'Authorization, Content-Type',
    'Access-Control-Allow-Methods': 'GET, OPTIONS',
    'Access-Control-Max-Age': '600',
    'Access-Control-Expose-Headers': 'ETag, Last-Modified, X-Request-Id',
    Vary: 'Origin',
  });
  const origin = request.headers.get('Origin');
  if (!origin) return headers;

  const allowedOrigins = (env.ALLOWED_ORIGINS ?? '')
    .split(',')
    .map((value) => value.trim())
    .filter(Boolean);
  if (!allowedOrigins.includes(origin)) return null;

  headers.set('Access-Control-Allow-Origin', origin);
  return headers;
}

function jsonResponse(
  body: Record<string, unknown>,
  status: number,
  headers = new Headers(),
): Response {
  headers.set('Cache-Control', 'no-store');
  headers.set('Content-Type', 'application/json; charset=utf-8');
  return new Response(JSON.stringify(body), { status, headers });
}

function queryValue(params: URLSearchParams, key: string): string | null {
  const values = params.getAll(key);
  if (values.length > 1) return null;
  return values[0] ?? null;
}

function validCoordinatePair(
  params: URLSearchParams,
  required: boolean,
): string | null {
  const lat = queryValue(params, 'lat');
  const lng = queryValue(params, 'lng');
  if ((lat === null) !== (lng === null) || (required && lat === null)) {
    return 'Coordenadas inválidas.';
  }
  if (lat === null || lng === null) return null;
  const numericLat = Number(lat);
  const numericLng = Number(lng);
  if (
    !lat.trim() ||
    !lng.trim() ||
    !Number.isFinite(numericLat) ||
    !Number.isFinite(numericLng) ||
    numericLat < -90 ||
    numericLat > 90 ||
    numericLng < -180 ||
    numericLng > 180
  ) {
    return 'Coordenadas inválidas.';
  }
  return null;
}

function validatePlaceQuery(params: URLSearchParams): string | null {
  const placeId = queryValue(params, 'placeId');
  if (!placeId?.trim() || placeId.length > 300) {
    return 'Lugar não informado.';
  }
  for (const key of ['name', 'address']) {
    const value = queryValue(params, key);
    if (value !== null && value.length > 500) return 'Parâmetro muito longo.';
  }
  return validCoordinatePair(params, false);
}

function validatePlaceDetailsQuery(params: URLSearchParams): string | null {
  const placeId = queryValue(params, 'placeId');
  const sessionToken = queryValue(params, 'sessionToken');
  if (!placeId?.trim() || placeId.length > 300) {
    return 'Lugar não informado.';
  }
  if (sessionToken !== null && sessionToken.length > 200) {
    return 'Parâmetro muito longo.';
  }
  return null;
}

function validateAutocomplete(params: URLSearchParams): string | null {
  const input = queryValue(params, 'input');
  if (input === null || input.length > 160) return 'Texto de busca inválido.';
  const kind = queryValue(params, 'kind');
  if (kind !== null && kind !== 'address') return 'Tipo de busca inválido.';

  for (const key of ['sessionToken', 'language', 'region']) {
    const value = queryValue(params, key);
    if (value !== null && value.length > 200) return 'Parâmetro muito longo.';
  }

  const coordinateError = validCoordinatePair(params, false);
  if (coordinateError) return coordinateError;
  const radius = queryValue(params, 'radius');
  if (radius !== null) {
    const value = Number(radius);
    if (!Number.isFinite(value) || value <= 0 || value > 50000) {
      return 'Raio de busca inválido.';
    }
  }
  const offset = queryValue(params, 'placeOffset');
  if (offset !== null) {
    const value = Number(offset);
    if (!Number.isSafeInteger(value) || value < 0 || value > 1000) {
      return 'Página de resultados inválida.';
    }
  }
  return null;
}

function validateRadius(
  params: URLSearchParams,
  maximum: number,
): string | null {
  const radius = queryValue(params, 'radiusKm');
  if (radius === null) return null;
  const value = Number(radius);
  if (!Number.isFinite(value) || value <= 0 || value > maximum) {
    return 'Raio de busca inválido.';
  }
  return null;
}

function validateFoodQuery(params: URLSearchParams): string | null {
  const coordinateError = validCoordinatePair(params, true);
  if (coordinateError) return coordinateError;
  const radiusError = validateRadius(params, 100);
  if (radiusError) return radiusError;
  const query = queryValue(params, 'q');
  if (query !== null && query.length > 100) return 'Texto de busca muito longo.';
  const category = queryValue(params, 'category');
  if (category !== null && !allowedFoodCategories.has(category)) {
    return 'Categoria inválida.';
  }
  return null;
}

function validatePharmacyQuery(params: URLSearchParams): string | null {
  return (
    validCoordinatePair(params, true) ??
    validateRadius(params, 100)
  );
}

function validateMedicineSearchQuery(params: URLSearchParams): string | null {
  const query = queryValue(params, 'q');
  if (query !== null && query.length > 100) return 'Texto de busca muito longo.';
  return null;
}

function normalizePlaceName(value: string): string {
  return value
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .trim();
}

function placeNameSimilarity(left: string, right: string): number {
  const a = normalizePlaceName(left);
  const b = normalizePlaceName(right);
  if (!a || !b) return 0;
  if (a === b) return 1;
  if (a.includes(b) || b.includes(a)) return 0.85;
  const leftTokens = new Set(a.split(' ').filter((word) => word.length >= 3));
  const rightTokens = new Set(b.split(' ').filter((word) => word.length >= 3));
  if (leftTokens.size === 0 || rightTokens.size === 0) return 0;
  let intersection = 0;
  for (const word of leftTokens) {
    if (rightTokens.has(word)) intersection++;
  }
  return intersection / Math.min(leftTokens.size, rightTokens.size);
}

function distanceKm(
  lat1: number,
  lng1: number,
  lat2: number,
  lng2: number,
): number {
  const radians = (degrees: number) => degrees * Math.PI / 180;
  const latDelta = radians(lat2 - lat1);
  const lngDelta = radians(lng2 - lng1);
  const value =
    Math.sin(latDelta / 2) ** 2 +
    Math.cos(radians(lat1)) *
      Math.cos(radians(lat2)) *
      Math.sin(lngDelta / 2) ** 2;
  return 6371 * 2 * Math.atan2(Math.sqrt(value), Math.sqrt(1 - value));
}

function parsePriceCents(raw: string): number | null {
  const normalized = raw.trim().replace(/^R\$\s*/i, '').replace(/\s/g, '');
  if (!/^\d+(?:\.\d{3})*(?:,\d{1,2})?$/.test(normalized)) return null;
  const cents = Number(normalized.replace(/\./g, '').replace(',', '.')) * 100;
  return Number.isSafeInteger(Math.round(cents)) && cents > 0
    ? Math.round(cents)
    : null;
}

function parseMenuOptionGroups(
  raw: unknown,
  categoryIndex: number,
  itemIndex: number,
): PlaceMenuItem['optionGroups'] {
  if (!Array.isArray(raw)) return [];
  const groups: PlaceMenuItem['optionGroups'] = [];
  for (const [groupIndex, rawGroup] of raw.entries()) {
    if (!rawGroup || typeof rawGroup !== 'object') continue;
    const group = rawGroup as Record<string, unknown>;
    if (typeof group.name !== 'string' || !Array.isArray(group.options)) continue;
    const options: PlaceMenuItem['optionGroups'][number]['options'] = [];
    for (const [optionIndex, rawOption] of group.options.entries()) {
      if (!rawOption || typeof rawOption !== 'object') continue;
      const option = rawOption as Record<string, unknown>;
      if (typeof option.name !== 'string') continue;
      options.push({
        id: `${categoryIndex}:${itemIndex}:${groupIndex}:${optionIndex}`,
        name: option.name,
        priceCents: parsePriceCents(
          typeof option.price === 'string' ? option.price : 'R$ 0,00',
        ) ?? 0,
      });
    }
    if (options.length === 0) continue;
    const maxSelections =
      typeof group.maxSelections === 'number' &&
      Number.isInteger(group.maxSelections) &&
      group.maxSelections > 0
        ? Math.min(group.maxSelections, options.length)
        : 1;
    groups.push({
      id: `${categoryIndex}:${itemIndex}:${groupIndex}`,
      name: group.name,
      required: group.required === true,
      maxSelections,
      options,
    });
  }
  return groups;
}

function isJsonObject(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function menuImageFiles(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  const files = new Set<string>();
  for (const rawCategory of raw) {
    if (!isJsonObject(rawCategory) || !Array.isArray(rawCategory.items)) {
      continue;
    }
    for (const rawItem of rawCategory.items) {
      if (!isJsonObject(rawItem) || typeof rawItem.imageFile !== 'string') {
        continue;
      }
      const file = rawItem.imageFile.trim();
      if (file) files.add(file);
    }
  }
  return [...files];
}

async function getMenuImageLinks(
  env: WorkerEnvironment,
  files: string[],
): Promise<Map<string, MenuImageLinks>> {
  const safeFiles = [...new Set(files.filter((file) => menuImageFilePattern.test(file)))];
  const batches: string[][] = [];
  for (let offset = 0; offset < safeFiles.length; offset += 80) {
    batches.push(safeFiles.slice(offset, offset + 80));
  }

  const results = await Promise.all(
    batches.map((batch) =>
      env.DB.prepare(
        'SELECT "imageFile","imageUrl","imageVariants" ' +
          'FROM "PlaceMenuCatalogImage" ' +
          `WHERE "imageFile" IN (${batch.map(() => '?').join(',')})`,
      ).bind(...batch).all<PlaceMenuCatalogImage>(),
    ),
  );
  const links = new Map<string, MenuImageLinks>();
  for (const row of results.flatMap((result) => result.results)) {
    let rawVariants: unknown;
    try {
      rawVariants = JSON.parse(row.imageVariants);
    } catch {
      throw new Error(`Variantes R2 inválidas no D1 para ${row.imageFile}`);
    }
    if (!isJsonObject(rawVariants)) {
      throw new Error(`Variantes R2 inválidas no D1 para ${row.imageFile}`);
    }

    const baseName = row.imageFile.slice(0, row.imageFile.lastIndexOf('.'));
    const variants = {} as Record<MenuImageVariant, string>;
    for (const variant of menuImageVariantNames) {
      const expectedUrl =
        `${menuImageUrlPrefix}${baseName}_${variant}.webp`;
      if (rawVariants[variant] !== expectedUrl) {
        throw new Error(`URL R2 inválida no D1 para ${row.imageFile}`);
      }
      variants[variant] = expectedUrl;
    }
    if (row.imageUrl !== variants.medium) {
      throw new Error(`URL principal R2 inválida no D1 para ${row.imageFile}`);
    }
    links.set(row.imageFile, { imageUrl: row.imageUrl, variants });
  }
  return links;
}

function parseMenuCategories(
  raw: unknown,
  imageLinks: ReadonlyMap<string, MenuImageLinks>,
) {
  if (!Array.isArray(raw)) return [];
  const categories: Array<{ name: string; items: PlaceMenuItem[] }> = [];
  for (const [categoryIndex, rawCategory] of raw.entries()) {
    if (!rawCategory || typeof rawCategory !== 'object') continue;
    const category = rawCategory as Record<string, unknown>;
    if (typeof category.name !== 'string' || !Array.isArray(category.items)) {
      continue;
    }
    const items: PlaceMenuItem[] = [];
    for (const [itemIndex, rawItem] of category.items.entries()) {
      if (!rawItem || typeof rawItem !== 'object') continue;
      const item = rawItem as Record<string, unknown>;
      if (typeof item.name !== 'string') continue;
      const price = typeof item.price === 'string' ? item.price : '';
      const imageFile =
        typeof item.imageFile === 'string' ? item.imageFile.trim() : '';
      const image = imageFile ? imageLinks.get(imageFile) : null;
      items.push({
        productKey: `${categoryIndex}:${itemIndex}`,
        name: item.name,
        description:
          typeof item.description === 'string' ? item.description : '',
        price,
        priceCents: parsePriceCents(price),
        priceOriginal:
          typeof item.priceOriginal === 'string' && item.priceOriginal
            ? item.priceOriginal
            : null,
        imageUrl: image?.imageUrl ?? null,
        imageVariants: image?.variants ?? null,
        optionGroups: parseMenuOptionGroups(
          item.optionGroups,
          categoryIndex,
          itemIndex,
        ),
      });
    }
    if (items.length > 0) categories.push({ name: category.name, items });
  }
  return categories;
}

async function getPlaceMenu(
  env: WorkerEnvironment,
  params: URLSearchParams,
): Promise<Record<string, unknown>> {
  const catalogsResult = await env.DB.prepare(
    'SELECT "placeKey", "name", "lat", "lng", "source", "sourceLabel" ' +
      'FROM "PlaceMenuCatalog" WHERE "active" = 1',
  ).all<PlaceMenuCatalog>();
  const catalogs = catalogsResult.results;
  const placeId = queryValue(params, 'placeId') ?? '';
  const fallbackName = queryValue(params, 'name') ?? '';
  const lat = queryValue(params, 'lat');
  const lng = queryValue(params, 'lng');
  const catalogMatch = /^catalog:place:(.+)$/.exec(placeId);
  const bareId = catalogMatch ? catalogMatch[1] : placeId;
  let match =
    catalogs.find((catalog) => catalog.placeKey === placeId) ??
    catalogs.find((catalog) => catalog.placeKey === `catalog:place:${bareId}`) ??
    catalogs.find((catalog) => catalog.placeKey.endsWith(`:${bareId}`)) ??
    null;

  if (!match && fallbackName && lat !== null && lng !== null) {
    const requestedLat = Number(lat);
    const requestedLng = Number(lng);
    let best: { catalog: PlaceMenuCatalog; score: number } | null = null;
    for (const catalog of catalogs) {
      if (catalog.lat === null || catalog.lng === null) continue;
      if (
        distanceKm(requestedLat, requestedLng, catalog.lat, catalog.lng) >
        0.2
      ) {
        continue;
      }
      const score = placeNameSimilarity(fallbackName, catalog.name);
      if (score >= 0.6 && (best === null || score > best.score)) {
        best = { catalog, score };
      }
    }
    match = best?.catalog ?? null;
  }

  if (!match) {
    return {
      placeKey: null,
      source: null,
      sourceLabel: null,
      categories: [],
      itemCount: 0,
    };
  }

  const chunkResult = await env.DB.prepare(
    'SELECT "payload" FROM "PlaceMenuCatalogChunk" ' +
      'WHERE "placeKey" = ? ORDER BY "chunkIndex" ASC',
  ).bind(match.placeKey).all<PlaceMenuCatalogChunk>();
  if (chunkResult.results.length === 0) {
    throw new Error('Catálogo sem conteúdo no D1');
  }
  const payload = JSON.parse(
    chunkResult.results.map((chunk) => chunk.payload).join(''),
  ) as { source?: unknown; sourceLabel?: unknown; categories?: unknown };
  const imageFiles = menuImageFiles(payload.categories);
  const imageLinks = await getMenuImageLinks(env, imageFiles);
  const missingImageFiles = imageFiles.filter((file) => !imageLinks.has(file));
  if (missingImageFiles.length > 0) {
    console.warn('Imagens do catálogo sem URLs R2 no D1', {
      placeKey: match.placeKey,
      count: missingImageFiles.length,
      imageFiles: missingImageFiles.slice(0, 20),
    });
  }
  const categories = parseMenuCategories(payload.categories, imageLinks);

  return {
    placeKey: match.placeKey,
    name: match.name,
    source: typeof payload.source === 'string' ? payload.source : match.source,
    sourceLabel:
      typeof payload.sourceLabel === 'string'
        ? payload.sourceLabel
        : match.sourceLabel,
    categories,
    itemCount: categories.reduce((count, category) => count + category.items.length, 0),
  };
}

function getPharmacyMedicineRoute(pathname: string): ContentRoute | null {
  const prefix = `${apiPrefix}/pharmacies/medicines/`;
  const suffix = '/nearby';
  if (!pathname.startsWith(prefix) || !pathname.endsWith(suffix)) return null;

  let medicineId: string;
  try {
    medicineId = decodeURIComponent(
      pathname.slice(prefix.length, -suffix.length),
    );
  } catch {
    return null;
  }
  if (!/^[A-Za-z0-9_-]{1,100}$/.test(medicineId)) return null;

  return {
    upstreamPath: `/pharmacies/medicines/${encodeURIComponent(medicineId)}/nearby`,
    queryKeys: ['lat', 'lng', 'radiusKm'],
    requiresAuth: true,
    validate: validatePharmacyQuery,
  };
}

function getMenuPhotoRoute(pathname: string): ContentRoute | null {
  const prefix = `${apiPrefix}/geo/places/menu/photo/`;
  if (!pathname.startsWith(prefix)) return null;

  let file: string;
  try {
    file = decodeURIComponent(pathname.slice(prefix.length));
  } catch {
    return null;
  }
  if (
    !/^[A-Za-z0-9][A-Za-z0-9._-]{0,254}$/.test(file) ||
    file === '.' ||
    file === '..'
  ) {
    return null;
  }
  return {
    upstreamPath: `/geo/places/menu/photo/${encodeURIComponent(file)}`,
    queryKeys: [],
    requiresAuth: false,
    publicAsset: true,
    assetPath: `menu-images/${file}`,
    validate: () => null,
  };
}

function buildApiUrl(base: string, path: string): URL | null {
  try {
    const baseUrl = new URL(base);
    if (
      baseUrl.protocol !== 'https:' ||
      baseUrl.username ||
      baseUrl.password ||
      baseUrl.search ||
      baseUrl.hash
    ) {
      return null;
    }
    baseUrl.pathname = `${baseUrl.pathname.replace(/\/+$/, '')}/`;
    return new URL(path.replace(/^\/+/, ''), baseUrl);
  } catch {
    return null;
  }
}

function primaryApiUrl(path: string): URL | null {
  return buildApiUrl('https://primary-api.internal/api/v1', path);
}

async function getLocalPlaceAutocomplete(
  env: WorkerEnvironment,
  params: URLSearchParams,
  cors: Headers,
): Promise<Response | null> {
  const input = queryValue(params, 'input')?.trim() ?? '';
  if (input.length < 3) return null;

  const normalizedInput = input.normalize('NFD').replace(/[\u0300-\u036f]/g, '');
  const like = `%${normalizedInput}%`;
  const likeLower = `%${normalizedInput.toLowerCase()}%`;
  const lat = Number(queryValue(params, 'lat') ?? '-5.5266');
  const lng = Number(queryValue(params, 'lng') ?? '-47.4777');
  const radius = Math.min(
    Math.max(Number(queryValue(params, 'radius') ?? '50000') || 50000, 1000),
    50000,
  );

  try {
    const result = await env.DB.prepare(
      `SELECT p."id", p."name", p."address", p."category", p."lat", p."lng",
              p."phone", p."website", p."openNow",
              COALESCE(NULLIF(TRIM(s."heroImage"), ''), NULLIF(TRIM(s."coverImage"), ''),
                       NULLIF(TRIM(p."imageUrl"), '')) AS "storeImageUrl"
       FROM "ImportedPlace" p
       LEFT JOIN "Store" s ON s."placeId" = p."id" AND s."status" = 'active'
       WHERE (p."active" = 1 OR p."active" = '1')
         AND (p."name" LIKE ? OR p."address" LIKE ? OR p."category" LIKE ?
           OR lower(p."name") LIKE ? OR lower(p."address") LIKE ? OR lower(p."category") LIKE ?)
       LIMIT 50`,
    )
      .bind(like, like, like, likeLower, likeLower, likeLower)
      .all<ImportedPlace>();

    const predictions = result.results
      .filter(
        (place) =>
          Number.isFinite(Number(place.lat)) &&
          Number.isFinite(Number(place.lng)) &&
          distanceKm(lat, lng, Number(place.lat), Number(place.lng)) * 1000 <= radius,
      )
      .map((place) => {
        const placeLat = Number(place.lat);
        const placeLng = Number(place.lng);
        const phone = place.phone?.trim() || null;
        const website = place.website?.trim() || null;
        const digits = phone?.replace(/\D/g, '') ?? '';
        const openNow =
          place.openNow == null
            ? null
            : place.openNow === true || Number(place.openNow) === 1;
        return {
          place_id: `catalog:place:${place.id}`,
          description: [place.name, place.address].filter(Boolean).join(', '),
          structured_formatting: {
            main_text: place.name,
            secondary_text: place.address ?? '',
          },
          distance_meters: Math.round(distanceKm(lat, lng, placeLat, placeLng) * 1000),
          types: [place.category ?? 'establishment'],
          source: 'catalog',
          meta: {
            lat: placeLat,
            lng: placeLng,
            kind: 'place',
            phone,
            website,
            storeImageUrl: place.storeImageUrl,
            openNow,
          },
          actions: {
            rideHere: true,
            ...(digits.length >= 10
              ? {
                  whatsapp: `https://wa.me/${digits.startsWith('55') ? digits : `55${digits}`}`,
                }
              : {}),
            ...(phone ? { phone } : {}),
            ...(website ? { websiteUrl: website } : {}),
          },
        };
      })
      .sort((left, right) => left.distance_meters - right.distance_meters)
      .slice(0, 10);

    if (predictions.length === 0) return null;
    return jsonResponse({
      predictions,
      provider: 'catalog',
      nlp: {
        kind: 'place',
        category: predictions[0]?.types[0] ?? null,
        confidence: 1,
        source: 'catalog',
      },
      notice: null,
    }, 200, cors);
  } catch (error) {
    console.error('Falha ao consultar o catálogo local de lugares', error);
    return null;
  }
}

function copyResponseHeaders(
  upstream: Response,
  cors: Headers,
  publicAsset: boolean,
): Headers {
  const headers = new Headers(cors);
  for (const key of [
    'content-type',
    'etag',
    'last-modified',
    'x-request-id',
    'ratelimit-limit',
    'ratelimit-remaining',
  ]) {
    const value = upstream.headers.get(key);
    if (value) headers.set(key, value);
  }
  const cacheControl = upstream.headers.get('cache-control');
  if (
    publicAsset &&
    cacheControl &&
    /^public\s*,\s*max-age=\d+(?:\s*,.*)?$/i.test(cacheControl)
  ) {
    headers.set('Cache-Control', cacheControl);
  } else {
    headers.set('Cache-Control', 'no-store');
  }
  return headers;
}

function forwardQuery(
  source: URLSearchParams,
  target: URL,
  keys: readonly string[],
): boolean {
  for (const key of keys) {
    const values = source.getAll(key);
    if (values.length > 1) return false;
    if (values.length === 1) target.searchParams.set(key, values[0]);
  }
  return true;
}

export default {
  async fetch(request: Request, env: WorkerEnvironment): Promise<Response> {
    const requestUrl = new URL(request.url);
    const contentRoute =
      contentRoutes[requestUrl.pathname] ??
      getPharmacyMedicineRoute(requestUrl.pathname) ??
      getMenuPhotoRoute(requestUrl.pathname);
    const isAutocomplete = requestUrl.pathname === autocompletePath;
    const cors = corsHeaders(request, env);
    if (!cors) return jsonResponse({ error: 'Origem não permitida.' }, 403);
    if (!isAutocomplete && !contentRoute) {
      return jsonResponse({ error: 'Rota não encontrada.' }, 404, cors);
    }

    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: cors });
    }
    if (request.method !== 'GET') {
      cors.set('Allow', 'GET, OPTIONS');
      return jsonResponse({ error: 'Método não permitido.' }, 405, cors);
    }

    if (isAutocomplete) {
      const validationError = validateAutocomplete(requestUrl.searchParams);
      if (validationError) {
        return jsonResponse({ error: validationError }, 400, cors);
      }
      const authorization = request.headers.get('Authorization') ?? '';
      if (!authorization.startsWith('Bearer ') || authorization.length <= 7) {
        return jsonResponse({ error: 'Autenticação necessária.' }, 401, cors);
      }

      const upstreamUrl = primaryApiUrl('/geo/places/autocomplete');
      if (!upstreamUrl) {
        return jsonResponse(
          { error: 'Busca indisponível no momento.' },
          503,
          cors,
        );
      }

      if (!forwardQuery(
        requestUrl.searchParams,
        upstreamUrl,
        forwardedAutocompleteKeys,
      )) {
        return jsonResponse({ error: 'Parâmetros inválidos.' }, 400, cors);
      }

      const upstreamHeaders = new Headers({
        Accept: 'application/json',
        Authorization: authorization,
      });
      return proxy(
        upstreamUrl,
        upstreamHeaders,
        cors,
        false,
        undefined,
        undefined,
        () => getLocalPlaceAutocomplete(env, requestUrl.searchParams, cors),
        (input, init) => env.PRIMARY_API.fetch(input, init),
      );
    }

    const route = contentRoute!;
    const validationError = route.validate(requestUrl.searchParams);
    if (validationError) {
      return jsonResponse({ error: validationError }, 400, cors);
    }
    const authorization = request.headers.get('Authorization') ?? '';
    if (
      route.requiresAuth &&
      (!authorization.startsWith('Bearer ') || authorization.length <= 7)
    ) {
      return jsonResponse({ error: 'Autenticação necessária.' }, 401, cors);
    }

    if (requestUrl.pathname === `${apiPrefix}/geo/places/menu`) {
      try {
        return jsonResponse(await getPlaceMenu(env, requestUrl.searchParams), 200, cors);
      } catch (error) {
        console.error('Falha ao carregar cardápio do D1', error);
        return jsonResponse(
          { error: 'Não foi possível carregar o cardápio agora.' },
          503,
          cors,
        );
      }
    }

    if (route.assetPath) {
      try {
        const asset = await env.MENU_IMAGES.get(route.assetPath);
        if (!asset) {
          return jsonResponse({ error: 'Imagem não encontrada.' }, 404, cors);
        }
        const etag = asset.httpEtag;
        const ifNoneMatch = request.headers.get('If-None-Match');
        if (etag && ifNoneMatch?.split(',').some((value) =>
          value.trim().replace(/^W\//, '') === etag
        )) {
          const headers = new Headers(cors);
          headers.set('ETag', etag);
          headers.set('Cache-Control', 'public, max-age=604800');
          return new Response(null, { status: 304, headers });
        }
        const headers = new Headers(cors);
        headers.set(
          'Content-Type',
          asset.httpMetadata?.contentType ?? 'application/octet-stream',
        );
        headers.set('Cache-Control', 'public, max-age=604800');
        if (etag) headers.set('ETag', etag);
        if (asset.size !== undefined) {
          headers.set('Content-Length', String(asset.size));
        }
        return new Response(asset.body, { status: 200, headers });
      } catch (error) {
        console.error('Falha ao carregar imagem do catálogo', error);
        return jsonResponse(
          { error: 'Não foi possível carregar a imagem agora.' },
          503,
          cors,
        );
      }
    }

    const upstreamUrl = primaryApiUrl(route.upstreamPath);
    if (!upstreamUrl) {
      return jsonResponse(
        { error: 'Conteúdo indisponível no momento.' },
        503,
        cors,
      );
    }
    if (!forwardQuery(requestUrl.searchParams, upstreamUrl, route.queryKeys)) {
      return jsonResponse({ error: 'Parâmetros inválidos.' }, 400, cors);
    }

    const upstreamHeaders = new Headers({ Accept: '*/*' });
    if (route.requiresAuth) upstreamHeaders.set('Authorization', authorization);
    if (route.publicAsset) {
      for (const header of ['If-None-Match', 'If-Modified-Since']) {
        const value = request.headers.get(header);
        if (value) upstreamHeaders.set(header, value);
      }
    }
    const fetcher = (input: RequestInfo | URL, init?: RequestInit) =>
      env.PRIMARY_API.fetch(input, init);
    return proxy(
      upstreamUrl,
      upstreamHeaders,
      cors,
      route.publicAsset ?? false,
      undefined,
      undefined,
      undefined,
      fetcher,
    );
  },
};

async function proxy(
  url: URL,
  requestHeaders: Headers,
  cors: Headers,
  publicAsset: boolean,
  fallbackUrl?: URL,
  fallbackHeaders?: Headers,
  fallbackOnError?: () => Promise<Response | null>,
  fetcher: typeof fetch = fetch,
): Promise<Response> {
  try {
    let upstream = await fetcher(url, {
      method: 'GET',
      headers: requestHeaders,
      redirect: 'manual',
      signal: AbortSignal.timeout(10_000),
    });
    if (upstream.status === 404 && fallbackUrl && fallbackHeaders) {
      upstream = await fetcher(fallbackUrl, {
        method: 'GET',
        headers: fallbackHeaders,
        redirect: 'manual',
        signal: AbortSignal.timeout(10_000),
      });
    }
    if (upstream.status >= 500 && fallbackOnError) {
      const localResponse = await fallbackOnError();
      if (localResponse) return localResponse;
    }
    if (
      upstream.status >= 300 &&
      upstream.status < 400 &&
      upstream.status !== 304
    ) {
      return jsonResponse({ error: 'Conteúdo indisponível no momento.' }, 502, cors);
    }
    return new Response(upstream.body, {
      status: upstream.status,
      headers: copyResponseHeaders(upstream, cors, publicAsset),
    });
  } catch {
    return jsonResponse(
      { error: 'Conteúdo indisponível no momento. Tente novamente.' },
      502,
      cors,
    );
  }
}
