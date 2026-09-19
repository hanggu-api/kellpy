import { prisma } from './prisma';
import logger from './logger';
import { randomUUID } from 'crypto';

/**
 * Motor de NLP com índice de aprendizado.
 *
 * Como funciona (sem `if` gigante, com índice real + similaridade):
 * 1. Normaliza a consulta (minúsculas, sem acento, sem pontuação).
 * 2. Gera trigramas de cada token e compara com o índice `SearchIndexEntry`
 *    via similaridade de Jaccard + match exato/prefixo.
 * 3. O índice é alimentado por:
 *    - seed inicial (vocabulário base de categorias);
 *    - aprendizado contínuo: cada busca e cada seleção do usuário
 *      incrementam o peso do termo (`hits`/`weight`).
 * 4. Consultas são registradas em `SearchQueryLog` para auditoria/curadoria.
 */

export type NlpAnalysis = {
  originalQuery: string;
  correctedQuery: string;
  intent: string | null;
  suggestions: string[];
  confidence: number;
  matchedTerm: string | null;
  source: 'index' | 'heuristic' | 'none' | 'cloudflare_ai';
};

/** Catálogo canônico de intenções: chave → palavra-chave + sugestões. */
export const INTENT_CATALOG: Record<string, { keyword: string; suggestions: string[] }> = {
  sorveteria: { keyword: 'sorveteria', suggestions: ['sorveteria', 'geladaria', 'açaí', 'doces'] },
  farmacia: { keyword: 'farmácia', suggestions: ['farmácia', 'drogaria', 'hospital', 'clínica'] },
  shopping: { keyword: 'shopping', suggestions: ['shopping', 'centro comercial', 'lojas'] },
  restaurante: { keyword: 'restaurante', suggestions: ['restaurante', 'lanchonete', 'pizzaria', 'padaria'] },
  posto: { keyword: 'posto de gasolina', suggestions: ['posto de gasolina', 'combustível', 'gasolina'] },
  supermercado: { keyword: 'supermercado', suggestions: ['supermercado', 'mercado', 'hortifruti'] },
  hotel: { keyword: 'hotel', suggestions: ['hotel', 'pousada', 'hospedagem'] },
  banco: { keyword: 'banco', suggestions: ['banco', 'caixa eletrônico', 'lotérica'] },
  escola: { keyword: 'escola', suggestions: ['escola', 'faculdade', 'creche'] },
  academia: { keyword: 'academia', suggestions: ['academia', 'crossfit', 'pilates'] },
  beleza: { keyword: 'salão de beleza', suggestions: ['salão de beleza', 'barbearia', 'estética'] },
  petshop: { keyword: 'pet shop', suggestions: ['pet shop', 'veterinária', 'banho e tosa'] },
  oficina: { keyword: 'oficina', suggestions: ['oficina', 'auto peças', 'borracharia'] },
};

/** Remove acentos, pontuação e normaliza espaços. */
export function normalize(text: string): string {
  return text
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9\s]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function tokenize(normalized: string): string[] {
  return normalized.split(' ').filter((t) => t.length >= 3);
}

function trigrams(term: string): Set<string> {
  const padded = `  ${term} `;
  const out = new Set<string>();
  for (let i = 0; i < padded.length - 2; i++) out.add(padded.slice(i, i + 3));
  return out;
}

/** Similaridade de Jaccard entre os trigramas de dois termos (0..1). */
export function similarity(a: string, b: string): number {
  if (a === b) return 1;
  const ta = trigrams(a);
  const tb = trigrams(b);
  if (ta.size === 0 || tb.size === 0) return 0;
  let inter = 0;
  for (const g of ta) if (tb.has(g)) inter++;
  return inter / (ta.size + tb.size - inter);
}

