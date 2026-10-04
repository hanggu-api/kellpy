import { z } from 'zod';

export const interpretationSchema = z.object({
  kind: z.enum(['address', 'place', 'product', 'service']),
  searchQuery: z.string().trim().min(2).max(160),
  category: z.string().trim().max(60),
  terms: z.array(z.string().trim().min(2).max(60)).max(8),
  openNow: z.boolean(),
  confidence: z.number().min(0).max(1),
});
export type SearchInterpretation = z.infer<typeof interpretationSchema>;
export type SearchAnalysis = SearchInterpretation & { source: 'cloudflare_ai' | 'memory' | 'literal' | 'heuristic' };
export type SearchPosition = { lat: number; lng: number; radius: number };
export interface SearchPrediction {
  place_id: string;
  description: string;
  structured_formatting: { main_text: string; secondary_text: string };
  distance_meters: number | null;
  types: string[];
  source: 'catalog' | 'google' | 'mapbox' | 'osm';
  meta: {
    lat: number | null; lng: number | null;
    kind: SearchInterpretation['kind'];
    openNow?: boolean | null; hoursCheckedAt?: string; openingHours?: string[];
    businessStatus?: string; phone?: string | null; website?: string | null;
    whatsapp?: string | null; orderUrl?: string | null;
    available?: boolean | null; sessionToken?: string;
    attributions?: Array<{ provider: string; providerUri?: string }>;
  };
}
export function normalizeSearch(query: string): string {
  return query.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/\s+/g, ' ').trim();
}
