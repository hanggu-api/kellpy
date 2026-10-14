import { prisma } from './prisma';
import { haversineKm } from './geo';
import { resolvePlaceGroup } from './place_groups';
import type { SearchAnalysis, SearchPosition, SearchPrediction } from './search_types';

export async function searchCatalog(analysis: SearchAnalysis, position: SearchPosition): Promise<SearchPrediction[]> {
  const terms = [...new Set([analysis.searchQuery, ...analysis.terms])].filter(Boolean);
  const latDelta = position.radius / 111000;
  const lngDelta = position.radius / (111000 * Math.max(0.01, Math.cos(position.lat * Math.PI / 180)));
  const bounds = { lat: { gte: position.lat - latDelta, lte: position.lat + latDelta }, lng: { gte: position.lng - lngDelta, lte: position.lng + lngDelta } };
  const contains = (term: string) => ({ contains: term, mode: 'insensitive' as const });
  // Farmácias cadastradas (tabela Pharmacy): entram quando o termo ou a categoria
  // indicam farmácia/drogaria — o kind pode ser 'product' ("farmácia") ou 'place'.
  const pharmacyTerms = terms.filter((t) =>
    /farmac|drogaria|pharmac|remedio|medicamento/i.test(t),
  );
  const wantsPharmacy =
    pharmacyTerms.length > 0 ||
    /pharmac|farmacia|drogaria/i.test(analysis.category);
  // As tabelas novas podem ainda não estar migradas; os cadastros existentes continuam pesquisáveis.
  const [places, items, stock, pharmacies] = await Promise.all([
    prisma.importedPlace.findMany({ where: { active: true, ...bounds,
      OR: terms.flatMap(term => [{ name: contains(term) }, { address: contains(term) }, { category: contains(term) }]),
    }, take: 200 }).catch(() => []),
    prisma.searchCatalogItem.findMany({ where: { active: true, AND: [{ OR: [{ available: true }, { available: null }] }], ...bounds,
      OR: terms.flatMap(term => [{ name: contains(term) }, { category: contains(term) }, { keywords: { has: term } }]),
    }, take: 200 }).catch(() => []),
    analysis.kind === 'product' ? prisma.pharmacyStock.findMany({ where: { inStock: true,
      medicine: { active: true, OR: terms.map(term => ({ name: contains(term) })) }, pharmacy: { ...bounds },
    }, include: { medicine: true, pharmacy: true }, take: 100 }).catch(() => []) : Promise.resolve([]),
    wantsPharmacy ? prisma.pharmacy.findMany({ where: { open: true, ...bounds,
      OR: pharmacyTerms.length
        ? pharmacyTerms.flatMap(term => [{ name: contains(term) }, { address: contains(term) }, { neighborhood: contains(term) }])
        : [{ city: contains('Imperatriz') }],
    }, take: 50 }).catch(() => []) : Promise.resolve([]),
  ]);
  const result: SearchPrediction[] = [
    ...places.map(p => ({
      place_id: `catalog:place:${p.id}`, description: `${p.name}, ${p.address}`,
      structured_formatting: { main_text: p.name, secondary_text: p.address }, distance_meters: null,
      types: [p.category], source: 'catalog' as const,
      meta: { lat: p.lat, lng: p.lng, kind: 'place' as const, phone: p.phone, website: p.website,
        group: resolvePlaceGroup([p.category], p.category, `${p.name} ${p.address}`),
        openNow: null, openingHours: p.openingHours ? [p.openingHours] : [] },
    })),
    ...items.map(p => ({
      place_id: `catalog:item:${p.id}`, description: `${p.name} — ${p.merchantName}, ${p.address}`,
      structured_formatting: { main_text: p.name, secondary_text: `${p.merchantName} · ${p.address}` }, distance_meters: null,
      types: [p.category], source: 'catalog' as const,
      meta: { lat: p.lat, lng: p.lng, kind: p.kind === 'product' ? 'product' as const : 'service' as const,
        phone: p.phone, website: p.website, whatsapp: p.whatsapp, orderUrl: p.orderUrl, available: p.available, openNow: null,
        group: resolvePlaceGroup([p.category], p.category, `${p.name} ${p.merchantName}`) },
    })),
    ...stock.filter(p => Date.now() - p.updatedAt.getTime() < 86400000).map(p => ({
      place_id: `catalog:stock:${p.id}`, description: `${p.medicine.name} — ${p.pharmacy.name}, ${p.pharmacy.address}`,
      structured_formatting: { main_text: p.medicine.name, secondary_text: `${p.pharmacy.name} · ${p.pharmacy.address}` },
      distance_meters: null, types: ['pharmacy'], source: 'catalog' as const,
      meta: { lat: p.pharmacy.lat, lng: p.pharmacy.lng, kind: 'product' as const, available: true,
        phone: p.pharmacy.phone, whatsapp: p.pharmacy.whatsapp, website: p.pharmacy.website, openNow: null,
        group: 'pharmacy' as const },
    })),
    // Farmácias cadastradas: entram como 'place' para aparecer na lista de
    // estabelecimentos (avatar usa o logo; detalhe usa o perfil local).
    ...pharmacies.map(p => ({
      place_id: `catalog:pharmacy:${p.id}`,
      description: `${p.name}, ${p.address}${p.neighborhood ? ` - ${p.neighborhood}` : ''}`,
      structured_formatting: { main_text: p.name, secondary_text: `${p.address}${p.neighborhood ? ` - ${p.neighborhood}` : ''}` },
      distance_meters: null, types: ['pharmacy'], source: 'catalog' as const,
      meta: { lat: p.lat, lng: p.lng, kind: 'place' as const,
        phone: p.phone, website: p.website, whatsapp: p.whatsapp,
        group: 'pharmacy' as const,
        openNow: p.is24h ? true : p.open, profileImageUrl: p.logoUrl ?? p.imageUrl ?? null },
    })),
  ];
  return result.map(p => ({ ...p, distance_meters: Math.round(haversineKm(position, { lat: p.meta.lat!, lng: p.meta.lng! }) * 1000) }))
    .filter(p => p.distance_meters <= position.radius && (!analysis.openNow || p.meta.openNow === true))
    .sort((a, b) => a.distance_meters - b.distance_meters).slice(0, 7);
}
