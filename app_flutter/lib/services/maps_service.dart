import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../utils/app_logger.dart';

typedef TokenProvider = String? Function();

/// Modelos simples para os resultados do Google Maps Platform.
class PlacePrediction {
  final String placeId;
  final String description;
  final String? mainText;
  final String? secondaryText;
  final int? distanceMeters;
  final List<String> types;

  const PlacePrediction({
    required this.placeId,
    required this.description,
    this.mainText,
    this.secondaryText,
    this.distanceMeters,
    this.types = const [],
  });

  factory PlacePrediction.fromJson(Map<String, dynamic> json) {
    return PlacePrediction(
      placeId: json['place_id'] as String,
      description: json['description'] as String,
      mainText:
          (json['structured_formatting'] as Map?)?['main_text'] as String?,
      secondaryText:
          (json['structured_formatting'] as Map?)?['secondary_text'] as String?,
      distanceMeters: (json['distance_meters'] as num?)?.round(),
      types: (json['types'] as List? ?? const []).whereType<String>().toList(),
    );
  }

  String get category {
    if (types.any((type) => type.contains('restaurant') || type == 'food')) {
      return 'Restaurante';
    }
    if (types.any((type) => type.contains('pharmacy'))) return 'Farmácia';
    if (types.any((type) => type.contains('hospital') || type == 'doctor')) {
      return 'Saúde';
    }
    if (types.any(
      (type) =>
          type.contains('supermarket') || type == 'grocery_or_supermarket',
    )) {
      return 'Mercado';
    }
    if (types.any((type) => type.contains('bank') || type.contains('store'))) {
      return 'Comércio';
    }
    return '';
  }

  String get distanceLabel {
    final meters = distanceMeters;
    if (meters == null) return '';
    if (meters < 1000) return '${meters}m';
    return '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  String get metaLabel {
    return [
      category,
      distanceLabel,
    ].where((value) => value.isNotEmpty).join('  •  ');
  }

  String fareLabel({required bool motorcycle}) {
    final km = (distanceMeters ?? 0) / 1000;
    final baseFare = 5.5 + km * 1.65;
    final fare = motorcycle ? baseFare * .85 : baseFare;
    final minimumApplied = fare < 8 ? 8 : fare;
    final prefix = distanceMeters == null ? 'a partir de ' : '';
    return '${prefix}R\$ ${minimumApplied.toStringAsFixed(2).replaceAll('.', ',')}';
  }
}

class PlaceLocation {
  final double lat;
  final double lng;
  final String? formattedAddress;

  const PlaceLocation({
    required this.lat,
    required this.lng,
    this.formattedAddress,
  });
}

/// Ponto geográfico simples (latitude/longitude).
class MapPoint {
  final double lat;
  final double lng;

  const MapPoint(this.lat, this.lng);
}

class NearbyDriver {
  final String id;
  final String name;
  final String vehicle;
  final double lat;
  final double lng;

  const NearbyDriver({
    required this.id,
    required this.name,
    required this.vehicle,
    required this.lat,
    required this.lng,
  });

  factory NearbyDriver.fromJson(Map<String, dynamic> json) => NearbyDriver(
    id: json['id'] as String,
    name: json['name'] as String? ?? 'Motorista',
    vehicle: json['vehicle'] as String? ?? 'carro',
    lat: (json['lat'] as num).toDouble(),
    lng: (json['lng'] as num).toDouble(),
  );
}

/// Serviço de integração com o Google Maps Platform.
///
/// Requer uma chave válida em `ApiConfig.googleMapsApiKey`
/// (definida via `--dart-define=GOOGLE_MAPS_API_KEY=...`).
///
/// APIs utilizadas (habilitar no Google Cloud Console):
/// - Places API (autocompletar e detalhes de endereço)
/// - Geocoding API (converter endereço em coordenadas e vice-versa)
/// - Directions API (rota entre origem e destino)
class MapsService {
  MapsService({http.Client? client, this.tokenProvider})
    : _client = client ?? http.Client();

  final http.Client _client;
  final TokenProvider? tokenProvider;

  String get _apiKey => ApiConfig.googleMapsApiKey;

  bool get isConfigured => _apiKey.isNotEmpty && _apiKey != 'YOUR_API_KEY_HERE';

