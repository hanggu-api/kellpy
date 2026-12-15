import { Router } from 'express';
import { z } from 'zod';
import { prisma } from '../lib/prisma';
import { asyncHandler } from '../lib/asyncHandler';
import { optionalAuth, requireAuth, requireRole } from '../lib/auth';
import { userRateLimit } from '../lib/rateLimit';

const router = Router();

function parseTargetQuery(value: unknown): Record<string, string> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return {};
  return Object.fromEntries(
    Object.entries(value as Record<string, unknown>)
      .filter(([, item]) => typeof item === 'string')
      .map(([name, item]) => [name, String(item)]),
  );
}

router.get('/resolve', optionalAuth, userRateLimit, asyncHandler(async (req, res) => {
  const key = typeof req.query.key === 'string' ? req.query.key.trim() : '';
  if (!/^[a-z0-9_.-]{3,80}$/i.test(key)) {
    res.status(400).json({ error: 'Chave de link inválida.' });
    return;
  }

  const link = await prisma.appRouteLink.findUnique({ where: { key } });
  if (!link || !link.enabled) {
    res.status(404).json({ error: 'Link não encontrado.' });
    return;
  }

  const target = new URL(link.targetPath, 'https://app.local');
  for (const [name, value] of Object.entries(parseTargetQuery(link.targetQuery))) {
    target.searchParams.set(name, value);
  }
  for (const [name, value] of Object.entries(req.query)) {
    if (name === 'key' || Array.isArray(value) || typeof value !== 'string') continue;
    target.searchParams.set(name, value);
  }

  res.json({
    key: link.key,
    sourcePath: link.sourcePath,
    targetPath: `${target.pathname}${target.search}`,
    enabled: link.enabled,
  });
}));

router.get('/', optionalAuth, userRateLimit, asyncHandler(async (_req, res) => {
  const links = await prisma.appRouteLink.findMany({
    where: { enabled: true },
    orderBy: { key: 'asc' },
  });
  res.json(links.map((link) => ({
    key: link.key,
    sourcePath: link.sourcePath,
    targetPath: link.targetPath,
    targetQuery: parseTargetQuery(link.targetQuery),
    audience: link.audience,
    enabled: link.enabled,
  })));
}));

const upsertSchema = z.object({
  key: z.string().regex(/^[a-z0-9_.-]{3,80}$/i),
  sourcePath: z.string().regex(/^\/[^\s]{1,200}$/),
  targetPath: z.string().regex(/^\/[^\s]{1,200}$/),
  targetQuery: z.record(z.string()).default({}),
  audience: z.enum(['PUBLIC', 'CLIENT', 'PROVIDER', 'STORE_OWNER', 'DELIVERY_DRIVER']).default('PUBLIC'),
  enabled: z.boolean().default(true),
  description: z.string().max(300).nullable().optional(),
});

router.put('/:key', requireAuth, requireRole('ADMIN'), userRateLimit, asyncHandler(async (req, res) => {
  const parsed = upsertSchema.safeParse({ ...req.body, key: req.params.key });
  if (!parsed.success) {
    res.status(400).json({ error: 'Dados inválidos.', details: parsed.error.flatten() });
    return;
  }

  const link = await prisma.appRouteLink.upsert({
    where: { key: parsed.data.key },
    create: parsed.data,
    update: {
      sourcePath: parsed.data.sourcePath,
      targetPath: parsed.data.targetPath,
      targetQuery: parsed.data.targetQuery,
      audience: parsed.data.audience,
      enabled: parsed.data.enabled,
      description: parsed.data.description,
    },
  });
  res.json(link);
}));

export default router;
