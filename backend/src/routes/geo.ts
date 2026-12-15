import { searchBoxRetrieve, validSearchSession } from '../lib/mapbox_searchbox';
import { osmPlaceDetails, overpassPOISearch } from '../lib/osm';
import { googleConfigured, googlePlaceDetails } from '../lib/google_places';
import logger from '../lib/logger';

import { timingSafeEqual } from 'crypto';
import { Request, Response, Router } from 'express';
import { requireAuth, optionalAuth } from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';
import { haversineKm, h3CellsWithinRadius } from '../lib/geo';
import {
  mapboxConfigured,
  mapboxReverseDetails,
  mapboxRoute,
} from '../lib/mapbox';
import { smartSearch, confirmSearchSelection, SearchUpstreamError } from '../lib/smart_search';
import { getPlaceProfile } from '../lib/place_profile';
import { getPlaceMenu, menuPhotoUrl, isAllowedMenuImage, menuImagesDir } from '../lib/place_menu';
import { createOrUpdatePublicPlaceLink } from '../lib/public_place_links';

const router = Router();

const STREETVIEW_TIMEOUT_MS = 8000;

function validCoordinates(lat: number, lng: number): boolean {
  return Number.isFinite(lat) && Number.isFinite(lng)
    && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;
}

function requireAutocompleteWorker(req: Request, res: Response, next: () => void): void {
  const expected = process.env.AUTOCOMPLETE_WORKER_SECRET?.trim();
  if (!expected) {
    res.status(503).json({ error: 'Busca indisponível no momento.' });
    return;
  }

  const receivedBytes = Buffer.from(req.get('x-autocomplete-worker-secret') ?? '');
  const expectedBytes = Buffer.from(expected);
  if (expectedBytes.length !== receivedBytes.length ||
      !timingSafeEqual(expectedBytes, receivedBytes)) {
    res.status(403).json({ error: 'Acesso negado.' });
    return;
  }

  next();
}

async function autocomplete(
  req: Request,
  res: Response,
  paginatePlaces = false,
): Promise<void> {
  res.set('Cache-Control', 'no-store');
  const input = String(req.query.input ?? '').trim();
  if (input.length < 3) { res.json({ predictions: [] }); return; }
  if (input.length > 160) { res.status(400).json({ error: 'Texto de busca muito longo' }); return; }
  const lat = req.query.lat === undefined ? -5.5266 : Number(req.query.lat);
  const lng = req.query.lng === undefined ? -47.4777 : Number(req.query.lng);
  const radius = Number(req.query.radius ?? 50000);
  if (req.query.lat === '' || req.query.lng === '' ||
      (req.query.lat === undefined) !== (req.query.lng === undefined) ||
      !validCoordinates(lat, lng) || !Number.isFinite(radius) || radius <= 0 || radius > 50000) {
    res.status(400).json({ error: 'Coordenadas ou raio de busca inválidos' }); return;
  }
  const session = String(req.query.sessionToken ?? '');
  if (session && !validSearchSession(session)) {
    res.status(400).json({ error: 'Sessão de busca inválida' }); return;
  }
  const placeOffset = Number(req.query.placeOffset ?? 0);
  if (!Number.isSafeInteger(placeOffset) || placeOffset < 0 || placeOffset > 1000) {
    res.status(400).json({ error: 'Página de resultados inválida' });
    return;
  }
  try {
    const result = await smartSearch(
      input,
      { lat, lng, radius },
      req.auth!.userId,
      session || undefined,
      req.query.kind === 'address',
    );
    if (!paginatePlaces) {
      res.json(result);
      return;
    }

    const addresses = result.predictions
      .filter((prediction) => prediction.meta.kind === 'address')
      .slice(0, 5);
    const products = result.predictions
      .filter((prediction) => prediction.meta.kind === 'product' || prediction.meta.kind === 'service')
      .slice(0, 4);
    const places = result.predictions.filter((prediction) => prediction.meta.kind === 'place');
    const pageSize = 20;
    const placePage = places.slice(placeOffset, placeOffset + pageSize);
    res.json({
      ...result,
      predictions: [...addresses, ...products, ...placePage],
      pagination: {
        placeOffset,
        placeLimit: pageSize,
        hasMorePlaces: placeOffset + placePage.length < places.length,
      },
    });
  } catch (error) {
    logger.warn('Busca contextual falhou', { error: error instanceof Error ? error.message : 'unknown' });
    res.status(error instanceof SearchUpstreamError && !googleConfigured() ? 503 : 502)
      .json({ error: 'Busca indisponível no momento. Tente novamente.' });
  }
}

