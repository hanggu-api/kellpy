import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../utils/app_logger.dart';
import 'fare_calculator.dart';
import 'package:uuid/uuid.dart';

typedef TokenProvider = String? Function();

/// Erro de autenticação ao buscar motoristas próximos: o token expirou ou
/// foi revogado no servidor. Quem chama deve parar o polling e pedir login.
class NearbyDriversAuthError implements Exception {
  const NearbyDriversAuthError();
}

/// Tipo de resultado retornado pelo backend com classificação da IA.
enum PlacePredictionKind { address, place, product, service }

/// Ações disponíveis para cada resultado (construídas pelo backend).
class PredictionActions {
  final bool rideHere; // Pode pedir corrida até aqui
  final String? whatsapp; // Link wa.me/<número>
  final String? phone; // Número para ligar
  final String? orderUrl; // Link de pedido online
  final String? websiteUrl; // Site do estabelecimento

  const PredictionActions({
    this.rideHere = false,
    this.whatsapp,
    this.phone,
    this.orderUrl,
    this.websiteUrl,
  });

  factory PredictionActions.fromJson(Map<String, dynamic> json) {
    return PredictionActions(
      rideHere: json['rideHere'] as bool? ?? false,
      whatsapp: json['whatsapp'] as String?,
      phone: json['phone'] as String?,
      orderUrl: json['orderUrl'] as String?,
      websiteUrl: json['websiteUrl'] as String?,
    );
  }

  bool get hasAnyAction =>
      rideHere ||
      whatsapp != null ||
      phone != null ||
      orderUrl != null ||
      websiteUrl != null;
}

/// Modelos simples para os resultados do Google Maps Platform.
class PlacePrediction {
  final String placeId;
  final String description;
  final String? mainText;
  final String? secondaryText;
  final int? distanceMeters;
  final List<String> types;

  /// Classificação da IA: address | place | product | service
  final PlacePredictionKind kind;

  /// Status de funcionamento (null = desconhecido)
  final bool? openNow;

  /// Ações contextuais disponíveis para este resultado
  final PredictionActions actions;

  /// Metadados opcionais (ex: lat/lng de resultado da busca por IA).
  final Map<String, dynamic>? meta;

  const PlacePrediction({
    required this.placeId,
    required this.description,
    this.mainText,
    this.secondaryText,
    this.distanceMeters,
    this.types = const [],
    this.kind = PlacePredictionKind.address,
    this.openNow,
    this.actions = const PredictionActions(),
    this.meta,
  });

  factory PlacePrediction.fromJson(Map<String, dynamic> json) {
    final metaMap = json['meta'] is Map
        ? Map<String, dynamic>.from(json['meta'] as Map)
        : null;
    final rawKind = metaMap?['kind'] as String? ?? 'address';
    final kind = switch (rawKind) {
      'place' => PlacePredictionKind.place,
      'product' => PlacePredictionKind.product,
      'service' => PlacePredictionKind.service,
      _ => PlacePredictionKind.address,
    };
    return PlacePrediction(
      placeId: json['place_id'] as String,
      description: json['description'] as String,
      mainText:
          (json['structured_formatting'] as Map?)?['main_text'] as String?,
      secondaryText:
          (json['structured_formatting'] as Map?)?['secondary_text'] as String?,
      distanceMeters: (json['distance_meters'] as num?)?.round(),
      types: (json['types'] as List? ?? const []).whereType<String>().toList(),
      kind: kind,
      openNow: metaMap?['openNow'] as bool?,
      actions: json['actions'] is Map
          ? PredictionActions.fromJson(
              Map<String, dynamic>.from(json['actions'] as Map),
            )
          : const PredictionActions(),
      meta: metaMap,
    );
  }

