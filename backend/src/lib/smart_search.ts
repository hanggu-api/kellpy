import { randomUUID } from 'crypto';
import { prisma } from './prisma';
import { interpretSearch, intentKey } from './search_intent';
import { searchCatalog } from './search_catalog';
import { searchGoogle, SearchUpstreamError, placesConfigured } from './google_search';
import { osmAutocomplete } from './osm';
import { searchBoxSuggest } from './mapbox_searchbox';
import { haversineKm } from './geo';
import { resolvePlaceGroup } from './place_groups';
import logger from './logger';
import type { SearchAnalysis, SearchPosition, SearchPrediction } from './search_types';

// ── Ações disponíveis por resultado ──────────────────────────────────────────
// O Flutter usa esses dados para exibir botões contextuais em cada card:
// "Pedir corrida até aqui", "WhatsApp", "Ligar", "Ver site"
export interface PredictionActions {
  rideHere: boolean;       // coordenadas disponíveis → pode solicitar corrida
  whatsapp?: string;       // link wa.me/<número>
  phone?: string;          // número E.164 para discagem direta
  orderUrl?: string;       // link de pedido/reserva online
  websiteUrl?: string;     // site do estabelecimento
}

function buildActions(p: SearchPrediction): PredictionActions {
  const hasCoords = p.meta.lat != null && p.meta.lng != null;
  const raw = p.meta.phone ?? null;
  const phone = raw?.replace(/\D/g, '') ?? null;
  const whatsapp = p.meta.whatsapp
    ? `https://wa.me/${p.meta.whatsapp.replace(/\D/g, '')}`
    : phone && phone.length >= 10
      ? `https://wa.me/55${phone}`
      : undefined;
  return {
    rideHere: hasCoords && p.meta.kind !== 'address',
    ...(whatsapp ? { whatsapp } : {}),
    ...(raw ? { phone: raw } : {}),
    ...(p.meta.orderUrl ? { orderUrl: p.meta.orderUrl } : {}),
    ...(p.meta.website ? { websiteUrl: p.meta.website } : {}),
  };
}

// ── Persistir resultados do Google no catálogo local ─────────────────────────
// Salva antes mesmo do usuário clicar — economiza chamadas futuras ao Google.
async function persistGoogleResults(
  predictions: Awaited<ReturnType<typeof searchGoogle>>,
) {
  if (!predictions.length) return;
  for (const p of predictions) {
    if (!p.meta.lat || !p.meta.lng) continue; // endereços sem coords: não persistir
    try {
      await prisma.importedPlace.upsert({
        where: { googlePlaceId: p.place_id },
        create: {
          id: randomUUID(),
          googlePlaceId: p.place_id,
          name: p.structured_formatting.main_text.slice(0, 300),
          address: p.structured_formatting.secondary_text.slice(0, 500),
          city: 'Imperatriz',
          lat: p.meta.lat,
          lng: p.meta.lng,
          category: p.meta.kind === 'place' ? (p.types[0] ?? 'establishment') : 'address',
          phone: p.meta.phone ?? undefined,
          website: p.meta.website ?? undefined,
          openingHours: p.meta.openingHours?.join('; '),
          source: 'google_autocomplete',
          cityContext: 'Imperatriz-MA',
          updatedAt: new Date(),
        },
        update: {
          openingHours: p.meta.openingHours?.join('; ') ?? undefined,
          phone: p.meta.phone ?? undefined,
          website: p.meta.website ?? undefined,
          updatedAt: new Date(),
        },
      });
    } catch (err) {
      logger.warn('Falha ao persistir resultado do Google', {
        placeId: p.place_id,
        error: (err as Error).message,
      });
    }
  }
}

async function searchOpenStreetMap(analysis: SearchAnalysis, position: SearchPosition): Promise<SearchPrediction[]> {
  const results = await osmAutocomplete(analysis.searchQuery, position.lat, position.lng);
  return results.map((result) => {
    const lat = Number(result.lat);
    const lng = Number(result.lon);
    return {
      place_id: result.place_id,
      description: result.description,
      structured_formatting: result.structured_formatting,
      distance_meters: result.distance_meters ?? Math.round(haversineKm(position, { lat, lng }) * 1000),
      types: result.types,
      source: 'osm' as const,
      meta: {
        lat,
        lng,
        kind: analysis.kind,
        group: resolvePlaceGroup(result.types, analysis.category, result.description),
        attributions: [{ provider: 'OpenStreetMap', providerUri: 'https://www.openstreetmap.org/copyright' }],
      },
    };
  });
}

