import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';
import '../utils/geo_distance.dart';

const foodCategories = <String, String>{
  '': 'Todos',
  'pizza': 'Pizzarias',
  'burger': 'Hamburguerias',
  'espetinho': 'Espetinhos',
  'acai': 'Açaí',
  'ice_cream': 'Sorveterias',
  'fast_food': 'Lanchonetes',
  'restaurant': 'Restaurantes',
  'cafe': 'Cafeterias',
  'bakery': 'Padarias',
  'pub': 'Bares',
  'food_court': 'Praças de alimentação',
};

class FoodPlace {
  final Map<String, dynamic> data;
  FoodPlace.fromJson(this.data);
  String get name => data['name'] as String;
  String get id => data['id'] as String? ?? '';
  String get categoryKey => data['category'] as String? ?? '';
  String get category => foodCategories[categoryKey] ?? 'Alimentação';
  String? text(String key) => data[key] as String?;
  double? get lat => (data['lat'] as num?)?.toDouble();
  double? get lng => (data['lng'] as num?)?.toDouble();
  double get distanceKm => (data['distanceKm'] as num).toDouble();
  String get distanceLabel => formatDistanceMeters(distanceKm * 1000);
}

class FoodService {
  FoodService({required this.tokenProvider, http.Client? client})
    : _client = client ?? http.Client();
  final String? Function() tokenProvider;
  final http.Client _client;

  Future<List<FoodPlace>> nearby({
    required double lat,
    required double lng,
    String category = '',
    String query = '',
  }) async {
    final token = tokenProvider();
    if (token == null || token.isEmpty) {
      throw Exception('Entre novamente para consultar.');
    }
    final uri = Uri.parse('${ApiConfig.edgeApiBaseUrl}/food/nearby').replace(
      queryParameters: {
        'lat': '$lat',
        'lng': '$lng',
        'radiusKm': '30',
        'q': query.trim(),
        if (category.isNotEmpty) 'category': category,
      },
    );
    final response = await _client
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw Exception(
        'Não foi possível carregar os estabelecimentos (HTTP ${response.statusCode}).',
      );
    }
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .map((e) => FoodPlace.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, dynamic>> details(String id) async {
    final token = tokenProvider();
    if (token == null || token.isEmpty) {
      throw Exception('Entre novamente para consultar.');
    }
    final uri = Uri.parse(
      '${ApiConfig.edgeApiBaseUrl}/food/${Uri.encodeComponent(id)}',
    );
    final response = await _client
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception(
        'Não foi possível carregar os detalhes do estabelecimento.',
      );
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  void dispose() => _client.close();
}
