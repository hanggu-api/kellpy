import { Router } from 'express';
import { requireAuth } from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';
import { haversineKm, h3CellsWithinRadius } from '../lib/geo';
import { mapsProvider, osmAutocomplete, osmPlaceDetails, osmReverse, osmRoute } from '../lib/osm';

const router = Router();

const GOOGLE_TIMEOUT_MS = 5000;

async function googleFetch(url: URL): Promise<Response> {
  return fetch(url, { signal: AbortSignal.timeout(GOOGLE_TIMEOUT_MS) });
}

function validCoordinates(lat: number, lng: number): boolean {
  return Number.isFinite(lat) && Number.isFinite(lng)
    && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;
}

router.get('/providers/nearby', requireAuth, asyncHandler(async (req, res) => {
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  const radiusKm = Math.min(Number(req.query.radiusKm ?? 10), 50);
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || !Number.isFinite(radiusKm)) {
    res.status(400).json({ error: 'Coordenadas inválidas' });
    return;
  }
  const cells = h3CellsWithinRadius({ lat, lng }, radiusKm);
  const freshSince = new Date(Date.now() - 2 * 60 * 1000);
  const providers = await prisma.provider.findMany({
    where: { available: true, active: true },
    include: {
      user: { select: { name: true } },
      locations: { where: { h3Cell: { in: cells }, updatedAt: { gte: freshSince } } },
      services: { where: { active: true }, select: { category: true } },
    },
  });
  const result = providers.flatMap((provider) => {
    const location = provider.locations;
    if (!location) return [];
    const distanceKm = haversineKm({ lat, lng }, location);
    if (distanceKm > radiusKm) return [];
    const vehicle = provider.services.some((service) => service.category === 'moto') ? 'moto' : 'carro';
    return [{ id: provider.id, name: provider.user.name, vehicle, lat: location.lat, lng: location.lng, distanceKm }];
  });
  res.json(result.sort((a, b) => a.distanceKm - b.distanceKm));
}));

function googleUrl(path: string, params: Record<string, string>): URL | null {
  const key = process.env.GOOGLE_MAPS_API_KEY;
  if (!key) return null;
  const url = new URL(`https://maps.googleapis.com/maps/api/${path}`);
  for (const [name, value] of Object.entries({ ...params, key })) {
    url.searchParams.set(name, value);
  }
  return url;
}

router.get('/places/autocomplete', requireAuth, asyncHandler(async (req, res) => {
  const input = String(req.query.input ?? '').trim();
  if (input.length < 3) { res.json({ predictions: [] }); return; }
  if (input.length > 120) { res.status(400).json({ error: 'Texto de busca muito longo' }); return; }
  const hasBias = req.query.lat != null || req.query.lng != null;
  const biasLat = Number(req.query.lat);
  const biasLng = Number(req.query.lng);
  if (hasBias && !validCoordinates(biasLat, biasLng)) {
    res.status(400).json({ error: 'Coordenadas de busca inválidas' });
    return;
  }
  const radius = Number(req.query.radius ?? 50000);
  if (!Number.isFinite(radius) || radius <= 0) {
    res.status(400).json({ error: 'Raio de busca inválido' });
    return;
  }
  if (mapsProvider !== 'google') {
    const predictions = await osmAutocomplete(input, hasBias ? biasLat : undefined, hasBias ? biasLng : undefined);
    res.json({ predictions, provider: 'osm' });
    return;
  }
  const url = googleUrl('place/autocomplete/json', {
    input,
    language: String(req.query.language ?? 'pt-BR'),
    region: String(req.query.region ?? 'br'),
    ...(hasBias
      ? {
          location: `${biasLat},${biasLng}`,
          origin: `${biasLat},${biasLng}`,
          radius: String(Math.min(radius, 50000)),
          strictbounds: 'true',
        }
      : {}),
  });
  if (!url) { res.status(503).json({ error: 'Places não configurado no servidor' }); return; }
  const response = await googleFetch(url);
  const data = await response.json() as { status?: string; predictions?: unknown[] };
  if (data.status !== 'OK' && data.status !== 'ZERO_RESULTS') {
    res.status(502).json({ error: 'Google Places indisponível' });
    return;
  }
  res.json({ predictions: data.predictions ?? [] });
}));

