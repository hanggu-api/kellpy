import { Router } from 'express';
import { requireAuth } from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';
import { learnFromQuery, learnFromSelection, analyzeQuery as localAnalyze, type NlpAnalysis } from '../lib/nlp';
import { CloudflareAiService } from '../lib/cloudflare_ai';
import logger from '../lib/logger';

const router = Router();
const aiService = new CloudflareAiService();

interface FeedbackBody {
  query?: unknown;
  selectedId?: unknown;
  useful?: unknown;
}

router.post('/feedback', requireAuth, asyncHandler(async (req, res) => {
  const body = (req.body ?? {}) as FeedbackBody;
  const query = String(body.query ?? '').trim();
  const selectedId = body.selectedId as string | null | undefined;
  const useful = body.useful as boolean | undefined;

  if (!query) {
    res.status(400).json({ error: 'query é obrigatório' });
    return;
  }
  if (useful === undefined) {
    res.status(400).json({ error: 'useful é obrigatório' });
    return;
  }

  try {
    await prisma.searchQueryLog.updateMany({
      where: {
        rawQuery: query,
        selectedId: selectedId ?? null,
        useful: null,
      },
      data: {
        selectedId: selectedId ?? undefined,
        useful,
      },
    });

    if (useful && selectedId) {
      await learnFromSelection(query, 'feedback', selectedId);
    }

    res.status(204).send();
  } catch (err: any) {
    logger.error('Feedback error', { error: err.message });
    res.status(500).json({ error: 'Erro ao registrar feedback' });
  }
}));

router.post('/select', requireAuth, asyncHandler(async (req, res) => {
  const body = (req.body ?? {}) as {
    query?: unknown;
    intent?: unknown;
    label?: unknown;
  };
  const query = String(body.query ?? '').trim();
  const intent = String(body.intent ?? 'general').trim() || 'general';
  const label = String(body.label ?? '').trim();

  if (!query || !label) {
    res.status(400).json({ error: 'query e label são obrigatórios' });
    return;
  }

  if (query.length > 300 || label.length > 300 || intent.length > 60) {
    res.status(400).json({ error: 'Dados de seleção muito longos' });
    return;
  }

  await learnFromSelection(query, intent, label);
  res.status(204).send();
}));

router.get('/index/top', requireAuth, asyncHandler(async (_req, res) => {
  const { topIndexEntries } = await import('../lib/nlp');
  const entries = await topIndexEntries(50);
  res.json({ entries });
}));

router.get('/index/stats', requireAuth, asyncHandler(async (_req, res) => {
  try {
    const totalEntries = await prisma.searchIndexEntry.count();
    const totalQueries = await prisma.searchQueryLog.count();
    const avgConfidence = await prisma.searchQueryLog.aggregate({
      _avg: { confidence: true },
    });

    const intentCounts = await prisma.searchQueryLog.groupBy({
      by: ['intent'],
      _count: { id: true },
      orderBy: { _count: { id: 'desc' } as any },
    });

    const topEntries = await prisma.searchIndexEntry.findMany({
      take: 20,
      orderBy: [{ hits: 'desc' }, { weight: 'desc' }],
      select: { term: true, intent: true, weight: true, hits: true },
    });

    res.json({
      totalEntries,
      totalQueries,
      avgConfidence: avgConfidence._avg.confidence ?? 0,
      intentDistribution: intentCounts,
      topEntries,
    });
  } catch (err: any) {
    logger.error('Index stats error', { error: err.message });
    res.status(500).json({ error: 'Erro ao obter estatísticas' });
  }
}));

router.get('/analyze', requireAuth, asyncHandler(async (req, res) => {
  const query = String(req.query.q ?? '').trim();
  if (query.length < 2) {
    res.status(400).json({ error: 'Query muito curta' });
    return;
  }
  const result = await localAnalyze(query, req.auth!.userId);
  res.json(result);
}));

router.get('/search', requireAuth, asyncHandler(async (req, res) => {
  const query = String(req.query.q ?? '').trim();
  const lat = Number(req.query.lat ?? -5.5266);
  const lng = Number(req.query.lng ?? -47.4777);
  const radius = Math.min(Number(req.query.radius ?? 30000), 50000);

  if (!aiService.isEnabled) {
    const localResult = await localAnalyze(query, req.auth!.userId);
    res.json({ ...localResult, addresses: [], source: 'local' });
    return;
  }

  const result = await aiService.searchWithAi(query, lat, lng, radius);
  res.json(result);
}));

router.post('/retrain', requireAuth, asyncHandler(async (req, res) => {
  if (!aiService.isEnabled) {
    res.status(503).json({ error: 'Cloudflare AI não disponível' });
    return;
  }

  try {
    const recentLogs = await prisma.searchQueryLog.findMany({
      where: {
        createdAt: { gte: new Date(Date.now() - 7 * 24 * 60 * 60 * 1000) },
      },
      take: 500,
      orderBy: { createdAt: 'desc' },
    });

    const intentFrequency: Record<string, number> = {};
    const successfulQueries: Array<{ query: string; intent: string; selected: boolean }> = [];

    for (const log of recentLogs) {
      if (log.intent) {
        intentFrequency[log.intent] = (intentFrequency[log.intent] ?? 0) + 1;
      }
      if (log.selectedId || log.useful === true) {
        successfulQueries.push({
          query: log.rawQuery,
          intent: log.intent ?? '',
          selected: log.useful === true,
        });
      }
    }

    const topIntents = Object.entries(intentFrequency)
      .sort((a, b) => b[1] - a[1])
      .slice(0, 10);

    const prompt = `Com base nos dados de busca dos últimos 7 dias:\n\n` +
      `Intenções mais frequentes: ${JSON.stringify(topIntents)}\n\n` +
      `Buscas bem-sucedidas (selecionadas/úteis): ${JSON.stringify(successfulQueries.slice(0, 50))}\n\n` +
      `Gere um JSON com sugestões de melhoria para o catálogo de intenções e pesos de correção: ` +
      `{"improvedCatalog": [{"intent": string, "keywords": [string], "weight": number, "reason": string}], ` +
      `"commonCorrections": [{"typo": string, "correct": string, "intent": string}]}`;

    const result = await aiService.analyzeQuery(prompt);

    await prisma.$executeRaw`
      INSERT INTO audit_log (actor_id, action, entity_type, entity_id, metadata, ip, created_at)
      VALUES (${req.auth!.userId}, 'ai_retrain', 'nlp', NULL, ${JSON.stringify({
        topIntents,
        queryCount: recentLogs.length,
        successfulQueries: successfulQueries.length,
        result: result,
      })}, 'system', NOW())
    `;

    res.json({
      retrained: true,
      topIntents,
      queryCount: recentLogs.length,
      successfulQueries: successfulQueries.length,
      timestamp: new Date().toISOString(),
    });
  } catch (err: any) {
    logger.error('Retrain error', { error: err.message });
    res.status(500).json({ error: 'Erro ao retreinar modelo' });
  }
}));

export default router;