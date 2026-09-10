import logger from './logger';

// Provedor de mapas gratuito (custo zero): OpenStreetMap via Nominatim
// (geocoding + autocomplete) e OSRM demo (rotas por ruas).
// Politica de uso: https://operations.osmfoundation.org/policies/nominatim/
// - User-Agent identificando o app (obrigatorio);
// - no maximo 1 req/s no Nominatim (aqui com throttle interno);
// - cache em memoria para nao repetir chamadas;
// - sem dados pessoais na URL (apenas coordenadas e texto de busca).

const NOMINATIM_BASE = process.env.OSM_NOMINATIM_URL?.trim() || 'https://nominatim.openstreetmap.org';
const OSRM_BASE = process.env.OSM_OSRM_URL?.trim() || 'https://router.project-osrm.org';
const USER_AGENT = process.env.OSM_USER_AGENT?.trim() || 'VeloDireto/1.0 (contato@velodireto.com.br)';
const TIMEOUT_MS = 8000;

// Configuravel: 'osm' (padrao, custo zero) ou 'google' (legado, pago).
export const mapsProvider = (process.env.MAPS_PROVIDER?.trim().toLowerCase() === 'google') ? 'google' : 'osm';
export const osmConfigured = true; // OSM publico nao exige chave

type CacheEntry = { expiresAt: number; value: unknown };
const cache = new Map<string, CacheEntry>();
const CACHE_TTL_MS = 10 * 60 * 1000;

function cacheGet<T>(key: string): T | null {
  const entry = cache.get(key);
  if (!entry || entry.expiresAt <= Date.now()) {
    if (entry) cache.delete(key);
    return null;
  }
  return entry.value as T;
}

function cacheSet(key: string, value: unknown): void {
  if (cache.size > 2000) {
    const now = Date.now();
    for (const [k, v] of cache) if (v.expiresAt <= now) cache.delete(k);
  }
  cache.set(key, { expiresAt: Date.now() + CACHE_TTL_MS, value });
}

// Throttle: Nominatim permite no maximo 1 req/s. Serializa as chamadas.
let lastNominatimAt = 0;
async function nominatimThrottle(): Promise<void> {
  const now = Date.now();
  const wait = 1100 - (now - lastNominatimAt);
  if (wait > 0) await new Promise((resolve) => setTimeout(resolve, wait));
  lastNominatimAt = Date.now();
}

async function fetchJson(url: URL, throttle: boolean): Promise<unknown> {
  if (throttle) await nominatimThrottle();
  const response = await fetch(url, {
    signal: AbortSignal.timeout(TIMEOUT_MS),
    headers: { 'User-Agent': USER_AGENT, 'Accept': 'application/json' },
  });
  if (!response.ok) throw new Error(`OSM HTTP ${response.status}`);
  return response.json();
}

export interface OsmPrediction {
  place_id: string;
  description: string;
  structured_formatting: { main_text: string; secondary_text: string };
  distance_meters?: number;
  types: string[];
  lat: string;
  lon: string;
}

export async function osmAutocomplete(input: string, lat?: number, lng?: number): Promise<OsmPrediction[]> {
  const cacheKey = `ac:${input}:${lat ?? ''}:${lng ?? ''}`;
  const cached = cacheGet<OsmPrediction[]>(cacheKey);
  if (cached) return cached;
  const url = new URL(`${NOMINATIM_BASE}/search`);
  url.searchParams.set('q', input);
  url.searchParams.set('format', 'jsonv2');
  url.searchParams.set('addressdetails', '1');
  url.searchParams.set('limit', '8');
  url.searchParams.set('countrycodes', 'br');
  url.searchParams.set('accept-language', 'pt-BR');
  if (lat != null && lng != null) {
    url.searchParams.set('lat', String(lat));
    url.searchParams.set('lon', String(lng));
  }
  try {
    const data = await fetchJson(url, true) as Array<{
      place_id?: number; display_name?: string; name?: string; lat?: string; lon?: string;
      class?: string; type?: string; address?: Record<string, string>;
    }>;
    const predictions: OsmPrediction[] = (Array.isArray(data) ? data : []).map((item) => {
      const address = item.address ?? {};
      const city = address.city || address.town || address.village || address.municipality || '';
      const state = address.state || '';
      const main = item.name || item.display_name?.split(',')[0] || input;
      const secondary = [city, state].filter(Boolean).join(' - ') || item.display_name || '';
      return {
        place_id: `osm:${item.lat ?? ''},${item.lon ?? ''}`,
        description: item.display_name ?? main,
        structured_formatting: { main_text: main, secondary_text: secondary },
        types: [item.class ?? 'place', item.type ?? ''].filter(Boolean),
        lat: item.lat ?? '',
        lon: item.lon ?? '',
      };
    });
    cacheSet(cacheKey, predictions);
    return predictions;
  } catch (error) {
    logger.warn('OSM autocomplete falhou', { error: (error as Error).message });
    return [];
  }
}

