export interface AiRunner {
  run(model: string, inputs: Record<string, unknown>): Promise<unknown>;
}
import { prisma } from './prisma';
import logger from './logger';
import { overpassPOISearch } from './osm';

interface CloudflareNlpResult {
  originalQuery: string;
  correctedQuery: string;
  intent: string;
  category: string;
  suggestions: string[];
  confidence: number;
  addresses: Array<{
    name: string;
    address: string;
    lat: number;
    lng: number;
    category: string;
  }>;
  /** Raio (m) usado na busca geolocalizada — ecoado para o cliente. */
  radius?: number;
}

interface LearningContext {
  topIntents: Array<{ intent: string; hits: number; weight: number }>;
  commonCorrections: Array<{ term: string; intent: string; weight: number }>;
}

const INTENT_CATEGORY_MAP: Record<string, string> = {
  busca_sorveteria: 'food',
  busca_geladaria: 'food',
  busca_doces: 'food',
  busca_restaurante: 'food',
  busca_lanchonete: 'food',
  busca_comida: 'food',
  busca_farmacia: 'health',
  busca_drograria: 'health',
  busca_hospital: 'health',
  busca_clinica: 'health',
  busca_saude: 'health',
  busca_medicamento: 'health',
  busca_shopping: 'shopping',
  busca_loja: 'shopping',
  busca_roupa: 'shopping',
  busca_moda: 'shopping',
  busca_posto: 'fuel',
  busca_combustivel: 'fuel',
  busca_gasolina: 'fuel',
  busca_supermercado: 'grocery',
  busca_mercado: 'grocery',
  busca_conveniencia: 'grocery',
};

export class CloudflareAiService {
  private ai: AiRunner | null;
  private enabled: boolean;

  constructor(binding?: AiRunner) {
    const accountId = process.env.CLOUDFLARE_ACCOUNT_ID;
    const token = process.env.CLOUDFLARE_API_TOKEN;
    this.ai = binding ?? (accountId && token ? {
      async run(model, inputs) {
        const response = await fetch(
          `https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(accountId)}/ai/run/${model}`,
          {
            method: 'POST',
            headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
            body: JSON.stringify(inputs),
            signal: AbortSignal.timeout(8000),
          },
        );
        if (!response.ok) throw new Error(`Workers AI HTTP ${response.status}`);
        const data = await response.json() as { success: boolean; result: unknown };
        if (!data.success) throw new Error('Workers AI request failed');
        return data.result;
      },
    } : null);
    this.enabled = this.ai !== null;
  }

  get isEnabled(): boolean {
    return this.enabled;
  }

  async getLearningContext(): Promise<LearningContext | null> {
    if (!this.enabled) return null;
    try {
      const topEntries = await prisma.searchIndexEntry.findMany({
        take: 30,
        orderBy: [{ hits: 'desc' }, { weight: 'desc' }],
        select: { term: true, intent: true, weight: true, hits: true },
      });

      const corrections = topEntries
        .filter((e) => e.weight > 2)
        .map((e) => ({ term: e.term, intent: e.intent, weight: e.weight }));

      const intents = new Map<string, { intent: string; hits: number; weight: number }>();
      for (const e of topEntries) {
        if (!intents.has(e.intent)) {
          intents.set(e.intent, { intent: e.intent, hits: 0, weight: 0 });
        }
        const current = intents.get(e.intent)!;
        current.hits += e.hits;
        current.weight = Math.max(current.weight, e.weight);
      }

      return {
        topIntents: Array.from(intents.values())
          .sort((a, b) => b.hits - a.hits)
          .slice(0, 10),
        commonCorrections: corrections.slice(0, 20),
      };
    } catch (err) {
      logger.warn('CloudflareAiService: Failed to get learning context', {
        error: (err as Error).message,
      });
      return null;
    }
  }

