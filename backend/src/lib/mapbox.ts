import logger from './logger';
import { haversineKm } from './geo';
import { normalizeAddressText } from './addressFormat';

// Mapbox Geocoding API — busca de endereços/autocomplete.
// Documentação: https://docs.mapbox.com/api/search/geocoding/
// O token é um token público (pk.*). O app já usa Mapbox para o mapa;
// reutilizamos o mesmo token para autocomplete de endereços.
//
// Limites de uso: https://docs.mapbox.com/api/guides/usage-limits/
// - Até 100.000 requisições/dia na maioria dos planos.
// - Sem custo adicional para camada de geocoding básica.
//
// Comportamento:
// - /geocoding/v5/mapbox.geojson/endereco.json?autocomplete=true&language=pt&limit=10
// - Retorna features com lugar_id, place_name, center, relevance, etc.

const MAPBOX_BASE = 'https://api.mapbox.com/geocoding/v5/mapbox.places';
const TIMEOUT_MS = 8000;
const DIRECTIONS_BASE = 'https://api.mapbox.com/directions/v5/mapbox';

export interface MapboxFeature {
  id: string;
  type: string;
  place_name: string;
  text: string;
  place_type: string[];
  relevance: number;
  center: number[];
  bbox: number[];
  properties?: Record<string, unknown>;
}

export interface MapboxResult {
  type: 'FeatureCollection';
  query: string[];
  features: MapboxFeature[];
  attribution: string;
}

export interface MapboxAddressComponents {
  street: string | null;
  number: string | null;
  city: string | null;
  state: string | null;
  postalCode: string | null;
}

export interface MapboxReverseResult {
  address: string;
  components: MapboxAddressComponents;
}

/**
 * Se o Mapbox está configurado (token presente).
 */
export const mapboxConfigured = (): boolean => {
  const token = process.env.MAPBOX_ACCESS_TOKEN?.trim();
  return token != null && token.startsWith('pk.');
};

export async function mapboxReverseDetails(
  lat: number,
  lng: number,
): Promise<MapboxReverseResult | null> {
  const token = process.env.MAPBOX_ACCESS_TOKEN?.trim();
  if (!token || !token.startsWith('pk.')) return null;
  const url = new URL(`${MAPBOX_BASE}/${lng},${lat}.json`);
  url.searchParams.set('access_token', token);
  url.searchParams.set('language', 'pt');
  url.searchParams.set('types', 'address,place,locality,postcode');
  const response = await fetch(url, { signal: AbortSignal.timeout(TIMEOUT_MS) });
  if (!response.ok) return null;
  const data = (await response.json()) as {
    features?: Array<{
      place_name?: string;
      text?: string;
      address?: string;
      place_type?: string[];
      context?: Array<{
        id?: string;
        text?: string;
        short_code?: string;
      }>;
    }>;
  };
  const feature = data.features?.[0];
  const address = feature?.place_name
    ? normalizeAddressText(feature.place_name)
    : null;
  if (!feature || !address) return null;

  const context = feature.context ?? [];
  const component = (...types: string[]) =>
    context.find((entry) =>
      types.some((type) => entry.id?.startsWith(`${type}.`)),
    );
  const region = component('region');
  const regionCode = region?.short_code?.split('-').at(-1)?.toUpperCase();
  const city = component('place', 'locality');
  const postcode = component('postcode');
  const isStreetAddress = feature.place_type?.includes('address') ?? false;

  return {
    address,
    components: {
      street: isStreetAddress ? feature.text?.trim() || null : null,
      number: isStreetAddress ? feature.address?.trim() || null : null,
      city: city?.text?.trim() || null,
      state: regionCode || region?.text?.trim() || null,
      postalCode: postcode?.text?.replace(/\D/g, '') || null,
    },
  };
}

export async function mapboxReverse(lat: number, lng: number): Promise<string | null> {
  return (await mapboxReverseDetails(lat, lng))?.address ?? null;
}

