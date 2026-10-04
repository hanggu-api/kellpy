import { createHash } from 'node:crypto';
import { prisma } from './prisma';
import logger from './logger';
import { haversineKm } from './geo';
import { normalizeAddressText } from './addressFormat';
import type { SearchAnalysis, SearchPosition, SearchPrediction } from './search_types';

const API = 'https://places.googleapis.com/v1';
const pending = new Map<string, Promise<SearchPrediction[]>>();
export class SearchUpstreamError extends Error {}
export const placesConfigured = () => Boolean(process.env.GOOGLE_PLACES_API_KEY?.trim());
const contentTtl = () => Math.max(0, Math.min(86400, Number(process.env.GOOGLE_PLACES_CONTENT_TTL_SECONDS) || 0));

async function googleRequest(path: string, body?: object, fields?: string): Promise<Record<string, unknown>> {
  if (!placesConfigured()) throw new SearchUpstreamError('Google Places não configurado');
  const response = await fetch(`${API}/${path}`, {
    method: body ? 'POST' : 'GET',
    headers: { 'X-Goog-Api-Key': process.env.GOOGLE_PLACES_API_KEY!.trim(),
      'Content-Type': 'application/json', ...(fields ? { 'X-Goog-FieldMask': fields } : {}) },
    ...(body ? { body: JSON.stringify(body) } : {}), signal: AbortSignal.timeout(8000),
  });
  if (!response.ok) throw new SearchUpstreamError(`Google Places indisponível (HTTP ${response.status})`);
  return await response.json() as Record<string, unknown>;
}

type GooglePlace = {
  id?: string; displayName?: { text?: string }; formattedAddress?: string;
  location?: { latitude: number; longitude: number }; types?: string[];
  currentOpeningHours?: { openNow?: boolean; weekdayDescriptions?: string[] };
  businessStatus?: string; internationalPhoneNumber?: string; websiteUri?: string;
  attributions?: Array<{ provider: string; providerUri?: string }>;
};
function placePrediction(place: GooglePlace, position: SearchPosition): SearchPrediction | null {
  const loc = place.location;
  if (!place.id || !loc || !Number.isFinite(loc.latitude) || !Number.isFinite(loc.longitude)) return null;
  const distance = Math.round(haversineKm(position, { lat: loc.latitude, lng: loc.longitude }) * 1000);
  if (distance > position.radius) return null;
  return {
    place_id: place.id,
    // O normalizador remove a repeticao do nome do POI, que alguns
    // provedores devolvem dentro do proprio endereco.
    description: normalizeAddressText(
      [place.displayName?.text, place.formattedAddress].filter(Boolean).join(', ')),
    structured_formatting: { main_text: place.displayName?.text ?? place.formattedAddress ?? '', secondary_text: place.formattedAddress ?? '' },
    distance_meters: distance, types: place.types ?? [], source: 'google',
    meta: { lat: loc.latitude, lng: loc.longitude, kind: 'place',
      openNow: place.businessStatus && place.businessStatus !== 'OPERATIONAL' ? false : place.currentOpeningHours?.openNow ?? null,
      hoursCheckedAt: new Date().toISOString(), openingHours: place.currentOpeningHours?.weekdayDescriptions,
      businessStatus: place.businessStatus, phone: place.internationalPhoneNumber, website: place.websiteUri,
      attributions: place.attributions,
    },
  };
}

