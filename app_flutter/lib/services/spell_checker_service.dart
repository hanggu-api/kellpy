import '../utils/app_logger.dart';

/// Serviço de correção ortográfica para autocompletar corrigindo
/// erros comuns de digitação em buscas de localização.
///
/// Exemplo: "intme" -> "interme", "shoppig" -> "shopping"
class SpellCheckerService {
  SpellCheckerService._();

  static final SpellCheckerService instance = SpellCheckerService._();

    /// Dicionário de correções comuns (palavras relacionadas a localização
  /// e estabelecimentos). Map: erro -> correção.
  static const Map<String, String> _commonFixes = {
    'inte': 'interme',
    'intem': 'intime',
    'intima': 'intime',
    'shoppig': 'shopping',
    'shoping': 'shopping',
    'shoppin': 'shopping',
    'shooping': 'shopping',
    'farmacia': 'farmácia',
    'restorante': 'restaurante',
    'resto': 'restaurante',
    'restarau': 'restaurante',
    'suermercado': 'supermercado',
    'supermercado': 'supermercado',
    'mercado': 'mercado',
    'merkado': 'mercado',
    'estacionamento': 'estacionamento',
    'estaciona': 'estacionamento',
    'gas': 'gasolina',
    'posto': 'posto',
    'postinho': 'posto',
    'farmácia24h': 'farmácia',
    'farmacia24': 'farmácia',
    'banco': 'banco',
    'banko': 'banco',
    'cinema': 'cinema',
    'teatro': 'teatro',
    'centro': 'centro',
    'centru': 'centro',
    'universidade': 'universidade',
    'univ': 'universidade',
    'escola': 'escola',
    'colegio': 'colégio',
    'hospital': 'hospital',
    'hospial': 'hospital',
    'clinica': 'clínica',
    'clínica': 'clínica',
    'lojinha': 'loja',
    'loja': 'loja',
    'construção': 'construção',
    'construçao': 'construção',
    'material': 'material',
    'padaria': 'padaria',
    'marche': 'marche',
    'marcene': 'marcenaria',
    'marcenaria': 'marcenaria',
    'imperatriz': 'imperatriz',
  };

  /// Corrige uma query inteira (ex: "shoppig imperatriz" -> "shopping imperatriz").
  /// Aplica correções no nível de palavra individual, preservando o espaçamento.
  String correctSentence(String input) {
    if (input.trim().isEmpty) return input;
    final words = input.split(' ');
    final corrected = words.map((word) => _correctWord(word)).toList();
    final result = corrected.join(' ');
    if (result != input) {
      AppLogger.debug('SpellChecker', 'Corrigido: "$input" → "$result"');
    }
    return result;
  }

  /// Corrige uma única palavra usando distância de ediição (Levenshtein).
  /// Se a palavra estiver no dicionário de correções exatas, usa ela direto.
  /// Caso contrário, tenta encontrar o match mais próximo dentro de um "threshold".
  String _correctWord(String word) {
    if (word.isEmpty) return word;

    // 1. Correção exata (case-insensitive).
    final lower = word.toLowerCase();
    final exactMatch = _commonFixes.entries.firstWhere(
      (entry) => entry.key == lower,
      orElse: () => const MapEntry('', ''),
    );
    if (exactMatch.key.isNotEmpty) {
      return _preserveCase(word, exactMatch.value);
    }

    // 2. Correção por distância de ediição (para erros de digitação).
    var bestMatch = '';
    var bestDistance = 999;
    for (final fixed in _commonFixes.values.toSet()) {
      final distance = _levenshtein(lower, fixed.toLowerCase());
      // Threshold dinâmico: aceita distância 1 para palavras <5 chars, 2 caso contrário.
      final threshold = fixed.length < 5 ? 1 : 2;
      if (distance <= threshold && distance < bestDistance) {
        bestDistance = distance;
        bestMatch = fixed;
      }
    }
    if (bestMatch.isNotEmpty) {
      return _preserveCase(word, bestMatch);
    }

    return word;
  }

  /// Preserva a capitalização original da palavra corrigida.
  String _preserveCase(String original, String corrected) {
    if (original.isEmpty) return corrected;
    if (original[0].toUpperCase() == original[0]) {
      // Primeira letra maiúscula: "Shopping"
      return corrected[0].toUpperCase() + corrected.substring(1);
    }
    return corrected.toLowerCase();
  }

  /// Algoritmo de distância de Levenshtein (número mínimo de edições:
  /// inserção, remoção ou substituição) entre duas strings.
  static int _levenshtein(String s, String t) {
    if (s == t) return 0;
    if (s.isEmpty) return t.length;
    if (t.isEmpty) return s.length;

    final m = s.length;
    final n = t.length;
    final dp = List.generate(m + 1, (_) => List.filled(n + 1, 0));

    for (var i = 0; i <= m; i++) {
      dp[i][0] = i;
    }
    for (var j = 0; j <= n; j++) {
      dp[0][j] = j;
    }

    for (var i = 1; i <= m; i++) {
      for (var j = 1; j <= n; j++) {
        if (s[i - 1] == t[j - 1]) {
          dp[i][j] = dp[i - 1][j - 1];
        } else {
          dp[i][j] = 1 + [dp[i - 1][j], dp[i][j - 1], dp[i - 1][j - 1]].reduce((a, b) => a < b ? a : b);
        }
      }
    }
    return dp[m][n];
  }
}