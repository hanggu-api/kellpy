import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_config.dart';
import '../models/promotion_artwork_design.dart';
import '../models/store.dart';
import '../utils/app_logger.dart';
import 'maps_service.dart' show TokenProvider;

class StoreApiException implements Exception {
  const StoreApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ClientStoreCartSnapshot {
  const ClientStoreCartSnapshot({required this.cart, required this.revision});

  final Map<String, dynamic>? cart;
  final int revision;
}

class StoreDeliveryAddressPreference {
  const StoreDeliveryAddressPreference({
    required this.address,
    required this.residenceType,
    this.complement,
    this.latitude,
    this.longitude,
  });

  final String address;
  final String residenceType;
  final String? complement;
  final double? latitude;
  final double? longitude;

  factory StoreDeliveryAddressPreference.fromJson(Map<String, dynamic> json) {
    final address = json['address'];
    final residenceType = json['residenceType'];
    final complement = json['complement'];
    if (address is! String ||
        address.trim().isEmpty ||
        (residenceType != 'HOUSE' && residenceType != 'APARTMENT') ||
        (complement != null && complement is! String)) {
      throw const FormatException('O endereço salvo está em formato inválido.');
    }

    double? coordinate(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! num || !value.isFinite) {
        throw const FormatException(
          'As coordenadas do endereço salvo estão inválidas.',
        );
      }
      return value.toDouble();
    }

    final latitude = coordinate('latitude');
    final longitude = coordinate('longitude');
    if ((latitude == null) != (longitude == null) ||
        (latitude != null && (latitude < -90 || latitude > 90)) ||
        (longitude != null && (longitude < -180 || longitude > 180))) {
      throw const FormatException(
        'As coordenadas do endereço salvo estão inválidas.',
      );
    }

    return StoreDeliveryAddressPreference(
      address: address.trim(),
      residenceType: residenceType as String,
      complement: (complement as String?)?.trim(),
      latitude: latitude,
      longitude: longitude,
    );
  }
}

class StoreProductSearchResult {
  const StoreProductSearchResult({
    required this.product,
    required this.store,
    required this.distanceKm,
  });

  final StoreProduct product;
  final StoreData store;
  final double distanceKm;

  factory StoreProductSearchResult.fromJson(Map<String, dynamic> json) {
    final product = json['product'];
    final store = json['store'];
    final distanceKm = json['distanceKm'];
    if (product is! Map || store is! Map || distanceKm is! num) {
      throw const FormatException(
        'Um resultado da busca de produtos está inválido.',
      );
    }
    return StoreProductSearchResult(
      product: StoreProduct.fromJson(Map<String, dynamic>.from(product)),
      store: StoreData.fromJson(Map<String, dynamic>.from(store)),
      distanceKm: distanceKm.toDouble(),
    );
  }
}

class StoreProductSearchPage {
  const StoreProductSearchPage({
    required this.products,
    required this.hasMore,
    required this.nextOffset,
  });

  final List<StoreProductSearchResult> products;
  final bool hasMore;
  final int nextOffset;
}

typedef PharmacyProductSearchResult = StoreProductSearchResult;
typedef PharmacyProductSearchPage = StoreProductSearchPage;

class StoreService {
  static const _nearbyStoresCacheKey = 'client.nearby-stores.v1';
  StoreService({http.Client? client, this.tokenProvider})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  final http.Client _client;
  final TokenProvider? tokenProvider;
  final bool _ownsClient;

