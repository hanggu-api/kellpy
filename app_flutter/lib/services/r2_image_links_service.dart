import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;

/// Mapeamento de imagens de menu para URLs públicas no R2.
///
/// Estrutura do JSON:
/// {
///   "nome_base_sem_extensao": {
///     "original": "nome_base.jpg",
///     "variantes": {
///       "thumb": "https://pub-.../nome_base_thumb.webp",
///       "small": "...",
///       "medium": "...",
///       "large": "...",
///       "thumb_2x": "...",
///       "small_2x": "...",
///       "medium_2x": "...",
///       "large_2x": "..."
///     }
///   }
/// }
class R2ImageLinksService {
  R2ImageLinksService._();

  static final R2ImageLinksService instance = R2ImageLinksService._();

  Map<String, dynamic>? _links;

  /// Carrega o JSON de links a partir do asset do Flutter.
  Future<void> load() async {
    if (_links != null) return;
    final jsonStr = await rootBundle.loadString(
      'assets/r2_links/menu_links.json',
    );
    _links = jsonDecode(jsonStr) as Map<String, dynamic>;
  }

  /// Retorna a URL pública de uma variante específica da imagem.
  ///
  /// [nomeBase] é o nome do arquivo sem extensão (ex: "vitta_abc123").
  /// [variante] é uma de: thumb, small, medium, large, thumb_2x, small_2x, medium_2x, large_2x.
  ///
  /// Retorna null se não encontrar.
  String? urlFor(String nomeBase, String variante) {
    final entry = _links?[nomeBase];
    if (entry == null) return null;
    final variantes = entry['variantes'] as Map<String, dynamic>?;
    return variantes?[variante] as String?;
  }

  /// Retorna a URL da variante 'thumb' (menor, para listas e grid).
  String? thumbUrl(String nomeBase) => urlFor(nomeBase, 'thumb');

  /// Retorna a URL da variante 'medium' (para cards e detalhes).
  String? mediumUrl(String nomeBase) => urlFor(nomeBase, 'medium');

  /// Retorna a URL da variante 'large' (para visualização em tela cheia).
  String? largeUrl(String nomeBase) => urlFor(nomeBase, 'large');

  /// Verifica se existe uma entrada para o nome base informado.
  bool hasImage(String nomeBase) {
    return _links?.containsKey(nomeBase) ?? false;
  }
}
