import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../utils/app_logger.dart';
import '../constants/api_config.dart';
import 'maps_service.dart';

/// Resultado da análise NLP da query do usuário.
class NlpAnalysis {
  final String originalQuery;
  final String correctedQuery;
  final String intent;
  final String category;
  final List<String> suggestions;
  final double confidence;
  final List<Map<String, dynamic>> addresses;

  /// Raio (m) usado na busca geolocalizada no backend.
  final double radius;

  const NlpAnalysis({
    required this.originalQuery,
    required this.correctedQuery,
    required this.intent,
    required this.suggestions,
    required this.confidence,
    this.addresses = const [],
    this.category = '',
    this.radius = 0,
  });

  factory NlpAnalysis.fromJson(Map<String, dynamic> json) => NlpAnalysis(
        originalQuery: json['originalQuery'] as String? ?? '',
        correctedQuery: json['correctedQuery'] as String? ?? '',
        intent: json['intent'] as String? ?? '',
        category: json['category'] as String? ?? '',
        suggestions:
            (json['suggestions'] as List? ?? []).whereType<String>().toList(),
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
        addresses: (json['addresses'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
        radius: (json['radius'] as num?)?.toDouble() ?? 0,
      );
}

/// Serviço de NLP com Cloudflare AI (Workers AI).
///
/// Usa os endpoints `/api/v1/ai/analyze` e `/api/v1/ai/search` para:
/// 1. Corrigir consultas mal escritas (ex: "sorvete portem" → "sorveteria")
/// 2. Mapear intenções do usuário (ex: "quero sorvete" → categoria "food")
/// 3. Entender contexto em linguagem natural via LLM (Llama 3.2)
/// 4. Retornar endereços REAIS (OpenStreetMap) onde o serviço está disponível
class NlpService {
  NlpService({http.Client? client, this.tokenProvider, this.userLat, this.userLng})
      : _client = client ?? http.Client();

  final http.Client _client;
  final TokenProvider? tokenProvider;

  /// Posição do usuário para ordenar endereços por distância (opcional;
  /// fallback: centro de Imperatriz, MA).
  final double? userLat;
  final double? userLng;

  void dispose() => _client.close();

  static const Duration _timeout = Duration(seconds: 10);

  Map<String, String> _authHeaders() {
    final token = tokenProvider?.call();
    return (token == null || token.isEmpty)
        ? const {}
        : {'Authorization': 'Bearer $token'};
  }

  /// Análise NLP da consulta (correção + intenção) via Cloudflare AI.
  /// Sem token válido o backend responde 401 → cai para análise local.
  Future<NlpAnalysis> analyzeQuery(String query) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/ai/analyze')
          .replace(queryParameters: {'q': query});
      final response = await _client
          .get(uri, headers: _authHeaders())
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return NlpAnalysis.fromJson(data);
      }

      AppLogger.warn('NlpService', 'HTTP ${response.statusCode}: ${response.body}');
      return fallbackAnalysis(query);
    } catch (e, s) {
      AppLogger.error('NlpService', 'Falha ao analisar query', error: e, stack: s);
      return fallbackAnalysis(query);
    }
  }

  /// Busca endereços REAIS onde há o serviço pedido, via IA no backend
  /// (`/ai/search`): LLM classifica a consulta + Overpass/OSM devolve
  /// estabelecimentos reais com coordenadas (nada é inventado pelo modelo).
  ///
  /// `originLat/Lng`: posição do usuário, usada para ordenar por distância.
  Future<List<PlacePrediction>> searchAiPlaces(
    String query, {
    double? originLat,
    double? originLng,
  }) async {
    try {
      final lat = originLat ?? userLat ?? -5.5266;
      final lng = originLng ?? userLng ?? -47.4777;
      final uri = Uri.parse('${ApiConfig.baseUrl}/ai/search')
          .replace(queryParameters: {
        'q': query,
        'lat': '$lat',
        'lng': '$lng',
        'radius': '30000',
      });
      final response = await _client
          .get(uri, headers: _authHeaders())
          .timeout(_timeout);

      if (response.statusCode != 200) {
        AppLogger.warn(
            'NlpService', 'Search HTTP ${response.statusCode}: ${response.body}');
        return [];
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final addresses = (data['addresses'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      return addresses.map<PlacePrediction>((addr) {
        final name = (addr['name'] as String?) ?? '';
        final address = (addr['address'] as String?) ?? '';
        final addrLat = (addr['lat'] as num?)?.toDouble();
        final addrLng = (addr['lng'] as num?)?.toDouble();
        final category = (addr['category'] as String?) ?? 'other';

        // Distância real até o usuário (haversine) para exibir/ordenar.
        int? distanceM;
        if (addrLat != null && addrLng != null) {
          distanceM = _haversineMeters(lat, lng, addrLat, addrLng);
        }

        final meta = <String, dynamic>{'category': category};
        if (addrLat != null) meta['lat'] = addrLat;
        if (addrLng != null) meta['lng'] = addrLng;

        return PlacePrediction(
          placeId: 'ai:${addrLat ?? 0}:${addrLng ?? 0}:$name',
          description: address.isNotEmpty ? address : name,
          mainText: name.isNotEmpty ? name : address,
          secondaryText: address,
          distanceMeters: distanceM,
          types: [category],
          group: placeGroupFromJson(null, types: [category], category: '$name $address'),
          meta: meta,
        );
      }).toList();
    } catch (e, s) {
      AppLogger.error('NlpService', 'Falha ao buscar lugares (IA)', error: e, stack: s);
      return [];
    }
  }

  /// Distância haversine em metros (sem depender do backend).
  static int _haversineMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const r = 6371000.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLng = _degToRad(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degToRad(lat1)) *
            math.cos(_degToRad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return (r * c).round();
  }

  static double _degToRad(double deg) => deg * math.pi / 180.0;

  NlpAnalysis fallbackAnalysis(String query) {
    final lower = query.toLowerCase();
    String intent = '';
    final suggestions = <String>[];

    if (lower.contains('sorvete') || lower.contains('gelado')) {
      intent = 'busca_sorveteria';
      suggestions.addAll(['sorveteria', 'geladaria', 'doces']);
    } else if (lower.contains('farm')) {
      intent = 'busca_farmacia';
      suggestions.addAll(['farmácia', 'drograria', '24h']);
    } else if (lower.contains('shop') || lower.contains('compra')) {
      intent = 'busca_shopping';
      suggestions.addAll(['shopping', 'centro comercial', 'lojas']);
    } else if (lower.contains('restau') || lower.contains('comer')) {
      intent = 'busca_restaurante';
      suggestions.addAll(['restaurante', 'lanchonete', 'comida']);
    } else if (lower.contains('posto') || lower.contains('gaso')) {
      intent = 'busca_posto';
      suggestions.addAll(['posto de gasolina', 'combustível', 'gasolina']);
    }

    return NlpAnalysis(
      originalQuery: query,
      correctedQuery: query,
      intent: intent,
      suggestions: suggestions,
      confidence: intent.isNotEmpty ? 0.7 : 0.4,
      addresses: [],
    );
  }
}