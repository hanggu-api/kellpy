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
  category: z.enum(['restaurant', 'fast_food', 'burger', 'pizza', 'cafe', 'bakery', 'ice_cream', 'pub', 'food_court', 'acai', 'espetinho']).optional(),
});

// Sinônimos PT-BR → categoria do diretório: "pizza" acha pizzaria, "espetinho"
// acha quem vende espetinho, mesmo quando o termo não está no nome do lugar.
// O casamento é por palavra inteira ("barbearia" não é bar).
const CATEGORY_KEYWORDS: Record<string, string[]> = {
  pizza: ['pizza', 'pizzaria'],
  burger: ['hamburguer', 'hamburger', 'hamburgueria', 'burger', 'burguer', 'burgueria', 'hanburge', 'amburguer'],
  ice_cream: ['sorvete', 'sorveteria', 'geladaria', 'popsicle', 'picole'],
  acai: ['açaí', 'acai', 'acaiteria'],
  espetinho: ['espetinho', 'espeto', 'churrasco', 'churrascaria', 'churrasqueira', 'assado', 'kebab'],
  cafe: ['cafe', 'cafeteria', 'coffee'],
  bakery: ['padaria', 'pao', 'confeitaria', 'pastelaria', 'salgados'],
  fast_food: ['lanche', 'lanchonete', 'hotdog', 'hot dog', 'cachorro quente', 'fast food', 'pastel'],
  pub: ['bar', 'pub', 'boteco', 'cervejaria', 'chopperia'],
  restaurant: ['restaurante', 'comida', 'comer', 'marmita', 'almoco', 'jantar'],
};

function categoriesFromQuery(raw: string): string[] | null {
  const q = raw.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
  if (!q) return null;
  const matched = new Set<string>();
  for (const [category, keywords] of Object.entries(CATEGORY_KEYWORDS)) {
    for (const keyword of keywords) {
      const normalized = keyword.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim();
      if (normalized && new RegExp(`\\b${normalized.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\b`).test(q)) {
        matched.add(category);
      }
    }
  }
  return matched.size ? [...matched] : null;
}

router.get('/nearby', asyncHandler(async (req, res) => {
  const parsed = querySchema.safeParse(req.query);
  if (!parsed.success) {
    res.status(400).json({ error: 'Coordenadas ou filtros inválidos' });
    return;
  }
  const { lat, lng, radiusKm, q, category } = parsed.data;
  const latitudeDelta = radiusKm / 110.574;
  const maxAbsLatitude = Math.min(90, Math.abs(lat) + latitudeDelta);
  const longitudeDelta =
    maxAbsLatitude >= 90
      ? 180
      : Math.min(
          180,
          radiusKm /
            (111.32 * Math.cos((maxAbsLatitude * Math.PI) / 180)),
        );
  // Termos de tipo (pizza, espetinho, açaí...) apontam para as categorias
  // correspondentes; o nome continua pesquisável em paralelo.
  const categories = q ? categoriesFromQuery(q) : null;
  const places = await prisma.importedPlace.findMany({
    where: {
      active: true,
      city: 'Imperatriz',
      lat: {
        gte: Math.max(-90, lat - latitudeDelta),
        lte: Math.min(90, lat + latitudeDelta),
      },
      lng: {
        gte: Math.max(-180, lng - longitudeDelta),
        lte: Math.min(180, lng + longitudeDelta),
      },
      ...(category ? { category } : {}),
      ...(q ? { OR: [
        { name: { contains: q, mode: 'insensitive' as const } },
        { neighborhood: { contains: q, mode: 'insensitive' as const } },
        ...(categories ? [{ category: { in: categories } }] : []),
      ] } : {}),
    },
    select: {
      id: true,
      name: true,
      category: true,
      lat: true,
      lng: true,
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
  const place = await prisma.importedPlace.findFirst({ where: { id: req.params.id, active: true } });
  if (!place) {
    res.status(404).json({ error: 'Estabelecimento não encontrado' });
    return;
  }
  res.json(place);
}));

export default router;
