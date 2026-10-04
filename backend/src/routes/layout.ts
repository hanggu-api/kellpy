import { Router } from 'express';
import { z } from 'zod';
import { optionalAuth, requireAuth, requireRole } from '../lib/auth';
import { userRateLimit } from '../lib/rateLimit';
import { asyncHandler } from '../lib/asyncHandler';
import { parseBody } from '../lib/validation';
import { getHomeLayout, getScreenLayout, invalidateLayoutCache, HOME_BLOCK_TYPES, CLIENT_HOME_BLOCK_TYPES, PROVIDER_HOME_BLOCK_TYPES, SCREEN_BLOCK_TYPES, OFFER_MODAL_LIMITS } from '../lib/home_layout';
import { prisma } from '../lib/prisma';
import { writeAuditLog } from '../lib/audit';
import { defaultScreenLayout, isAllowedScreenAction, SCREEN_REGISTRY, screenDefinition } from '../lib/screen_registry';

const router = Router();

// Leitura: disponível para qualquer usuário autenticado (app Flutter e web).
// A Home sempre cai no layout padrão se o banco não tiver nada cadastrado.
router.get('/home', requireAuth, userRateLimit, asyncHandler(async (req, res) => {
  const raw = typeof req.query.audience === 'string' ? req.query.audience : 'CLIENT';
  const audience = raw === 'PROVIDER' ? 'PROVIDER' : 'CLIENT';
  const includeDisabled = req.query.includeDisabled === 'true' && req.auth!.role === 'ADMIN';
  res.json(await getHomeLayout(audience, includeDisabled));
}));

router.get('/screens', requireAuth, requireRole('ADMIN'), userRateLimit, (_req, res) => {
  res.json(SCREEN_REGISTRY);
});

// Leitura de qualquer tela pelo `key` (perfil, carteira, login...).
// Tela sem layout no banco volta com `blocks: []` e `source: 'none'`, e o app
// usa a versão fixa em Dart — que é o comportamento atual.
router.get('/screen', optionalAuth, userRateLimit, asyncHandler(async (req, res) => {
  const key = typeof req.query.key === 'string' ? req.query.key.trim() : '';
  if (!/^[a-z0-9_]{3,60}$/.test(key)) {
    res.status(400).json({ error: 'Informe um key valido (a-z, 0-9 e _)' });
    return;
  }
  const screen = screenDefinition(key);
  if (!screen) { res.status(404).json({ error: 'Tela sem definição SDUI' }); return; }
  if (!screen.publicRead && req.auth?.userId === 'anonymous-user') {
    res.status(401).json({ error: 'Token não informado' });
    return;
  }
  if (screen.audience !== 'PUBLIC' && req.auth?.role !== 'ADMIN' &&
      req.auth?.role !== screen.audience) {
    res.status(403).json({ error: 'Acesso negado' });
    return;
  }
  const includeDisabled = req.query.includeDisabled === 'true' && req.auth!.role === 'ADMIN';
  const layout = await getScreenLayout(key, undefined, includeDisabled);
  res.json(layout.source === 'none' ? defaultScreenLayout(key) : layout);
}));

function layoutSchemaFor(types: readonly string[]) {
  const blockSchema = z.object({
    type: z.enum(types as unknown as [string, ...string[]]),
    order: z.number().int().min(0).max(999),
    enabled: z.boolean().default(true),
    title: z.string().max(120).optional(),
    props: z.record(z.unknown()).default({}),
    visibleWhen: z.record(z.unknown()).default({}),
  });
  return z.object({
    key: z.string().min(3).max(60),
    title: z.string().min(2).max(120),
    audience: z.enum(['CLIENT', 'PROVIDER', 'BOTH']).default('CLIENT'),
    active: z.boolean().default(true),
    blocks: z.array(blockSchema).min(1).max(40),
  });
}

const layoutSchema = layoutSchemaFor(HOME_BLOCK_TYPES);
const screenSchema = layoutSchemaFor(SCREEN_BLOCK_TYPES);

const layoutWithModalSchema = layoutSchema.superRefine((layout, context) => {
  const allowedTypes = layout.audience === 'PROVIDER'
    ? PROVIDER_HOME_BLOCK_TYPES
    : layout.audience === 'CLIENT'
      ? CLIENT_HOME_BLOCK_TYPES
      : HOME_BLOCK_TYPES;
  layout.blocks.forEach((block, index) => {
    if (!(allowedTypes as readonly string[]).includes(block.type)) {
      context.addIssue({
        code: z.ZodIssueCode.custom,
        path: ['blocks', index, 'type'],
        message: `Bloco ${block.type} não é válido para a audiência ${layout.audience}`,
      });
    }
    if (block.type !== 'offer_modal') return;
    for (const [key, limits] of Object.entries(OFFER_MODAL_LIMITS)) {
      const raw = block.props[key];
      if (raw === undefined) continue;
      const value = Number(raw);
      if (!Number.isInteger(value) || value < limits.min || value > limits.max) {
        context.addIssue({
          code: z.ZodIssueCode.custom,
          path: ['blocks', index, 'props', key],
          message: `${key} deve ser um inteiro entre ${limits.min} e ${limits.max}`,
        });
      }
    }
  });
});