router.get('/providers/nearby', requireAuth, asyncHandler(async (req, res) => {
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  const radiusKm = Math.min(Number(req.query.radiusKm ?? 10), 50);
  if (!validCoordinates(lat, lng) || !Number.isFinite(radiusKm) || radiusKm <= 0) {
    res.status(400).json({ error: 'Coordenadas inválidas' });
    return;
  }
  const cells = h3CellsWithinRadius({ lat, lng }, radiusKm);
  const freshSince = new Date(Date.now() - 2 * 60 * 1000);
  const providers = await prisma.provider.findMany({
    where: {
      available: true,
      active: true,
      vehicleVerificationStatus: 'APPROVED',
      user: {
        active: true,
        verification: { is: { status: 'APPROVED' } },
      },
      locations: { h3Cell: { in: cells }, updatedAt: { gte: freshSince } },
    },
    select: {
      id: true,
      displayName: true,
      user: { select: { name: true } },
      locations: { select: { lat: true, lng: true } },
      services: { where: { active: true }, select: { category: true } },
    },
  });
  const result = providers.flatMap((provider) => {
    const location = provider.locations;
    if (!location) return [];
    const distanceKm = haversineKm({ lat, lng }, location);
    if (distanceKm > radiusKm) return [];
    const vehicle = provider.services.some((service: { category: string }) => service.category === 'moto') ? 'moto' : 'carro';
    return [{
      id: provider.id,
      name: provider.displayName?.trim() || provider.user.name,
      vehicle,
      lat: location.lat,
      lng: location.lng,
      distanceKm,
    }];
  });
  res.json(result.sort((a, b) => a.distanceKm - b.distanceKm));
}));

router.get(
  '/internal/places/autocomplete',
  requireAutocompleteWorker,
  requireAuth,
  asyncHandler((req, res) => autocomplete(req, res, true)),
);

router.get('/places/autocomplete', optionalAuth, asyncHandler((req, res) => autocomplete(req, res)));

router.post('/places/select', requireAuth, asyncHandler(async (req, res) => {
  const { searchId, placeId } = req.body ?? {};
  if (typeof searchId !== 'string' || typeof placeId !== 'string' ||
      !searchId || !placeId || searchId.length > 100 || placeId.length > 300) {
    res.status(400).json({ error: 'searchId e placeId são obrigatórios' }); return;
  }
  const accepted = await confirmSearchSelection(searchId, placeId, req.auth!.userId);
  if (!accepted) { res.status(404).json({ error: 'Seleção não pertence a esta busca ou expirou' }); return; }
  res.status(204).send();
}));

router.get('/places/details', requireAuth, asyncHandler(async (req, res) => {
  const placeId = String(req.query.placeId ?? '').trim();
  if (!placeId) { res.status(400).json({ error: 'Lugar não informado' }); return; }
  if (placeId.length > 300) { res.status(400).json({ error: 'Identificador de lugar inválido' }); return; }
  if (placeId.startsWith('osm:')) {
    const details = await osmPlaceDetails(placeId);
    if (!details) { res.status(404).json({ error: 'Detalhes do endereço não encontrados' }); return; }
    res.json({ lat: details.lat, lng: details.lng, address: details.address, provider: 'osm' });
    return;
  }
  // place_id do Google Places (ChIJ.../Ei.../Ej...): resolver via Place Details API.
  if (!placeId.startsWith('mapbox:') && !placeId.startsWith('osm:')) {
    if (!googleConfigured()) {
      res.status(503).json({ error: 'Google Places nao configurado no servidor' });
      return;
    }
    try {
      const details = await googlePlaceDetails(placeId, String(req.query.sessionToken ?? '') || undefined);
      if (!details) { res.status(404).json({ error: 'Detalhes do lugar não encontrados' }); return; }
      res.json({ lat: details.lat, lng: details.lng, address: details.address, name: details.name, provider: 'google' });
    } catch {
      res.status(502).json({ error: 'Não foi possível consultar o lugar no Google Places' });
    }
    return;
  }

  const session = String(req.query.sessionToken ?? '');
  if (session) {
    res.set('Cache-Control', 'no-store');
    if (!validSearchSession(session)) {
      res.status(400).json({ error: 'Sessão de busca inválida' }); return;
    }
    if (!mapboxConfigured()) {
      res.status(503).json({ error: 'Mapbox não configurado no servidor' }); return;
    }
    try {
      const result = await searchBoxRetrieve(placeId, session);
      if (!result) { res.status(404).json({ error: 'Endereço não encontrado' }); return; }
      res.json(result);
    } catch {
      res.status(502).json({ error: 'Não foi possível consultar o endereço na Mapbox' });
    }
    return;
  }
  const parts = placeId.split('.');
  if (!mapboxConfigured() || parts.length < 2) { res.status(404).json({ error: 'Detalhes do endereço não encontrados' }); return; }
  res.status(400).json({ error: 'Use as coordenadas retornadas no autocomplete Mapbox' });
}));