/** Distância de Levenshtein limitada (para erros de digitação curtos). */
export function levenshtein(a: string, b: string): number {
  if (a === b) return 0;
  const m = a.length;
  const n = b.length;
  if (m === 0) return n;
  if (n === 0) return m;
  let prev = Array.from({ length: n + 1 }, (_, i) => i);
  for (let i = 1; i <= m; i++) {
    const curr = [i];
    for (let j = 1; j <= n; j++) {
      const cost = a[i - 1] === b[j - 1] ? 0 : 1;
      curr[j] = Math.min(curr[j - 1] + 1, prev[j] + 1, prev[j - 1] + cost);
    }
    prev = curr;
  }
  return prev[n];
}

/**
 * Busca a melhor entrada do índice para um token.
 * Retorna null se nada suficientemente parecido for encontrado.
 */
function bestMatchForToken(
  token: string,
  candidates: Array<{ term: string; intent: string; weight: number; hits: number }>,
): { entry: (typeof candidates)[number]; score: number } | null {
  let best: { entry: (typeof candidates)[number]; score: number } | null = null;

  for (const entry of candidates) {
    let score = 0;

    if (entry.term === token) {
      score = 1;
    } else if (entry.term.startsWith(token) || token.startsWith(entry.term)) {
      // Prefixo: "super" casa com "supermercado".
      const ratio = Math.min(entry.term.length, token.length) /
        Math.max(entry.term.length, token.length);
      score = 0.75 + 0.2 * ratio;
    } else {
      const sim = similarity(token, entry.term);
      const maxLen = Math.max(token.length, entry.term.length);
      const lev = levenshtein(token, entry.term);
      const levScore = maxLen === 0 ? 0 : 1 - lev / maxLen;

      // Aceita erro curto de digitação (ex: "sorvete" ~ "sorveteria").
      if (lev <= 2 && maxLen >= 5) score = Math.max(score, 0.72 + 0.15 * levScore);
      if (sim >= 0.45) score = Math.max(score, sim);
    }

    // O peso do índice (aprendizado) desempata e prioriza o que o povo usa.
    score += Math.min(entry.weight, 20) * 0.004;

    if (score > 0.55 && (!best || score > best.score)) {
      best = { entry, score };
    }
  }

  return best;
}

/** Serializa a lista de sugestões canônicas de uma intenção. */
function suggestionsFor(intent: string | null): string[] {
  if (!intent) return [];
  return INTENT_CATALOG[intent]?.suggestions ?? [];
}

/** Palavra canônica de uma intenção (usada como query corrigida). */
function keywordFor(intent: string | null): string | null {
  if (!intent) return null;
  return INTENT_CATALOG[intent]?.keyword ?? null;
}

type IndexRow = { term: string; intent: string; weight: number; hits: number };

/** Palavras típicas de logradouro usadas para detectar busca de endereço. */
const ROAD_WORDS = new Set([
  'av', 'avenida', 'rua', 'travessa', 'tv', 'alameda', 'al', 'estrada', 'est',
  'rodovia', 'rod', 'br', 'ma', 'km', 'jardim', 'jd', 'quadra', 'qd',
  'conjunto', 'cj', 'lote', 'lt', 'setor', 'beco', 'vila', 'praca', 'praca',
  'passagem', 'bairro', 'bloco', 'ap', 'apt', 'sala',
]);

/**
 * Detecta se a consulta parece um ENDEREÇO (rua/avenida + número, CEP etc.).
 * Consultas de endereço nunca devem ser reescritas como categoria de
 * comércio — senão "av bernado sayao 245" viraria "supermercado".
 */
export function looksLikeAddress(normalizedQuery: string): boolean {
  const tokens = normalizedQuery.split(' ').filter(Boolean);
  if (tokens.length === 0) return false;
  const hasCep = /\b\d{5}-?\d{3}\b/.test(normalizedQuery);
  // Número puro ou com sufixo de unidade ("245", "245a"), mas não "24h".
  const hasNumber = tokens.some((t) => /^\d{1,5}[a-z]?$/.test(t) && !/^\d+h$/.test(t));
  const hasRoadWord = tokens.some((t) => ROAD_WORDS.has(t));
  return hasCep || hasNumber || (hasRoadWord && tokens.length >= 2);
}