  async analyzeQuery(query: string, radiusM = 30000): Promise<CloudflareNlpResult> {
    if (!this.enabled || this.ai === null) {
      return this.fallbackAnalysis(query);
    }

    const ai = this.ai;
    const context = await this.getLearningContext();

    let contextPrompt = '';
    if (context) {
      contextPrompt =
        `\nDADOS DE APRENDIZADO (dos últimos usos):\n` +
        `- Intenções mais usadas: ${context.topIntents.map((i) => `${i.intent} (${i.hits} usos)`).join(', ')}\n` +
        `- Correções comuns: ${context.commonCorrections.map((c) => `${c.term}→${c.intent}`).join(', ') || 'nenhuma'}\n`;
    }

    try {
      const result = await ai.run(
        '@cf/meta/llama-3.2-3b-instruct' as any,
        {
          messages: [
            {
              role: 'system',
              content:
                'Você é um assistente de busca geolocalizada para um app de transporte e serviços. ' +
                contextPrompt +
                'Analise a consulta do usuário e retorne JSON estrito com: ' +
                '{"originalQuery": string, "correctedQuery": string, "intent": string (uma destas: ' +
                Object.keys(INTENT_CATEGORY_MAP).map((k) => `"${k}"`).join(', ') +
                '), "category": string (food/health/shopping/fuel/grocery/other), ' +
                '"suggestions": string[], "confidence": number (0-1)}. ' +
                'NUNCA invente endereços, nomes de lugares ou coordenadas: ' +
                'os endereços reais são buscados separadamente no OpenStreetMap. ' +
                'CORRIGA erros de digitação usando o padrão das correções comuns. ' +
                'Responda APENAS com JSON válido, sem texto adicional.',
            },
            {
              role: 'user',
              content: `Analise esta consulta: "${query}"`,
            },
          ],
          temperature: 0.3,
          max_tokens: 1024,
        },
      );

      const textResult = typeof result === 'string' ? result : (result as any).response ?? (result as any).text ?? JSON.stringify(result);
      const parsed = this.parseAiResponse(textResult);
      return parsed;
    } catch (error) {
      console.error('Cloudflare AI analyzeQuery error:', error);
      return this.fallbackAnalysis(query);
    }
  }

  async searchWithAi(
    query: string,
    lat: number,
    lng: number,
    radiusMeters: number = 30000,
  ): Promise<CloudflareNlpResult> {
    const radius = Math.min(Math.max(radiusMeters, 500), 50000);

    // 1. A IA (Cloudflare Workers AI) apenas CORRIGE e CLASSIFICA a consulta
    //    (ex.: "hanburge" → "hamburguer", categoria food). Ela não inventa
    //    endereços: os locais vêm de dados reais do OpenStreetMap.
    const analysis = await this.analyzeQuery(query, radius);

    // 2. Endereços REAIS onde há o serviço (Overpass API do OSM, custo zero).
    try {
      const effectiveQuery = analysis.correctedQuery || query;
      let pois = await overpassPOISearch(effectiveQuery, lat, lng, radius);
      if (pois.length === 0 && analysis.correctedQuery && analysis.correctedQuery !== query) {
        // Segunda chance com o texto original (ex.: correção muito agressiva).
        pois = await overpassPOISearch(query, lat, lng, radius);
      }

      const addresses = pois.map((poi) => ({
        name: poi.name,
        address: poi.address,
        lat: poi.lat,
        lng: poi.lng,
        category: poi.category,
      }));
      return { ...analysis, addresses, radius };
    } catch (error) {
      logger.warn('CloudflareAiService.searchWithAi falhou', {
        error: (error as Error).message,
      });
      return { ...analysis, addresses: [], radius };
    }
  }

  private parseAiResponse(text: string): CloudflareNlpResult {
    try {
      const jsonStr = text.trim();
      const cleaned = jsonStr.replace(/```(?:json)?\s*/g, '').trim();
      const parsed = JSON.parse(cleaned) as CloudflareNlpResult;
      return {
        originalQuery: parsed.originalQuery ?? '',
        correctedQuery: parsed.correctedQuery ?? parsed.originalQuery ?? '',
        intent: parsed.intent ?? '',
        category: parsed.category ?? 'other',
        suggestions: Array.isArray(parsed.suggestions) ? parsed.suggestions : [],
        confidence: typeof parsed.confidence === 'number' ? parsed.confidence : 0.7,
        addresses: Array.isArray(parsed.addresses) ? parsed.addresses : [],
      };
    } catch {
      return this.fallbackAnalysis('');
    }
  }

  private fallbackAnalysis(query: string): CloudflareNlpResult {
    const lower = query.toLowerCase();
    let category = 'other';
    let intent = '';

    for (const [key, cat] of Object.entries(INTENT_CATEGORY_MAP)) {
      if (lower.includes(key) || lower.includes(key.replace('busca_', ''))) {
        category = cat;
        intent = key;
        break;
      }
    }

    return {
      originalQuery: query,
      correctedQuery: query,
      intent,
      category,
      suggestions: [],
      confidence: 0.5,
      addresses: [],
    };
  }
}

export const cloudflareAiService = new CloudflareAiService();