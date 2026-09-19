import { Router } from 'express';
import { requireAuth } from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';
import { CloudflareAiService } from '../lib/cloudflare_ai';
import logger from '../lib/logger';

const router = Router();
const aiService = new CloudflareAiService();

interface PlaceImport {
  name: string;
  address: string;
  lat: number;
  lng: number;
  category?: string;
  neighborhood?: string;
  city?: string;
  postcode?: string;
  phone?: string;
  website?: string;
  opening_hours?: string;
  source?: string;
}

router.post('/places', requireAuth, asyncHandler(async (req, res) => {
  const places = (req.body?.places ?? []) as PlaceImport[];
  const category = String(req.body?.category ?? 'imported');
  const city = String(req.body?.city ?? 'Imperatriz-MA');

  if (!Array.isArray(places) || places.length === 0) {
    res.status(400).json({ error: 'places é obrigatório' });
    return;
  }
  if (places.length > 500) {
    res.status(400).json({ error: 'Máximo 500 lugares por importação' });
    return;
  }

  let imported = 0;
  let skipped = 0;
  const errors: string[] = [];

  for (const place of places) {
    try {
      const lat = Number(place.lat);
      const lng = Number(place.lng);
      if (!Number.isFinite(lat) || !Number.isFinite(lng)) {
        errors.push(`Coordenadas inválidas: ${place.name}`);
        continue;
      }
      if (lat < -90 || lat > 90 || lng < -180 || lng > 180) {
        errors.push(`Coordenadas fora do range: ${place.name}`);
        continue;
      }

      await prisma.importedPlace.create({
        data: {
          name: place.name?.slice(0, 300) ?? 'Sem nome',
          address: place.address?.slice(0, 500) ?? '',
          neighborhood: place.neighborhood?.slice(0, 200) ?? null,
          city: place.city?.slice(0, 200) ?? city,
          postcode: place.postcode?.slice(0, 20) ?? null,
          lat,
          lng,
          category: place.category?.slice(0, 100) ?? category,
          phone: place.phone?.slice(0, 50) ?? null,
          website: place.website?.slice(0, 500) ?? null,
          openingHours: place.opening_hours?.slice(0, 300) ?? null,
          source: place.source ?? 'import',
          cityContext: city,
        },
      });
      imported++;
    } catch (err: any) {
      errors.push(`${place.name}: ${err.message}`);
      skipped++;
    }
  }

  logger.info('Places import', {
    category,
    imported,
    skipped,
    errors: errors.length,
  });

  res.status(201).json({
    imported,
    skipped,
    errors: errors.slice(0, 20),
    total: places.length,
  });
}));

router.get('/places/stats', requireAuth, asyncHandler(async (_req, res) => {
  const stats = await prisma.importedPlace.groupBy({
    by: ['category'],
    _count: { id: true },
    orderBy: { _count: { id: 'desc' } as any },
  });

  const total = await prisma.importedPlace.count();

  res.json({
    total,
    byCategory: stats,
  });
}));

router.get('/places/nearby', requireAuth, asyncHandler(async (req, res) => {
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  const radius = Number(req.query.radius ?? 5000);
  const category = String(req.query.category ?? '');

  if (!Number.isFinite(lat) || !Number.isFinite(lng)) {
    res.status(400).json({ error: 'Coordenadas inválidas' });
    return;
  }

  const where: any = {
    lat: { gte: lat - 0.5, lte: lat + 0.5 },
    lng: { gte: lng - 0.5, lte: lng + 0.5 },
  };

  if (category) {
    where.category = category;
  }

  const places = await prisma.importedPlace.findMany({
    where,
    take: 50,
    orderBy: { name: 'asc' },
  });

  const haversine = (lat1: number, lng1: number, lat2: number, lng2: number): number => {
    const R = 6371;
    const dLat = (lat2 - lat1) * Math.PI / 180;
    const dLng = (lng2 - lng1) * Math.PI / 180;
    const a = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
      Math.cos(lat1 * Math.PI / 180) * Math.cos(lat2 * Math.PI / 180) *
      Math.sin(dLng / 2) * Math.sin(dLng / 2);
    return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  };

  const withDistance = places
    .map((p: { lat: number; lng: number; name: string }) => ({
      ...p,
      distanceM: Math.round(haversine(lat, lng, p.lat, p.lng) * 1000),
    }))
    .filter((p: { distanceM: number }) => p.distanceM <= radius)
    .sort((a: { distanceM: number }, b: { distanceM: number }) => a.distanceM - b.distanceM);

  res.json({ places: withDistance, total: withDistance.length });
}));

router.get('/places/ai-suggest', requireAuth, asyncHandler(async (req, res) => {
  const query = String(req.query.q ?? '').trim();
  if (query.length < 3) {
    res.status(400).json({ error: 'Query muito curta' });
    return;
  }

  if (!aiService.isEnabled) {
    res.json({
      message: 'Cloudflare AI não disponível',
      fallback: true,
    });
    return;
  }

  const result = await aiService.analyzeQuery(query);
  res.json(result);
}));

export default router;