router.get('/places/details', requireAuth, asyncHandler(async (req, res) => {
  const placeId = String(req.query.placeId ?? '').trim();
  if (!placeId) { res.status(400).json({ error: 'Lugar não informado' }); return; }
  if (placeId.length > 300) { res.status(400).json({ error: 'Identificador de lugar inválido' }); return; }
  if (mapsProvider !== 'google') {
    const place = await osmPlaceDetails(placeId);
    if (!place) { res.status(404).json({ error: 'Detalhes do endereço não encontrados' }); return; }
    res.json({ lat: place.lat, lng: place.lng, address: place.address, provider: 'osm' });
    return;
  }
  const url = googleUrl('place/details/json', {
    place_id: placeId,
    language: 'pt-BR',
    fields: 'geometry,formatted_address',
  });
  if (!url) { res.status(503).json({ error: 'Places não configurado no servidor' }); return; }
  const response = await googleFetch(url);
  const data = await response.json() as {
    status?: string;
    result?: {
      formatted_address?: string;
      geometry?: { location?: { lat?: number; lng?: number } };
    };
  };
  const location = data.result?.geometry?.location;
  if (data.status !== 'OK' || location?.lat == null || location.lng == null) {
    res.status(404).json({ error: 'Detalhes do endereço não encontrados' });
    return;
  }
  res.json({
    lat: location.lat,
    lng: location.lng,
    address: data.result?.formatted_address,
  });
}));

router.get('/reverse', requireAuth, asyncHandler(async (req, res) => {
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  const key = process.env.GOOGLE_MAPS_API_KEY;

  if (!Number.isFinite(lat) || !Number.isFinite(lng) || lat < -90 || lat > 90 || lng < -180 || lng > 180) {
    res.status(400).json({ error: 'Coordenadas inválidas' });
    return;
  }
  if (mapsProvider !== 'google') {
    const address = await osmReverse(lat, lng);
    if (!address) { res.status(404).json({ error: 'Endereço não encontrado' }); return; }
    res.json({ address, provider: 'osm' });
    return;
  }
  if (!key) {
    res.status(503).json({ error: 'Geocodificação não configurada no servidor' });
    return;
  }

  const url = new URL('https://maps.googleapis.com/maps/api/geocode/json');
  url.searchParams.set('latlng', `${lat},${lng}`);
  url.searchParams.set('language', 'pt-BR');
  url.searchParams.set('key', key);

  const response = await googleFetch(url);
  if (!response.ok) {
    res.status(502).json({ error: 'Google Geocoding indisponível' });
    return;
  }
  const data = await response.json() as {
    status?: string;
    results?: Array<{ formatted_address?: string }>;
  };
  const address = data.results?.[0]?.formatted_address;
  if (data.status !== 'OK' || !address) {
    res.status(404).json({ error: 'Endereço não encontrado' });
    return;
  }
  res.json({ address });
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

  if (mapsProvider !== 'google') {
    const route = await osmRoute(originLat, originLng, destLat, destLng);
    if (!route) { res.status(404).json({ error: 'Rota não encontrada' }); return; }
    res.json({ encoded: route.encoded, distanceM: Math.round(route.distanceM), durationS: Math.round(route.durationS), provider: 'osm' });
    return;
  }
  const url = googleUrl('directions/json', {
    origin: `${originLat},${originLng}`,
    destination: `${destLat},${destLng}`,
    mode: 'driving',
    language: 'pt-BR',
  });
  if (!url) {
    res.status(503).json({ error: 'Directions não configurado no servidor' });
    return;
  }

  const response = await googleFetch(url);
  if (!response.ok) {
    res.status(502).json({ error: 'Google Directions indisponível' });
    return;
  }
  const data = await response.json() as {
    status?: string;
    routes?: Array<{ overview_polyline?: { points?: string } }>;
  };
  const encoded = data.routes?.[0]?.overview_polyline?.points;
  if (data.status !== 'OK' || !encoded) {
    res.status(404).json({ error: 'Rota não encontrada', status: data.status });
    return;
  }
  res.json({ encoded });
}));

export default router;
