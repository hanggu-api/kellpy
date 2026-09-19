import { prisma } from './prisma';
import { haversineKm } from './geo';
import type { SearchAnalysis, SearchPosition, SearchPrediction } from './search_types';

export async function searchCatalog(analysis: SearchAnalysis, position: SearchPosition): Promise<SearchPrediction[]> {
  const terms = [...new Set([analysis.searchQuery, ...analysis.terms])].filter(Boolean);
  const latDelta = position.radius / 111000;
  const lngDelta = position.radius / (111000 * Math.max(0.01, Math.cos(position.lat * Math.PI / 180)));
  const bounds = { lat: { gte: position.lat - latDelta, lte: position.lat + latDelta }, lng: { gte: position.lng - lngDelta, lte: position.lng + lngDelta } };
  const contains = (term: string) => ({ contains: term, mode: 'insensitive' as const });
  // As tabelas novas podem ainda não estar migradas; os cadastros existentes continuam pesquisáveis.
  const [places, items, stock] = await Promise.all([
    prisma.importedPlace.findMany({ where: { active: true, ...bounds,
      OR: terms.flatMap(term => [{ name: contains(term) }, { address: contains(term) }, { category: contains(term) }]),
    }, take: 200 }).catch(() => []),
    prisma.searchCatalogItem.findMany({ where: { active: true, AND: [{ OR: [{ available: true }, { available: null }] }], ...bounds,
      OR: terms.flatMap(term => [{ name: contains(term) }, { category: contains(term) }, { keywords: { has: term } }]),
    }, take: 200 }).catch(() => []),
    analysis.kind === 'product' ? prisma.pharmacyStock.findMany({ where: { inStock: true,
      Medicine: { active: true, OR: terms.map(term => ({ name: contains(term) })) }, Pharmacy: { ...bounds },
    }, include: { Medicine: true, Pharmacy: true }, take: 100 }).catch(() => []) : Promise.resolve([]),
  ]);
  const result: SearchPrediction[] = [
    ...places.map(p => ({
      place_id: `catalog:place:${p.id}`, description: `${p.name}, ${p.address}`,
      structured_formatting: { main_text: p.name, secondary_text: p.address }, distance_meters: null,
      types: [p.category], source: 'catalog' as const,
      meta: { lat: p.lat, lng: p.lng, kind: 'place' as const, phone: p.phone, website: p.website,
        openNow: null, openingHours: p.openingHours ? [p.openingHours] : [] },
    })),
    ...items.map(p => ({
      place_id: `catalog:item:${p.id}`, description: `${p.name} — ${p.merchantName}, ${p.address}`,
      structured_formatting: { main_text: p.name, secondary_text: `${p.merchantName} · ${p.address}` }, distance_meters: null,
      types: [p.category], source: 'catalog' as const,
      meta: { lat: p.lat, lng: p.lng, kind: p.kind === 'product' ? 'product' as const : 'service' as const,
        phone: p.phone, website: p.website, whatsapp: p.whatsapp, orderUrl: p.orderUrl, available: p.available, openNow: null },
    })),
    ...stock.filter(p => Date.now() - p.updatedAt.getTime() < 86400000).map(p => ({
      place_id: `catalog:stock:${p.id}`, description: `${p.Medicine.name} — ${p.Pharmacy.name}, ${p.Pharmacy.address}`,
      structured_formatting: { main_text: p.Medicine.name, secondary_text: `${p.Pharmacy.name} · ${p.Pharmacy.address}` },
      distance_meters: null, types: ['pharmacy'], source: 'catalog' as const,
      meta: { lat: p.Pharmacy.lat, lng: p.Pharmacy.lng, kind: 'product' as const, available: true,
        phone: p.Pharmacy.phone, whatsapp: p.Pharmacy.whatsapp, website: p.Pharmacy.website, openNow: null },
    })),
  ];
  return result.map(p => ({ ...p, distance_meters: Math.round(haversineKm(position, { lat: p.meta.lat!, lng: p.meta.lng! }) * 1000) }))
    .filter(p => p.distance_meters <= position.radius && (!analysis.openNow || p.meta.openNow === true))
    .sort((a, b) => a.distance_meters - b.distance_meters).slice(0, 7);
}