// ── Busca principal ───────────────────────────────────────────────────────────
export async function smartSearch(
  input: string,
  position: SearchPosition,
  userId: string,
  session?: string,
  forceAddress = false,
) {
  const interpreted = await interpretSearch(input);
  const analysis = forceAddress && interpreted.kind !== 'address'
    ? { ...interpreted, kind: 'address' as const }
    : interpreted;

  // 1. Catálogo local (custo zero — banco próprio / dados do scraper)
  let predictions = await searchCatalog(analysis, position);
  let provider = predictions.length ? 'catalog' : analysis.kind === 'address' ? 'mapbox' : 'google';

  // 2. Addresses use Mapbox Search Box; place searches retain Google enrichment.
  if (!predictions.length) {
    if (analysis.kind === 'address') {
      try {
        const searchSession = session ?? randomUUID();
        const result = await searchBoxSuggest(
          analysis.searchQuery,
          searchSession,
          position.lat,
          position.lng,
          'address,street,poi,place,locality,neighborhood,postcode',
        );
        predictions = result.predictions.map((prediction) => ({
          place_id: prediction.place_id,
          description: prediction.description,
          structured_formatting: prediction.structured_formatting,
          distance_meters: prediction.distance_meters ?? null,
          types: prediction.types,
          source: 'mapbox' as const,
          meta: {
            lat: null,
            lng: null,
            kind: 'address' as const,
            group: 'generic' as const,
            sessionToken: searchSession,
            attributions: [{
              provider: 'Mapbox',
              providerUri: 'https://www.mapbox.com/about/maps/',
            }],
          },
        }));
        provider = 'mapbox';
      } catch (error) {
        logger.warn('Mapbox Search Box indisponível; usando OpenStreetMap', {
          error: error instanceof Error ? error.message : 'unknown',
        });
        predictions = await searchOpenStreetMap(analysis, position);
        provider = 'osm';
      }
    } else if (placesConfigured()) {
      try {
        predictions = await searchGoogle(analysis, position, session);
        persistGoogleResults(predictions).catch(() =>
          logger.warn('Persistência em background falhou'),
        );
        provider = 'google';
      } catch (error) {
        logger.warn('Google Places indisponível; usando OpenStreetMap', {
          error: error instanceof Error ? error.message : 'unknown',
        });
        predictions = await searchOpenStreetMap(analysis, position);
        provider = 'osm';
      }
    } else {
      predictions = await searchOpenStreetMap(analysis, position);
      provider = 'osm';
    }
  }

  // 3. Filtro geográfico estrito: descarta sugestões a mais de 50km (50.000m)
  // ou que mencionem outros estados distantes (ex: - SP, - MG, - TO, - RJ) quando a busca é em Imperatriz - MA.
  const isLocalMA = Math.abs(position.lat - (-5.5266)) < 2 && Math.abs(position.lng - (-47.4777)) < 2;
  predictions = predictions.filter(p => {
    if (p.distance_meters !== null && p.distance_meters > position.radius) {
      return false;
    }
    if (isLocalMA) {
      const text = `${p.description} ${p.structured_formatting.secondary_text}`;
      if (/\b(SP|MG|RJ|PR|RS|SC|BA|GO|PE|CE|DF|ES|MT|MS|AM|AL|PB|RN|SE|PI|AC|AP|RO|RR)\b/i.test(text) &&
          !/\b(MA|Maranh[aã]o|Imperatriz)\b/i.test(text)) {
        return false;
      }
    }
    return true;
  });

  // 4. Registra o receipt de seleção (para aprendizado confirmado)
  const receipt = predictions.length
    ? await prisma.searchSelectionReceipt
        .create({
          data: {
            id: randomUUID(),
            userId,
            intentKey: intentKey(input),
            placeIds: predictions.map(p => p.place_id),
            expiresAt: new Date(Date.now() + 15 * 60000),
          },
        })
        .catch(() => {
          logger.warn('Seleção não poderá ser aprendida: banco indisponível');
          return null;
        })
    : null;

  // 4. Enriquece cada prediction com ações contextuais e mantém a sessão Google
  // nos resultados de endereço; o helper Mapbox já inclui o próprio token.
  const enrichedPredictions = predictions.map(p => ({
    ...p,
    actions: buildActions(p),
    meta: {
      ...p.meta,
      // Resultados Google não carregam o token no meta; o Mapbox já carrega.
      ...(p.source === 'google' && p.meta.kind === 'address' && session
        ? { sessionToken: session }
        : {}),
    },
  }));

  return {
    predictions: enrichedPredictions,
    provider,
    searchId: receipt?.id ?? null,
    nlp: {
      kind: analysis.kind,
      category: analysis.category,
      intent: analysis.category || null,
      originalQuery: input,
      correctedQuery: analysis.searchQuery,
      openNow: analysis.openNow,
      confidence: analysis.confidence,
      source: analysis.source,
    },
    notice:
      analysis.source === 'literal'
        ? 'Interpretação indisponível. Buscando o texto digitado.'
        : null,
  };
}

export async function confirmSearchSelection(
  searchId: string,
  placeId: string,
  userId: string,
): Promise<boolean> {
  return prisma.$transaction(async tx => {
    const receipt = await tx.searchSelectionReceipt.findFirst({
      where: { id: searchId, userId, expiresAt: { gt: new Date() }, placeIds: { has: placeId } },
    });
    if (!receipt) return false;
    const claimed = await tx.searchSelectionReceipt.updateMany({
      where: { id: searchId, confirmed: false },
      data: { confirmed: true },
    });
    if (claimed.count) {
      await tx.searchIntentMemory
        .updateMany({
          where: { key: receipt.intentKey },
          data: { confirmations: { increment: 1 } },
        })
        .catch(() => {});
    }
    return true;
  });
}

export { SearchUpstreamError };
