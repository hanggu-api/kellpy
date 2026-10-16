export interface WorkerEnvironment {
  VPS_API_BASE_URL: string;
  VPS_AUTOCOMPLETE_API_URL: string;
  VPS_AUTOCOMPLETE_SECRET: string;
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
] as const;

type ContentRoute = {
  upstreamPath: string;
  queryKeys: readonly string[];
  requiresAuth: boolean;
  validate: (params: URLSearchParams) => string | null;
  publicAsset?: boolean;
};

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
    validate: () => null,
  };
}

function buildApiUrl(env: WorkerEnvironment, path: string): URL | null {
  try {
    const baseUrl = new URL(env.VPS_API_BASE_URL);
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

function autocompleteUrl(env: WorkerEnvironment): URL | null {
  try {
    const url = new URL(env.VPS_AUTOCOMPLETE_API_URL);
    if (
      url.protocol !== 'https:' ||
      url.username ||
      url.password ||
      url.search ||
      url.hash
    ) {
      return null;
    }
    return url;
  } catch {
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
      if (!env.VPS_AUTOCOMPLETE_SECRET?.trim()) {
        return jsonResponse(
          { error: 'Busca indisponível no momento.' },
          503,
          cors,
        );
      }

      const upstreamUrl = autocompleteUrl(env);
      if (!upstreamUrl) {
        return jsonResponse(
          { error: 'Busca indisponível no momento.' },
          503,
          cors,
        );
      }
      if (
        !forwardQuery(
          requestUrl.searchParams,
          upstreamUrl,
          forwardedAutocompleteKeys,
        )
      ) {
        return jsonResponse({ error: 'Parâmetros inválidos.' }, 400, cors);
      }

      const upstreamHeaders = new Headers({
        Accept: 'application/json',
        Authorization: authorization,
        'X-Autocomplete-Worker-Secret': env.VPS_AUTOCOMPLETE_SECRET,
      });
      return proxy(upstreamUrl, upstreamHeaders, cors, false);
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

    const upstreamUrl = buildApiUrl(env, route.upstreamPath);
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
    return proxy(upstreamUrl, upstreamHeaders, cors, route.publicAsset ?? false);
  },
};

async function proxy(
  url: URL,
  requestHeaders: Headers,
  cors: Headers,
  publicAsset: boolean,
): Promise<Response> {
  try {
    const upstream = await fetch(url, {
      method: 'GET',
      headers: requestHeaders,
      redirect: 'manual',
      signal: AbortSignal.timeout(10_000),
    });
    if (upstream.status >= 300 && upstream.status < 400 && upstream.status !== 304) {
      return jsonResponse(
        { error: 'Conteúdo indisponível no momento.' },
        502,
        cors,
      );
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