  Map<String, String> get _headers {
    final token = tokenProvider?.call();
    return {
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<List<StoreData>> searchStores({
    required String query,
    double? lat,
    double? lng,
    String? type,
    int limit = 20,
  }) async {
    final uri = Uri.parse('${ApiConfig.storeApiBaseUrl}/stores/search').replace(
      queryParameters: {
        'q': query.trim(),
        if (lat != null) 'lat': '$lat',
        if (lng != null) 'lng': '$lng',
        if (type != null && type.isNotEmpty) 'type': type,
        'limit': '$limit',
      },
    );
    final body = await _get(uri);
    if (body is! List) {
      throw const FormatException('Resposta inválida ao buscar lojas.');
    }
    return body
        .whereType<Map>()
        .map((item) => StoreData.fromJson(Map<String, dynamic>.from(item)))
        .toList(growable: false);
  }

  Future<StoreProductSearchPage> searchPharmacyProducts({
    required String query,
    required double lat,
    required double lng,
    int limit = 30,
    int offset = 0,
  }) => _searchNearbyProducts(
    endpoint: 'pharmacy-products/search',
    searchLabel: 'medicamentos',
    query: query,
    lat: lat,
    lng: lng,
    limit: limit,
    offset: offset,
  );

  Future<StoreProductSearchPage> searchFoodProducts({
    required String query,
    required double lat,
    required double lng,
    int limit = 30,
    int offset = 0,
  }) => _searchNearbyProducts(
    endpoint: 'food-products/search',
    searchLabel: 'pratos',
    query: query,
    lat: lat,
    lng: lng,
    limit: limit,
    offset: offset,
  );

  Future<StoreProductSearchPage> _searchNearbyProducts({
    required String endpoint,
    required String searchLabel,
    required String query,
    required double lat,
    required double lng,
    required int limit,
    required int offset,
  }) async {
    final normalizedQuery = query.trim();
    if (normalizedQuery.runes.length < 2) {
      return const StoreProductSearchPage(
        products: [],
        hasMore: false,
        nextOffset: 0,
      );
    }
    if (lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180 ||
        !lat.isFinite ||
        !lng.isFinite ||
        limit < 1 ||
        limit > 50 ||
        offset < 0 ||
        offset > 10000) {
      throw ArgumentError(
        'Localização, limite ou página inválida para buscar $searchLabel.',
      );
    }

    final uri =
        Uri.parse(
          '${ApiConfig.storeApiBaseUrl}/stores/$endpoint',
        ).replace(
          queryParameters: {
            'q': normalizedQuery,
            'lat': '$lat',
            'lng': '$lng',
            'limit': '$limit',
            'offset': '$offset',
          },
        );
    final body = await _get(uri);
    if (body is! Map ||
        body['products'] is! List ||
        body['hasMore'] is! bool ||
        body['nextOffset'] is! int) {
      throw FormatException('Resposta inválida ao buscar $searchLabel.');
    }
    final products = (body['products'] as List)
        .map((item) {
          if (item is! Map) {
            throw const FormatException(
              'Um resultado da busca de produtos está inválido.',
            );
          }
          return StoreProductSearchResult.fromJson(
            Map<String, dynamic>.from(item),
          );
        })
        .toList(growable: false);
    return StoreProductSearchPage(
      products: products,
      hasMore: body['hasMore'] as bool,
      nextOffset: body['nextOffset'] as int,
    );
  }

  Future<StoreSearchSnapshot> searchNearbyStores({
    double? lat,
    double? lng,
    String? type,
    int limit = 50,
    double? radiusKm,
  }) async {
    final longitude = lng;
    final normalizedType = type?.trim();
    if ((lat == null) != (longitude == null) ||
        (lat != null &&
            (lat < -90 || lat > 90 || longitude! < -180 || longitude > 180)) ||
        (normalizedType != null && normalizedType.isEmpty) ||
        (radiusKm != null &&
            (!radiusKm.isFinite || radiusKm <= 0 || radiusKm > 100)) ||
        limit < 1 ||
        limit > 50) {
      throw ArgumentError('Localização ou limite inválido para buscar lojas.');
    }

    final typeParameters = normalizedType == null
        ? const <String, String>{}
        : {'type': normalizedType};
    final uri = Uri.parse('${ApiConfig.storeApiBaseUrl}/stores/search').replace(
      queryParameters: {
        if (lat != null) 'lat': '$lat',
        if (longitude != null) 'lng': '$longitude',
        ...typeParameters,
        if (radiusKm != null) 'radiusKm': '$radiusKm',
        'limit': '$limit',
      },
    );
    try {
      final body = await _get(uri);
      if (body is! List) {
        throw const FormatException('Resposta inválida ao buscar lojas.');
      }
      final stores = body
          .whereType<Map>()
          .map((item) => StoreData.fromJson(Map<String, dynamic>.from(item)))
          .toList(growable: false);
      final fetchedAt = DateTime.now().toUtc();
      try {
        final preferences = await SharedPreferences.getInstance();
        final saved = await preferences.setString(
          _nearbyStoresCacheKeyForType(normalizedType),
          jsonEncode({
            'fetchedAt': fetchedAt.toIso8601String(),
            'stores': body,
          }),
        );
        if (!saved) {
          throw StateError('Não foi possível salvar a lista de lojas offline.');
        }
      } catch (error, stack) {
        AppLogger.warn(
          'StoreService',
          'Não foi possível atualizar o cache das lojas.',
          error: error,
          stack: stack,
        );
      }
      return StoreSearchSnapshot(
        stores: stores,
        isStale: false,
        lastUpdatedAt: fetchedAt,
      );
    } on StoreApiException catch (error, stack) {
      return _cachedNearbyStoresOrRethrow(error, stack, normalizedType);
    } on http.ClientException catch (error, stack) {
      return _cachedNearbyStoresOrRethrow(error, stack, normalizedType);
    } on TimeoutException catch (error, stack) {
      return _cachedNearbyStoresOrRethrow(error, stack, normalizedType);
    }
  }

  Future<StoreDirectoryPage> searchExplorePlaces({
    double? lat,
    double? lng,
    String? type,
    int limit = 50,
    int offset = 0,
  }) async {
    if ((lat == null) != (lng == null) ||
        (lat != null && (lat < -90 || lat > 90 || lng! < -180 || lng > 180)) ||
        (type != null && type.isEmpty) ||
        limit < 1 ||
        limit > 50 ||
        offset < 0) {
      throw ArgumentError('Filtros inválidos para explorar estabelecimentos.');
    }

    final uri = Uri.parse('${ApiConfig.storeApiBaseUrl}/places/explore')
        .replace(
          queryParameters: {
            'lat': ?lat?.toString(),
            'lng': ?lng?.toString(),
            'type': ?type,
            'limit': '$limit',
            'offset': '$offset',
          },
        );
    final body = await _get(uri);
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao explorar locais.');
    }
    return StoreDirectoryPage.fromJson(Map<String, dynamic>.from(body));
  }

  String _nearbyStoresCacheKeyForType(String? type) =>
      '$_nearbyStoresCacheKey:${type ?? 'all'}';

  Future<StoreSearchSnapshot> _cachedNearbyStoresOrRethrow(
    Object error,
    StackTrace stack,
    String? type,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    final cached = preferences.getString(_nearbyStoresCacheKeyForType(type));
    if (cached == null) Error.throwWithStackTrace(error, stack);

    final decoded = jsonDecode(cached);
    if (decoded is! Map ||
        decoded['stores'] is! List ||
        decoded['fetchedAt'] is! String) {
      throw const FormatException('O cache de lojas está inválido.');
    }
    final stores = (decoded['stores'] as List)
        .whereType<Map>()
        .map((item) => StoreData.fromJson(Map<String, dynamic>.from(item)))
        .toList(growable: false);
    final lastUpdatedAt = DateTime.tryParse(decoded['fetchedAt'] as String);
    if (lastUpdatedAt == null) {
      throw const FormatException('A data do cache de lojas está inválida.');
    }
    AppLogger.warn(
      'StoreService',
      'Exibindo a última lista de lojas salva após falha de rede: $error',
    );
    return StoreSearchSnapshot(
      stores: stores,
      isStale: true,
      lastUpdatedAt: lastUpdatedAt,
    );
  }

  Future<StoreData> getStore(String slug) async {
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/stores/${Uri.encodeComponent(slug)}',
    );
    final body = await _get(uri);
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao carregar a loja.');
    }
    return StoreData.fromJson(Map<String, dynamic>.from(body));
  }

  Future<ClientFavorites> getClientFavorites() async {
    final body = await _get(
      Uri.parse('${ApiConfig.storeApiBaseUrl}/client/favorites'),
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao carregar favoritos.');
    }
    return ClientFavorites.fromJson(Map<String, dynamic>.from(body));
  }

  Future<ClientStoreCartSnapshot> getClientStoreCart() async {
    final body = await _get(
      Uri.parse('${ApiConfig.storeApiBaseUrl}/client/store-cart'),
    );
    if (body is! Map ||
        body['revision'] is! int ||
        (body['cart'] != null && body['cart'] is! Map)) {
      throw const FormatException('Resposta inválida ao carregar a sacola.');
    }
    return ClientStoreCartSnapshot(
      cart: body['cart'] == null
          ? null
          : Map<String, dynamic>.from(body['cart'] as Map),
      revision: body['revision'] as int,
    );
  }

  Future<ClientStoreCartSnapshot> saveClientStoreCart({
    required Map<String, dynamic>? cart,
    required int revision,
  }) async {
    final body = await _mutate(
      'PUT',
      Uri.parse('${ApiConfig.storeApiBaseUrl}/client/store-cart'),
      {'cart': cart, 'revision': revision},
    );
    if (body is! Map ||
        body['revision'] is! int ||
        (body['cart'] != null && body['cart'] is! Map)) {
      throw const FormatException('Resposta inválida ao salvar a sacola.');
    }
    return ClientStoreCartSnapshot(
      cart: body['cart'] == null
          ? null
          : Map<String, dynamic>.from(body['cart'] as Map),
      revision: body['revision'] as int,
    );
  }

  Future<void> setStoreFavorite({
    required String storeId,
    required bool favorite,
  }) async {
    final body = await _mutate(
      favorite ? 'PUT' : 'DELETE',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/favorites/stores/'
        '${Uri.encodeComponent(storeId)}',
      ),
      const {},
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao atualizar favorito.');
    }
  }

  Future<void> setProductFavorite({
    required String productId,
    required bool favorite,
  }) async {
    final body = await _mutate(
      favorite ? 'PUT' : 'DELETE',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/favorites/products/'
        '${Uri.encodeComponent(productId)}',
      ),
      const {},
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao atualizar favorito.');
    }
  }

  Future<StoreCatalogData> getCatalog(String slug, {String? category}) async {
    final uri =
        Uri.parse(
          '${ApiConfig.storeApiBaseUrl}/stores/${Uri.encodeComponent(slug)}/catalog',
        ).replace(
          queryParameters: {
            if (category != null && category.isNotEmpty) 'category': category,
          },
        );
    final body = await _get(uri);
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao carregar o catálogo.');
    }
    return StoreCatalogData.fromJson(Map<String, dynamic>.from(body));
  }

  Future<List<StoreAvailabilitySlot>> getAvailability(
    String slug, {
    required DateTime date,
  }) async {
    final dateKey =
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/stores/${Uri.encodeComponent(slug)}/availability',
    ).replace(queryParameters: {'date': dateKey});
    final body = await _get(uri);
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao carregar horários.');
    }
    final slots = body['slots'];
    if (slots is! List) {
      throw const FormatException('A resposta de horários não contém slots.');
    }
    return slots
        .whereType<Map>()
        .map(
          (item) =>
              StoreAvailabilitySlot.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
  }

  Future<void> recordStoreView(String slug) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/stores/${Uri.encodeComponent(slug)}/views',
      ),
      const {},
    );
    if (body is! Map || body['recorded'] != true) {
      throw const FormatException('Resposta inválida ao registrar a visita.');
    }
  }

  Future<void> recordPromotionEvent({
    required String slug,
    required String promotionId,
    required String eventType,
  }) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/stores/${Uri.encodeComponent(slug)}'
        '/promotions/${Uri.encodeComponent(promotionId)}/events',
      ),
      {'eventType': eventType},
    );
    if (body is! Map ||
        (body['recorded'] != true && body['deduplicated'] != true)) {
      throw const FormatException(
        'Resposta inválida ao registrar a interação da promoção.',
      );
    }
  }

  Future<StoreAppointment> requestStoreAppointment({
    required String slug,
    required String slotId,
    String? customerNote,
  }) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/stores/'
        '${Uri.encodeComponent(slug)}/appointments',
      ),
      {
        'slotId': slotId,
        if (customerNote?.trim().isNotEmpty == true)
          'customerNote': customerNote!.trim(),
      },
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao solicitar horário.');
    }
    return StoreAppointment.fromJson(Map<String, dynamic>.from(body));
  }

  Future<List<StoreAppointment>> getCustomerStoreAppointments() async =>
      (await _getMapList(
        Uri.parse('${ApiConfig.storeApiBaseUrl}/client/store-appointments'),
        'agendamentos',
      )).map(StoreAppointment.fromJson).toList(growable: false);

  Future<void> cancelCustomerStoreAppointment(String appointmentId) async {
    await _mutate(
      'PATCH',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/store-appointments/'
        '${Uri.encodeComponent(appointmentId)}',
      ),
      {'status': 'CANCELLED'},
    );
  }

  Future<List<StoreAppointment>> getManagedAppointments(String storeId) async =>
      (await _getMapList(
        Uri.parse(
          '${ApiConfig.storeApiBaseUrl}/provider/stores/'
          '${Uri.encodeComponent(storeId)}/appointments',
        ),
        'agendamentos da loja',
      )).map(StoreAppointment.fromJson).toList(growable: false);

  Future<void> updateManagedAppointment(
    String storeId,
    String appointmentId, {
    required String status,
    String? merchantNote,
  }) async {
    await _mutate(
      'PATCH',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/appointments/'
        '${Uri.encodeComponent(appointmentId)}',
      ),
      {
        'status': status,
        if (merchantNote?.trim().isNotEmpty == true)
          'merchantNote': merchantNote!.trim(),
      },
    );
  }

  Future<StoreMerchantAnalytics> getStoreAnalytics(
    String storeId, {
    String period = '7d',
  }) async {
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/analytics',
    ).replace(queryParameters: {'period': period});
    final body = await _get(uri);
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao carregar relatórios.');
    }
    return StoreMerchantAnalytics.fromJson(Map<String, dynamic>.from(body));
  }

  Future<StorePromotionAnalytics> getStorePromotionAnalytics(
    String storeId, {
    String period = '7d',
  }) async {
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/promotion-analytics',
    ).replace(queryParameters: {'period': period});
    final body = await _get(uri);
    if (body is! Map) {
      throw const FormatException(
        'Resposta inválida ao carregar métricas das promoções.',
      );
    }
    return StorePromotionAnalytics.fromJson(Map<String, dynamic>.from(body));
  }

  Future<List<StorePromotion>> getManagedPromotions(String storeId) async =>
      (await _getMapList(
        Uri.parse(
          '${ApiConfig.storeApiBaseUrl}/provider/stores/'
          '${Uri.encodeComponent(storeId)}/promotions',
        ),
        'promoções',
      )).map(StorePromotion.fromJson).toList(growable: false);

  Future<void> saveManagedPromotion(
    String storeId, {
    String? promotionId,
    required Map<String, Object?> values,
  }) async {
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/promotions'
      '${promotionId == null ? '' : '/${Uri.encodeComponent(promotionId)}'}',
    );
    await _mutate(promotionId == null ? 'POST' : 'PATCH', uri, values);
  }

  Future<void> saveManagedPromotionArtworkDesign(
    String storeId,
    String promotionId,
    PromotionArtworkDesign design,
  ) async {
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/promotions/'
      '${Uri.encodeComponent(promotionId)}/artwork',
    );
    await _mutate('PATCH', uri, design.toApiJson());
  }

  Future<void> deleteManagedPromotion(
    String storeId,
    String promotionId,
  ) async {
    await _mutate(
      'DELETE',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/promotions/'
        '${Uri.encodeComponent(promotionId)}',
      ),
    );
  }

  Future<List<StoreCategory>> getManagedCategories(String storeId) async =>
      (await _getMapList(
        Uri.parse(
          '${ApiConfig.storeApiBaseUrl}/provider/stores/'
          '${Uri.encodeComponent(storeId)}/categories',
        ),
        'categorias',
      )).map(StoreCategory.fromJson).toList(growable: false);

  Future<StoreCategory> saveManagedCategory(
    String storeId, {
    String? categoryId,
    required Map<String, Object?> values,
  }) async {
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/categories'
      '${categoryId == null ? '' : '/${Uri.encodeComponent(categoryId)}'}',
    );
    final body = await _mutate(
      categoryId == null ? 'POST' : 'PATCH',
      uri,
      values,
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao salvar categoria.');
    }
    return StoreCategory.fromJson(Map<String, dynamic>.from(body));
  }

  Future<String> uploadManagedCategoryImage(
    String storeId,
    String categoryId, {
    required List<int> bytes,
    required String contentType,
  }) async {
    if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
      throw ArgumentError('A imagem deve ter entre 1 byte e 5 MB.');
    }
    if (!const {
      'image/jpeg',
      'image/png',
      'image/webp',
    }.contains(contentType)) {
      throw ArgumentError('Use uma imagem JPG, PNG ou WEBP.');
    }
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/categories/'
      '${Uri.encodeComponent(categoryId)}/image',
    );
    try {
      final request = http.Request('PUT', uri)
        ..headers.addAll(_headers)
        ..headers['Content-Type'] = contentType
        ..bodyBytes = bytes;
      final response = await http.Response.fromStream(
        await _client.send(request),
      ).timeout(const Duration(seconds: 30));
      dynamic body;
      try {
        body = response.body.isEmpty ? null : jsonDecode(response.body);
      } on FormatException {
        throw const FormatException('Resposta inválida ao enviar a imagem.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogger.warn(
          'StoreService',
          'PUT ${uri.path} -> HTTP ${response.statusCode}',
        );
        final message = body is Map && body['error'] is String
            ? body['error'] as String
            : 'Não foi possível enviar a imagem (HTTP ${response.statusCode}).';
        throw StoreApiException(message, statusCode: response.statusCode);
      }
      if (body is! Map || body['imageUrl'] is! String) {
        throw const FormatException('Resposta inválida ao enviar a imagem.');
      }
      return body['imageUrl'] as String;
    } on StoreApiException {
      rethrow;
    } catch (error, stack) {
      AppLogger.error(
        'StoreService',
        'Falha ao enviar imagem da categoria para ${uri.path}',
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  Future<void> deleteManagedCategory(String storeId, String categoryId) async {
    await _mutate(
      'DELETE',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/categories/'
        '${Uri.encodeComponent(categoryId)}',
      ),
    );
  }

  Future<List<StoreOffering>> getManagedServices(String storeId) async =>
      (await _getMapList(
        Uri.parse(
          '${ApiConfig.storeApiBaseUrl}/provider/stores/'
          '${Uri.encodeComponent(storeId)}/services',
        ),
        'serviços',
      )).map(StoreOffering.fromJson).toList(growable: false);

  Future<StoreOffering> saveManagedService(
    String storeId, {
    String? serviceId,
    required Map<String, Object?> values,
  }) async {
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/services'
      '${serviceId == null ? '' : '/${Uri.encodeComponent(serviceId)}'}',
    );
    final body = await _mutate(
      serviceId == null ? 'POST' : 'PATCH',
      uri,
      values,
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao salvar serviço.');
    }
    return StoreOffering.fromJson(Map<String, dynamic>.from(body));
  }

  Future<void> deleteManagedService(String storeId, String serviceId) async {
    await _mutate(
      'DELETE',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/services/'
        '${Uri.encodeComponent(serviceId)}',
      ),
    );
  }

  Future<List<StoreProfessional>> getManagedProfessionals(
    String storeId,
  ) async => (await _getMapList(
    Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/professionals',
    ),
    'profissionais',
  )).map(StoreProfessional.fromJson).toList(growable: false);

  Future<StoreProfessional> saveManagedProfessional(
    String storeId, {
    String? professionalId,
    required Map<String, Object?> values,
  }) async {
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/professionals'
      '${professionalId == null ? '' : '/${Uri.encodeComponent(professionalId)}'}',
    );
    final body = await _mutate(
      professionalId == null ? 'POST' : 'PATCH',
      uri,
      values,
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao salvar profissional.');
    }
    return StoreProfessional.fromJson(Map<String, dynamic>.from(body));
  }

  Future<void> deleteManagedProfessional(
    String storeId,
    String professionalId,
  ) async {
    await _mutate(
      'DELETE',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/professionals/'
        '${Uri.encodeComponent(professionalId)}',
      ),
    );
  }

  Future<List<StoreAvailabilitySlot>> getManagedAvailability(
    String storeId, {
    required DateTime date,
  }) async {
    final dateKey =
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/availability',
    ).replace(queryParameters: {'date': dateKey});
    return (await _getMapList(
      uri,
      'agenda',
    )).map(StoreAvailabilitySlot.fromJson).toList(growable: false);
  }

  Future<void> createManagedAvailability(
    String storeId, {
    required Map<String, Object?> values,
  }) async {
    await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/availability',
      ),
      values,
    );
  }

  Future<void> deleteManagedAvailability(String storeId, String slotId) async {
    await _mutate(
      'DELETE',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/availability/'
        '${Uri.encodeComponent(slotId)}',
      ),
    );
  }

  Future<List<StoreData>> getManagedStores() async {
    final body = await _get(
      Uri.parse('${ApiConfig.storeApiBaseUrl}/provider/stores'),
    );
    if (body is! List) {
      throw const FormatException('Resposta inválida ao carregar lojas.');
    }
    return body
        .whereType<Map>()
        .map((item) => StoreData.fromJson(Map<String, dynamic>.from(item)))
        .toList(growable: false);
  }

  Future<List<StoreProduct>> getManagedProducts(String storeId) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/products',
      ),
    );
    if (body is! List) {
      throw const FormatException('Resposta inválida ao carregar produtos.');
    }
    return body
        .whereType<Map>()
        .map((item) => StoreProduct.fromJson(Map<String, dynamic>.from(item)))
        .toList(growable: false);
  }

  Future<List<StoreOrderSummary>> getManagedOrders(String storeId) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/orders',
      ),
    );
    if (body is! List) {
      throw const FormatException('Resposta inválida ao carregar pedidos.');
    }
    return body
        .whereType<Map>()
        .map(
          (item) => StoreOrderSummary.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> getDeliveryDriverInvitations() async {
    final body = await _get(
      Uri.parse('${ApiConfig.storeApiBaseUrl}/delivery-driver/invitations'),
    );
    if (body is! List) {
      throw const FormatException('Resposta inválida ao carregar convites.');
    }
    return body
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<Map<String, dynamic>> getDeliveryDriverProfile() async {
    final body = await _get(
      Uri.parse('${ApiConfig.storeApiBaseUrl}/delivery-driver/profile'),
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao carregar o perfil.');
    }
    return Map<String, dynamic>.from(body);
  }

  Future<Map<String, dynamic>> getDeliveryDriverEarnings({
    required DateTime dayStart,
    required DateTime dayEnd,
  }) async {
    final uri =
        Uri.parse(
          '${ApiConfig.storeApiBaseUrl}/delivery-driver/earnings',
        ).replace(
          queryParameters: {
            'dayStart': dayStart.toUtc().toIso8601String(),
            'dayEnd': dayEnd.toUtc().toIso8601String(),
          },
        );
    final body = await _get(uri);
    if (body is! Map ||
        body['confirmedCents'] is! num ||
        body['confirmedDeliveries'] is! num) {
      throw const FormatException(
        'Resposta inválida ao carregar os ganhos confirmados.',
      );
    }
    return Map<String, dynamic>.from(body);
  }

  Future<void> updateDeliveryDriverProfile(Map<String, Object?> values) async {
    await _mutate(
      'PATCH',
      Uri.parse('${ApiConfig.storeApiBaseUrl}/delivery-driver/profile'),
      values,
    );
  }

  Future<bool> getDeliveryDriverAvailability() async {
    final body = await _get(
      Uri.parse('${ApiConfig.storeApiBaseUrl}/delivery-driver/availability'),
    );
    if (body is! Map || body['available'] is! bool) {
      throw const FormatException(
        'Resposta inválida ao carregar disponibilidade.',
      );
    }
    return body['available'] as bool;
  }

  Future<void> setDeliveryDriverAvailability(bool available) async {
    await _mutate(
      'PATCH',
      Uri.parse('${ApiConfig.storeApiBaseUrl}/delivery-driver/availability'),
      {'available': available},
    );
  }

  Future<List<Map<String, dynamic>>> getManagedStoreCouriers(
    String storeId,
  ) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/couriers',
      ),
    );
    if (body is! List) {
      throw const FormatException(
        'Resposta inválida ao carregar entregadores.',
      );
    }
    return body
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> inviteStoreCourier(String storeId, String email) async {
    await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/couriers',
      ),
      {'email': email.trim()},
    );
  }

  Future<Map<String, dynamic>> dispatchStoreOrder(
    String storeId,
    String orderId,
  ) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/orders/'
        '${Uri.encodeComponent(orderId)}/dispatch',
      ),
      const {},
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao despachar o pedido.');
    }
    return Map<String, dynamic>.from(body);
  }

  Future<String> getStorePickupPin(String storeId, String orderId) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/orders/'
        '${Uri.encodeComponent(orderId)}/pickup-pin',
      ),
    );
    if (body is! Map || body['pickupPin'] is! String) {
      throw const FormatException(
        'Não foi possível carregar o PIN de retirada.',
      );
    }
    return body['pickupPin'] as String;
  }

  Future<void> settleStoreCourierFreight(
    String storeId,
    String orderId,
    String method,
  ) async {
    await _mutate(
      'PATCH',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/orders/'
        '${Uri.encodeComponent(orderId)}/courier-settlement',
      ),
      {'method': method},
    );
  }

  Future<List<Map<String, dynamic>>> getDeliveryDriverDeliveries() async {
    final body = await _get(
      Uri.parse('${ApiConfig.storeApiBaseUrl}/delivery-driver/deliveries'),
    );
    if (body is! List) {
      throw const FormatException('Resposta inválida ao carregar entregas.');
    }
    return body
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> answerDeliveryInvitation(String id, bool accept) async {
    await _mutate(
      'PATCH',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/delivery-driver/invitations/'
        '${Uri.encodeComponent(id)}',
      ),
      {'status': accept ? 'ACCEPTED' : 'DECLINED'},
    );
  }

  Future<void> updateDeliveryAssignment(
    String assignmentId,
    String action, {
    String? pin,
  }) async {
    await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/delivery-driver/deliveries/'
        '${Uri.encodeComponent(assignmentId)}/$action',
      ),
      {'pin': ?pin},
    );
  }

  Future<void> updateDeliveryDriverLocation(double lat, double lng) async {
    await _mutate(
      'POST',
      Uri.parse('${ApiConfig.storeApiBaseUrl}/delivery-driver/location'),
      {'lat': lat, 'lng': lng},
    );
  }

  Future<String> getCustomerDeliveryPin(String orderId) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/orders/'
        '${Uri.encodeComponent(orderId)}/delivery-pin',
      ),
    );
    if (body is! Map || body['deliveryPin'] is! String) {
      throw const FormatException(
        'Não foi possível carregar o PIN de entrega.',
      );
    }
    return body['deliveryPin'] as String;
  }

  Future<StoreMercadoPagoStatus> getManagedStoreMercadoPagoStatus(
    String storeId,
  ) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/mercadopago',
      ),
    );
    if (body is! Map) {
      throw const FormatException(
        'Resposta inválida ao carregar a conexão Mercado Pago.',
      );
    }
    return StoreMercadoPagoStatus.fromJson(Map<String, dynamic>.from(body));
  }

  Future<Uri> connectManagedStoreMercadoPago(String storeId) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/mercadopago/connect',
      ),
      const {},
    );
    if (body is! Map || body['authorizationUrl'] is! String) {
      throw const FormatException(
        'Resposta inválida ao iniciar a conexão Mercado Pago.',
      );
    }
    final uri = Uri.tryParse(body['authorizationUrl'] as String);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'auth.mercadopago.com.br') {
      throw const FormatException('URL de autorização Mercado Pago inválida.');
    }
    return uri;
  }

  Future<StoreMercadoPagoPointStatus> getManagedStoreMercadoPagoPointStatus(
    String storeId,
  ) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/mercadopago-point',
      ),
    );
    if (body is! Map) {
      throw const FormatException(
        'Resposta inválida ao carregar a conexão Mercado Pago Point.',
      );
    }
    return StoreMercadoPagoPointStatus.fromJson(
      Map<String, dynamic>.from(body),
    );
  }

  Future<Uri> connectManagedStoreMercadoPagoPoint(String storeId) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/mercadopago-point/connect',
      ),
      const {},
    );
    if (body is! Map || body['authorizationUrl'] is! String) {
      throw const FormatException(
        'Resposta inválida ao iniciar a conexão Mercado Pago Point.',
      );
    }
    final uri = Uri.tryParse(body['authorizationUrl'] as String);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'auth.mercadopago.com.br') {
      throw const FormatException(
        'URL de autorização Mercado Pago Point inválida.',
      );
    }
    return uri;
  }

  Future<StoreMercadoPagoPointDevices> getManagedStoreMercadoPagoPointDevices(
    String storeId,
  ) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/mercadopago-point/devices',
      ),
    );
    if (body is! Map || body['devices'] is! List) {
      throw const FormatException(
        'Resposta inválida ao carregar as maquininhas Point.',
      );
    }
    return StoreMercadoPagoPointDevices.fromJson(
      Map<String, dynamic>.from(body),
    );
  }

  Future<void> selectManagedStoreMercadoPagoPointDevice(
    String storeId,
    String deviceId,
  ) async {
    await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/mercadopago-point/device/selection',
      ),
      {'deviceId': deviceId},
    );
  }

  Future<Map<String, dynamic>> activateManagedStoreMercadoPagoPointDevice(
    String storeId,
    String deviceId,
  ) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/mercadopago-point/device/activation',
      ),
      {'deviceId': deviceId, 'consent': true},
    );
    if (body is! Map ||
        body['deviceId'] != deviceId ||
        body['operatingMode'] != 'PDV' ||
        body['restartMayBeRequired'] is! bool) {
      throw const FormatException(
        'Resposta inválida ao ativar o modo PDV da maquininha.',
      );
    }
    return Map<String, dynamic>.from(body);
  }

  Future<Map<String, dynamic>> createManagedStorePointCharge(
    String storeId, {
    required int amountCents,
    required String description,
    required String idempotencyKey,
  }) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/mercadopago-point/charges',
      ),
      {'amountCents': amountCents, 'description': description},
      {'Idempotency-Key': idempotencyKey},
    );
    if (body is! Map ||
        body['chargeId'] is! String ||
        body['paymentStatus'] is! String ||
        body['amountCents'] is! num) {
      throw const FormatException(
        'Resposta inválida ao enviar cobrança para a maquininha.',
      );
    }
    return Map<String, dynamic>.from(body);
  }

  Future<Map<String, dynamic>> getManagedStorePointCharge(
    String storeId,
    String chargeId,
  ) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/mercadopago-point/charges/'
        '${Uri.encodeComponent(chargeId)}',
      ),
    );
    if (body is! Map ||
        body['chargeId'] is! String ||
        body['paymentStatus'] is! String ||
        body['amountCents'] is! num) {
      throw const FormatException(
        'Resposta inválida ao consultar a cobrança da maquininha.',
      );
    }
    return Map<String, dynamic>.from(body);
  }

  Future<Map<String, dynamic>?> getManagedStorePendingPointCharge(
    String storeId,
  ) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/mercadopago-point/charges',
      ),
    );
    if (body is! Map || !body.containsKey('charge')) {
      throw const FormatException(
        'Resposta inválida ao carregar a cobrança pendente da maquininha.',
      );
    }
    final charge = body['charge'];
    if (charge == null) return null;
    if (charge is! Map ||
        charge['chargeId'] is! String ||
        charge['paymentStatus'] is! String ||
        charge['amountCents'] is! num) {
      throw const FormatException(
        'Resposta inválida ao carregar a cobrança pendente da maquininha.',
      );
    }
    return Map<String, dynamic>.from(charge);
  }

  Future<Map<String, dynamic>> requestDeliveryDriverPointPayment(
    String assignmentId,
  ) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/delivery-driver/deliveries/'
        '${Uri.encodeComponent(assignmentId)}/point-payment',
      ),
      const {},
    );
    if (body is! Map ||
        body['paymentStatus'] is! String ||
        body['amountCents'] is! num ||
        body['applicationFeeCents'] is! num) {
      throw const FormatException(
        'Resposta inválida ao consultar o pagamento na maquininha Point.',
      );
    }
    return Map<String, dynamic>.from(body);
  }

  Future<StoreData> updateManagedStore(
    String storeId,
    Map<String, Object?> changes,
  ) async {
    final body = await _mutate(
      'PATCH',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}',
      ),
      changes,
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao salvar a loja.');
    }
    return StoreData.fromJson(Map<String, dynamic>.from(body));
  }

  Future<StoreData> uploadManagedStoreLogo(
    String storeId, {
    required List<int> bytes,
    required String contentType,
  }) async {
    if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
      throw ArgumentError('A imagem deve ter entre 1 byte e 5 MB.');
    }
    if (!const {
      'image/jpeg',
      'image/png',
      'image/webp',
    }.contains(contentType)) {
      throw ArgumentError('Use uma imagem JPG, PNG ou WEBP.');
    }
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/logo-image',
    );
    try {
      final request = http.Request('PUT', uri)
        ..headers.addAll(_headers)
        ..headers['Content-Type'] = contentType
        ..bodyBytes = bytes;
      final response = await http.Response.fromStream(
        await _client.send(request),
      ).timeout(const Duration(seconds: 30));
      dynamic body;
      try {
        body = response.body.isEmpty ? null : jsonDecode(response.body);
      } on FormatException {
        throw const FormatException('Resposta inválida ao enviar a imagem.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogger.warn(
          'StoreService',
          'PUT ${uri.path} -> HTTP ${response.statusCode}',
        );
        final message = body is Map && body['error'] is String
            ? body['error'] as String
            : 'Não foi possível enviar a imagem (HTTP ${response.statusCode}).';
        throw StoreApiException(message, statusCode: response.statusCode);
      }
      if (body is! Map || body['logoImage'] is! String) {
        throw const FormatException('Resposta inválida ao enviar a imagem.');
      }
      return StoreData.fromJson(Map<String, dynamic>.from(body));
    } on StoreApiException {
      rethrow;
    } catch (error, stack) {
      AppLogger.error(
        'StoreService',
        'Falha ao enviar imagem da loja para ${uri.path}',
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  Future<StoreProduct> saveManagedProduct(
    String storeId, {
    String? productId,
    required Map<String, Object?> values,
  }) async {
    final encodedStoreId = Uri.encodeComponent(storeId);
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/$encodedStoreId/products'
      '${productId == null ? '' : '/${Uri.encodeComponent(productId)}'}',
    );
    final body = await _mutate(
      productId == null ? 'POST' : 'PATCH',
      uri,
      values,
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao salvar o produto.');
    }
    return StoreProduct.fromJson(Map<String, dynamic>.from(body));
  }

  Future<void> deleteManagedProduct(String storeId, String productId) async {
    await _mutate(
      'DELETE',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/products/'
        '${Uri.encodeComponent(productId)}',
      ),
    );
  }

  Future<void> saveManagedVariant(
    String storeId,
    String productId, {
    String? variantId,
    required Map<String, Object?> values,
  }) async {
    final path =
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/products/'
        '${Uri.encodeComponent(productId)}/variants'
        '${variantId == null ? '' : '/${Uri.encodeComponent(variantId)}'}';
    await _mutate(
      variantId == null ? 'POST' : 'PATCH',
      Uri.parse(path),
      values,
    );
  }

  Future<void> deleteManagedVariant(
    String storeId,
    String productId,
    String variantId,
  ) async {
    await _mutate(
      'DELETE',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/products/'
        '${Uri.encodeComponent(productId)}/variants/'
        '${Uri.encodeComponent(variantId)}',
      ),
    );
  }

  Future<void> updateManagedOrderStatus(
    String storeId,
    String orderId,
    String status,
  ) async {
    await _mutate(
      'PATCH',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/orders/'
        '${Uri.encodeComponent(orderId)}',
      ),
      {'status': status},
    );
  }

  Future<void> confirmManagedOrderPayment(
    String storeId,
    String orderId,
  ) async {
    await _mutate(
      'PATCH',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/orders/'
        '${Uri.encodeComponent(orderId)}/payment',
      ),
      const {},
    );
  }

  Future<StoreDeliveryQuote> createDeliveryQuote({
    required String slug,
    required String deliveryAddress,
  }) async {
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/stores/${Uri.encodeComponent(slug)}'
      '/delivery-quotes',
    );
    final body = await _mutate('POST', uri, {
      'deliveryAddress': deliveryAddress.trim(),
    });
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao calcular a entrega.');
    }
    return StoreDeliveryQuote.fromJson(Map<String, dynamic>.from(body));
  }

  Future<StoreDeliveryEstimate> estimateDelivery({
    required String slug,
    required double latitude,
    required double longitude,
  }) async {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      throw ArgumentError('Localização inválida para estimar a entrega.');
    }
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/stores/${Uri.encodeComponent(slug)}'
      '/delivery-quotes',
    );
    final body = await _mutate('POST', uri, {
      'preview': true,
      'deliveryLat': latitude,
      'deliveryLng': longitude,
    });
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao estimar a entrega.');
    }
    return StoreDeliveryEstimate.fromJson(Map<String, dynamic>.from(body));
  }

  Future<StoreDeliveryAddressPreference?>
  getClientStoreDeliveryAddress() async {
    final body = await _get(
      Uri.parse('${ApiConfig.storeApiBaseUrl}/client/store-delivery-address'),
    );
    if (body is! Map) {
      throw const FormatException(
        'Resposta inválida ao carregar o endereço salvo.',
      );
    }
    final values = Map<String, dynamic>.from(body);
    if (values['address'] == null) return null;
    return StoreDeliveryAddressPreference.fromJson(values);
  }

  Future<StoreDeliveryAddressPreference> saveClientStoreDeliveryAddress({
    required String address,
    required String residenceType,
    String? complement,
    double? latitude,
    double? longitude,
  }) async {
    final body = await _mutate(
      'PUT',
      Uri.parse('${ApiConfig.storeApiBaseUrl}/client/store-delivery-address'),
      {
        'address': address.trim(),
        'residenceType': residenceType,
        'complement': complement?.trim(),
        'latitude': latitude,
        'longitude': longitude,
      },
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao salvar o endereço.');
    }
    return StoreDeliveryAddressPreference.fromJson(
      Map<String, dynamic>.from(body),
    );
  }

  Future<StorePaymentOptions> getStorePaymentOptions(String storeSlug) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/stores/'
        '${Uri.encodeComponent(storeSlug)}/payment-options',
      ),
    );
    if (body is! Map) {
      throw const FormatException('Resposta de pagamentos da loja inválida.');
    }
    return StorePaymentOptions.fromJson(Map<String, dynamic>.from(body));
  }

  Future<bool> isStorePixAvailable(String storeSlug) async {
    final options = await getStorePaymentOptions(storeSlug);
    return options.pixAvailable;
  }

  Future<StoreOrderReceipt> createOrder({
    required String slug,
    required List<StoreOrderLineInput> items,
    required String deliveryMethod,
    required String idempotencyKey,
    String paymentMethod = 'CONTACT_STORE',
    String? deliveryQuoteId,
    String? deliveryAddress,
    String? notes,
  }) async {
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/stores/${Uri.encodeComponent(slug)}/orders',
    );
    try {
      final response = await _client
          .post(
            uri,
            headers: {
              ..._headers,
              'Content-Type': 'application/json',
              'Idempotency-Key': idempotencyKey,
            },
            body: jsonEncode({
              'items': items.map((item) => item.toJson()).toList(),
              'deliveryMethod': deliveryMethod,
              if (paymentMethod != 'CONTACT_STORE')
                'paymentMethod': paymentMethod,
              'deliveryQuoteId': ?deliveryQuoteId,
              'deliveryAddress': ?deliveryAddress,
              if (notes != null && notes.isNotEmpty) 'notes': notes,
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogger.warn(
          'StoreService',
          'POST ${uri.path} -> HTTP ${response.statusCode}',
        );
        throw StoreApiException(
          'Não foi possível registrar o pedido (HTTP ${response.statusCode}).',
          statusCode: response.statusCode,
        );
      }
      final body = jsonDecode(response.body);
      if (body is! Map) {
        throw const FormatException('Resposta inválida ao registrar o pedido.');
      }
      return StoreOrderReceipt.fromJson(Map<String, dynamic>.from(body));
    } on StoreApiException {
      rethrow;
    } catch (error, stack) {
      AppLogger.error(
        'StoreService',
        'Falha ao registrar pedido em ${uri.path}',
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  Future<StoreOrderReceipt> createPixPayment({
    required String slug,
    required String orderId,
  }) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/stores/${Uri.encodeComponent(slug)}'
        '/orders/${Uri.encodeComponent(orderId)}/payments/pix',
      ),
      const {},
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao iniciar o Pix.');
    }
    return StoreOrderReceipt.fromJson(Map<String, dynamic>.from(body));
  }

  Future<StoreOrderReceipt> getOrderPayment({
    required String slug,
    required String orderId,
  }) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/stores/${Uri.encodeComponent(slug)}'
        '/orders/${Uri.encodeComponent(orderId)}/payment',
      ),
    );
    if (body is! Map) {
      throw const FormatException(
        'Resposta inválida ao consultar o pagamento.',
      );
    }
    return StoreOrderReceipt.fromJson(Map<String, dynamic>.from(body));
  }

  Future<List<CustomerStoreOrder>> getCustomerStoreOrders() async {
    final body = await _get(
      Uri.parse('${ApiConfig.storeApiBaseUrl}/client/store-orders'),
    );
    if (body is! List) {
      throw const FormatException(
        'Resposta inválida ao carregar seus pedidos.',
      );
    }
    return body
        .whereType<Map>()
        .map(
          (item) =>
              CustomerStoreOrder.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
  }

  Future<void> createCustomerStoreOrderReview({
    required String orderId,
    required int rating,
    String? comment,
  }) async {
    if (rating < 1 || rating > 5) {
      throw ArgumentError.value(rating, 'rating', 'A nota deve ser de 1 a 5.');
    }
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/store-orders/'
        '${Uri.encodeComponent(orderId)}/review',
      ),
      {
        'rating': rating,
        if (comment?.trim().isNotEmpty == true) 'comment': comment!.trim(),
      },
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao avaliar a loja.');
    }
  }

  Future<void> createCustomerStoreProductReview({
    required String orderId,
    required String productId,
    required int rating,
    String? comment,
  }) async {
    if (rating < 1 || rating > 5) {
      throw ArgumentError.value(rating, 'rating', 'A nota deve ser de 1 a 5.');
    }
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/store-orders/'
        '${Uri.encodeComponent(orderId)}/products/'
        '${Uri.encodeComponent(productId)}/review',
      ),
      {
        'rating': rating,
        if (comment?.trim().isNotEmpty == true) 'comment': comment!.trim(),
      },
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao avaliar o produto.');
    }
  }

  Future<StoreOrderTracking> getCustomerStoreOrderTracking(
    String orderId,
  ) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/store-orders/'
        '${Uri.encodeComponent(orderId)}/tracking',
      ),
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao acompanhar o pedido.');
    }
    return StoreOrderTracking.fromJson(Map<String, dynamic>.from(body));
  }

  Future<String> cancelCustomerStoreOrder(String orderId) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/store-orders/'
        '${Uri.encodeComponent(orderId)}/cancel',
      ),
      const {},
    );
    if (body is! Map || body['status'] is! String) {
      throw const FormatException('Resposta inválida ao cancelar o pedido.');
    }
    return body['status'] as String;
  }

  Future<dynamic> _get(Uri uri) async {
    try {
      final response = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogger.warn(
          'StoreService',
          'GET ${uri.path} -> HTTP ${response.statusCode}',
        );
        throw StoreApiException(
          'Não foi possível carregar os dados da loja (HTTP ${response.statusCode}).',
          statusCode: response.statusCode,
        );
      }
      return jsonDecode(response.body);
    } on StoreApiException {
      rethrow;
    } catch (error, stack) {
      AppLogger.error(
        'StoreService',
        'Falha ao consultar ${uri.path}',
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> _getMapList(
    Uri uri,
    String description,
  ) async {
    final body = await _get(uri);
    if (body is! List) {
      throw FormatException('Resposta inválida ao carregar $description.');
    }
    return body
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<dynamic> _mutate(
    String method,
    Uri uri, [
    Map<String, Object?>? values,
    Map<String, String>? extraHeaders,
  ]) async {
    try {
      final request = http.Request(method, uri)
        ..headers.addAll(_headers)
        ..headers['Content-Type'] = 'application/json';
      if (extraHeaders != null) request.headers.addAll(extraHeaders);
      if (values != null) request.body = jsonEncode(values);
      final response = await http.Response.fromStream(
        await _client.send(request),
      ).timeout(const Duration(seconds: 12));
      dynamic body;
      try {
        body = response.body.isEmpty ? null : jsonDecode(response.body);
      } on FormatException {
        throw const FormatException('Resposta inválida do servidor da loja.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogger.warn(
          'StoreService',
          '$method ${uri.path} -> HTTP ${response.statusCode}',
        );
        final message = body is Map && body['error'] is String
            ? body['error'] as String
            : 'Não foi possível salvar as alterações (HTTP ${response.statusCode}).';
        throw StoreApiException(message, statusCode: response.statusCode);
      }
      return body;
    } on StoreApiException {
      rethrow;
    } catch (error, stack) {
      AppLogger.error(
        'StoreService',
        'Falha ao enviar $method para ${uri.path}',
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