/**
 * Analisa a consulta do usuário usando o índice de aprendizado.
 *
 * Fluxo:
 *  1. normaliza a consulta;
 *  2. tenta match exato/prefixo/fuzzy no índice (SearchIndexEntry);
 *  3. se não achar, cai na heurística de palavras-chave do catálogo;
 *  4. registra a consulta em SearchQueryLog (alimenta o aprendizado).
 *
 * Nunca lança: em falha do banco retorna análise neutra.
 */
export async function analyzeQuery(
  rawQuery: string,
  userId?: string | null,
): Promise<NlpAnalysis> {
  const original = rawQuery.trim();
  const normalized = normalize(original);
  const tokens = tokenize(normalized);

  const neutral: NlpAnalysis = {
    originalQuery: original,
    correctedQuery: original,
    intent: null,
    suggestions: [],
    confidence: 0,
    matchedTerm: null,
    source: 'none',
  };

  if (tokens.length === 0) return neutral;

  try {
    // 1. Match direto no índice (cobre exato, prefixo e fuzzy).
    const exactRows = await prisma.searchIndexEntry.findMany({
      where: { term: { in: tokens } },
      orderBy: [{ weight: 'desc' }, { hits: 'desc' }],
      take: 20,
      select: { term: true, intent: true, weight: true, hits: true },
    });

    let best: { entry: IndexRow; score: number } | null = null;
    let source: NlpAnalysis['source'] = 'none';

    if (exactRows.length > 0) {
      const top = exactRows[0];
      best = { entry: top, score: 1 };
      source = 'index';
    }

    if (!best) {
      // Poucas entradas no índice (tabela pequena) — vale carregar e comparar.
      const fuzzyRows = await prisma.searchIndexEntry.findMany({
        orderBy: [{ weight: 'desc' }, { hits: 'desc' }],
        take: 400,
        select: { term: true, intent: true, weight: true, hits: true },
      });

      for (const token of tokens) {
        const match = bestMatchForToken(token, fuzzyRows);
        if (match && (!best || match.score > best.score)) {
          best = match;
          source = 'index';
        }
      }
    }

    // 2. Fallback heurístico: procura palavra-chave do catálogo dentro da query.
    if (!best) {
      for (const [intent, cfg] of Object.entries(INTENT_CATALOG)) {
        const kw = normalize(cfg.keyword);
        if (kw && (normalized.includes(kw) || kw.includes(normalized))) {
          const analysis: NlpAnalysis = {
            originalQuery: original,
            correctedQuery: cfg.keyword,
            intent,
            suggestions: cfg.suggestions,
            confidence: 0.6,
            matchedTerm: kw,
            source: 'heuristic',
          };
          await recordQueryLog(analysis, userId, 0);
          return analysis;
        }
      }
      await recordQueryLog(neutral, userId, 0);
      return neutral;
    }

    const intent = best.entry.intent;
    const corrected = keywordFor(intent) ?? best.entry.term;
    const analysis: NlpAnalysis = {
      originalQuery: original,
      correctedQuery: corrected,
      intent,
      suggestions: suggestionsFor(intent),
      confidence: Math.min(1, Number(best.score.toFixed(3))),
      matchedTerm: best.entry.term,
      source,
    };

    await recordQueryLog(analysis, userId, suggestionsFor(intent).length);
    return analysis;
  } catch (err) {
    logger.warn('NLP analyzeQuery falhou', { error: (err as Error).message });
    return neutral;
  }
}

/** Registra a consulta para auditoria/curadoria (nunca quebra a busca). */
export async function recordQueryLog(
  analysis: NlpAnalysis,
  userId: string | null | undefined,
  resultCount: number,
): Promise<void> {
  try {
    await prisma.searchQueryLog.create({
      data: {
        id: randomUUID(),
        userId: userId ?? null,
        rawQuery: analysis.originalQuery.slice(0, 300),
        normalizedQuery: normalize(analysis.originalQuery).slice(0, 300),
        correctedQuery: analysis.correctedQuery.slice(0, 300),
        intent: analysis.intent,
        confidence: analysis.confidence,
        resultCount,
      },
    });
  } catch (err) {
    logger.debug('NLP recordQueryLog falhou', { error: (err as Error).message });
  }
}

