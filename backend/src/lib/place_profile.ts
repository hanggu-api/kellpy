import { prisma } from './prisma';
import { googlePlaceProfile, placesConfigured } from './google_search';
import { haversineKm } from './geo';
import { menuImageUrl } from './menu_image_url';
import type { PlaceProfile } from './google_search';

// Redes sociais/contatos vindos do catálogo local (scraper/enrich.py).
export interface PlaceSocial {
  instagram: string | null;
  facebook: string | null;
  whatsapp: string | null;
  email: string | null;
  orderUrl: string | null;
}

export interface PlaceProfileResult {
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
  directionsUrl: string;
  streetViewUrl: string | null;
  profileImageUrl: string | null;
  photos: { uri: string }[];
  types: string[];
  social: PlaceSocial;
  cached: boolean;
  source: 'google' | 'local' | 'none';
}

// A capa Street View é servida pelo próprio backend (/geo/streetview/photo),
// que injeta a chave do Google server-side — a chave nunca chega ao app.
function buildStreetViewUrl(lat: number, lng: number): string | null {
  if (!placesConfigured()) return null;
  const base = process.env.PUBLIC_API_BASE_URL?.trim();
  if (!base) return null;
  const url = new URL('/geo/streetview/photo', base.replace(/\/$/, ''));
  url.searchParams.set('lat', String(lat));
  url.searchParams.set('lng', String(lng));
  url.searchParams.set('width', '900');
  url.searchParams.set('height', '500');
  return url.toString();
}

function buildDirectionsUrl(lat: number, lng: number, name: string): string {
  const q = encodeURIComponent(name ? `${name} ${lat},${lng}` : `${lat},${lng}`);
  return `https://www.google.com/maps/dir/?api=1&destination=${q}`;
}

function placeProfileImageUrl(
  name: string,
  placeId: string,
  localPlaceId: string | null,
): string | null {
  const normalizedName = normalizeName(name);
  const smilleFoodsId = '3bbfe186-65f1-4a6a-bd2a-a0498825171a';
  if (
    normalizedName !== 'restaurante smille foods'
    && normalizedName !== 'smille foods'
    && localPlaceId !== smilleFoodsId
    && placeId !== `catalog:place:${smilleFoodsId}`
  ) return null;
  return menuImageUrl('smille_foods_profile.png');
}

import type { ImportedPlace, Pharmacy } from '@prisma/client';

// Tenta localizar o estabelecimento no catálogo local para complementar com
// redes sociais e links de pedido descobertos pelo scraper.
//
// A correspondência por proximidade só é aceita quando o nome do cadastro bate
// com o que o usuário clicou (senão "grudaria" os dados de um vizinho diferente).
export function normalizeName(s: string): string {
  return s
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .trim();
}

export function nameSimilarity(a: string, b: string): number {
  const na = normalizeName(a);
  const nb = normalizeName(b);
  if (!na || !nb) return 0;
  if (na === nb) return 1;
  if (na.includes(nb) || nb.includes(na)) return 0.85;
  const ta = new Set(na.split(' ').filter((w) => w.length >= 3));
  const tb = new Set(nb.split(' ').filter((w) => w.length >= 3));
  if (ta.size === 0 || tb.size === 0) return 0;
  let inter = 0;
  for (const w of ta) if (tb.has(w)) inter++;
  return inter / Math.min(ta.size, tb.size);
}

async function findLocalSocial(
  placeId: string,
  fallbackName: string,
  lat: number | null,
  lng: number | null,
): Promise<ImportedPlace | null> {
  // 1) ID exato do catálogo local (mais confiável possível).
  const catalogMatch = /^catalog:place:(.+)$/.exec(placeId);
  if (catalogMatch) {
    const byId = await prisma.importedPlace.findUnique({ where: { id: catalogMatch[1] } }).catch(() => null);
    if (byId) return byId;
  }

  // 2) Match exato pelo googlePlaceId.
  if (placeId && !placeId.startsWith('osm:') && !placeId.startsWith('mapbox:') && !placeId.startsWith('catalog:')) {
    const byGoogle = await prisma.importedPlace.findFirst({ where: { googlePlaceId: placeId } });
    if (byGoogle) return byGoogle;
  }

  // 3) Proximidade — só aceita se o nome bater com o item clicado.
  if (lat != null && lng != null) {
    const near = await prisma.importedPlace.findMany({
      where: { active: true, lat: { gte: lat - 0.002, lte: lat + 0.002 }, lng: { gte: lng - 0.002, lte: lng + 0.002 } },
      take: 20,
    });
    let best: { place: ImportedPlace; score: number } | null = null;
    for (const p of near) {
      if (haversineKm({ lat, lng }, { lat: p.lat, lng: p.lng }) >= 0.15) continue;
      const score = nameSimilarity(fallbackName, p.name);
      if (score >= 0.6 && (best == null || score > best.score)) best = { place: p, score };
    }
    if (best) return best.place;
  }
  return null;
}