async function fetchSearch(analysis: SearchAnalysis, position: SearchPosition, session?: string): Promise<SearchPrediction[]> {
  const center = { latitude: position.lat, longitude: position.lng };
  if (analysis.kind === 'address') {
    const inputWithCity = /\b(imperatriz|maranhao|ma)\b/i.test(analysis.searchQuery)
      ? analysis.searchQuery
      : `${analysis.searchQuery}, Imperatriz - MA`;
    const data = await googleRequest('places:autocomplete', {
      input: inputWithCity, languageCode: 'pt-BR', includedRegionCodes: ['br'],
      locationBias: { circle: { center, radius: position.radius } }, origin: center,
      ...(session ? { sessionToken: session } : {}),
    });
    type Suggestion = { placePrediction?: { placeId: string; text?: { text?: string };
      structuredFormat?: { mainText?: { text?: string }; secondaryText?: { text?: string } };
      distanceMeters?: number; types?: string[] } };
    return ((data.suggestions ?? []) as Suggestion[]).flatMap(({ placePrediction: p }) => p ? [{
      place_id: p.placeId, description: p.text?.text ?? '',
      structured_formatting: { main_text: p.structuredFormat?.mainText?.text ?? p.text?.text ?? '', secondary_text: p.structuredFormat?.secondaryText?.text ?? '' },
      distance_meters: p.distanceMeters ?? null, types: p.types ?? [], source: 'google' as const,
      meta: { lat: null, lng: null, kind: 'address' as const },
    }] : []).slice(0, 7);
  }
  const fields = ['id', 'displayName', 'formattedAddress', 'location', 'types', 'currentOpeningHours', 'businessStatus', 'internationalPhoneNumber', 'websiteUri', 'attributions'];
  const data = await googleRequest('places:searchText', {
    textQuery: analysis.searchQuery, languageCode: 'pt-BR', regionCode: 'BR', pageSize: 10,
    locationBias: { circle: { center, radius: position.radius } }, openNow: analysis.openNow,
  }, fields.map(field => `places.${field}`).join(','));
  return ((data.places ?? []) as GooglePlace[]).flatMap(place => {
    const prediction = placePrediction(place, position);
    return prediction ? [prediction] : [];
  }).slice(0, 7);
}

export async function searchGoogle(analysis: SearchAnalysis, position: SearchPosition, session?: string): Promise<SearchPrediction[]> {
  const key = createHash('sha256').update(JSON.stringify(['v1', analysis.kind, analysis.searchQuery, analysis.openNow, position])).digest('hex');
  const ttl = contentTtl();
  if (ttl > 0) {
    const cached = await prisma.searchResultCache.findUnique({ where: { key } }).catch(() => null);
    if (cached && cached.expiresAt.getTime() > Date.now() && Date.now() - cached.updatedAt.getTime() < ttl * 1000) {
      const predictions = cached.payload as unknown as SearchPrediction[];
      return predictions.map(p => ({ ...p, meta: { ...p.meta,
        openNow: p.meta.hoursCheckedAt && Date.now() - Date.parse(p.meta.hoursCheckedAt) > 300000 ? null : p.meta.openNow,
      } })).filter(p => !analysis.openNow || p.meta.openNow === true);
    }
  }
  // Dedupe apenas requisições simultâneas; sessões de autocomplete são independentes.
  const pendingKey = `${key}:${analysis.kind === 'address' ? session ?? '' : ''}`;
  const current = pending.get(pendingKey);
  if (current) return current;
  const task = (async () => {
    const predictions = await fetchSearch(analysis, position, session);
    await Promise.all(predictions.map(p => prisma.searchPlaceReference.upsert({
      where: { placeId: p.place_id }, create: { placeId: p.place_id }, update: { updatedAt: new Date() },
    }))).catch(() => logger.warn('IDs Google não foram persistidos; verificar migração/conexão do banco'));
    if (ttl > 0 && predictions.length) {
      const payload = JSON.parse(JSON.stringify(predictions));
      const expiresAt = new Date(Date.now() + Math.min(ttl, analysis.openNow ? 300 : ttl) * 1000);
      await prisma.searchResultCache.upsert({ where: { key }, create: { key, payload, expiresAt },
        update: { payload, expiresAt },
      }).catch(() => logger.warn('Cache licenciado não foi persistido'));
    }
    return predictions;
  })();
  pending.set(pendingKey, task);
  try { return await task; } finally { pending.delete(pendingKey); }
}

export async function googleDetails(placeId: string, session?: string) {
  const query = new URLSearchParams({ languageCode: 'pt-BR', ...(session ? { sessionToken: session } : {}) });
  const place = await googleRequest(`places/${encodeURIComponent(placeId)}?${query}`, undefined, 'id,displayName,formattedAddress,location') as GooglePlace;
  const loc = place.location;
  if (!loc) return null;
  return {
    placeId,
    name: place.displayName?.text ?? '',
    address: normalizeAddressText(place.formattedAddress),
    lat: loc.latitude,
    lng: loc.longitude,
  };
}
