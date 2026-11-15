import type { D1Database } from '@cloudflare/workers-types';

type ProhibitedTermRow = { normalizedTerm: string };

export function normalizeChatModerationText(value: string): string[] {
  const normalized = value
    .normalize('NFD')
    .replace(/\p{M}/gu, '')
    .toLowerCase()
    .replace(/[0]/g, 'o')
    .replace(/[1|]/g, 'i')
    .replace(/[3]/g, 'e')
    .replace(/[4@]/g, 'a')
    .replace(/[5$]/g, 's')
    .replace(/[7]/g, 't')
    .replace(/[8]/g, 'b')
    .replace(/(.)\1{2,}/gu, '$1$1')
    .replace(/[^\p{L}\p{N}\s]/gu, '');
  return normalized.split(/\s+/u).filter(Boolean);
}

export function containsProhibitedChatText(
  value: string,
  prohibitedTerms: readonly string[],
): boolean {
  const words = normalizeChatModerationText(value);
  return prohibitedTerms.some((rawTerm) => {
    const term = normalizeChatModerationText(rawTerm);
    if (term.length === 0 || term.length > words.length) return false;
    for (let start = 0; start <= words.length - term.length; start += 1) {
      const matches = term.every((termWord, offset) => {
        const word = words[start + offset];
        if (word === termWord) return true;
        const suffix = word.slice(termWord.length);
        return (
          termWord.length >= 6 &&
          word.startsWith(termWord) &&
          /^(?:s|es|a|as|o|os|inho|inha|inhos|inhas)$/u.test(suffix)
        );
      });
      if (matches) return true;
    }
    return false;
  });
}

export async function prohibitedChatTerms(
  database: D1Database,
): Promise<string[]> {
  const result = await database
    .prepare(`
      SELECT "normalizedTerm"
      FROM "ProhibitedChatTerm"
      WHERE "language"='pt-BR' AND "active"=1
      ORDER BY length("normalizedTerm") DESC
    `)
    .all<ProhibitedTermRow>();
  return (result.results ?? []).map((row) => row.normalizedTerm);
}

export async function containsProhibitedChatContent(
  database: D1Database,
  value: string,
): Promise<boolean> {
  return containsProhibitedChatText(value, await prohibitedChatTerms(database));
}