export async function osmPlaceDetails(placeId: string): Promise<{ lat: number; lng: number; address: string } | null> {
  const cached = cacheGet<{ lat: number; lng: number; address: string }>(`pd:${placeId}`);
  if (cached) return cached;
  // place_id "osm:lat,lng" das nossas predicoes ja carrega a coordenada:
  // resolve direto via reverse, sem nova busca.
  const raw = placeId.startsWith('osm:') ? placeId.slice(4) : placeId;
  const parts = raw.split(',');
  if (parts.length === 2) {
    const lat = Number(parts[0]);
    const lng = Number(parts[1]);
    if (Number.isFinite(lat) && Number.isFinite(lng)) {
      const address = await osmReverse(lat, lng);
      const result = { lat, lng, address: address ?? `${lat},${lng}` };
      cacheSet(`pd:${placeId}`, result);
      return result;
    }
  }
  return null;
}

export async function osmReverse(lat: number, lng: number): Promise<string | null> {
  const cacheKey = `rev:${lat.toFixed(5)},${lng.toFixed(5)}`;
  const cached = cacheGet<string>(cacheKey);
  if (cached) return cached;
  const url = new URL(`${NOMINATIM_BASE}/reverse`);
  url.searchParams.set('lat', String(lat));
  url.searchParams.set('lon', String(lng));
  url.searchParams.set('format', 'jsonv2');
  url.searchParams.set('zoom', '18');
  url.searchParams.set('accept-language', 'pt-BR');
  try {
    const data = await fetchJson(url, true) as { display_name?: string };
    if (!data.display_name) return null;
    cacheSet(cacheKey, data.display_name);
    return data.display_name;
  } catch (error) {
    logger.warn('OSM reverse falhou', { error: (error as Error).message });
    return null;
  }
}

export async function osmRoute(originLat: number, originLng: number, destLat: number, destLng: number): Promise<{ encoded: string; distanceM: number; durationS: number } | null> {
  const cacheKey = `rt:${originLat.toFixed(5)},${originLng.toFixed(5)}:${destLat.toFixed(5)},${destLng.toFixed(5)}`;
  const cached = cacheGet<{ encoded: string; distanceM: number; durationS: number }>(cacheKey);
  if (cached) return cached;
  const url = new URL(`${OSRM_BASE}/route/v1/driving/${originLng},${originLat};${destLng},${destLat}`);
  url.searchParams.set('overview', 'full');
  url.searchParams.set('geometries', 'polyline');
  try {
    const data = await fetchJson(url, false) as {
      code?: string; routes?: Array<{ geometry?: string; distance?: number; duration?: number }>;
    };
    const route = data.routes?.[0];
    if (data.code !== 'Ok' || !route?.geometry) return null;
    const result = { encoded: route.geometry, distanceM: route.distance ?? 0, durationS: route.duration ?? 0 };
    cacheSet(cacheKey, result);
    return result;
  } catch (error) {
    logger.warn('OSRM route falhou', { error: (error as Error).message });
    return null;
  }
}
