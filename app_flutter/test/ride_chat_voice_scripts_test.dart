import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/ride_chat_voice_scripts.dart';

void main() {
  group('RideChatVoiceScripts', () {
    test('reads passenger text aloud', () {
      expect(
        RideChatVoiceScripts.incomingMessage({
          'kind': 'TEXT',
          'body': 'Estou chegando.',
        }),
        'Mensagem do passageiro: Estou chegando.',
      );
    });

    test('corrects only known missing accents in the spoken text', () {
      final message = {
        'kind': 'TEXT',
        'body': 'NAO, voce tambem ja esta aqui. Sao 2 km ate o proximo ponto.',
      };

      expect(
        RideChatVoiceScripts.incomingMessage(message),
        'Mensagem do passageiro: NÃO, você também já esta aqui. '
        'São 2 km até o próximo ponto.',
      );
      expect(
        message['body'],
        'NAO, voce tambem ja esta aqui. Sao 2 km ate o proximo ponto.',
      );
    });

    test('describes non-text messages without reading empty content', () {
      expect(
        RideChatVoiceScripts.incomingMessage({'kind': 'AUDIO'}),
        'O passageiro enviou uma mensagem de áudio.',
      );
      expect(
        RideChatVoiceScripts.incomingMessage({'kind': 'LOCATION'}),
        'O passageiro compartilhou uma localização.',
      );
    });

    test('recognizes the reply command as a whole word', () {
      expect(RideChatVoiceScripts.isReplyCommand('pode responder'), isTrue);
      expect(RideChatVoiceScripts.isReplyCommand('responder agora'), isTrue);
      expect(RideChatVoiceScripts.isReplyCommand('resposta'), isFalse);
    });

    test('removes an optional spoken send command from a reply', () {
      expect(
        RideChatVoiceScripts.replyText('Estou chegando enviar.'),
        'Estou chegando',
      );
      expect(
        RideChatVoiceScripts.replyText('Estou chegando'),
        'Estou chegando',
      );
      expect(RideChatVoiceScripts.replyText('enviar'), isEmpty);
    });
  });
}