export async function mapboxRoute(
  originLat: number,
  originLng: number,
  destLat: number,
  destLng: number,
  profile: 'driving' | 'walking' = 'driving',
): Promise<{ encoded: string; distanceM: number; durationS: number } | null> {
  const token = process.env.MAPBOX_ACCESS_TOKEN?.trim();
  if (!token || !token.startsWith('pk.')) return null;
  const coordinates = `${originLng},${originLat};${destLng},${destLat}`;
  const url = new URL(`${DIRECTIONS_BASE}/${profile}/${coordinates}`);
  url.searchParams.set('access_token', token);
  url.searchParams.set('geometries', 'polyline');
  url.searchParams.set('overview', 'full');
  url.searchParams.set('steps', 'false');
  const response = await fetch(url, { signal: AbortSignal.timeout(TIMEOUT_MS) });
  if (!response.ok) return null;
  const data = await response.json() as {
    code?: string;
    routes?: Array<{ geometry?: string; distance?: number; duration?: number }>;
  };
  const route = data.routes?.[0];
  if (data.code !== 'Ok' || !route?.geometry) return null;
  return {
    encoded: route.geometry,
    distanceM: route.distance ?? 0,
    durationS: route.duration ?? 0,
  };
}

/**
 * Autocomplete de endereços usando Mapbox Geocoding API.
 *
 * @param input  texto digitado pelo usuário (minimo 3 caracteres)
 * @param biasLat opcional — latitude de bias para proximidade
 * @param biasLng opcional — longitude de bias para proximidade
 * @returns lista de predições mapeadas para o formato unificado PlacePrediction
 */
export async function mapboxAutocomplete(
  input: string,
  biasLat?: number,
  biasLng?: number,
): Promise<Array<{
  placeId: string;
  description: string;
  mainText: string;
  secondaryText: string;
  distanceMeters: number;
  types: string[];
  lat: number;
  lng: number;
  source: 'mapbox';
}>> {
  const token = process.env.MAPBOX_ACCESS_TOKEN?.trim();
  if (!token || !token.startsWith('pk.')) {
    logger.warn('Mapbox autocomplete ignorado: token ausente ou invalido');
    return [];
  }

  const url = new URL(`${MAPBOX_BASE}/geojson/${encodeURIComponent(input)}.json`);
  url.searchParams.set('access_token', token);
  url.searchParams.set('autocomplete', 'true');
  url.searchParams.set('language', 'pt');
  url.searchParams.set('limit', '10');
  url.searchParams.set('types', 'address,place,region,locality,postcode');

  // Bias de posição (proximidade)
  if (biasLat != null && biasLng != null) {
    // Mapbox usa bounding box em vez de ponto único.
    // Criamos um bbox pequeno: +/- 0.05 graus (~5km no equador)
    const halfDeg = 0.05;
    url.searchParams.set(
      'bbox',
      `${biasLng - halfDeg},${biasLat - halfDeg},${biasLng + halfDeg},${biasLat + halfDeg}`,
    );
  }

  try {
    const response = await fetch(url, {
      signal: AbortSignal.timeout(TIMEOUT_MS),
      headers: { Accept: 'application/json' },
    });

    if (!response.ok) {
      logger.warn('Mapbox Geocoding HTTP', { status: response.status, input });
      return [];
    }

    const data = (await response.json()) as MapboxResult;
    if (!data.features || data.features.length === 0) return [];

    // Centro de bias para calculo de distancia (se nao houver bbox, usar coordenadas se fornecidas)
    const centerLat = biasLat ?? -5.5266; // fallback: centro de Imperatriz
    const centerLng = biasLng ?? -47.4777;

  return data.features.map((feature) => {
      const [lng, lat] = feature.center;
      const distanceM = Math.round(haversineKm({ lat: centerLat, lng: centerLng }, { lat, lng }) * 1000);

      // Endereco no formato canonico do projeto antes de virar texto na UI.
      const address = normalizeAddressText(feature.place_name) || feature.text;
      const parts = address.split(',').map((s) => s.trim());
      const mainText = parts[0] ?? feature.text;
      const secondaryText = parts.slice(1).join(', ');

      // Tipos Mapbox mapeados para tipos genéricos compatíveis com OSM
      const placeTypes = feature.place_type.map((t) => t.toLowerCase());
      const types: string[] = [];
      if (placeTypes.some((t) => t.includes('address') || t.includes('street'))) {
        types.push('street_address');
      }
      if (placeTypes.some((t) => t.includes('place'))) {
        types.push('establishment');
      }
      if (placeTypes.some((t) => t.includes('locality') || t.includes('region'))) {
        types.push('locality');
      }
      if (placeTypes.some((t) => t.includes('postcode'))) {
        types.push('postcode');
      }

      return {
        placeId: feature.id,
        description: address,
        mainText,
        secondaryText,
        distanceMeters: distanceM,
        types,
        lat,
        lng,
        source: 'mapbox',
      };
    });
  } catch (error) {
    logger.warn('Mapbox autocomplete falhou', { error: (error as Error).message });
    return [];
  }
}
