import path from 'node:path';
import { prisma } from './prisma';
import { haversineKm } from './geo';
import { nameSimilarity } from './place_profile';

// ── Cardápio do estabelecimento (place page / marketplace) ─────────────────
//
// O documento completo vive em PlaceMenu.payload (gerado a partir de
// prisma/data/menus/*.json pelo seed). Aqui apenas validamos/montamos a
// resposta e resolvemos a identificação do lugar, espelhando a mesma lógica
// do findLocalSocial: chave exata primeiro, e só então nome + proximidade.

export interface PlaceMenuCategoryItem {
  productKey: string;
  name: string;
  description: string;
  price: string;
  priceCents: number | null;
  priceOriginal: string | null;
  imageUrl: string | null;
  optionGroups: PlaceMenuOptionGroup[];
}

export interface PlaceMenuOptionGroup {
  id: string;
  name: string;
  required: boolean;
  maxSelections: number;
  options: PlaceMenuOption[];
}

export interface PlaceMenuOption {
  id: string;
  name: string;
  priceCents: number;
}

export interface PlaceMenuCategory {
  name: string;
  items: PlaceMenuCategoryItem[];
}

export interface PlaceMenuResult {
  placeKey: string;
  name: string;
  source: string;
  sourceLabel: string | null;
  categories: PlaceMenuCategory[];
  itemCount: number;
}

interface MenuPayload {
  source?: unknown;
  sourceLabel?: unknown;
  categories?: unknown;
}

function parseCategories(raw: unknown): PlaceMenuCategory[] {
  if (!Array.isArray(raw)) return [];
  const categories: PlaceMenuCategory[] = [];
  for (const [categoryIndex, cat] of raw.entries()) {
    if (!cat || typeof cat !== 'object') continue;
    const c = cat as { name?: unknown; items?: unknown };
    if (typeof c.name !== 'string' || !Array.isArray(c.items)) continue;
    const items: PlaceMenuCategoryItem[] = [];
    for (const [itemIndex, rawItem] of c.items.entries()) {
      if (!rawItem || typeof rawItem !== 'object') continue;
      const it = rawItem as Record<string, unknown>;
      if (typeof it.name !== 'string') continue;
      const price = typeof it.price === 'string' ? it.price : '';
      items.push({
        productKey: `${categoryIndex}:${itemIndex}`,
        name: it.name,
        description: typeof it.description === 'string' ? it.description : '',
        price,
        priceCents: parsePriceCents(price),
        priceOriginal: typeof it.priceOriginal === 'string' && it.priceOriginal ? it.priceOriginal : null,
        imageUrl: typeof it.imageFile === 'string' && it.imageFile ? menuPhotoUrl(it.imageFile) : null,
        optionGroups: parseOptionGroups(it.optionGroups, categoryIndex, itemIndex),
      });
    }
    if (items.length > 0) categories.push({ name: c.name, items });
  }
  return categories;
}

function parsePriceCents(raw: string): number | null {
  const normalized = raw.trim().replace(/^R\$\s*/i, '').replace(/\s/g, '');
  if (!/^\d+(?:\.\d{3})*(?:,\d{1,2})?$/.test(normalized)) return null;
  const cents = Number(normalized.replace(/\./g, '').replace(',', '.')) * 100;
  return Number.isSafeInteger(Math.round(cents)) && cents > 0
    ? Math.round(cents)
    : null;
}

