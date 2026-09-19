import { Router } from 'express';
import { z } from 'zod';
import { requireAuth } from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';
import { haversineKm } from '../lib/geo';

const router = Router();
router.use(requireAuth);

const coordinate = (min: number, max: number) => z.string().trim().min(1)
  .transform(Number).pipe(z.number().finite().min(min).max(max));
const querySchema = z.object({
  lat: coordinate(-90, 90),
  lng: coordinate(-180, 180),
  radiusKm: coordinate(0.01, 100).default('30'),
  q: z.string().trim().max(100).default(''),
  category: z.enum(['restaurant', 'fast_food', 'burger', 'pizza', 'cafe', 'bakery', 'ice_cream', 'pub', 'food_court']).optional(),
});

router.get('/nearby', asyncHandler(async (req, res) => {
  const parsed = querySchema.safeParse(req.query);
  if (!parsed.success) {
    res.status(400).json({ error: 'Coordenadas ou filtros inválidos' });
    return;
  }
  const { lat, lng, radiusKm, q, category } = parsed.data;
  const places = await prisma.foodPlace.findMany({
    where: {
      active: true,
      city: 'Imperatriz',
      ...(category ? { category } : {}),
      ...(q ? { OR: [
        { name: { contains: q, mode: 'insensitive' as const } },
        { cuisine: { contains: q, mode: 'insensitive' as const } },
        { neighborhood: { contains: q, mode: 'insensitive' as const } },
      ] } : {}),
    },
  });
  // Filtrar e ordenar ANTES de arredondar: respeita o raio inclusive nas bordas.
  const result = places.map((place) => ({
    ...place, distanceKm: haversineKm({ lat, lng }, { lat: place.lat, lng: place.lng }),
  })).filter((place) => place.distanceKm <= radiusKm)
    .sort((a, b) => a.distanceKm - b.distanceKm || a.name.localeCompare(b.name))
    .map((place) => ({ ...place, distanceKm: Math.round(place.distanceKm * 1000) / 1000 }));
  res.json(result);
}));

router.get('/:id', asyncHandler(async (req, res) => {
  const place = await prisma.foodPlace.findFirst({ where: { id: req.params.id, active: true } });
  if (!place) {
    res.status(404).json({ error: 'Estabelecimento não encontrado' });
    return;
  }
  res.json(place);
}));

export default router;
