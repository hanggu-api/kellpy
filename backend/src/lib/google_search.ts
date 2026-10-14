import { createHash } from 'node:crypto';
import { prisma } from './prisma';
import logger from './logger';
import { haversineKm } from './geo';
import { normalizeAddressText } from './addressFormat';
import { resolvePlaceGroup } from './place_groups';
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
function placePrediction(place: GooglePlace, position: SearchPosition, analysis?: SearchAnalysis): SearchPrediction | null {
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
      group: resolvePlaceGroup(place.types ?? [], analysis?.category, `${place.displayName?.text ?? ''} ${place.formattedAddress ?? ''}`),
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
      meta: { lat: null, lng: null, kind: 'address' as const, group: 'generic' as const },
    }] : []).slice(0, 7);
  }
  const fields = ['id', 'displayName', 'formattedAddress', 'location', 'types', 'currentOpeningHours', 'businessStatus', 'internationalPhoneNumber', 'websiteUri', 'attributions'];
  const data = await googleRequest('places:searchText', {
    textQuery: analysis.searchQuery, languageCode: 'pt-BR', regionCode: 'BR', pageSize: 10,
    locationBias: { circle: { center, radius: position.radius } }, openNow: analysis.openNow,
  }, fields.map(field => `places.${field}`).join(','));
  return ((data.places ?? []) as GooglePlace[]).flatMap(place => {
    const prediction = placePrediction(place, position, analysis);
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

// ── Perfil completo do lugar (nota, fotos, contatos, horários) ───────────────
// Usado pela "página do local" no app. Campos cobrados pelo Place Details (New);
// resultado cacheado 30 dias em GooglePlaceDetail para não repetir o gasto.
const PROFILE_FIELDS = [
  'id', 'displayName', 'formattedAddress', 'location', 'rating', 'userRatingCount',
  'websiteUri', 'nationalPhoneNumber', 'internationalPhoneNumber', 'regularOpeningHours',
  'editorialSummary', 'googleMapsUri', 'photos', 'types', 'primaryTypeDisplayName',
  'priceLevel', 'businessStatus',
];

export interface PlacePhoto { uri: string }

export interface PlaceProfile {
  placeId: string;
  name: string;
  address: string;
  lat: number | null;
  lng: number | null;
  rating: number | null;
  userRatingsTotal: number | null;
  category: string | null;
  editorial: string | null;
  phone: string | null;
  website: string | null;
  openNow: boolean | null;
  openingHours: string[];
  priceLevel: number | null;
  businessStatus: string | null;
  mapsUri: string | null;
  photos: PlacePhoto[];
  types: string[];
  cached: boolean;
}

type GoogleProfilePlace = {
  id?: string; displayName?: { text?: string }; formattedAddress?: string;
  location?: { latitude: number; longitude: number };
  rating?: number; userRatingCount?: number;
  websiteUri?: string; nationalPhoneNumber?: string; internationalPhoneNumber?: string;
  regularOpeningHours?: { openNow?: boolean; weekdayDescriptions?: string[] };
  editorialSummary?: { text?: string }; googleMapsUri?: string;
  photos?: Array<{ name: string; widthPx?: number; heightPx?: number }>;
  types?: string[]; primaryTypeDisplayName?: { text?: string };
  priceLevel?: number; businessStatus?: string;
};

// photoUri deixa o cache com URIs de foto já expiradas (durar só ~1h). Re-resolve
// as URIs mantendo os demais campos do cache — nunca chama Place Details (New)
// de novo, apenas o media gratuito das fotos.
async function rehydratePhotos(profile: PlaceProfile): Promise<PlaceProfile> {
  if (!profile.photos.length) return profile;
  const fresh = await Promise.all(profile.photos.map(photo => resolvePhotoUri(photo.uri)));
  const photos = fresh.filter((p): p is PlacePhoto => p != null);
  return photos.length ? { ...profile, photos } : profile;
}

// Resolve o photoUri (URL pública temporária) de uma foto do Places (New).
async function resolvePhotoUri(photoName: string): Promise<PlacePhoto | null> {
  if (!placesConfigured()) return null;
  try {
    const url = `https://places.googleapis.com/v1/${photoName}/media?maxWidthPx=900&skipHttpRedirect=true`;
    const response = await fetch(url, {
      headers: { 'X-Goog-Api-Key': process.env.GOOGLE_PLACES_API_KEY!.trim() },
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) return null;
    const data = (await response.json()) as { photoUri?: string };
    return data.photoUri ? { uri: data.photoUri } : null;
  } catch {
    return null;
  }
}

function toProfile(placeId: string, place: GoogleProfilePlace, photos: PlacePhoto[]): PlaceProfile {
  const loc = place.location;
  return {
    placeId,
    name: place.displayName?.text ?? '',
    address: normalizeAddressText(place.formattedAddress ?? ''),
    lat: loc && Number.isFinite(loc.latitude) ? loc.latitude : null,
    lng: loc && Number.isFinite(loc.longitude) ? loc.longitude : null,
    rating: typeof place.rating === 'number' ? place.rating : null,
    userRatingsTotal: typeof place.userRatingCount === 'number' ? place.userRatingCount : null,
    category: place.primaryTypeDisplayName?.text ?? null,
    editorial: place.editorialSummary?.text ?? null,
    phone: place.internationalPhoneNumber ?? place.nationalPhoneNumber ?? null,
    website: place.websiteUri ?? null,
    openNow: place.regularOpeningHours?.openNow ?? null,
    openingHours: place.regularOpeningHours?.weekdayDescriptions ?? [],
    priceLevel: typeof place.priceLevel === 'number' ? place.priceLevel : null,
    businessStatus: place.businessStatus ?? null,
    mapsUri: place.googleMapsUri ?? null,
    photos,
    types: place.types ?? [],
    cached: false,
  };
}

export async function googlePlaceProfile(placeId: string): Promise<PlaceProfile | null> {
  if (!placesConfigured()) return null;

  // Cache read-through: evita pagar o Place Details (New) a cada abertura.
  const cached = await prisma.googlePlaceDetail.findUnique({ where: { placeId } }).catch(() => null);
  if (cached?.googleResponse && cached.lat != null && cached.lng != null) {
    try {
      const parsed = JSON.parse(cached.googleResponse) as PlaceProfile;
      if (parsed && Array.isArray(parsed.photos)) return rehydratePhotos({ ...parsed, cached: true });
    } catch {
      // JSON inválido: ignora e consulta a API de novo.
    }
  }

  const query = new URLSearchParams({ languageCode: 'pt-BR', regionCode: 'BR' });
  const place = await googleRequest(
    `places/${encodeURIComponent(placeId)}?${query}`,
    undefined,
    PROFILE_FIELDS.join(','),
  ) as GoogleProfilePlace;
  const loc = place.location;
  if (!loc) return null;

  // Resolve até 4 fotos em paralelo.
  const photoNames = (place.photos ?? []).slice(0, 4).map(p => p.name).filter(Boolean);
  const photos = (await Promise.all(photoNames.map(resolvePhotoUri))).filter(
    (p): p is PlacePhoto => p != null,
  );

  const profile = toProfile(placeId, place, photos);
  await prisma.googlePlaceDetail.upsert({
    where: { placeId },
    create: {
      placeId,
      name: profile.name || null,
      formattedAddress: profile.address || null,
      website: profile.website ?? undefined,
      internationalPhoneNumber: profile.phone ?? undefined,
      googleMapsUri: profile.mapsUri ?? undefined,
      rating: profile.rating ?? undefined,
      userRatingsTotal: profile.userRatingsTotal ?? undefined,
      primaryType: profile.category ?? undefined,
      businessStatus: profile.businessStatus ?? undefined,
      openingHours: profile.openingHours.join('; ') || undefined,
      weekdayText: profile.openingHours.join('; ') || undefined,
      priceLevel: profile.priceLevel ?? undefined,
      lat: profile.lat ?? undefined,
      lng: profile.lng ?? undefined,
      types: profile.types.join(',') || undefined,
      googleResponse: JSON.stringify(profile),
    },
    update: {
      name: profile.name || null,
      formattedAddress: profile.address || null,
      website: profile.website ?? undefined,
      internationalPhoneNumber: profile.phone ?? undefined,
      googleMapsUri: profile.mapsUri ?? undefined,
      rating: profile.rating ?? undefined,
      userRatingsTotal: profile.userRatingsTotal ?? undefined,
      primaryType: profile.category ?? undefined,
      businessStatus: profile.businessStatus ?? undefined,
      openingHours: profile.openingHours.join('; ') || undefined,
      weekdayText: profile.openingHours.join('; ') || undefined,
      priceLevel: profile.priceLevel ?? undefined,
      lat: profile.lat ?? undefined,
      lng: profile.lng ?? undefined,
      types: profile.types.join(',') || undefined,
      googleResponse: JSON.stringify(profile),
    },
  }).catch(() => logger.warn('Perfil do lugar não foi cacheado'));
  return profile;
}
