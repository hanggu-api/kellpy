import { normalizeAddressText } from './addressFormat';

const BASE = 'https://api.mapbox.com/search/searchbox/v1';
export const validSearchSession = (value: string): boolean =>
  /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);

async function request(path: string, params: Record<string, string>, token?: string | null) {
  let accessToken: string | undefined;
  if (token === undefined) {
    if (typeof process !== 'undefined') accessToken = process.env.MAPBOX_ACCESS_TOKEN?.trim();
  } else {
    accessToken = token?.trim();
  }
  if (!accessToken?.startsWith('pk.')) throw new Error('Mapbox não configurado');
  const url = new URL(`${BASE}/${path}`);
  url.search = new URLSearchParams({
    ...params, access_token: accessToken,
  }).toString();
  const response = await fetch(url, {
    signal: AbortSignal.timeout(8000), headers: { Accept: 'application/json' },
  });
  if (!response.ok) throw new Error(`Search Box HTTP ${response.status}`);
  return response.json();
}

interface Suggestion {
  mapbox_id: string;
  name: string;
  name_preferred?: string;
  full_address?: string;
  place_formatted?: string;
  feature_type?: string;
  poi_category?: string[];
  distance?: number;
}

export async function searchBoxSuggest(
  input: string,
  session: string,
  lat: number,
  lng: number,
  types = 'address,street,poi,place,locality,neighborhood,postcode',
  token?: string | null,
  limit = 10,
) {
  const data = await request('suggest', {
    q: input, session_token: session, language: 'pt', country: 'br',
    proximity: `${lng},${lat}`, limit: String(limit),
    types,
  }, token) as { suggestions?: Suggestion[]; attribution?: string };
  return {
    attribution: data.attribution,
    predictions: (data.suggestions ?? [])
      .filter((p) => typeof p.mapbox_id === 'string' && typeof p.name === 'string')
      .map((p) => ({
        place_id: `mapbox:${p.mapbox_id}`,
        description: normalizeAddressText(
          p.full_address || [p.name, p.place_formatted].filter(Boolean).join(', ')),
        structured_formatting: {
          main_text: p.name_preferred || p.name,
          secondary_text: p.place_formatted || '',
        },
        distance_meters: Number.isFinite(p.distance) ? p.distance : undefined,
        types: [p.feature_type ?? 'place', ...(p.poi_category ?? [])],
        source: 'mapbox_searchbox',
        // Suggestions do not have coordinates. Resolve only on selection.
        meta: { sessionToken: session },
      })),
  };
}

export async function searchBoxRetrieve(id: string, session: string, token?: string | null) {
  const mapboxId = id.startsWith('mapbox:') ? id.slice('mapbox:'.length) : id;
  const data = await request(`retrieve/${encodeURIComponent(mapboxId)}`, {
    session_token: session, language: 'pt',
  }, token) as { features?: Array<{
    geometry?: { coordinates?: number[] };
    properties?: { full_address?: string; name?: string; place_formatted?: string };
  }> };
  const feature = data.features?.[0];
  const [lng, lat] = feature?.geometry?.coordinates ?? [];
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) return null;
  const p = feature?.properties;
  return {
    lat, lng,
    address: normalizeAddressText(
      p?.full_address || [p?.name, p?.place_formatted].filter(Boolean).join(', ')),
    provider: 'mapbox_searchbox',
  };
}