router.get('/reverse', requireAuth, asyncHandler(async (req, res) => {
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);

  if (!Number.isFinite(lat) || !Number.isFinite(lng) || lat < -90 || lat > 90 || lng < -180 || lng > 180) {
    res.status(400).json({ error: 'Coordenadas inválidas' });
    return;
  }
  if (!mapboxConfigured()) {
    res.status(503).json({ error: 'Mapbox não configurado no servidor' });
    return;
  }
  const result = await mapboxReverseDetails(lat, lng);
  if (!result) {
    res.status(404).json({ error: 'Endereço não encontrado' });
    return;
  }
  res.json({ ...result, provider: 'mapbox' });
}));

router.get('/directions', requireAuth, asyncHandler(async (req, res) => {
  const originLat = Number(req.query.originLat);
  const originLng = Number(req.query.originLng);
  const destLat = Number(req.query.destLat);
  const destLng = Number(req.query.destLng);
  if (!validCoordinates(originLat, originLng) || !validCoordinates(destLat, destLng)) {
    res.status(400).json({ error: 'Coordenadas inválidas' });
    return;
  }
  const profile = req.query.profile === undefined ? 'driving' : req.query.profile;
  if (profile !== 'driving' && profile !== 'walking') {
    res.status(400).json({ error: 'Perfil de rota inválido' });
    return;
  }

  if (!mapboxConfigured()) {
    res.status(503).json({ error: 'Mapbox não configurado no servidor' });
    return;
  }
  const route = await mapboxRoute(originLat, originLng, destLat, destLng, profile);
  if (!route) {
    res.status(404).json({ error: 'Rota não encontrada' });
    return;
  }
  res.json({ ...route, provider: 'mapbox' });
}));

// ── Google Street View via backend (a chave nunca sai do servidor) ──
// Aceita GOOGLE_PLACES_API_KEY ou GOOGLE_MAPS_API_KEY.
function googleKeyForStreetView(): string | undefined {
  const placesKey = process.env.GOOGLE_PLACES_API_KEY?.trim();
  if (placesKey != null && placesKey !== '') return placesKey;
  const mapsKey = process.env.GOOGLE_MAPS_API_KEY?.trim();
  if (mapsKey != null && mapsKey !== '') return mapsKey;
  return undefined;
}

function streetViewConfigured(): boolean {
  const key = googleKeyForStreetView();
  return key != null && key.startsWith('AIza');
}

function clampInt(value: number, fallback: number, min: number, max: number): number {
  if (!Number.isFinite(value)) return fallback;
  return Math.min(Math.max(Math.round(value), min), max);
}

