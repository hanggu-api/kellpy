import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/chat_moderation.dart';

void main() {
  group('ChatModeration', () {
    test(
      'normalizes accents, punctuation, and common character substitutions',
      () {
        expect(ChatModeration.normalize('AÇÁO b@d-w0rd!'), ['acao', 'badword']);
      },
    );

    test('matches full words and common suffixes, not substrings', () {
      const terms = ['ofensivo', 'insulto longo'];

      expect(
        ChatModeration.containsProhibitedText('Isso é OFENSÍVO!', terms),
        isTrue,
      );
      expect(
        ChatModeration.containsProhibitedText('insulto longo demais', terms),
        isTrue,
      );
      expect(
        ChatModeration.containsProhibitedText('superofensivo', terms),
        isFalse,
      );
    });

    test('detects terms written with punctuation between letters', () {
      expect(
        ChatModeration.containsProhibitedText('b.a.d-w0rd', ['badword']),
        isTrue,
      );
    });
  });
}