  Future<List<NearbyDriver>> getNearbyDrivers({
    required double lat,
    required double lng,
  }) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/providers/nearby').replace(
          queryParameters: {'lat': '$lat', 'lng': '$lng', 'radiusKm': '10'},
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) {
        AppLogger.warn(
          'MapsService',
          'Autocomplete HTTP ${response.statusCode}: ${response.body}',
        );
        return [];
      }
      final data = jsonDecode(response.body) as List;
      return data
          .map((item) => NearbyDriver.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (error) {
      AppLogger.warn('MapsService', 'Autocomplete indisponível: $error');
      return [];
    }
  }

  /// Autocompletar endereços (Places Autocomplete).
  /// Retorna lista vazia se a chave não estiver configurada ou em caso de erro.
  Future<List<PlacePrediction>> searchPlaces(
    String input, {
    String? language,
    String? region,
    double? biasLat,
    double? biasLng,
    double radiusMeters = 50000,
  }) async {
    if (input.trim().length < 3) return [];
    return _searchPlacesOnBackend(
      input,
      language: language,
      region: region,
      biasLat: biasLat,
      biasLng: biasLng,
      radiusMeters: radiusMeters,
    );
  }

  /// Detalhes de um lugar a partir do place_id (Places Details).
  Future<PlaceLocation?> getPlaceDetails(String placeId) async {
    return _getPlaceDetailsOnBackend(placeId);
  }

  Future<List<PlacePrediction>> _searchPlacesOnBackend(
    String input, {
    String? language,
    String? region,
    double? biasLat,
    double? biasLng,
    double radiusMeters = 50000,
  }) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/places/autocomplete').replace(
          queryParameters: {
            'input': input,
            'language': language ?? 'pt-BR',
            'region': region ?? 'br',
            if (biasLat != null && biasLng != null) 'lat': '$biasLat',
            if (biasLat != null && biasLng != null) 'lng': '$biasLng',
            if (biasLat != null && biasLng != null)
              'radius': '${radiusMeters.round()}',
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) return [];
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return (data['predictions'] as List? ?? [])
          .map((item) => PlacePrediction.fromJson(item as Map<String, dynamic>))
          .take(5)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<PlaceLocation?> _getPlaceDetailsOnBackend(String placeId) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return null;
    try {
      final response = await _client.get(
        Uri.parse(
          '${ApiConfig.baseUrl}/geo/places/details',
        ).replace(queryParameters: {'placeId': placeId}),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return PlaceLocation(
        lat: (data['lat'] as num).toDouble(),
        lng: (data['lng'] as num).toDouble(),
        formattedAddress: data['address'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  /// Converte um endereço em coordenadas (Geocoding).
  Future<PlaceLocation?> geocodeAddress(String address) async {
    if (address.trim().isEmpty) return null;
    final predictions = await _searchPlacesOnBackend(address);
    if (predictions.isEmpty) return null;
    return _getPlaceDetailsOnBackend(predictions.first.placeId);
  }

  /// Converte coordenadas em endereço (Geocoding reverso).
  Future<String?> reverseGeocode(double lat, double lng) async {
    return _reverseGeocodeOnBackend(lat, lng);
  }

  Future<String?> _reverseGeocodeOnBackend(double lat, double lng) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return null;
    try {
      final response = await _client.get(
        Uri.parse(
          '${ApiConfig.baseUrl}/geo/reverse',
        ).replace(queryParameters: {'lat': '$lat', 'lng': '$lng'}),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return data['address'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Busca a rota entre dois pontos (Directions API).
  /// Retorna a lista de pontos decodificados da polilinha.
  Future<List<MapPoint>> getRoute({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
  }) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/directions').replace(
          queryParameters: {
            'originLat': '$originLat',
            'originLng': '$originLng',
            'destLat': '$destLat',
            'destLng': '$destLng',
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) {
        AppLogger.warn(
          'MapsService',
          'Directions HTTP ${response.statusCode}: ${response.body}',
        );
        return [];
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final encoded = data['encoded'] as String?;
      return encoded == null ? [] : decodePolyline(encoded);
    } catch (_) {
      return [];
    }
  }

  /// Decodifica uma polilinha codificada do Google
  /// (https://developers.google.com/maps/documentation/utilities/polylinealgorithm).
  static List<MapPoint> decodePolyline(String encoded) {
    final points = <MapPoint>[];
    var index = 0;
    var lat = 0;
    var lng = 0;

    while (index < encoded.length) {
      var b = 0;
      var shift = 0;
      var result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      points.add(MapPoint(lat / 1e5, lng / 1e5));
    }

    return points;
  }

  void dispose() {
    _client.close();
  }
}
