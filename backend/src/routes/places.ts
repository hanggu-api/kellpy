import { Router } from 'express';
import { z } from 'zod';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';
import { haversineKm } from '../lib/geo';

const router = Router();
// Sem autenticação para autocomplete público

const coordinate = (min: number, max: number) => z.string().trim().min(1)
  .transform(Number).pipe(z.number().finite().min(min).max(max));

const querySchema = z.object({
  lat: coordinate(-90, 90),
  lng: coordinate(-180, 180),
  radiusKm: coordinate(0.01, 100).default('10'),
  q: z.string().trim().max(100).default(''),
  category: z.string().optional(),
  limit: coordinate(1, 50).default('20'),
});

interface ImportedPlace {
  id: string;
  name: string;
  address: string;
  neighborhood: string | null;
  city: string;
  state: string;
  postcode: string | null;
  lat: number;
  lng: number;
  category: string;
  phone: string | null;
  website: string | null;
  openingHours: string | null;
  source: string;
  cityContext: string;
  active: boolean;
  createdAt: Date;
  updatedAt: Date;
  distanceKm?: number;
}

/**
 * GET /api/places/autocomplete
 * Busca lugares para autocomplete (nome + proximidade)
 * Query: lat, lng, radiusKm, q (texto), category, limit
 */
router.get('/autocomplete', asyncHandler(async (req, res) => {
  const parsed = querySchema.safeParse(req.query);
  if (!parsed.success) {
    res.status(400).json({ error: 'Parâmetros inválidos', details: parsed.error.flatten() });
    return;
  }

  const { lat, lng, radiusKm, q, category, limit } = parsed.data;

  // Query raw SQL para tabela ImportedPlace (não está no Prisma schema)
  const sql = `
    SELECT 
      id, name, address, neighborhood, city, state, postcode,
      lat, lng, category, phone, website, "openingHours",
      source, "cityContext", active, "createdAt", "updatedAt"
    FROM "ImportedPlace"
    WHERE active = true AND "cityContext" = 'Imperatriz-MA'
    ${q ? `AND (name ILIKE $1 OR address ILIKE $1 OR category ILIKE $1)` : ''}
    ${category ? `AND category = $${q ? 2 : 1}` : ''}
    ORDER BY 
      CASE WHEN $${q ? (category ? 3 : 2) : (category ? 2 : 1)} > 0 AND name ILIKE $${q ? (category ? 3 : 2) : (category ? 2 : 1)} THEN 0 ELSE 1 END,
      name
    LIMIT $${q ? (category ? 4 : 3) : (category ? 3 : 2)}
  `;

  const params = [];
  if (q) params.push(`%${q}%`);
  if (category) params.push(category);
  if (q || category) params.push(q ? `%${q}%` : '%');
  params.push(limit);

  try {
    console.log('Executing SQL with params:', params);
    const places = await prisma.$queryRawUnsafe<ImportedPlace[]>(sql, ...params);
    console.log('Found places:', places.length);

    // Calcular distância e filtrar por raio
    const withDistance = places
      .map(place => ({
        ...place,
        distanceKm: haversineKm({ lat, lng }, { lat: place.lat, lng: place.lng })
      }))
      .filter(place => place.distanceKm <= radiusKm)
      .sort((a, b) => a.distanceKm - b.distanceKm)
      .slice(0, limit)
      .map(place => ({
        ...place,
        distanceKm: Math.round(place.distanceKm * 1000) / 1000
      }));

    res.json(withDistance);
  } catch (error) {
    console.error('Erro ao buscar lugares:', error);
    res.status(500).json({ error: 'Erro interno ao buscar lugares' });
  }
}));

/**
 * GET /api/places/categories
 * Lista categorias disponíveis
 */
router.get('/categories', asyncHandler(async (req, res) => {
  const sql = `
    SELECT DISTINCT category, COUNT(*) as count
    FROM "ImportedPlace"
    WHERE active = true AND "cityContext" = 'Imperatriz-MA'
    GROUP BY category
    ORDER BY count DESC
  `;
  const categories = await prisma.$queryRawUnsafe<{category: string, count: number}[]>(sql);
  res.json(categories.map(c => ({ category: c.category, count: Number(c.count) })));
}));

export default router;