  /// Coordenadas fornecidas pelo provedor, sem resolver seu ID em outro serviço.
  PlaceLocation? get location {
    final lat = meta?['lat'];
    final lng = meta?['lng'];
    if (lat is! num ||
        lng is! num ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180) {
      return null;
    }
    return PlaceLocation(
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      formattedAddress: description,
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

  int? get durationMinutes {
    final meters = distanceMeters;
    if (meters == null || meters <= 0) return null;
    final km = meters / 1000.0;
    // Média de velocidade urbana no trânsito de Imperatriz (~30 km/h) + 2 min embarque/sinais
    return math.max(2, ((km / 30.0) * 60).round() + 2);
  }

  String get durationLabel {
    final mins = durationMinutes;
    if (mins == null) return '';
    if (mins >= 60) {
      final hours = mins ~/ 60;
      final remMins = mins % 60;
      return remMins > 0 ? '~${hours}h ${remMins}min' : '~${hours}h';
    }
    return '~$mins min';
  }

  /// Ícone e cor do status de abertura para exibição no card.
  String? get openStatusLabel {
    if (openNow == null) return null;
    return openNow! ? 'Aberto agora' : 'Fechado';
  }

  String get metaLabel {
    final parts = [
      if (category.isNotEmpty) category,
      if (distanceLabel.isNotEmpty) distanceLabel,
      if (durationLabel.isNotEmpty) durationLabel,
    ];
    return parts.join('  •  ');
  }

  String fareLabel({required bool motorcycle}) {
    final km = (distanceMeters ?? 0) / 1000.0;
    // FareCalculator trabalha com graus geográficos. O código anterior
    // passava `km` como latitude, transformando 3 km em milhares de km e
    // gerando tarifas absurdamente altas nos cards do autocomplete.
    final destinationLat = km / 111.32;
    final estimate = FareCalculator.calculate(
      origin: const PlaceLocation(lat: 0, lng: 0),
      destination: PlaceLocation(lat: destinationLat, lng: 0),
      category: motorcycle ? 'moto' : 'carro',
      route: [const MapPoint(0, 0), MapPoint(destinationLat, 0)],
    );
    final prefix = distanceMeters == null ? 'a partir de ' : '';
    return '${prefix}R\$ ${estimate.price.toStringAsFixed(2).replaceAll('.', ',')}';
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

/// Negócio/ponto de interesse real retornado pela Overpass API (OSM).
/// Gratuito, sem chave API.
class PoiResult {
  final String id;
  final String name;
  final String category;
  final String osmType;
  final double lat;
  final double lng;
  final int distanceM;
  final String address;
  final String? phone;
  final String? openingHours;
  final String? website;
  final bool? isOpenNow;

  const PoiResult({
    required this.id,
    required this.name,
    required this.category,
    required this.osmType,
    required this.lat,
    required this.lng,
    required this.distanceM,
    required this.address,
    this.phone,
    this.openingHours,
    this.website,
    this.isOpenNow,
  });

  factory PoiResult.fromJson(Map<String, dynamic> json) => PoiResult(
    id: json['id'] as String,
    name: json['name'] as String,
    category: json['category'] as String? ?? '',
    osmType: json['osmType'] as String? ?? 'place',
    lat: (json['lat'] as num).toDouble(),
    lng: (json['lng'] as num).toDouble(),
    distanceM: (json['distanceM'] as num).round(),
    address: json['address'] as String? ?? '',
    phone: json['phone'] as String?,
    openingHours: json['openingHours'] as String?,
    website: json['website'] as String?,
    isOpenNow: json['isOpenNow'] as bool?,
  );

  String get distanceLabel {
    if (distanceM < 1000) return '${distanceM}m';
    return '${(distanceM / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  String get emoji {
    switch (osmType) {
      case 'restaurant':
        return '🍽️';
      case 'fast_food':
        return '🍔';
      case 'cafe':
        return '☕';
      case 'bakery':
        return '🥖';
      case 'pharmacy':
        return '💊';
      case 'hospital':
        return '🏥';
      case 'clinic':
      case 'doctors':
        return '🩺';
      case 'dentist':
        return '🦷';
      case 'clothes':
      case 'fashion':
      case 'boutique':
        return '👗';
      case 'shoes':
        return '👟';
      case 'supermarket':
        return '🛒';
      case 'convenience':
      case 'grocery':
        return '🛍️';
      case 'bank':
        return '🏦';
      case 'atm':
        return '💳';
      case 'fuel':
        return '⛽';
      default:
        return '📍';
    }
  }
}

/// Serviço de mapas do VeloDireto (custo zero por padrão).
///
/// Toda busca passa pelo backend (`/geo/...`), que usa OpenStreetMap
/// (Nominatim + OSRM) sem chave nem cobrança. O Google Maps é apenas
/// renderização no aparelho (SDK nativo) e fallback de servidor
/// opt-in via `MAPS_PROVIDER=google` no backend.
class MapsService {
  /// Coordenadas do centro de Imperatriz, MA — usadas como fallback
  /// quando a localização real do usuário não está disponível.
  static const double _imperiatrizLat = -5.5266;
  static const double _imperiatrizLng = -47.4777;

  /// Raio padrão de busca em metros (50 km cobre Imperatriz e região).
  static const double defaultSearchRadiusMeters = 50000.0;

  MapsService({http.Client? client, this.tokenProvider})
    : _client = client ?? http.Client();

  final http.Client _client;
  final TokenProvider? tokenProvider;
  String? _searchSession;
  DateTime? _sessionStarted;
  int _sessionRequests = 0;
  DateTime? _nearbyUnavailableUntil;
  bool _nearbyNetworkWarningLogged = false;

  /// Última resposta NLP do backend (salva para o widget consumir após searchPlaces).
  Map<String, dynamic>? _lastNlp;
  Map<String, dynamic>? get lastNlp => _lastNlp;

  String _sessionForSearch() {
    if (_searchSession == null ||
        _sessionRequests >= 49 ||
        DateTime.now().difference(_sessionStarted!).inSeconds >= 170) {
      _searchSession = const Uuid().v4();
      _sessionStarted = DateTime.now();
      _sessionRequests = 0;
    }
    _sessionRequests++;
    return _searchSession!;
  }

  void endSearchSession() {
    _searchSession = null;
    _sessionStarted = null;
    _sessionRequests = 0;
  }

  // As buscas de endereco/rota passam pelo backend OSM (custo zero)
  // e nao exigem chave de servidor no app.
  bool get isConfigured => true;

  Future<List<NearbyDriver>> getNearbyDrivers({
    required double lat,
    required double lng,
  }) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    final unavailableUntil = _nearbyUnavailableUntil;
    if (unavailableUntil != null && DateTime.now().isBefore(unavailableUntil)) {
      return [];
    }
    try {
      final response = await _client
          .get(
            Uri.parse('${ApiConfig.baseUrl}/geo/providers/nearby').replace(
              queryParameters: {'lat': '$lat', 'lng': '$lng', 'radiusKm': '10'},
            ),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 401) {
        // Token expirou no servidor (producao): força re-login em vez de
        // repetir a chamada a cada 5s.
        throw const NearbyDriversAuthError();
      }
      if (response.statusCode != 200) {
        AppLogger.warn(
          'MapsService',
          'NearbyDrivers HTTP ${response.statusCode}: ${response.body}',
        );
        return [];
      }
      _nearbyUnavailableUntil = null;
      _nearbyNetworkWarningLogged = false;
      final data = jsonDecode(response.body) as List;
      return data
          .map((item) => NearbyDriver.fromJson(item as Map<String, dynamic>))
          .toList();
    } on NearbyDriversAuthError {
      rethrow;
    } catch (error) {
      _nearbyUnavailableUntil = DateTime.now().add(const Duration(seconds: 30));
      if (!_nearbyNetworkWarningLogged) {
        AppLogger.warn(
          'MapsService',
          'NearbyDrivers indisponível; nova tentativa em 30s: $error',
        );
        _nearbyNetworkWarningLogged = true;
      }
      return [];
    }
  }

  /// Autocomplete Mapbox Search Box via backend, com fallback Geocoding.
  /// Resultados temporários; chamadas sujeitas à cobrança da Mapbox.
  Future<List<PlacePrediction>> searchPlaces(
    String input, {
    String? language,
    String? region,
    double? biasLat,
    double? biasLng,
    double radiusMeters = defaultSearchRadiusMeters,
  }) async {
    if (input.trim().length < 3) return [];
    // Usa Imperatriz como fallback quando não há localização real disponível,
    // garantindo que resultados sempre sejam relevantes para a cidade.
    final effectiveLat = biasLat ?? _imperiatrizLat;
    final effectiveLng = biasLng ?? _imperiatrizLng;
    return _searchPlacesOnBackend(
      input,
      language: language,
      region: region,
      biasLat: effectiveLat,
      biasLng: effectiveLng,
      radiusMeters: radiusMeters,
    );
  }

  /// Resolve a seleção com a sessão que produziu a sugestão.
  Future<PlaceLocation?> getPlaceDetails(
    String placeId, {
    String? sessionToken,
  }) async {
    try {
      return await _getPlaceDetailsOnBackend(
        placeId,
        sessionToken: sessionToken,
      );
    } finally {
      endSearchSession();
    }
  }

  /// Busca negócios reais (restaurantes, farmácias, lojas, etc.) via
  /// Overpass API — 100% gratuita, sem chave API.
  ///
  /// Só retorna resultados quando o texto tem intenção de negócio
  /// detectável (ex: "farmácia", "restaurante", "roupa").
  Future<List<PoiResult>> searchPOIs(
    String input, {
    double? lat,
    double? lng,
    double radiusMeters = defaultSearchRadiusMeters,
  }) async {
    if (input.trim().length < 3) return [];
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    final effectiveLat = lat ?? _imperiatrizLat;
    final effectiveLng = lng ?? _imperiatrizLng;
    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/pois').replace(
          queryParameters: {
            'input': input,
            'lat': '$effectiveLat',
            'lng': '$effectiveLng',
            'radius': '${radiusMeters.round()}',
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) return [];
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return (data['pois'] as List? ?? [])
          .map((item) => PoiResult.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<PlacePrediction>> _searchPlacesOnBackend(
    String input, {
    String? language,
    String? region,
    double? biasLat,
    double? biasLng,
    double radiusMeters = defaultSearchRadiusMeters,
  }) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    // Garante que bias e radius são sempre enviados — sem isso o backend
    // retorna resultados de qualquer lugar do Brasil.
    final lat = biasLat ?? _imperiatrizLat;
    final lng = biasLng ?? _imperiatrizLng;

    // Suggestions belong to one session and are never persisted.
    final session = _sessionForSearch();
    final sw = Stopwatch()..start();

    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/places/autocomplete').replace(
          queryParameters: {
            'input': input,
            'sessionToken': session,
            'language': language ?? 'pt-BR',
            'region': region ?? 'br',
            'lat': '$lat',
            'lng': '$lng',
            'radius': '${radiusMeters.round()}',
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      sw.stop();
      if (response.statusCode != 200) {
        AppLogger.warn(
          'SMART_SEARCH',
          'HTTP ${response.statusCode} para query "$input" (${sw.elapsedMilliseconds}ms)',
        );
        return [];
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final provider = data['provider'] as String? ?? 'desconhecido';
      final isCatalog = provider == 'catalog';
      final providerLabel = isCatalog
          ? '💚 BANCO LOCAL (Custo Zero)'
          : provider == 'google'
          ? '🌐 GOOGLE PLACES API'
          : provider == 'osm'
          ? '🗺️ OPENSTREETMAP'
          : '🗺️ MAPBOX';

      // Salva o NLP do backend para o widget exibir chip de intenção
      if (data['nlp'] is Map) {
        _lastNlp = Map<String, dynamic>.from(data['nlp'] as Map);
      } else {
        _lastNlp = null;
      }

      // Workers antigos retornam `suggestions`; versões novas retornam
      // `predictions`. Aceitar ambos evita que o autocomplete fique vazio
      // enquanto o worker publicado é atualizado.
      final rawPredictions = data['predictions'] as List?;
      final rawSuggestions = data['suggestions'] as List?;
      final predictionsJson =
          rawPredictions ??
          (rawSuggestions ?? []).map((item) {
            final suggestion = Map<String, dynamic>.from(item as Map);
            return {
              'place_id': 'osm:${suggestion['placeId']}',
              'description': suggestion['description'] ?? '',
              'structured_formatting': {
                'main_text': suggestion['description'] ?? '',
                'secondary_text': '',
              },
              'types': ['geocode'],
              'source': 'mapbox',
              'meta': {
                'lat': suggestion['lat'],
                'lng': suggestion['lng'],
                'kind': 'address',
              },
            };
          }).toList();
      final predictions = predictionsJson
          .map((item) => PlacePrediction.fromJson(item as Map<String, dynamic>))
          .take(10)
          .toList();

      final nlpKind = _lastNlp?['kind'] ?? 'desconhecido';
      final nlpCategory = _lastNlp?['category'] ?? '-';
      final nlpSource = _lastNlp?['source'] ?? '-';

      AppLogger.info(
        'SMART_SEARCH',
        'Query: "$input" | Provedor: $providerLabel | Resultados: ${predictions.length} | NLP: {kind: $nlpKind, cat: $nlpCategory, src: $nlpSource} | Latência: ${sw.elapsedMilliseconds}ms',
      );

      return predictions;
    } catch (error) {
      sw.stop();
      AppLogger.warn(
        'SMART_SEARCH',
        'Falha na busca para "$input" (${sw.elapsedMilliseconds}ms): $error',
      );
      _lastNlp = null;
      return [];
    }
  }

  Future<PlaceLocation?> _getPlaceDetailsOnBackend(
    String placeId, {
    String? sessionToken,
  }) async {
    final token = tokenProvider?.call();
    if (token?.isEmpty ?? true) return null;
    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/places/details').replace(
          queryParameters: {
            'placeId': placeId,
            if (sessionToken != null && sessionToken.isNotEmpty)
              'sessionToken': sessionToken,
          },
        ),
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
    final prediction = predictions.first;
    if (prediction.location != null) {
      endSearchSession();
      return prediction.location;
    }
    return getPlaceDetails(
      prediction.placeId,
      sessionToken: prediction.meta?['sessionToken'] as String?,
    );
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

  /// Busca a rota entre dois pontos (OSRM via backend, custo zero).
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
      final points = encoded != null
          ? decodePolyline(encoded)
          : (data['points'] as List? ?? const [])
                .whereType<Map>()
                .map(
                  (point) => MapPoint(
                    (point['lat'] as num).toDouble(),
                    (point['lng'] as num).toDouble(),
                  ),
                )
                .toList();
      if (!_isPlausibleRoute(
        points,
        originLat: originLat,
        originLng: originLng,
        destLat: destLat,
        destLng: destLng,
      )) {
        AppLogger.warn(
          'MapsService',
          'Discarded implausible directions geometry',
        );
        return [];
      }
      return points;
    } catch (_) {
      return [];
    }
  }

  bool _isPlausibleRoute(
    List<MapPoint> points, {
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
  }) {
    if (points.length < 2 ||
        points.any(
          (point) =>
              !point.lat.isFinite ||
              !point.lng.isFinite ||
              point.lat.abs() > 90 ||
              point.lng.abs() > 180,
        )) {
      return false;
    }

    const endpointSnapToleranceKm = 2.0;
    final directDistanceKm = _distanceKm(
      originLat,
      originLng,
      destLat,
      destLng,
    );
    if (_distanceKm(originLat, originLng, points.first.lat, points.first.lng) >
            endpointSnapToleranceKm ||
        _distanceKm(destLat, destLng, points.last.lat, points.last.lng) >
            endpointSnapToleranceKm) {
      return false;
    }

    var routeDistanceKm = 0.0;
    for (var index = 1; index < points.length; index++) {
      routeDistanceKm += _distanceKm(
        points[index - 1].lat,
        points[index - 1].lng,
        points[index].lat,
        points[index].lng,
      );
    }
    return routeDistanceKm <=
        math.max(directDistanceKm * 8, directDistanceKm + 5);
  }

  double _distanceKm(double lat1, double lng1, double lat2, double lng2) {
    const earthRadiusKm = 6371.0;
    final dLat = _radians(lat2 - lat1);
    final dLng = _radians(lng2 - lng1);
    final a =
        math.pow(math.sin(dLat / 2), 2) +
        math.pow(math.sin(dLng / 2), 2) *
            math.cos(_radians(lat1)) *
            math.cos(_radians(lat2));
    return 2 * earthRadiusKm * math.asin(math.sqrt(a));
  }

  double _radians(double degrees) => degrees * math.pi / 180;

  /// Decodifica polilinha (mesmo algoritmo Google/OSRM).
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
