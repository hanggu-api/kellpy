import { Router } from 'express';
import { requireAuth } from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';
import { haversineKm } from '../lib/geo';

const router = Router();
router.use(requireAuth);

function validCoords(lat: number, lng: number): boolean {
  return Number.isFinite(lat) && Number.isFinite(lng)
    && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;
}

function dec(v: unknown): number | null {
  if (v == null) return null;
  if (typeof v === 'number') return v;
  const n = Number(String(v));
  return Number.isFinite(n) ? n : null;
}

/**
 * GET /pharmacies/nearby?lat&lng&radiusKm
 * Lista farmácias ordenadas por distância (haversine).
 */
router.get('/nearby', asyncHandler(async (req, res) => {
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  const radiusKm = Math.min(Number(req.query.radiusKm ?? 30), 100);
  if (!validCoords(lat, lng) || !Number.isFinite(radiusKm) || radiusKm <= 0) {
    res.status(400).json({ error: 'Coordenadas inválidas' });
    return;
  }
  const pharmacies = await prisma.pharmacy.findMany({ where: { open: true } });
  const result = pharmacies
    .map((p) => ({
      ...p,
      distanceKm: Math.round(haversineKm({ lat, lng }, { lat: p.lat, lng: p.lng }) * 100) / 100,
    }))
    .filter((p) => p.distanceKm <= radiusKm)
    .sort((a, b) => a.distanceKm - b.distanceKm);
  res.json(result);
}));

/**
 * GET /pharmacies/medicines?q
 * Busca remédios no catálogo (autocomplete).
 */
router.get('/medicines', asyncHandler(async (req, res) => {
  const q = String(req.query.q ?? '').trim();
  if (q.length < 2) { res.json([]); return; }
  const medicines = await prisma.medicine.findMany({
    where: { active: true, name: { contains: q, mode: 'insensitive' } },
    take: 10,
    orderBy: { name: 'asc' },
  });
  res.json(medicines);
}));
/**
 * GET /pharmacies/medicines/:id/nearby?lat&lng&radiusKm
 * ⭐ Ao clicar no remédio: farmácias COM o remédio em estoque,
 * ordenadas por distância.
 */
router.get('/medicines/:id/nearby', asyncHandler(async (req, res) => {
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  const radiusKm = Math.min(Number(req.query.radiusKm ?? 30), 100);
  if (!validCoords(lat, lng) || !Number.isFinite(radiusKm) || radiusKm <= 0) {
    res.status(400).json({ error: 'Coordenadas inválidas' });
    return;
  }
  const medicine = await prisma.medicine.findUnique({ where: { id: req.params.id } });
  if (!medicine) { res.status(404).json({ error: 'Remédio não encontrado' }); return; }
  const stocks = await prisma.pharmacyStock.findMany({
    where: { medicineId: medicine.id, inStock: true, pharmacy: { open: true } },
    include: { pharmacy: true },
  });
  // Sem integração de estoque, mostrar o diretório sem afirmar disponibilidade.
  const pharmacies = await prisma.pharmacy.findMany({ where: { open: true } });
  const stockByPharmacy = new Map(stocks.map((s) => [s.pharmacyId, s]));
  const result = pharmacies
    .map((pharmacy) => {
      const stock = stockByPharmacy.get(pharmacy.id);
      const distanceKm = Math.round(
        haversineKm({ lat, lng }, { lat: pharmacy.lat, lng: pharmacy.lng }) * 100,
      ) / 100;
      return {
        pharmacy: { ...pharmacy, distanceKm },
        price: stock ? dec(stock.price) : null,
        availability: stock ? 'in_stock' : 'unconfirmed',
        distanceKm,
      };
    })
    .filter((r) => r.distanceKm <= radiusKm)
    .sort((a, b) => a.distanceKm - b.distanceKm);
  res.json({ medicine, pharmacies: result });
}));

/**
 * GET /pharmacies/:id — detalhe (endereço, telefone, site, instagram, logo).
 */
router.get('/:id', asyncHandler(async (req, res) => {
  const pharmacy = await prisma.pharmacy.findUnique({
    where: { id: req.params.id },
    include: {
      stocks: {
        where: { inStock: true },
        include: { medicine: true },
        take: 50,
      },
    },
  });
  if (!pharmacy) { res.status(404).json({ error: 'Farmácia não encontrada' }); return; }
  res.json({
    ...pharmacy,
    medicines: pharmacy.stocks.map((s) => ({
      id: s.medicine.id,
      name: s.medicine.name,
      dosage: s.medicine.dosage,
      price: dec(s.price),
    })),
    stocks: undefined,
  });
}));

export default router;
