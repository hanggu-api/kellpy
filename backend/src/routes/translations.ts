import { Router } from 'express';
import { z } from 'zod';
import { asyncHandler } from '../lib/asyncHandler';
import { requireAuth, requireRole } from '../lib/auth';
import { prisma } from '../lib/prisma';
import { userRateLimit } from '../lib/rateLimit';

const router = Router();
router.use(userRateLimit);

const localeSchema = z.string().regex(/^[a-z]{2}(_[A-Z]{2})?$/);
const translationsSchema = z
  .record(z.string().min(1).max(200), z.string().max(10_000))
  .refine((translations) => Object.keys(translations).length <= 1_000);
const syncSchema = z.object({
  locale: localeSchema,
  translations: translationsSchema,
  lastSync: z.string().datetime({ offset: true }).max(64).optional(),
});

/**
 * GET /api/v1/translations/:locale
 * Returns all translations for a given locale
 * Query params:
 *   - context: optional filter by context (e.g., "auth", "rides", "store")
 *   - keys: comma-separated list of specific keys to fetch
 *   - since: ISO timestamp to fetch only translations updated after this time (for incremental sync)
 */
router.get('/:locale', asyncHandler(async (req, res) => {
  const { locale } = req.params;
  const { context, keys, since } = req.query;

  // Validate locale format (e.g., en, pt_BR, pt_PT, es, fr)
  if (!/^[a-z]{2}(_[A-Z]{2})?$/.test(locale)) {
    res.status(400).json({ error: 'Invalid locale format' });
    return;
  }

  // Note: This route runs on Express with Prisma, not on Worker with D1
  // For D1, use the worker route handler instead
  const translations = await prisma.translation.findMany({
    where: {
      locale,
      ...(context && { context }),
      ...(keys && typeof keys === 'string' && { key: { in: keys.split(',').map(k => k.trim()) } }),
      ...(since && { updatedAt: { gt: new Date(since) } }),
    },
    select: { key: true, value: true, context: true, updatedAt: true },
    orderBy: { key: 'asc' },
  });

  const map: Record<string, string> = {};
  for (const t of translations) {
    map[t.key] = t.value;
  }

  res.json({
    locale,
    translations: map,
    count: translations.length,
    timestamp: new Date().toISOString(),
  });
}));

/**
 * POST /api/v1/translations/sync
 * Batch sync endpoint for mobile apps
 * Body: { locale, translations: { key: value }, lastSync?: ISO timestamp }
 * Returns: { synced: number, conflicts: [] }
 */
router.post('/sync', requireAuth, requireRole('ADMIN'), asyncHandler(async (req, res) => {
  const parsed = syncSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: 'Invalid translation sync payload' });
    return;
  }

  const { locale, translations, lastSync } = parsed.data;
  const keys = Object.keys(translations);
  if (keys.length === 0) {
    res.json({ synced: 0, conflicts: [] });
    return;
  }

  // Fetch existing translations to detect conflicts
  const existing = await prisma.translation.findMany({
    where: { locale, key: { in: keys } },
    select: { key: true, value: true, updatedAt: true },
  });

  const existingMap = new Map(existing.map(e => [e.key, e]));
  const conflicts: string[] = [];
  const toUpsert: Array<{ locale: string; key: string; value: string }> = [];

  for (const key of keys) {
    const value = translations[key];
    const existingEntry = existingMap.get(key);

    if (existingEntry && lastSync) {
      const lastSyncDate = new Date(lastSync);
      if (existingEntry.updatedAt > lastSyncDate && existingEntry.value !== value) {
        conflicts.push(key);
        continue;
      }
    }

    toUpsert.push({ locale, key, value });
  }

  if (toUpsert.length > 0) {
    await prisma.$transaction(
      toUpsert.map(t =>
        prisma.translation.upsert({
          where: { locale_key: { locale: t.locale, key: t.key } },
          update: { value: t.value, updatedAt: new Date() },
          create: t,
        })
      )
    );
  }

  res.json({ synced: toUpsert.length, conflicts });
}));

/**
 * GET /api/v1/translations/:locale/manifest
 * Returns metadata about available translations for a locale
 * Used to check if update is needed
 */
router.get('/:locale/manifest', asyncHandler(async (req, res) => {
  const { locale } = req.params;

  if (!/^[a-z]{2}(_[A-Z]{2})?$/.test(locale)) {
    res.status(400).json({ error: 'Invalid locale format' });
    return;
  }

  const [count, latest] = await Promise.all([
    prisma.translation.count({ where: { locale } }),
    prisma.translation.findFirst({
      where: { locale },
      orderBy: { updatedAt: 'desc' },
      select: { updatedAt: true },
    }),
  ]);

  res.json({
    locale,
    count,
    lastUpdated: latest?.updatedAt.toISOString() ?? null,
  });
}));

export default router;