router.get('/streetview/metadata', requireAuth, asyncHandler(async (req, res) => {
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  if (!validCoordinates(lat, lng)) {
    res.status(400).json({ error: 'Coordenadas inválidas' });
    return;
  }
  if (!streetViewConfigured()) {
    res.status(503).json({ available: false, error: 'Google Street View não configurado no servidor' });
    return;
  }
  const key = googleKeyForStreetView()!;
  const url = new URL('https://maps.googleapis.com/maps/api/streetview/metadata');
  url.searchParams.set('location', `${lat},${lng}`);
  url.searchParams.set('source', 'outdoor');
  url.searchParams.set('key', key);
  try {
    const response = await fetch(url, {
      signal: AbortSignal.timeout(STREETVIEW_TIMEOUT_MS),
      headers: { Accept: 'application/json' },
    });
    if (!response.ok) {
      logger.warn('Street View metadata HTTP', { status: response.status });
      res.status(502).json({ available: false, error: 'Erro na consulta ao Street View' });
      return;
    }
    const data = (await response.json()) as {
      status?: string;
      date?: string;
      location?: { lat: number; lng: number };
      pano_id?: string;
    };
    res.json({
      available: data.status === 'OK',
      status: data.status ?? 'UNKNOWN',
      date: data.date ?? null,
      location: data.location ?? null,
      panoId: data.pano_id ?? null,
    });
  } catch (err) {
    logger.warn('Erro Street View metadata', { error: (err as Error).message });
    res.status(502).json({ available: false, error: 'Erro na consulta ao Street View' });
  }
}));

router.get('/streetview/photo', requireAuth, asyncHandler(async (req, res) => {
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  if (!validCoordinates(lat, lng)) {
    res.status(400).json({ error: 'Coordenadas inválidas' });
    return;
  }
  if (!streetViewConfigured()) {
    res.status(503).json({ error: 'Google Street View não configurado no servidor' });
    return;
  }
  const key = googleKeyForStreetView()!;
  const width = clampInt(Number(req.query.width ?? 400), 400, 160, 640);
  const height = clampInt(Number(req.query.height ?? 300), 300, 160, 640);
  const heading = clampInt(Number(req.query.heading ?? 0), 0, 0, 360);
  const pitch = clampInt(Number(req.query.pitch ?? 0), 0, -90, 90);
  const fov = clampInt(Number(req.query.fov ?? 90), 90, 10, 120);
  const url = new URL('https://maps.googleapis.com/maps/api/streetview');
  url.searchParams.set('size', `${width}x${height}`);
  url.searchParams.set('location', `${lat},${lng}`);
  url.searchParams.set('heading', `${heading}`);
  url.searchParams.set('pitch', `${pitch}`);
  url.searchParams.set('fov', `${fov}`);
  url.searchParams.set('source', 'outdoor');
  url.searchParams.set('key', key);
  try {
    const response = await fetch(url, { signal: AbortSignal.timeout(STREETVIEW_TIMEOUT_MS) });
    if (!response.ok) {
      if (response.status === 404) {
        res.status(404).json({ error: 'Foto Street View não encontrada para este local' });
        return;
      }
      logger.warn('Street View photo HTTP', { status: response.status });
      res.status(502).json({ error: 'Erro ao carregar foto Street View' });
      return;
    }
    const buffer = Buffer.from(await response.arrayBuffer());
    res.set('Content-Type', 'image/jpeg');
    res.set('Cache-Control', 'public, max-age=86400');
    res.send(buffer);
  } catch (err) {
    logger.warn('Erro Street View photo', { error: (err as Error).message });
    res.status(502).json({ error: 'Erro ao carregar foto Street View' });
  }
}));


// ── POIs via Overpass API (OpenStreetMap, custo zero) ──
// Retorna estabelecimentos reais (restaurantes, farmácias, mercados, etc.)
// detectados pelo texto de busca. Usado pelo Flutter searchPOIs().
router.get('/pois', requireAuth, asyncHandler(async (req, res) => {
  const input = String(req.query.input ?? '').trim();
  if (input.length < 3) { res.json({ pois: [] }); return; }
  if (input.length > 120) { res.status(400).json({ error: 'Texto de busca muito longo' }); return; }
  const lat = Number(req.query.lat ?? -5.5266);
  const lng = Number(req.query.lng ?? -47.4777);
  if (!validCoordinates(lat, lng)) {
    res.status(400).json({ error: 'Coordenadas inválidas' });
    return;
  }
  const radiusM = Math.min(Number(req.query.radius ?? 50000), 50000);
  if (!Number.isFinite(radiusM) || radiusM <= 0) {
    res.status(400).json({ error: 'Raio de busca inválido' });
    return;
  }
  try {
    const pois = await overpassPOISearch(input, lat, lng, radiusM);
    res.json({ pois });
  } catch (err) {
    logger.warn('POI search falhou', { error: (err as Error).message });
    res.status(502).json({ error: 'Erro na busca de estabelecimentos' });
  }
}));

