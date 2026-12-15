import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/maps_service.dart';
import '../utils/app_logger.dart';

/// Serviço para cache local de buscas de localização.
///
/// Grava localmente no dispositivo (shared_preferences) os resultados das
/// buscas via API paga (Nominatim/Mapbox), de modo que buscas repetidas por
/// qualquer usuário do app sejam atendidas do cache sem consumir quota da API.
class SearchCacheService {
  // v2 invalida resultados antigos que não tinham as coordenadas do Mapbox.
  // Sem meta.lat/meta.lng, selecionar um item exigia uma consulta de detalhes
  // e deixava a tela de autocomplete aberta.
  static const String _cacheKey = 'search_cache_v2';

  /// Salva uma busca e seus resultados no cache local.
  Future<void> saveSearch(String query, List<PlacePrediction> results) async {
    if (query.trim().isEmpty || results.isEmpty) return;

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<dynamic> raw = jsonDecode(prefs.getString(_cacheKey) ?? '[]');

    final Map<String, dynamic> entry = {
      'query': query,
      'results': results.map((r) => _predictionToJson(r)).toList(),
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'hits': 0,
    };

    // Se já existe uma entrada para essa query, atualiza (reativa TTL e reordena).
    bool found = false;
    for (int i = 0; i < raw.length; i++) {
      final item = Map<String, dynamic>.from(raw[i] as Map);
      if ((item['query'] as String?)?.toLowerCase() == query.toLowerCase()) {
        // Incrementa hits, mantém resultados mais recentes.
        entry['hits'] = (item['hits'] as int? ?? 0) + 1;
        raw[i] = entry;
        found = true;
        break;
      }
    }
    if (!found) {
      raw.add(entry);
    }

    await prefs.setString(_cacheKey, jsonEncode(raw));
    AppLogger.debug('SearchCache', 'Gravado no cache: "$query" (${results.length} resultados)');
  }

  /// Recupera os resultados cacheados para uma query.
  /// Retorna `null` se não houver cache ou se a entrada expirou (TTL 7 dias).
  Future<List<PlacePrediction>?> getCachedResults(String query) async {
    if (query.trim().isEmpty) return null;

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<dynamic> raw = jsonDecode(prefs.getString(_cacheKey) ?? '[]');

    const ttlMs = 7 * 24 * 60 * 60 * 1000; // 7 dias

    for (final item in raw) {
      final data = Map<String, dynamic>.from(item as Map);
      if ((data['query'] as String?)?.toLowerCase() == query.toLowerCase()) {
        final createdAtMs = data['createdAt'] as int? ?? 0;
        if (DateTime.now().millisecondsSinceEpoch - createdAtMs > ttlMs) {
          AppLogger.debug('SearchCache', 'Cache expirado para "$query" (>7 dias)');
          // Remove entrada expirada em background (não aguarda).
          removeSearch(query);
          return null;
        }
        final hits = data['hits'] as int? ?? 0;
        AppLogger.debug('SearchCache', 'Cache HIT para "$query" (hits=$hits)');
        return (data['results'] as List)
            .map((e) => PlacePrediction.fromJson(e as Map<String, dynamic>))
            .toList();
      }
    }
    AppLogger.debug('SearchCache', 'Cache MISS para "$query"');
    return null;
  }

  /// Remove uma entrada específica do cache.
  Future<void> removeSearch(String query) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<dynamic> raw = jsonDecode(prefs.getString(_cacheKey) ?? '[]');
    raw.removeWhere(
      (item) =>
          (Map<String, dynamic>.from(item as Map)['query'] as String?)?.toLowerCase() ==
          query.toLowerCase(),
    );
    await prefs.setString(_cacheKey, jsonEncode(raw));
  }

  /// Limpa entradas mais antigas que o TTL (manutenção periódica).
  Future<int> cleanupExpired() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<dynamic> raw = jsonDecode(prefs.getString(_cacheKey) ?? '[]');
    const ttlMs = 7 * 24 * 60 * 60 * 1000;
    final before = raw.length;
    raw.removeWhere((item) {
      final data = Map<String, dynamic>.from(item as Map);
      final createdAtMs = data['createdAt'] as int? ?? 0;
      return DateTime.now().millisecondsSinceEpoch - createdAtMs > ttlMs;
    });
    if (raw.length != before) {
      await prefs.setString(_cacheKey, jsonEncode(raw));
    }
    return before - raw.length;
  }

  /// Serializa um PlacePrediction para JSON (para gravar no cache).
  static Map<String, dynamic> _predictionToJson(PlacePrediction p) {
    final meta = <String, dynamic>{...?p.meta, 'group': p.group.name};
    return {
      'place_id': p.placeId,
      'description': p.description,
      'structured_formatting': {
        'main_text': p.mainText,
        'secondary_text': p.secondaryText,
      },
      'distance_meters': p.distanceMeters,
      'types': p.types,
      'meta': meta,
    };
  }
}