const screenWithActionsSchema = screenSchema.superRefine((layout, context) => {
  const screen = screenDefinition(layout.key);
  if (!screen) {
    context.addIssue({ code: z.ZodIssueCode.custom, path: ['key'], message: 'Tela sem definição SDUI' });
  }
  if (screen?.nativeContentRequired && !layout.blocks.some((block) => block.type === 'native_content' && block.enabled)) {
    context.addIssue({
      code: z.ZodIssueCode.custom,
      path: ['blocks'],
      message: 'Esta tela precisa manter o conteúdo seguro nativo.',
    });
  }
  layout.blocks.forEach((block, index) => {
    if (block.type !== 'action_button') return;
    const actionId = block.props.actionId ?? block.props.action;
    if (!isAllowedScreenAction(layout.key, actionId)) {
      context.addIssue({
        code: z.ZodIssueCode.custom,
        path: ['blocks', index, 'props', 'actionId'],
        message: 'Ação não permitida para esta tela',
      });
    }
  });
});

// Escrita: só ADMIN, e sempre com rastro em auditoria.
router.put(
  '/home',
  requireAuth,
  requireRole('ADMIN'),
  userRateLimit,
  asyncHandler(async (req, res) => {
    const { data, error } = parseBody(layoutWithModalSchema, req.body);
    if (error || !data) { res.status(400).json({ error: error ?? 'Dados invalidos' }); return; }

    const saved = await prisma.$transaction(async (tx) => {
      const layout = await tx.homeLayout.upsert({
        where: { key: data.key },
        create: {
          key: data.key,
          title: data.title,
          audience: data.audience,
          active: data.active,
          version: 1,
        },
        update: {
          title: data.title,
          audience: data.audience,
          active: data.active,
          version: { increment: 1 },
        },
      });

      await tx.homeBlock.deleteMany({ where: { layoutId: layout.id } });
      await tx.homeBlock.createMany({
        data: data.blocks.map((block) => ({
          layoutId: layout.id,
          type: block.type,
          order: block.order,
          enabled: block.enabled,
          title: block.title ?? null,
          props: block.props as object,
          visibleWhen: block.visibleWhen as object,
        })),
      });
      return layout;
    });

    invalidateLayoutCache();
    await writeAuditLog({
      actorId: req.auth!.userId,
      action: 'HOME_LAYOUT_UPDATED',
      entityType: 'HomeLayout',
      entityId: saved.id,
      metadata: { key: saved.key, version: saved.version, blocks: data.blocks.length },
      ip: req.ip,
    });

    res.json(await getHomeLayout(data.audience === 'PROVIDER' ? 'PROVIDER' : 'CLIENT', true));
  }),
);

router.put('/screen', requireAuth, requireRole('ADMIN'), userRateLimit, asyncHandler(async (req, res) => {
  const { data, error } = parseBody(screenWithActionsSchema, req.body);
  if (error || !data) { res.status(400).json({ error: error ?? 'Dados invalidos' }); return; }
  if (!/^[a-z0-9_]{3,60}$/.test(data.key) || data.key === 'client_home' || data.key === 'provider_home') {
    res.status(400).json({ error: 'Informe uma key de tela válida' });
    return;
  }

  const saved = await prisma.$transaction(async (tx) => {
    const layout = await tx.homeLayout.upsert({
      where: { key: data.key },
      create: { key: data.key, title: data.title, audience: 'BOTH', active: data.active, version: 1 },
      update: { title: data.title, audience: 'BOTH', active: data.active, version: { increment: 1 } },
    });
    await tx.homeBlock.deleteMany({ where: { layoutId: layout.id } });
    await tx.homeBlock.createMany({
      data: data.blocks.map((block) => ({
        layoutId: layout.id,
        type: block.type,
        order: block.order,
        enabled: block.enabled,
        title: block.title ?? null,
        props: block.props as object,
        visibleWhen: block.visibleWhen as object,
      })),
    });
    return layout;
  });

  invalidateLayoutCache();
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'SCREEN_LAYOUT_UPDATED',
    entityType: 'HomeLayout',
    entityId: saved.id,
    metadata: { key: saved.key, version: saved.version, blocks: data.blocks.length },
    ip: req.ip,
  });
  res.json(await getScreenLayout(data.key, undefined, true));
}));

export default router;