router.post('/places/public-links', requireAuth, asyncHandler(async (req, res) => {
  const body = req.body && typeof req.body === 'object'
    ? req.body as Record<string, unknown>
    : {};
  const placeId = typeof body.placeId === 'string' ? body.placeId.trim() : '';
  const name = typeof body.name === 'string' ? body.name.trim() : '';
  const address = typeof body.address === 'string' ? body.address.trim() : '';
  const group = typeof body.group === 'string' ? body.group.trim() : '';
  const category = typeof body.category === 'string' && body.category.trim()
    ? body.category.trim()
    : null;
  const rawTypes = body.types == null ? [] : body.types;
  const types = Array.isArray(rawTypes)
    ? rawTypes.filter((type): type is string => typeof type === 'string')
      .map((type) => type.trim())
    : null;
  const lat = body.lat == null ? null : typeof body.lat === 'number' ? body.lat : NaN;
  const lng = body.lng == null ? null : typeof body.lng === 'number' ? body.lng : NaN;
  const validGroups = new Set(['food', 'pharmacy', 'fuel', 'hotel', 'generic']);

  if (
    !placeId || placeId.length > 300
    || !name || name.length > 200
    || address.length > 500
    || !validGroups.has(group)
    || (body.category != null && typeof body.category !== 'string')
    || (category !== null && category.length > 100)
    || types === null
    || !Array.isArray(rawTypes)
    || rawTypes.some((type) => typeof type !== 'string')
    || types.length > 30
    || types.some((type) => type.length > 100)
    || ((lat === null) !== (lng === null))
    || (lat !== null && lng !== null && !validCoordinates(lat, lng))
  ) {
    res.status(400).json({ error: 'Dados inválidos para criar o link público.' });
    return;
  }

  const link = await createOrUpdatePublicPlaceLink({
    placeId,
    name,
    address,
    group,
    category,
    types,
    lat,
    lng,
  });
  res.status(200).json(link);
}));

router.get('/places/public-links/:slug', asyncHandler(async (req, res) => {
  const slug = String(req.params.slug ?? '');
  if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug) || slug.length > 100) {
    res.status(404).json({ error: 'Estabelecimento não encontrado.' });
    return;
  }
  const link = await prisma.publicPlaceLink.findUnique({ where: { slug } });
  if (!link) {
    res.status(404).json({ error: 'Estabelecimento não encontrado.' });
    return;
  }
  res.set('Cache-Control', 'public, max-age=300');
  res.json(link);
}));

router.get('/places/public-links/:slug/profile', asyncHandler(async (req, res) => {
  const link = await prisma.publicPlaceLink.findUnique({
    where: { slug: String(req.params.slug ?? '') },
  });
  if (!link) {
    res.status(404).json({ error: 'Estabelecimento não encontrado.' });
    return;
  }
  res.set('Cache-Control', 'public, max-age=300');
  let profile;
  try {
    profile = await getPlaceProfile({
      placeId: link.placeId,
      fallbackName: link.name,
      fallbackAddress: link.address,
      lat: link.lat,
      lng: link.lng,
    });
  } catch (err) {
    logger.warn('Perfil público do local falhou', { error: (err as Error).message });
    res.status(502).json({ error: 'Não foi possível montar o perfil do local' });
    return;
  }
  if (!profile) {
    res.status(502).json({ error: 'Não foi possível montar o perfil do local' });
    return;
  }
  res.json(profile);
}));

router.get('/places/public-links/:slug/menu', asyncHandler(async (req, res) => {
  const link = await prisma.publicPlaceLink.findUnique({
    where: { slug: String(req.params.slug ?? '') },
  });
  if (!link) {
    res.status(404).json({ error: 'Estabelecimento não encontrado.' });
    return;
  }
  res.set('Cache-Control', 'public, max-age=300');
  let menu;
  try {
    menu = await getPlaceMenu({
      placeId: link.placeId,
      fallbackName: link.name,
      lat: link.lat,
      lng: link.lng,
    });
  } catch (err) {
    logger.warn('Cardápio público do local falhou', { error: (err as Error).message });
    res.status(503).json({ error: 'Não foi possível carregar o cardápio agora' });
    return;
  }
  if (!menu) {
    res.json({ placeKey: null, source: null, sourceLabel: null, categories: [], itemCount: 0 });
    return;
  }
  res.json({
    ...menu,
    categories: menu.categories.map((c) => ({
      name: c.name,
      items: c.items.map((i) => ({
        productKey: i.productKey,
        name: i.name,
        description: i.description,
        price: i.price,
        priceCents: i.priceCents,
        priceOriginal: i.priceOriginal,
        imageUrl: i.imageUrl,
        optionGroups: i.optionGroups,
      })),
    })),
  });
}));

