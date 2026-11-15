class RideChatVoiceScripts {
  const RideChatVoiceScripts._();

  static const _accentCorrections = <String, String>{
    'ate': 'até',
    'alguem': 'alguém',
    'agua': 'água',
    'dificil': 'difícil',
    'facil': 'fácil',
    'irma': 'irmã',
    'irmao': 'irmão',
    'ja': 'já',
    'mae': 'mãe',
    'nao': 'não',
    'ninguem': 'ninguém',
    'onibus': 'ônibus',
    'proxima': 'próxima',
    'proximo': 'próximo',
    'rapida': 'rápida',
    'rapido': 'rápido',
    'sao': 'são',
    'tambem': 'também',
    'transito': 'trânsito',
    'ultimo': 'último',
    'ultima': 'última',
    'voce': 'você',
    'voces': 'vocês',
  };

  static final _wordPattern = RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]+', unicode: true);

  static String incomingMessage(Map<String, dynamic> message) {
    final kind = (message['kind'] as String? ?? 'TEXT').toUpperCase();
    final body = (message['body'] as String? ?? '').trim();
    return switch (kind) {
      'AUDIO' => 'O passageiro enviou uma mensagem de áudio.',
      'IMAGE' => 'O passageiro enviou uma foto.',
      'VIDEO' => 'O passageiro enviou um vídeo.',
      'LOCATION' => 'O passageiro compartilhou uma localização.',
      _ when body.isNotEmpty =>
        'Mensagem do passageiro: ${_correctAccentsOnly(body)}',
      _ => 'O passageiro enviou uma nova mensagem.',
    };
  }

  static String _correctAccentsOnly(String text) =>
      text.replaceAllMapped(_wordPattern, (match) {
        final word = match[0]!;
        final corrected = _accentCorrections[word.toLowerCase()];
        if (corrected == null) return word;
        if (word == word.toUpperCase()) return corrected.toUpperCase();
        if (word[0] == word[0].toUpperCase()) {
          return '${corrected[0].toUpperCase()}${corrected.substring(1)}';
        }
        return corrected;
      });

  static bool isReplyCommand(String recognizedWords) => RegExp(
    r'\bresponder\b',
    caseSensitive: false,
  ).hasMatch(recognizedWords.trim());

  static String replyText(String recognizedWords) {
    final reply = recognizedWords
        .trim()
        .replaceFirst(RegExp(r'\s+enviar[.!?]?\s*$', caseSensitive: false), '')
        .trim();
    return reply.toLowerCase() == 'enviar' ? '' : reply;
  }
}
