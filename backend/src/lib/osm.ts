import logger from './logger';
import { haversineKm } from './geo';
import { normalizeAddressText, formatAddress } from './addressFormat';

// Provedor de mapas gratuito (custo zero): OpenStreetMap via Nominatim
// (geocoding + autocomplete) e OSRM demo (rotas por ruas).
// Politica de uso: https://operations.osmfoundation.org/policies/nominatim/
// - User-Agent identificando o app (obrigatorio);
// - no maximo 1 req/s no Nominatim (aqui com throttle interno);
// - cache em memoria para nao repetir chamadas;
// - sem dados pessoais na URL (apenas coordenadas e texto de busca).

const NOMINATIM_BASE = process.env.OSM_NOMINATIM_URL?.trim() || 'https://nominatim.openstreetmap.org';
const OSRM_BASE = process.env.OSM_OSRM_URL?.trim() || 'https://router.project-osrm.org';
const USER_AGENT = process.env.OSM_USER_AGENT?.trim() || 'Kelpy/1.0 (contato@velodireto.com.br)';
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
let nominatimQueue: Promise<void> = Promise.resolve();
let lastNominatimAt = 0;
function nominatimThrottle(): Promise<void> {
  const slot = nominatimQueue.then(async () => {
    const wait = 1100 - (Date.now() - lastNominatimAt);
    if (wait > 0) await new Promise((resolve) => setTimeout(resolve, wait));
    lastNominatimAt = Date.now();
  });
  nominatimQueue = slot.catch(() => undefined);
  return slot;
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

// Raio maximo de busca para autocomplete (metros).
export const AUTOCOMPLETE_MAX_RADIUS_M = 50000;

// Converte metros em grados aproximados para construir un bounding box.
function metersToDeg(lat: number, meters: number): { dLat: number; dLng: number } {
  // 1 grado de latitud ~ 111.32 km
  const kms = meters / 1000;
  const dLat = kms / 111.32;
  // 1 grado de longitud se acorta por cos(lat)
  const cosLat = Math.max(0.01, Math.cos((lat * Math.PI) / 180));
  const dLng = kms / (111.32 * cosLat);
  return { dLat, dLng };
}

export async function osmAutocomplete(input: string, lat?: number, lng?: number): Promise<OsmPrediction[]> {
  const cacheKey = `ac:${input}:${lat ?? ''}:${lng ?? ''}`;
  const cached = cacheGet<OsmPrediction[]>(cacheKey);
  if (cached) return cached;

  const hasBias = lat != null && lng != null && Number.isFinite(lat) && Number.isFinite(lng);

  let data: Array<{
    place_id?: number; display_name?: string; name?: string; lat?: string; lon?: string;
    class?: string; type?: string; address?: Record<string, string>;
  }> = [];

  const buildUrl = (bounded: boolean): URL => {
    const url = new URL(`${NOMINATIM_BASE}/search`);
    // Se o usuário não incluiu a cidade na busca, anexa 'Imperatriz' para direcionar o geocoder
    const queryWithCity = /\b(imperatriz|ma|maranhao)\b/i.test(input)
      ? input
      : `${input}, Imperatriz, MA`;
    url.searchParams.set('q', queryWithCity);
    url.searchParams.set('format', 'jsonv2');
    url.searchParams.set('addressdetails', '1');
    // Limite alto: a filtragem por raio (<=60km) e a ordenação por distância
    // acontecem abaixo; trazer muitos permite a lista completa do bairro/cidade
    // e a paginação por rolagem no app. O app ainda pagina de 10 em 10.
    url.searchParams.set('limit', '50');
    url.searchParams.set('countrycodes', 'br');
    url.searchParams.set('accept-language', 'pt-BR');
    if (hasBias) {
      // Usa um raio de 50km para delimitar a caixa de visualização (viewbox)
      const { dLat, dLng } = metersToDeg(lat!, AUTOCOMPLETE_MAX_RADIUS_M);
      url.searchParams.set('viewbox', `${lng! - dLng},${lat! + dLat},${lng! + dLng},${lat! - dLat}`);
      if (bounded) {
        url.searchParams.set('bounded', '1');
      }
    }
    return url;
  };

  try {
    // 1ª tentativa: tenta busca estrita delimitada na área do usuário
    data = await fetchJson(buildUrl(hasBias), true) as typeof data;
    // 2ª tentativa: se a busca estrita não encontrou resultados, usa a viewbox apenas como viés de proximidade (bounded=0)
    if (Array.isArray(data) && data.length === 0 && hasBias) {
      data = await fetchJson(buildUrl(false), true) as typeof data;
      logger.info('OSM autocomplete: usando viés de proximidade sem limite estrito', { input, lat, lng });
    }
  } catch (error) {
    logger.warn('OSM autocomplete falhou', { error: (error as Error).message });
    return [];
  }

  const toPrediction = (item: typeof data[0]): OsmPrediction => {
    const address = item.address ?? {};
    const city = address.city || address.town || address.village || address.municipality || '';
    const state = address.state || '';
    const main = item.name || item.display_name?.split(',')[0] || input;
    const secondary = [city, state].filter(Boolean).join(' - ') || item.display_name || '';
    return {
      place_id: `osm:${item.lat ?? ''},${item.lon ?? ''}`,
      description: item.display_name ? normalizeAddressText(item.display_name) : main,
      structured_formatting: { main_text: main, secondary_text: secondary },
      types: [item.class ?? 'place', item.type ?? ''].filter(Boolean),
      lat: item.lat ?? '',
      lon: item.lon ?? '',
    };
  };

  let predictions = (Array.isArray(data) ? data : []).map(toPrediction);

  if (hasBias) {
    const withDistance = predictions.map((p) => {
      const itemLat = Number(p.lat);
      const itemLng = Number(p.lon);
      const meters = Number.isFinite(itemLat) && Number.isFinite(itemLng)
        ? Math.round(haversineKm({ lat: lat!, lng: lng! }, { lat: itemLat, lng: itemLng }) * 1000)
        : null;
      return { p, meters };
    });

    // Filtro ESTRITO: descarta rigorosamente qualquer resultado fora do raio local de 60 km de Imperatriz.
    const localMatches = withDistance.filter((e) => e.meters != null && e.meters <= 60000);

    predictions = localMatches
      .sort((a, b) => (a.meters ?? Number.MAX_SAFE_INTEGER) - (b.meters ?? Number.MAX_SAFE_INTEGER))
      .map((e) => ({ ...e.p, distance_meters: e.meters ?? undefined }));
  }

  cacheSet(cacheKey, predictions);
  return predictions;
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
    if (parts.every((part) => part.trim() !== '')
      && Number.isFinite(lat) && Number.isFinite(lng)
      && Math.abs(lat) <= 90 && Math.abs(lng) <= 180) {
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
    const address = normalizeAddressText(data.display_name);
    cacheSet(cacheKey, address);
    return address;
  } catch (error) {
    logger.warn('OSM reverse falhou', { error: (error as Error).message });
    return null;
  }
}

// ─── Overpass API — busca de POIs (negócios reais) ─────────────────────────
// API gratuita e oficial do OpenStreetMap para consultas avançadas de
// pontos de interesse: restaurantes, farmácias, lojas, etc.
// Política de uso: https://wiki.openstreetmap.org/wiki/Overpass_API
const OVERPASS_BASE = process.env.OSM_OVERPASS_URL?.trim() || 'https://overpass-api.de/api/interpreter';
const OVERPASS_TIMEOUT_MS = 10000;

export interface PoiResult {
  id: string;
  name: string;
  category: string;       // ex: 'Restaurante', 'Farmácia'
  osmType: string;        // restaurant, pharmacy, supermarket...
  lat: number;
  lng: number;
  distanceM: number;
  address: string;
  phone?: string;
  openingHours?: string;
  website?: string;
  isOpenNow?: boolean;
}

// Mapeia intenção de busca para tags OSM correspondentes
const INTENT_TAG_MAP: Record<string, { tags: string[][]; label: string }> = {
  food: {
    label: 'Alimentação',
    tags: [
      ['amenity', 'restaurant'],
      ['amenity', 'fast_food'],
      ['amenity', 'cafe'],
      ['amenity', 'bakery'],
      ['amenity', 'food_court'],
      ['shop', 'bakery'],
    ],
  },
  health: {
    label: 'Saúde',
    tags: [
      ['amenity', 'pharmacy'],
      ['amenity', 'hospital'],
      ['amenity', 'clinic'],
      ['amenity', 'doctors'],
      ['amenity', 'dentist'],
      ['healthcare', 'pharmacy'],
    ],
  },
  fashion: {
    label: 'Moda',
    tags: [
      ['shop', 'clothes'],
      ['shop', 'shoes'],
      ['shop', 'fashion'],
      ['shop', 'accessories'],
      ['shop', 'boutique'],
    ],
  },
  market: {
    label: 'Mercado',
    tags: [
      ['shop', 'supermarket'],
      ['shop', 'convenience'],
      ['shop', 'grocery'],
      ['amenity', 'marketplace'],
    ],
  },
  fuel: {
    label: 'Posto',
    tags: [['amenity', 'fuel']],
  },
  bank: {
    label: 'Banco/Caixa',
    tags: [
      ['amenity', 'bank'],
      ['amenity', 'atm'],
    ],
  },
};

// Detecta intenção a partir do texto livre do usuário
export function detectOverpassIntent(input: string): string | null {
  const q = input.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
  if (/restau|comida|lanche|hambur|pizza|fome|almoco|jantar|cafe|padaria|fast.?food/.test(q)) return 'food';
  if (/farmac|remedio|remdio|hospital|clinica|denti|saude|medic/.test(q)) return 'health';
  if (/roupa|moda|vestua|calçado|calcado|sapato|tenis|boutique/.test(q)) return 'fashion';
  if (/mercado|superm|mercearia|groceri/.test(q)) return 'market';
  if (/posto|gasolina|combusti|abastec/.test(q)) return 'fuel';
  if (/banco|caixa|atm/.test(q)) return 'bank';
  return null;
}

function osmCategoryLabel(tags: Record<string, string>): string {
  const a = tags.amenity ?? '';
  const s = tags.shop ?? '';
  if (a === 'restaurant') return 'Restaurante';
  if (a === 'fast_food') return 'Restaurante de comida rápida';
  if (a === 'cafe') return 'Café';
  if (a === 'bakery' || s === 'bakery') return 'Padaria';
  if (a === 'pharmacy' || tags.healthcare === 'pharmacy') return 'Farmácia';
  if (a === 'hospital') return 'Hospital';
  if (a === 'clinic' || a === 'doctors') return 'Clínica';
  if (a === 'dentist') return 'Dentista';
  if (s === 'clothes' || s === 'fashion' || s === 'boutique') return 'Loja de Roupas';
  if (s === 'shoes') return 'Sapataria';
  if (s === 'supermarket') return 'Supermercado';
  if (s === 'convenience' || s === 'grocery') return 'Mercadinho';
  if (a === 'bank') return 'Banco';
  if (a === 'atm') return 'Caixa Eletrônico';
  if (a === 'fuel') return 'Posto de Combustível';
  return tags.name ? 'Estabelecimento' : 'Local';
}

function isOpenNow(openingHours?: string): boolean | undefined {
  if (!openingHours) return undefined;
  // Verificação simples para "24/7"
  if (openingHours === '24/7') return true;
  // Não parsear horários complexos no servidor — retorna undefined
  return undefined;
}

function buildOverpassQuery(intent: string, lat: number, lng: number, radiusM: number): string {
  const config = INTENT_TAG_MAP[intent];
  if (!config) return '';
  const around = `(around:${radiusM},${lat},${lng})`;
  const nodeQueries = config.tags.map(([k, v]) => `node["${k}"="${v}"]${around};`).join('\n  ');
  const wayQueries = config.tags.map(([k, v]) => `way["${k}"="${v}"]${around};`).join('\n  ');
  return `
[out:json][timeout:8];
(
  ${nodeQueries}
  ${wayQueries}
);
out body center 200;
`.trim();
}

export async function overpassPOISearch(
  input: string,
  lat: number,
  lng: number,
  radiusM: number = 30000,
): Promise<PoiResult[]> {
  const intent = detectOverpassIntent(input);
  if (!intent) return [];

  const cacheKey = `op:${intent}:${lat.toFixed(3)},${lng.toFixed(3)}:${radiusM}`;
  const cached = cacheGet<PoiResult[]>(cacheKey);
  if (cached) return cached;

  const query = buildOverpassQuery(intent, lat, lng, radiusM);
  try {
    const url = new URL(OVERPASS_BASE);
    const response = await fetch(url, {
      method: 'POST',
      body: `data=${encodeURIComponent(query)}`,
      headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'User-Agent': USER_AGENT },
      signal: AbortSignal.timeout(OVERPASS_TIMEOUT_MS),
    });
    if (!response.ok) throw new Error(`Overpass HTTP ${response.status}`);
    const data = await response.json() as {
      elements?: Array<{
        id: number;
        type: string;
        lat?: number;
        lon?: number;
        center?: { lat: number; lon: number };
        tags?: Record<string, string>;
      }>;
    };

    const results: PoiResult[] = (data.elements ?? [])
      .filter((el) => el.tags?.name)
      .map((el) => {
        const elLat = el.lat ?? el.center?.lat ?? lat;
        const elLng = el.lon ?? el.center?.lon ?? lng;
        const tags = el.tags ?? {};
        const dist = Math.round(haversineKm({ lat, lng }, { lat: elLat, lng: elLng }) * 1000);
        const city = tags['addr:city'] || '';
        const neighborhood = tags['addr:suburb'] || '';
        const address = formatAddress({
          street: tags['addr:street'],
          number: tags['addr:housenumber'],
          neighborhood, city,
          state: tags['addr:state'], postalCode: tags['addr:postcode'],
        }) || 'Imperatriz, MA';
        return {
          id: `ovp:${el.id}`,
          name: tags.name,
          category: osmCategoryLabel(tags),
          osmType: tags.amenity ?? tags.shop ?? tags.healthcare ?? 'place',
          lat: elLat,
          lng: elLng,
          distanceM: dist,
          address,
          phone: tags.phone ?? tags['contact:phone'],
          openingHours: tags.opening_hours,
          website: tags.website ?? tags['contact:website'],
          isOpenNow: isOpenNow(tags.opening_hours),
        };
      })
      .filter((r) => r.distanceM <= radiusM)
      .sort((a, b) => a.distanceM - b.distanceM);

    cacheSet(cacheKey, results);
    return results;
  } catch (error) {
    logger.warn('Overpass POI search falhou', { error: (error as Error).message });
    return [];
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
