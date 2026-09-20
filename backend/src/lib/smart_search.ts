import { randomUUID } from 'crypto';
import { prisma } from './prisma';
import { interpretSearch, intentKey } from './search_intent';
import { searchCatalog } from './search_catalog';
import { searchGoogle, SearchUpstreamError, placesConfigured } from './google_search';
import { mapboxAutocomplete } from './mapbox';
import logger from './logger';
import type { SearchPosition, SearchPrediction } from './search_types';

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

// ── Busca principal ───────────────────────────────────────────────────────────
export async function smartSearch(
  input: string,
  position: SearchPosition,
  userId: string,
  session?: string,
) {
  const analysis = await interpretSearch(input);

  // 1. Catálogo local (custo zero — banco próprio / dados do scraper)
  let predictions = await searchCatalog(analysis, position);
  let provider = predictions.length ? 'catalog' : 'google';

  // 2. Google Places (ou Mapbox como fallback) quando catálogo não tem resultado
  if (!predictions.length) {
    if (placesConfigured()) {
      predictions = await searchGoogle(analysis, position, session);
      // Persiste resultados em background antes mesmo do clique
      persistGoogleResults(predictions).catch(() =>
        logger.warn('Persistência em background falhou'),
      );
    } else {
      provider = 'mapbox';
      const mapboxResults = await mapboxAutocomplete(input, position.lat, position.lng);
      predictions = mapboxResults.map(p => ({
        place_id: p.placeId,
        description: p.description,
        structured_formatting: { main_text: p.mainText, secondary_text: p.secondaryText },
        distance_meters: p.distanceMeters,
        types: p.types,
        source: 'mapbox' as const,
        meta: { lat: p.lat, lng: p.lng, kind: 'place' as const },
      }));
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

  // 4. Enriquece cada prediction com ações contextuais e sessionToken (endereços)
  const enrichedPredictions = predictions.map(p => ({
    ...p,
    actions: buildActions(p),
    meta: {
      ...p.meta,
      // sessionToken só vai em resultados de endereço do Google (Places Autocomplete)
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
