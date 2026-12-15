import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import 'maps_service.dart';

class ClientRecentHistoryException implements Exception {
  const ClientRecentHistoryException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ClientRecentSearch {
  const ClientRecentSearch({required this.query, required this.selectedName});

  final String query;
  final String selectedName;

  factory ClientRecentSearch.fromJson(Map<String, dynamic> json) {
    final query = json['query'];
    final selectedName = json['selectedName'];
    if (query is! String || selectedName is! String) {
      throw const FormatException('Busca recente inválida.');
    }
    return ClientRecentSearch(query: query, selectedName: selectedName);
  }
}

class ClientRecentStore {
  const ClientRecentStore({
    required this.placeId,
    required this.name,
    required this.address,
    required this.group,
    required this.types,
    required this.lat,
    required this.lng,
    required this.storeSlug,
  });

  final String placeId;
  final String name;
  final String address;
  final PlaceGroup group;
  final List<String> types;
  final double? lat;
  final double? lng;
  final String? storeSlug;

  factory ClientRecentStore.fromJson(Map<String, dynamic> json) {
    final placeId = json['placeId'];
    final name = json['name'];
    final address = json['address'];
    final group = switch (json['group']) {
      'food' => PlaceGroup.food,
      'pharmacy' => PlaceGroup.pharmacy,
      'fuel' => PlaceGroup.fuel,
      'hotel' => PlaceGroup.hotel,
      'generic' => PlaceGroup.generic,
      _ => throw const FormatException('Categoria da loja recente inválida.'),
    };
    final rawTypes = json['types'];
    if (placeId is! String ||
        name is! String ||
        address is! String ||
        rawTypes is! List ||
        !rawTypes.every((type) => type is String)) {
      throw const FormatException('Loja recente inválida.');
    }
    final rawLat = json['lat'];
    final rawLng = json['lng'];
    if ((rawLat != null && rawLat is! num) ||
        (rawLng != null && rawLng is! num) ||
        ((rawLat == null) != (rawLng == null))) {
      throw const FormatException('Coordenadas da loja recente inválidas.');
    }
    final storeSlug = json['storeSlug'];
    if (storeSlug != null && storeSlug is! String) {
      throw const FormatException('Identificador da loja recente inválido.');
    }
    return ClientRecentStore(
      placeId: placeId,
      name: name,
      address: address,
      group: group,
      types: rawTypes.cast<String>(),
      lat: (rawLat as num?)?.toDouble(),
      lng: (rawLng as num?)?.toDouble(),
      storeSlug: storeSlug as String?,
    );
  }

  PlacePrediction toPrediction() => PlacePrediction(
    placeId: placeId,
    description: address,
    mainText: name,
    types: types,
    kind: PlacePredictionKind.place,
    group: group,
    meta: {
      'kind': 'place',
      'group': group.name,
      'lat': lat,
      'lng': lng,
      'storeSlug': storeSlug,
    },
  );
}

class ClientRecentHistory {
  const ClientRecentHistory({required this.searches, required this.stores});

  final List<ClientRecentSearch> searches;
  final List<ClientRecentStore> stores;

  factory ClientRecentHistory.fromJson(Map<String, dynamic> json) {
    final searches = json['recentSearches'];
    final stores = json['recentStores'];
    if (searches is! List || stores is! List) {
      throw const FormatException('Resposta de histórico recente inválida.');
    }
    return ClientRecentHistory(
      searches: searches
          .map(
            (item) => ClientRecentSearch.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(growable: false),
      stores: stores
          .map(
            (item) => ClientRecentStore.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(growable: false),
    );
  }
}

class ClientRecentHistoryService {
  ClientRecentHistoryService({required this.tokenProvider});

  final TokenProvider? tokenProvider;

  Map<String, String> get _headers {
    final token = tokenProvider?.call();
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<ClientRecentHistory> load() async {
    final response = await http
        .get(
          Uri.parse('${ApiConfig.baseUrl}/search/history'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw ClientRecentHistoryException(
        'Não foi possível carregar seu histórico recente.',
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const FormatException('Resposta de histórico recente inválida.');
    }
    return ClientRecentHistory.fromJson(Map<String, dynamic>.from(decoded));
  }

  Future<void> recordSelection({
    required String query,
    required PlacePrediction place,
  }) async {
    final location = place.location;
    final response = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/search/history/selection'),
          headers: _headers,
          body: jsonEncode({
            'query': query.trim(),
            'placeId': place.placeId,
            'name': place.mainText ?? place.description,
            'address': place.description,
            'group': place.group.name,
            'types': place.types,
            'lat': location?.lat,
            'lng': location?.lng,
            'storeSlug': place.meta?['storeSlug'],
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw ClientRecentHistoryException(
        'Não foi possível salvar este acesso no histórico.',
        statusCode: response.statusCode,
      );
    }
  }
}
