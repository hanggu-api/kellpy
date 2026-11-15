class ChatModeration {
  const ChatModeration._();

  static List<String> normalize(String value) {
    final normalized = value
        .toLowerCase()
        .replaceAll(RegExp(r'[áàâãä]'), 'a')
        .replaceAll(RegExp(r'[éèêë]'), 'e')
        .replaceAll(RegExp(r'[íìîï]'), 'i')
        .replaceAll(RegExp(r'[óòôõö]'), 'o')
        .replaceAll(RegExp(r'[úùûü]'), 'u')
        .replaceAll('ç', 'c')
        .replaceAll('0', 'o')
        .replaceAll(RegExp(r'[1|]'), 'i')
        .replaceAll('3', 'e')
        .replaceAll(RegExp(r'[4@]'), 'a')
        .replaceAll(RegExp(r'[5$]'), 's')
        .replaceAll('7', 't')
        .replaceAll('8', 'b')
        .replaceAll(RegExp(r'(.)\1{2,}'), r'$1$1')
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), '');
    return normalized
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
  }

  static bool containsProhibitedText(
    String value,
    Iterable<String> prohibitedTerms,
  ) {
    final words = normalize(value);
    for (final rawTerm in prohibitedTerms) {
      final term = normalize(rawTerm);
      if (term.isEmpty || term.length > words.length) continue;

      for (var start = 0; start <= words.length - term.length; start++) {
        var matches = true;
        for (var offset = 0; offset < term.length; offset++) {
          final termWord = term[offset];
          final word = words[start + offset];
          if (word == termWord) continue;
          final suffix = word.startsWith(termWord)
              ? word.substring(termWord.length)
              : '';
          final acceptedSuffix = const {
            's',
            'es',
            'a',
            'as',
            'o',
            'os',
            'inho',
            'inha',
            'inhos',
            'inhas',
          }.contains(suffix);
          if (termWord.length < 6 ||
              !acceptedSuffix ||
              !word.startsWith(termWord)) {
            matches = false;
            break;
          }
        }
        if (matches) return true;
      }
    }
    return false;
  }
}