// ── Perfil completo do local (página/micro-site) ──
// Junta Google Places (nota, fotos, horários) + catálogo local (redes sociais,
// pedido online, contatos) num único payload para a tela do app.
router.get('/places/profile', requireAuth, asyncHandler(async (req, res) => {
  res.set('Cache-Control', 'private, max-age=300');
  const placeId = String(req.query.placeId ?? '').trim();
  if (!placeId || placeId.length > 300) {
    res.status(400).json({ error: 'Lugar não informado' });
    return;
  }
  const lat = req.query.lat === undefined ? null : Number(req.query.lat);
  const lng = req.query.lng === undefined ? null : Number(req.query.lng);
  if ((lat != null && !Number.isFinite(lat)) || (lng != null && !Number.isFinite(lng))) {
    res.status(400).json({ error: 'Coordenadas inválidas' });
    return;
  }
  const profile = await getPlaceProfile({
    placeId,
    fallbackName: String(req.query.name ?? ''),
    fallbackAddress: String(req.query.address ?? ''),
    lat,
    lng,
  }).catch((err) => {
    logger.warn('Perfil do local falhou', { error: (err as Error).message });
    return null;
  });
  if (!profile) {
    res.status(502).json({ error: 'Não foi possível montar o perfil do local' });
    return;
  }
  res.json(profile);
}));

// ── Cardápio do local (place page / marketplace) ──
// Documento do estabelecimento (categorias + itens com preço/descrição/foto).
// Sem cardápio cadastrado → 200 com categories [] (não é erro: a tela apenas
// não exibe a seção da lojinha).
router.get('/places/menu', requireAuth, asyncHandler(async (req, res) => {
  res.set('Cache-Control', 'private, max-age=300');
  const placeId = String(req.query.placeId ?? '').trim();
  if (!placeId || placeId.length > 300) {
    res.status(400).json({ error: 'Lugar não informado' });
    return;
  }
  const lat = req.query.lat === undefined ? null : Number(req.query.lat);
  const lng = req.query.lng === undefined ? null : Number(req.query.lng);
  if ((lat == null) !== (lng == null) || (lat != null && !validCoordinates(lat, lng as number))) {
    res.status(400).json({ error: 'Coordenadas inválidas' });
    return;
  }
  let menu;
  try {
    menu = await getPlaceMenu({
      placeId,
      fallbackName: String(req.query.name ?? ''),
      lat,
      lng,
    });
  } catch (err) {
    logger.warn('Cardápio do local falhou', { error: (err as Error).message });
    res.status(503).json({ error: 'Não foi possível carregar o cardápio agora' });
    return;
  }
  if (!menu) {
    res.json({ placeKey: null, source: null, sourceLabel: null, categories: [], itemCount: 0 });
    return;
  }
  res.json({
    ...menu,
    categories: menu.categories.map((c) => ({
      name: c.name,
      items: c.items.map((i) => ({
        productKey: i.productKey,
        name: i.name,
        description: i.description,
        price: i.price,
        priceCents: i.priceCents,
        priceOriginal: i.priceOriginal,
        imageUrl: i.imageUrl,
        optionGroups: i.optionGroups,
      })),
    })),
  });
}));

// ── Fotos do cardápio (arquivos estáticos em backend/data/menu_images) ──
// Público e cacheável: o <Image> do Flutter não envia token; não há dado
// sensível aqui (só fotos de cardápio).
router.get('/places/menu/photo/:file', asyncHandler(async (req, res) => {
  const file = String(req.params.file ?? '');
  if (!isAllowedMenuImage(file)) {
    res.status(400).json({ error: 'Arquivo inválido' });
    return;
  }
  const dir = menuImagesDir();
  res.sendFile(file, { root: dir, headers: { 'Cache-Control': 'public, max-age=604800' } }, (err) => {
    if (err && !res.headersSent) {
      res.status(404).json({ error: 'Foto não encontrada' });
    }
  });
}));

export default router;