function parseOptionGroups(
  raw: unknown,
  categoryIndex: number,
  itemIndex: number,
): PlaceMenuOptionGroup[] {
  if (!Array.isArray(raw)) return [];
  const groups: PlaceMenuOptionGroup[] = [];
  for (const [groupIndex, rawGroup] of raw.entries()) {
    if (!rawGroup || typeof rawGroup !== 'object') continue;
    const group = rawGroup as Record<string, unknown>;
    if (typeof group.name !== 'string' || !Array.isArray(group.options)) continue;
    const options: PlaceMenuOption[] = [];
    for (const [optionIndex, rawOption] of group.options.entries()) {
      if (!rawOption || typeof rawOption !== 'object') continue;
      const option = rawOption as Record<string, unknown>;
      if (typeof option.name !== 'string') continue;
      const priceCents = parsePriceCents(
        typeof option.price === 'string' ? option.price : 'R$ 0,00',
      ) ?? 0;
      options.push({
        id: `${categoryIndex}:${itemIndex}:${groupIndex}:${optionIndex}`,
        name: option.name,
        priceCents,
      });
    }
    if (options.length === 0) continue;
    const maxSelections = typeof group.maxSelections === 'number' &&
        Number.isInteger(group.maxSelections) && group.maxSelections > 0
      ? Math.min(group.maxSelections, options.length)
      : 1;
    groups.push({
      id: `${categoryIndex}:${itemIndex}:${groupIndex}`,
      name: group.name,
      required: group.required === true,
      maxSelections,
      options,
    });
  }
  return groups;
}

/**
 * Localiza o cardápio do lugar.
 *
 * 1) Chave exata: placeKey === placeId (e o id cru do ImportedPlace, cobrindo
 *    o prefixo "catalog:place:").
 * 2) Fallback por proximidade + nome (≥0.6): cobre o clique num placeId do
 *    Google/Mapbox, cuja chave não temos cadastro — mesma régua usada pelo
 *    perfil do lugar para não "grudar" cardápio de vizinho diferente.
 */
export async function getPlaceMenu(params: {
  placeId: string;
  fallbackName?: string;
  lat?: number | null;
  lng?: number | null;
}): Promise<PlaceMenuResult | null> {
  const { placeId, fallbackName = '', lat = null, lng = null } = params;

  const candidates = await prisma.placeMenu.findMany({ where: { active: true } });
  if (candidates.length === 0) return null;

  const catalogMatch = /^catalog:place:(.+)$/.exec(placeId);
  const bareId = catalogMatch ? catalogMatch[1] : placeId;

  let match =
    candidates.find((m) => m.placeKey === placeId)
    ?? candidates.find((m) => m.placeKey === `catalog:place:${bareId}`)
    ?? candidates.find((m) => m.placeKey.endsWith(`:${bareId}`))
    ?? null;

  if (!match && fallbackName && lat != null && lng != null) {
    let best: { menu: (typeof candidates)[number]; score: number } | null = null;
    for (const m of candidates) {
      if (m.lat == null || m.lng == null) continue;
      if (haversineKm({ lat, lng }, { lat: m.lat, lng: m.lng }) > 0.2) continue;
      const score = nameSimilarity(fallbackName, m.name);
      if (score >= 0.6 && (best == null || score > best.score)) best = { menu: m, score };
    }
    match = best?.menu ?? null;
  }

  if (!match) return null;

  const payload = (match.payload ?? {}) as MenuPayload;
  const categories = parseCategories(payload.categories);
  if (categories.length === 0) return null;

  return {
    placeKey: match.placeKey,
    name: match.name,
    source: typeof payload.source === 'string' ? payload.source : 'unknown',
    sourceLabel: typeof payload.sourceLabel === 'string' ? payload.sourceLabel : null,
    categories,
    itemCount: categories.reduce((acc, c) => acc + c.items.length, 0),
  };
}

/** Caminho relativo (o app prefixa com ApiConfig.baseUrl). */
export function menuPhotoUrl(imageFile: string): string {
  return `/geo/places/menu/photo/${encodeURIComponent(imageFile)}`;
}

// Arquivos de foto servidos de prisma/data/menu_images — nome estrito para
// barrar path traversal (sem "/", ".." ou caracteres fora do esperado).
const MENU_IMAGE_FILE_RE = /^[A-Za-z0-9][A-Za-z0-9_-]*\.(?:jpg|jpeg|png|webp)$/i;

export function isAllowedMenuImage(file: string): boolean {
  return MENU_IMAGE_FILE_RE.test(file);
}

// dist/routes → backend/... e src/routes → backend/... (mesmo relativo).
export function menuImagesDir(): string {
  return path.resolve(__dirname, '../../prisma/data/menu_images');
}