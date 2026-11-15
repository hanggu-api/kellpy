import { describe, expect, it } from 'vitest';
import { containsProhibitedChatText, normalizeChatModerationText } from './chatModeration';

describe('chat moderation text matching', () => {
  it('normalizes Portuguese accents, punctuation, and common character substitutions', () => {
    expect(normalizeChatModerationText('AÇÁO b@d-w0rd!')).toEqual([
      'acao',
      'badword',
    ]);
  });

  it('matches exact words and common suffixes without matching substrings', () => {
    const terms = ['ofensivo', 'insulto longo'];

    expect(containsProhibitedChatText('Isso é OFENSÍVO!', terms)).toBe(true);
    expect(containsProhibitedChatText('insulto longo demais', terms)).toBe(true);
    expect(containsProhibitedChatText('superofensivo', terms)).toBe(false);
    expect(containsProhibitedChatText('palavra comum', terms)).toBe(false);
  });

  it('detects letters split by punctuation', () => {
    expect(containsProhibitedChatText('b.a.d-w0rd', ['badword'])).toBe(true);
  });
});