/**
 * Aprendizado por consulta: associa os tokens da busca a uma intenção
 * e reforça o peso do termo que casou.
 *
 * Ex.: usuário digita "sorvete portem" e o sistema resolve "sorveteria"
 * → "sorvete" e "portem" entram no índice apontando para `sorveteria`.
 */
export async function learnFromQuery(
  rawQuery: string,
  intent: string,
  matchedTerm?: string | null,
): Promise<void> {
  if (!intent) return;
  const tokens = tokenize(normalize(rawQuery));
  if (tokens.length === 0) return;

  try {
    for (const token of tokens) {
      await prisma.searchIndexEntry.upsert({
        where: { term_intent: { term: token, intent } },
        create: { id: randomUUID(), term: token, intent, weight: 1.2, hits: 1, source: 'learned', updatedAt: new Date() },
        update: { weight: { increment: 0.6 }, hits: { increment: 1 }, updatedAt: new Date() },
      });
    }

    if (matchedTerm) {
      await prisma.searchIndexEntry.updateMany({
        where: { term: matchedTerm, intent },
        data: { weight: { increment: 0.4 }, hits: { increment: 1 } },
      });
    }
  } catch (err) {
    logger.debug('NLP learnFromQuery falhou', { error: (err as Error).message });
  }
}

/**
 * Aprendizado por seleção: quando o usuário escolhe um resultado,
 * o vínculo termo → intenção fica muito mais forte.
 */
export async function learnFromSelection(
  rawQuery: string,
  intent: string,
  selectedLabel: string,
): Promise<void> {
  if (!intent) return;
  const tokens = tokenize(normalize(rawQuery));
  const labelTokens = tokenize(normalize(selectedLabel));
  const all = [...new Set([...tokens, ...labelTokens])];
  if (all.length === 0) return;

  try {
    for (const token of all) {
      await prisma.searchIndexEntry.upsert({
        where: { term_intent: { term: token, intent } },
        create: { id: randomUUID(), term: token, intent, weight: 2, hits: 1, source: 'selection', updatedAt: new Date() },
        update: { weight: { increment: 1.5 }, hits: { increment: 1 }, updatedAt: new Date() },
      });
    }
  } catch (err) {
    logger.debug('NLP learnFromSelection falhou', { error: (err as Error).message });
  }
}

/** Marca feedback (útil / não útil) de um resultado selecionado. */
export async function recordFeedback(
  logId: string,
  selectedId: string | null,
  useful: boolean,
): Promise<void> {
  try {
    await prisma.searchQueryLog.update({
      where: { id: logId },
      data: { selectedId, useful },
    });
  } catch (err) {
    logger.debug('NLP recordFeedback falhou', { error: (err as Error).message });
  }
}

/**
 * Popula o índice com o vocabulário base do catálogo.
 * Idempotente: pode rodar em toda inicialização/deploy.
 */
export async function seedSearchIndex(): Promise<number> {
  let count = 0;

  for (const [intent, cfg] of Object.entries(INTENT_CATALOG)) {
    const terms = new Set<string>([normalize(cfg.keyword), intent, ...cfg.suggestions.map(normalize)]);

    for (const term of terms) {
      if (!term || term.length < 3) continue;
      await prisma.searchIndexEntry.upsert({
        where: { term_intent: { term: term, intent } },
        create: { id: randomUUID(), term, intent, weight: 1, hits: 0, source: 'seed', updatedAt: new Date() },
        update: { updatedAt: new Date() },
      });
      count++;
    }
  }

  logger.info('Índice de busca (NLP) populado', { entries: count });
  return count;
}

/** Retorna as entradas mais usadas — base para analytics/curadoria. */
export async function topIndexEntries(limit = 30): Promise<IndexRow[]> {
  return prisma.searchIndexEntry.findMany({
    orderBy: [{ hits: 'desc' }, { weight: 'desc' }],
    take: Math.min(Math.max(limit, 1), 200),
    select: { term: true, intent: true, weight: true, hits: true },
  });
}