// Farmácia cadastrada na tabela Pharmacy: procurada por ID (place_id
// catalog:pharmacy:<id>) ou por nome+proximidade — o cadastro próprio tem
// prioridade sobre ImportedPlace/scraper (logo, telefone e endereço corretos).
async function findLocalPharmacy(
  placeId: string,
  fallbackName: string,
  lat: number | null,
  lng: number | null,
): Promise<Pharmacy | null> {
  const catalogMatch = /^catalog:pharmacy:(.+)$/.exec(placeId);
  if (catalogMatch) {
    const byId = await prisma.pharmacy.findUnique({ where: { id: catalogMatch[1] } }).catch(() => null);
    if (byId) return byId;
  }
  if (lat != null && lng != null && fallbackName.trim().length >= 3) {
    const near = await prisma.pharmacy.findMany({
      where: { open: true, lat: { gte: lat - 0.002, lte: lat + 0.002 }, lng: { gte: lng - 0.002, lte: lng + 0.002 } },
      take: 20,
    }).catch(() => []);
    let best: { place: Pharmacy; score: number } | null = null;
    for (const p of near) {
      if (haversineKm({ lat, lng }, { lat: p.lat, lng: p.lng }) >= 0.15) continue;
      const score = nameSimilarity(fallbackName, p.name);
      if (score >= 0.6 && (best == null || score > best.score)) best = { place: p, score };
    }
    if (best) return best.place;
  }
  return null;
}

export async function getPlaceProfile(params: {
  placeId: string;
  fallbackName?: string;
  fallbackAddress?: string;
  lat?: number | null;
  lng?: number | null;
}): Promise<PlaceProfileResult> {
  const { placeId, fallbackName = '', fallbackAddress = '' } = params;
  let profile: PlaceProfile | null = null;

  // Place ID do Google → busca perfil rico (nota, fotos, contatos).
  const isGoogle = placeId.startsWith('ChIJ') || placeId.startsWith('Ei') || placeId.startsWith('Ej') || placeId.startsWith('E') || /^[A-Za-z0-9_-]{20,}$/.test(placeId);
  if (isGoogle && !placeId.startsWith('osm:') && !placeId.startsWith('mapbox:')) {
    profile = await googlePlaceProfile(placeId).catch(() => null);
  }

  const local = await findLocalSocial(placeId, fallbackName, profile?.lat ?? params.lat ?? null, profile?.lng ?? params.lng ?? null);
  const lp = local ?? null;
  // Farmácia cadastrada tem prioridade sobre o scraper (logo, telefone, endereço corretos).
  const pharm = await findLocalPharmacy(placeId, fallbackName, profile?.lat ?? params.lat ?? null, profile?.lng ?? params.lng ?? null);

  const lat = profile?.lat ?? pharm?.lat ?? lp?.lat ?? params.lat ?? null;
  const lng = profile?.lng ?? pharm?.lng ?? lp?.lng ?? params.lng ?? null;
  // O nome que o usuário clicou tem prioridade sobre um palpite por proximidade:
  // só deixamos o cadastro local assumir o nome se ele realmente for o mesmo lugar.
  const pharmNameOk = !pharm || nameSimilarity(fallbackName || profile?.name || '', pharm.name) >= 0.6;
  const name = profile?.name || (pharmNameOk ? pharm?.name : null) || fallbackName || lp?.name || 'Local';

  // Redes: prioriza o cadastro da farmácia, depois o catálogo local (scraper), completa com o Google.
  const whatsapp = pharm?.whatsapp ?? lp?.whatsapp ?? null;
  const website = profile?.website || pharm?.website || lp?.website || null;
  const orderUrl = (lp as { orderUrl?: string | null } | null)?.orderUrl
    ?? detectIfood(website)
    ?? null;

  const social: PlaceSocial = {
    instagram: lp?.instagram ?? detectInstagramFromWebsite(website),
    facebook: lp?.facebook ?? detectFacebookFromWebsite(website),
    whatsapp,
    email: lp?.email ?? null,
    orderUrl,
  };

  const source: PlaceProfileResult['source'] = profile ? 'google' : lp ? 'local' : 'none';

  return {
    placeId,
    name,
    address: profile?.address || lp?.address || fallbackAddress || '',
    lat,
    lng,
    rating: profile?.rating ?? null,
    userRatingsTotal: profile?.userRatingsTotal ?? null,
    category: profile?.category || lp?.category || null,
    editorial: profile?.editorial ?? null,
    phone: profile?.phone || lp?.phone || null,
    website,
    openNow: profile?.openNow ?? lp?.openNow ?? null,
    openingHours: profile?.openingHours ?? (lp?.openingHours ? lp.openingHours.split('; ') : []),
    priceLevel: profile?.priceLevel ?? null,
    businessStatus: profile?.businessStatus ?? null,
    mapsUri: profile?.mapsUri ?? null,
    directionsUrl: lat != null && lng != null ? buildDirectionsUrl(lat, lng, name) : '',
    streetViewUrl: lat != null && lng != null ? buildStreetViewUrl(lat, lng) : null,
    profileImageUrl: placeProfileImageUrl(name, placeId, lp?.id ?? null),
    photos: profile?.photos ?? [],
    types: profile?.types ?? [],
    social,
    cached: profile?.cached ?? false,
    source,
  };
}

function detectIfood(website: string | null): string | null {
  if (website && /ifood\.com\.br/i.test(website)) return website;
  return null;
}

function detectInstagramFromWebsite(website: string | null): string | null {
  if (website && /instagram\.com/i.test(website)) return website;
  return null;
}

function detectFacebookFromWebsite(website: string | null): string | null {
  if (website && /facebook\.com/i.test(website)) return website;
  return null;
}
