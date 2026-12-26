import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_config.dart';
import '../models/pharmacy_prescription_request.dart';
import '../models/promotion_artwork_design.dart';
import '../models/store.dart';
import '../models/store_link_request.dart';
import '../modules/media/media_upload_service.dart';
import '../utils/app_logger.dart';
import 'maps_service.dart' show TokenProvider;

bool _storeServiceBool(dynamic value) =>
    value == true || value == 1 || value == '1';

String? _storeServiceOptionalText(dynamic value) {
  if (value is! String || value.trim().isEmpty) return null;
  return value.trim();
}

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

class StoreDiningTableData {
  const StoreDiningTableData({
    required this.id,
    required this.label,
    required this.publicId,
    required this.active,
    required this.sessionOpen,
    this.sessionId,
    this.expiresAt,
  });

  final String id;
  final String label;
  final String publicId;
  final bool active;
  final bool sessionOpen;
  final String? sessionId;
  final DateTime? expiresAt;

  factory StoreDiningTableData.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final label = json['label'];
    final publicId = json['publicId'];
    if (id is! String ||
        id.isEmpty ||
        label is! String ||
        label.isEmpty ||
        publicId is! String ||
        publicId.isEmpty) {
      throw const FormatException('Uma mesa da loja está inválida.');
    }
    final sessionId = _storeServiceOptionalText(json['sessionId']);
    return StoreDiningTableData(
      id: id,
      label: label,
      publicId: publicId,
      active: _storeServiceBool(json['active']),
      sessionOpen: json['sessionOpen'] == true || sessionId != null,
      sessionId: sessionId,
      expiresAt: DateTime.tryParse(json['expiresAt'] as String? ?? ''),
    );
  }
}

class StoreDiningTableResolution {
  const StoreDiningTableResolution({
    required this.tableId,
    required this.label,
    required this.publicId,
    required this.storeId,
    required this.storeSlug,
    required this.storeName,
    required this.sessionId,
    required this.expiresAt,
  });

  final String tableId;
  final String label;
  final String publicId;
  final String storeId;
  final String storeSlug;
  final String storeName;
  final String sessionId;
  final DateTime expiresAt;

  factory StoreDiningTableResolution.fromJson(Map<String, dynamic> json) {
    final tableId = json['tableId'];
    final label = json['label'];
    final publicId = json['publicId'];
    final storeId = json['storeId'];
    final storeSlug = json['storeSlug'];
    final storeName = json['storeName'];
    final sessionId = json['sessionId'];
    final expiresAt = DateTime.tryParse(json['expiresAt'] as String? ?? '');
    if ([
          tableId,
          label,
          publicId,
          storeId,
          storeSlug,
          storeName,
          sessionId,
        ].any((value) => value is! String || value.isEmpty) ||
        expiresAt == null) {
      throw const FormatException('O QR da mesa retornou dados inválidos.');
    }
    return StoreDiningTableResolution(
      tableId: tableId as String,
      label: label as String,
      publicId: publicId as String,
      storeId: storeId as String,
      storeSlug: storeSlug as String,
      storeName: storeName as String,
      sessionId: sessionId as String,
      expiresAt: expiresAt,
    );
  }
}

class StoreWaiterStore {
  const StoreWaiterStore({
    required this.storeId,
    required this.slug,
    required this.name,
  });

  final String storeId;
  final String slug;
  final String name;

  factory StoreWaiterStore.fromJson(Map<String, dynamic> json) {
    final storeId = json['storeId'];
    final slug = json['slug'];
    final name = json['name'];
    if (storeId is! String ||
        storeId.isEmpty ||
        slug is! String ||
        slug.isEmpty ||
        name is! String ||
        name.isEmpty) {
      throw const FormatException(
        'Uma loja vinculada ao garçom está inválida.',
      );
    }
    return StoreWaiterStore(storeId: storeId, slug: slug, name: name);
  }
}

class StoreStaffMember {
  const StoreStaffMember({
    required this.userId,
    required this.name,
    required this.role,
    this.createdAt,
  });

  final String userId;
  final String name;
  final String role;
  final DateTime? createdAt;

  factory StoreStaffMember.fromJson(Map<String, dynamic> json) {
    final userId = json['userId'];
    final name = json['name'];
    final role = json['role'];
    if (userId is! String ||
        userId.isEmpty ||
        name is! String ||
        role is! String) {
      throw const FormatException('Um colaborador da loja está inválido.');
    }
    return StoreStaffMember(
      userId: userId,
      name: name,
      role: role,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
    );
  }
}

class StoreDiningSessionData {
  const StoreDiningSessionData({
    required this.id,
    required this.openedAt,
    required this.expiresAt,
  });

  final String id;
  final DateTime openedAt;
  final DateTime expiresAt;

  factory StoreDiningSessionData.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final openedAt = DateTime.tryParse(json['openedAt'] as String? ?? '');
    final expiresAt = DateTime.tryParse(json['expiresAt'] as String? ?? '');
    if (id is! String || id.isEmpty || openedAt == null || expiresAt == null) {
      throw const FormatException('A sessão da mesa está inválida.');
    }
    return StoreDiningSessionData(
      id: id,
      openedAt: openedAt,
      expiresAt: expiresAt,
    );
  }
}

class StoreStaffInviteData {
  const StoreStaffInviteData({
    required this.id,
    required this.code,
    required this.expiresAt,
  });

  final String id;
  final String code;
  final DateTime expiresAt;

  factory StoreStaffInviteData.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final code = json['code'];
    final expiresAt = DateTime.tryParse(json['expiresAt'] as String? ?? '');
    if (id is! String ||
        id.isEmpty ||
        code is! String ||
        code.isEmpty ||
        expiresAt == null) {
      throw const FormatException('O convite de garçom está inválido.');
    }
    return StoreStaffInviteData(id: id, code: code, expiresAt: expiresAt);
  }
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
    this.suggestedQuery,
  });

  final List<StoreProductSearchResult> products;
  final bool hasMore;
  final int nextOffset;
  final String? suggestedQuery;
}

class StoreFoodSocialFeedItem {
  const StoreFoodSocialFeedItem({
    required this.product,
    required this.store,
    required this.distanceKm,
    required this.likeCount,
    required this.commentCount,
    required this.likedByMe,
  });

  final StoreProduct product;
  final StoreData store;
  final double distanceKm;
  final int likeCount;
  final int commentCount;
  final bool likedByMe;

  factory StoreFoodSocialFeedItem.fromJson(Map<String, dynamic> json) {
    final product = json['product'];
    final store = json['store'];
    final distanceKm = json['distanceKm'];
    if (product is! Map || store is! Map || distanceKm is! num) {
      throw const FormatException('Uma publicação de prato está inválida.');
    }
    return StoreFoodSocialFeedItem(
      product: StoreProduct.fromJson(Map<String, dynamic>.from(product)),
      store: StoreData.fromJson(Map<String, dynamic>.from(store)),
      distanceKm: distanceKm.toDouble(),
      likeCount: (json['likeCount'] as num?)?.toInt() ?? 0,
      commentCount: (json['commentCount'] as num?)?.toInt() ?? 0,
      likedByMe: _storeServiceBool(json['likedByMe']),
    );
  }
}

class StoreFoodSocialFeedPage {
  const StoreFoodSocialFeedPage({
    required this.items,
    required this.hasMore,
    required this.nextOffset,
  });

  final List<StoreFoodSocialFeedItem> items;
  final bool hasMore;
  final int nextOffset;
}

class StoreFoodRecommendation {
  const StoreFoodRecommendation({
    required this.id,
    required this.name,
    required this.description,
    required this.priceCents,
    required this.category,
    required this.reason,
    this.imageUrl,
  });

  final String id;
  final String name;
  final String description;
  final int priceCents;
  final String category;
  final String reason;
  final String? imageUrl;

  factory StoreFoodRecommendation.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final priceCents = json['priceCents'];
    final reason = json['reason'];
    if (id is! String ||
        id.isEmpty ||
        name is! String ||
        name.isEmpty ||
        priceCents is! num ||
        !priceCents.isFinite ||
        priceCents < 0 ||
        reason is! String ||
        reason.isEmpty) {
      throw const FormatException('Sugestão de acompanhamento inválida.');
    }
    return StoreFoodRecommendation(
      id: id,
      name: name,
      description: json['description'] as String? ?? '',
      priceCents: priceCents.toInt(),
      category: json['category'] as String? ?? '',
      reason: reason,
      imageUrl: _storeServiceOptionalText(json['imageUrl']),
    );
  }
}

class StoreFoodComboRecommendations {
  const StoreFoodComboRecommendations({
    required this.beverages,
    required this.accompaniments,
  });

  final List<StoreFoodRecommendation> beverages;
  final List<StoreFoodRecommendation> accompaniments;

  factory StoreFoodComboRecommendations.fromJson(Map<String, dynamic> json) {
    List<StoreFoodRecommendation> parseItems(String key) {
      final items = json[key];
      if (items is! List) {
        throw const FormatException(
          'Resposta inválida de sugestões de comida.',
        );
      }
      return items
          .map((item) {
            if (item is! Map) {
              throw const FormatException(
                'Sugestão de acompanhamento inválida.',
              );
            }
            final product = item['product'];
            final reason = item['reason'];
            if (product is! Map || reason is! String) {
              throw const FormatException(
                'Sugestão de acompanhamento inválida.',
              );
            }
            return StoreFoodRecommendation.fromJson({
              ...Map<String, dynamic>.from(product),
              'reason': reason,
            });
          })
          .toList(growable: false);
    }

    return StoreFoodComboRecommendations(
      beverages: parseItems('beverages'),
      accompaniments: parseItems('accompaniments'),
    );
  }
}

class StoreFoodSocialComment {
  const StoreFoodSocialComment({
    required this.id,
    required this.productId,
    required this.comment,
    required this.createdAt,
    required this.likeCount,
    required this.likedByMe,
    this.authorName,
    this.authorAvatarUrl,
    this.parentId,
    this.attachmentMediaType,
    this.attachmentContentType,
    this.attachmentUrl,
    this.attachmentSizeBytes,
    this.attachmentDurationMs,
  });

  final String id;
  final String productId;
  final String? parentId;
  final String comment;
  final DateTime? createdAt;
  final String? authorName;
  final String? authorAvatarUrl;
  final int likeCount;
  final bool likedByMe;
  final String? attachmentMediaType;
  final String? attachmentContentType;
  final String? attachmentUrl;
  final int? attachmentSizeBytes;
  final int? attachmentDurationMs;

  factory StoreFoodSocialComment.fromJson(Map<String, dynamic> json) =>
      StoreFoodSocialComment(
        id: json['id'] as String? ?? '',
        productId: json['productId'] as String? ?? '',
        parentId: _storeServiceOptionalText(json['parentId']),
        comment: json['comment'] as String? ?? '',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
        authorName: _storeServiceOptionalText(json['authorName']),
        authorAvatarUrl: _storeServiceOptionalText(json['authorAvatarUrl']),
        likeCount: (json['likeCount'] as num?)?.toInt() ?? 0,
        likedByMe: _storeServiceBool(json['likedByMe']),
        attachmentMediaType: _storeServiceOptionalText(
          json['attachmentMediaType'],
        ),
        attachmentContentType: _storeServiceOptionalText(
          json['attachmentContentType'],
        ),
        attachmentUrl: _storeServiceOptionalText(json['attachmentUrl']),
        attachmentSizeBytes: (json['attachmentSizeBytes'] as num?)?.toInt(),
        attachmentDurationMs: (json['attachmentDurationMs'] as num?)?.toInt(),
      );

  StoreFoodSocialComment copyWith({int? likeCount, bool? likedByMe}) =>
      StoreFoodSocialComment(
        id: id,
        productId: productId,
        parentId: parentId,
        comment: comment,
        createdAt: createdAt,
        authorName: authorName,
        authorAvatarUrl: authorAvatarUrl,
        likeCount: likeCount ?? this.likeCount,
        likedByMe: likedByMe ?? this.likedByMe,
        attachmentMediaType: attachmentMediaType,
        attachmentContentType: attachmentContentType,
        attachmentUrl: attachmentUrl,
        attachmentSizeBytes: attachmentSizeBytes,
        attachmentDurationMs: attachmentDurationMs,
      );
}

typedef PharmacyProductSearchResult = StoreProductSearchResult;
typedef PharmacyProductSearchPage = StoreProductSearchPage;

class StoreServiceRequest {
  const StoreServiceRequest({
    required this.id,
    required this.requestType,
    required this.description,
    required this.serviceAddress,
    required this.status,
    required this.createdAt,
    this.businessCategoryId,
    this.businessCategoryName,
    this.storeId,
    this.storeName,
    this.assignedStoreId,
    this.assignedStoreName,
    this.serviceId,
    this.serviceName,
    this.serviceOfferingId,
    this.serviceOfferingTitle,
    this.quotedAmountCents,
    this.merchantNote,
    this.offerStatus,
    this.customerName,
    this.professionCode,
    this.professionTitle,
    this.serviceCity,
    this.serviceNeighborhood,
    this.offers = const [],
  });

  final String id;
  final String requestType;
  final String description;
  final String serviceAddress;
  final String status;
  final String createdAt;
  final String? businessCategoryId;
  final String? businessCategoryName;
  final String? storeId;
  final String? storeName;
  final String? assignedStoreId;
  final String? assignedStoreName;
  final String? serviceId;
  final String? serviceName;
  final String? serviceOfferingId;
  final String? serviceOfferingTitle;
  final int? quotedAmountCents;
  final String? merchantNote;
  final String? offerStatus;
  final String? customerName;
  final String? professionCode;
  final String? professionTitle;
  final String? serviceCity;
  final String? serviceNeighborhood;
  final List<StoreServiceRequestOffer> offers;

  factory StoreServiceRequest.fromJson(Map<String, dynamic> json) {
    String requiredText(String key) {
      final value = json[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Solicitação inválida: $key.');
      }
      return value;
    }

    String? optionalText(String key) {
      final value = json[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    final quotedAmount = json['quotedAmountCents'];
    if (quotedAmount != null && quotedAmount is! num) {
      throw const FormatException('Valor do orçamento inválido.');
    }
    final rawOffers = json['offers'];
    if (rawOffers != null && rawOffers is! List) {
      throw const FormatException('Propostas da solicitação inválidas.');
    }
    return StoreServiceRequest(
      id: requiredText('id'),
      requestType: requiredText('requestType'),
      description: requiredText('description'),
      serviceAddress: requiredText('serviceAddress'),
      status: requiredText('status'),
      createdAt: requiredText('createdAt'),
      businessCategoryId: optionalText('businessCategoryId'),
      businessCategoryName: optionalText('businessCategoryName'),
      storeId: optionalText('storeId'),
      storeName: optionalText('storeName'),
      assignedStoreId: optionalText('assignedStoreId'),
      assignedStoreName: optionalText('assignedStoreName'),
      serviceId: optionalText('serviceId'),
      serviceName: optionalText('serviceName'),
      serviceOfferingId: optionalText('serviceOfferingId'),
      serviceOfferingTitle: optionalText('serviceOfferingTitle'),
      quotedAmountCents: (quotedAmount as num?)?.toInt(),
      merchantNote: optionalText('merchantNote'),
      offerStatus: optionalText('offerStatus'),
      customerName: optionalText('customerName'),
      professionCode: optionalText('professionCode'),
      professionTitle: optionalText('professionTitle'),
      serviceCity: optionalText('serviceCity'),
      serviceNeighborhood: optionalText('serviceNeighborhood'),
      offers: (rawOffers as List? ?? const [])
          .whereType<Map>()
          .map(
            (item) => StoreServiceRequestOffer.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .toList(growable: false),
    );
  }
}

class StoreServiceRequestOffer {
  const StoreServiceRequestOffer({
    required this.storeId,
    required this.storeName,
    required this.status,
    this.quotedAmountCents,
    this.providerMessage,
  });

  final String storeId;
  final String storeName;
  final String status;
  final int? quotedAmountCents;
  final String? providerMessage;

  factory StoreServiceRequestOffer.fromJson(Map<String, dynamic> json) {
    final storeId = json['storeId'];
    final storeName = json['storeName'];
    final status = json['status'];
    final amount = json['quotedAmountCents'];
    final message = json['providerMessage'];
    if (storeId is! String ||
        storeName is! String ||
        status is! String ||
        (amount != null && amount is! num) ||
        (message != null && message is! String)) {
      throw const FormatException('Proposta de serviço inválida.');
    }
    return StoreServiceRequestOffer(
      storeId: storeId,
      storeName: storeName,
      status: status,
      quotedAmountCents: (amount as num?)?.toInt(),
      providerMessage: message as String?,
    );
  }
}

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

  Future<StoreFoodSocialFeedPage> getFoodSocialFeed({
    required double lat,
    required double lng,
    int limit = 20,
    int offset = 0,
    String? placeId,
  }) async {
    final uri = Uri.parse('${ApiConfig.storeApiBaseUrl}/client/food-feed')
        .replace(
          queryParameters: {
            'lat': '$lat',
            'lng': '$lng',
            'limit': '$limit',
            'offset': '$offset',
            'placeId': ?placeId,
          },
        );
    final body = await _get(uri);
    if (body is! Map ||
        body['items'] is! List ||
        body['hasMore'] is! bool ||
        body['nextOffset'] is! num) {
      throw const FormatException('Resposta inválida ao carregar o feed.');
    }
    return StoreFoodSocialFeedPage(
      items: (body['items'] as List)
          .whereType<Map>()
          .map(
            (item) => StoreFoodSocialFeedItem.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .toList(growable: false),
      hasMore: body['hasMore'] as bool,
      nextOffset: (body['nextOffset'] as num).toInt(),
    );
  }

  Future<StoreFoodComboRecommendations> getFoodComboRecommendations(
    String productId,
  ) async {
    if (productId.trim().isEmpty) {
      throw ArgumentError.value(
        productId,
        'productId',
        'Não pode estar vazio.',
      );
    }
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/stores/food-products/'
      '${Uri.encodeComponent(productId)}/combo-recommendations',
    );
    final body = await _get(uri);
    if (body is! Map) {
      throw const FormatException('Resposta inválida de sugestões de comida.');
    }
    return StoreFoodComboRecommendations.fromJson(
      Map<String, dynamic>.from(body),
    );
  }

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

    final uri = Uri.parse('${ApiConfig.storeApiBaseUrl}/stores/$endpoint')
        .replace(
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
      suggestedQuery: body['suggestedQuery'] is String
          ? (body['suggestedQuery'] as String).trim()
          : null,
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

  Future<void> setFoodProductLiked({
    required String productId,
    required bool liked,
  }) async {
    final body = await _mutate(
      liked ? 'PUT' : 'DELETE',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/food-products/'
        '${Uri.encodeComponent(productId)}/like',
      ),
      const {},
    );
    if (body is! Map || body['liked'] != liked) {
      throw const FormatException('Resposta inválida ao curtir o prato.');
    }
  }

  Future<List<StoreFoodSocialComment>> getFoodProductComments(
    String productId,
  ) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/food-products/'
        '${Uri.encodeComponent(productId)}/comments',
      ),
    );
    if (body is! Map || body['comments'] is! List) {
      throw const FormatException('Resposta inválida ao carregar comentários.');
    }
    return (body['comments'] as List)
        .whereType<Map>()
        .map(
          (comment) => StoreFoodSocialComment.fromJson(
            Map<String, dynamic>.from(comment),
          ),
        )
        .toList(growable: false);
  }

  Future<List<String>> getChatModerationTerms() async {
    final body = await _get(
      Uri.parse('${ApiConfig.storeApiBaseUrl}/chat/moderation/terms'),
    );
    if (body is! Map || body['terms'] is! List) {
      throw const FormatException(
        'Resposta inválida ao carregar a moderação de comentários.',
      );
    }
    return (body['terms'] as List)
        .whereType<String>()
        .map((term) => term.trim())
        .where((term) => term.isNotEmpty)
        .toSet()
        .toList(growable: false);
  }

  Future<StoreFoodSocialComment> createFoodProductComment({
    required String productId,
    required String comment,
    String? parentId,
    String? uploadSessionId,
  }) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/food-products/'
        '${Uri.encodeComponent(productId)}/comments',
      ),
      {
        'comment': comment,
        ...?parentId == null ? null : {'parentId': parentId},
        ...?uploadSessionId == null
            ? null
            : {'uploadSessionId': uploadSessionId},
      },
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao publicar comentário.');
    }
    return StoreFoodSocialComment.fromJson(Map<String, dynamic>.from(body));
  }

  Future<void> setFoodProductCommentLiked({
    required String commentId,
    required bool liked,
  }) async {
    final body = await _mutate(
      liked ? 'PUT' : 'DELETE',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/food-comments/'
        '${Uri.encodeComponent(commentId)}/like',
      ),
      const {},
    );
    if (body is! Map || body['liked'] != liked) {
      throw const FormatException('Resposta inválida ao apoiar comentário.');
    }
  }

  Future<String> uploadFoodCommentAttachment({
    required String productId,
    required String mediaType,
    required String contentType,
    required int sizeBytes,
    required Stream<List<int>> Function(int start, int end) openRead,
    void Function(int transferredBytes, int totalBytes)? onProgress,
  }) async {
    const imageContentTypes = {'image/jpeg', 'image/png', 'image/webp'};
    const videoContentTypes = {'video/mp4', 'video/quicktime'};
    const imageMaxBytes = 5 * 1024 * 1024;
    const videoMaxBytes = 50 * 1024 * 1024;
    final isVideo = mediaType == 'VIDEO';
    final allowedTypes = isVideo ? videoContentTypes : imageContentTypes;
    final maxBytes = isVideo ? videoMaxBytes : imageMaxBytes;
    if (!allowedTypes.contains(contentType) ||
        sizeBytes <= 0 ||
        sizeBytes > maxBytes) {
      throw const FormatException(
        'Use JPG, PNG ou WEBP até 5 MB, ou MP4/QuickTime até 50 MB e 60 segundos.',
      );
    }

    final productPath =
        '${ApiConfig.storeApiBaseUrl}/client/food-products/'
        '${Uri.encodeComponent(productId)}/comments';
    final sessionBody = await _mutate(
      'POST',
      Uri.parse('$productPath/uploads'),
      {
        'mediaType': mediaType,
        'contentType': contentType,
        'sizeBytes': sizeBytes,
      },
    );
    if (sessionBody is! Map ||
        sessionBody['sessionId'] is! String ||
        sessionBody['partSizeBytes'] is! num) {
      throw const FormatException('Resposta inválida ao iniciar o anexo.');
    }
    final sessionId = sessionBody['sessionId'] as String;
    final partSizeBytes = (sessionBody['partSizeBytes'] as num).toInt();
    final uploadPath = '$productPath/uploads/${Uri.encodeComponent(sessionId)}';
    final uploader = MediaUploadService(_client);
    try {
      for (
        var offset = 0, partNumber = 1;
        offset < sizeBytes;
        partNumber += 1
      ) {
        final chunkSize = (sizeBytes - offset).clamp(0, partSizeBytes).toInt();
        await uploader.putStream(
          url: Uri.parse('$uploadPath/parts/$partNumber'),
          sizeBytes: chunkSize,
          contentType: 'application/octet-stream',
          bytes: openRead(offset, offset + chunkSize),
          headers: _headers,
          onProgress: (sentBytes, _) =>
              onProgress?.call(offset + sentBytes, sizeBytes),
        );
        offset += chunkSize;
      }
      final completed = await _mutate(
        'POST',
        Uri.parse('$uploadPath/complete'),
        const {},
      );
      if (completed is! Map || completed['sessionId'] != sessionId) {
        throw const FormatException('Resposta inválida ao concluir o anexo.');
      }
      return sessionId;
    } on Object catch (error) {
      try {
        await _mutate('DELETE', Uri.parse(uploadPath));
      } on Object catch (cleanupError) {
        throw StoreApiException(
          'Falha ao enviar o anexo: $error. '
          'Também não foi possível cancelar o envio: $cleanupError',
        );
      }
      rethrow;
    }
  }

  Future<void> cancelFoodCommentAttachment({
    required String productId,
    required String uploadSessionId,
  }) async {
    await _mutate(
      'DELETE',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/food-products/'
        '${Uri.encodeComponent(productId)}/comments/uploads/'
        '${Uri.encodeComponent(uploadSessionId)}',
      ),
    );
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
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/categories/'
      '${Uri.encodeComponent(categoryId)}/image',
    );
    final body = await _uploadManagedImage(uri, bytes, contentType);
    final imageUrl = body['imageUrl'];
    if (imageUrl is! String) {
      throw const FormatException('Resposta inválida ao enviar a imagem.');
    }
    return imageUrl;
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

  Future<String> importManagedCategoryCommonsImage(
    String storeId,
    String categoryId, {
    required int pageId,
  }) async {
    if (pageId < 1) {
      throw ArgumentError.value(pageId, 'pageId', 'Deve ser positivo.');
    }
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/categories/'
        '${Uri.encodeComponent(categoryId)}/image',
      ),
      {'pageId': pageId},
    );
    if (body is! Map || body['imageUrl'] is! String) {
      throw const FormatException(
        'Resposta inválida ao salvar imagem do Wikimedia Commons.',
      );
    }
    return body['imageUrl'] as String;
  }

  Future<void> reorderManagedCategories(
    String storeId,
    List<String> categoryIds,
  ) async {
    if (categoryIds.isEmpty ||
        categoryIds.any((id) => id.isEmpty) ||
        categoryIds.toSet().length != categoryIds.length) {
      throw ArgumentError(
        'A lista de categorias precisa ser completa e única.',
      );
    }
    await _mutate(
      'PUT',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/categories/order',
      ),
      {'categoryIds': categoryIds},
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

  Future<StoreServiceRequest> createStoreServiceRequest({
    required String requestType,
    required String businessCategoryId,
    required String description,
    required String serviceAddress,
    required double latitude,
    required double longitude,
    required String serviceCity,
    String? serviceNeighborhood,
    String? professionCode,
    String? serviceOfferingId,
    String? storeId,
    String? serviceId,
  }) async {
    if (!const {'QUOTE', 'EMERGENCY'}.contains(requestType) ||
        businessCategoryId.trim().isEmpty ||
        description.trim().length < 10 ||
        serviceAddress.trim().length < 5 ||
        serviceCity.trim().length < 2 ||
        !latitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        !longitude.isFinite ||
        longitude < -180 ||
        longitude > 180 ||
        (requestType == 'QUOTE' &&
            (storeId?.trim().isNotEmpty != true) &&
            (professionCode?.trim().isNotEmpty != true)) ||
        (serviceOfferingId?.trim().isNotEmpty == true &&
            professionCode?.trim().isNotEmpty != true)) {
      throw ArgumentError('Confira os dados da solicitação.');
    }
    final body = await _mutate(
      'POST',
      Uri.parse('${ApiConfig.storeApiBaseUrl}/client/store-service-requests'),
      {
        'requestType': requestType,
        'businessCategoryId': businessCategoryId,
        'description': description.trim(),
        'serviceAddress': serviceAddress.trim(),
        'latitude': latitude,
        'longitude': longitude,
        'serviceCity': serviceCity.trim(),
        if (serviceNeighborhood?.trim().isNotEmpty == true)
          'serviceNeighborhood': serviceNeighborhood!.trim(),
        if (professionCode?.trim().isNotEmpty == true)
          'professionCode': professionCode!.trim(),
        if (serviceOfferingId?.trim().isNotEmpty == true)
          'serviceOfferingId': serviceOfferingId!.trim(),
        if (storeId?.trim().isNotEmpty == true) 'storeId': storeId!.trim(),
        if (serviceId?.trim().isNotEmpty == true)
          'serviceId': serviceId!.trim(),
      },
    );
    if (body is! Map ||
        body['id'] is! String ||
        body['status'] is! String ||
        body['requestType'] is! String ||
        body['createdAt'] is! String) {
      throw const FormatException('Resposta inválida ao criar solicitação.');
    }
    return StoreServiceRequest.fromJson({
      'id': body['id'],
      'requestType': body['requestType'],
      'description': description.trim(),
      'serviceAddress': serviceAddress.trim(),
      'status': body['status'],
      'createdAt': body['createdAt'],
      'businessCategoryId': businessCategoryId,
      'storeId': storeId,
      'serviceOfferingId': serviceOfferingId,
    });
  }

  Future<void> uploadStoreServiceRequestMedia({
    required String requestId,
    required String mediaType,
    required String contentType,
    required Uint8List bytes,
  }) async {
    if (bytes.isEmpty) throw const FormatException('Arquivo vazio.');
    final response = await _client.post(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/service-marketplace/requests/'
        '${Uri.encodeComponent(requestId)}/media',
      ),
      headers: {
        ..._headers,
        'Content-Type': contentType,
        'X-Media-Type': mediaType,
      },
      body: bytes,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StoreApiException(
        'Não foi possível enviar a mídia (${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
  }

  Future<PharmacyPrescriptionRequest> submitPharmacyPrescription({
    required String storeId,
    required String contentType,
    required Uint8List bytes,
  }) async {
    const allowedContentTypes = {
      'application/pdf',
      'image/jpeg',
      'image/png',
      'image/webp',
    };
    const maxBytes = 10 * 1024 * 1024;
    if (storeId.trim().isEmpty ||
        bytes.isEmpty ||
        bytes.length > maxBytes ||
        !allowedContentTypes.contains(contentType)) {
      throw ArgumentError('Escolha uma foto ou PDF de até 10 MB.');
    }

    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/service-marketplace/pharmacy-prescriptions',
    ).replace(queryParameters: {'storeId': storeId});
    final response = await _client
        .post(
          uri,
          headers: {..._headers, 'Content-Type': contentType},
          body: bytes,
        )
        .timeout(const Duration(seconds: 30));
    dynamic body;
    try {
      body = jsonDecode(response.body);
    } on FormatException {
      throw const FormatException('Resposta inválida ao enviar a receita.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = body is Map && body['error'] is String
          ? body['error'] as String
          : 'Não foi possível enviar a receita (HTTP ${response.statusCode}).';
      throw StoreApiException(message, statusCode: response.statusCode);
    }
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao enviar a receita.');
    }
    return PharmacyPrescriptionRequest.fromJson(
      Map<String, dynamic>.from(body),
    );
  }

  Future<List<PharmacyPrescriptionRequest>>
  getCustomerPharmacyPrescriptions() async => (await _getMapList(
    Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/service-marketplace/pharmacy-prescriptions',
    ),
    'receitas enviadas',
  )).map(PharmacyPrescriptionRequest.fromJson).toList(growable: false);

  Future<List<PharmacyPrescriptionRequest>> getManagedPharmacyPrescriptions(
    String storeId,
  ) async => (await _getMapList(
    Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/service-marketplace/provider/stores/'
      '${Uri.encodeComponent(storeId)}/pharmacy-prescriptions',
    ),
    'receitas para revisar',
  )).map(PharmacyPrescriptionRequest.fromJson).toList(growable: false);

  Future<Uint8List> getManagedPharmacyPrescriptionFile({
    required String storeId,
    required String requestId,
  }) async {
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/service-marketplace/provider/stores/'
      '${Uri.encodeComponent(storeId)}/pharmacy-prescriptions/'
      '${Uri.encodeComponent(requestId)}/file',
    );
    final response = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var message =
          'Não foi possível abrir o arquivo (HTTP ${response.statusCode}).';
      try {
        final body = jsonDecode(response.body);
        if (body is Map && body['error'] is String) {
          message = body['error'] as String;
        }
      } on FormatException {
        // Keep the HTTP status message when the response is not JSON.
      }
      throw StoreApiException(message, statusCode: response.statusCode);
    }
    return response.bodyBytes;
  }

  Future<void> reviewPharmacyPrescription({
    required String storeId,
    required String requestId,
    String? note,
  }) async {
    await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/service-marketplace/provider/stores/'
        '${Uri.encodeComponent(storeId)}/pharmacy-prescriptions/'
        '${Uri.encodeComponent(requestId)}/review',
      ),
      {'note': note?.trim() ?? ''},
    );
  }

  Future<List<StoreServiceRequest>> getCustomerStoreServiceRequests() async =>
      (await _getMapList(
        Uri.parse('${ApiConfig.storeApiBaseUrl}/client/store-service-requests'),
        'solicitações de serviço',
      )).map(StoreServiceRequest.fromJson).toList(growable: false);

  Future<void> cancelCustomerStoreServiceRequest(String requestId) async {
    await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/store-service-requests/'
        '${Uri.encodeComponent(requestId)}/cancel',
      ),
      const {},
    );
  }

  Future<void> selectCustomerStoreServiceOffer({
    required String requestId,
    required String storeId,
  }) async {
    await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/store-service-requests/'
        '${Uri.encodeComponent(requestId)}/offers/'
        '${Uri.encodeComponent(storeId)}/select',
      ),
      const {},
    );
  }

  Future<List<Map<String, dynamic>>> getStoreServiceRequestMessages({
    required String requestId,
    required String storeId,
    required bool provider,
  }) async {
    final path = provider
        ? '/provider/stores/${Uri.encodeComponent(storeId)}'
              '/service-requests/${Uri.encodeComponent(requestId)}/messages'
        : '/client/store-service-requests/${Uri.encodeComponent(requestId)}'
              '/offers/${Uri.encodeComponent(storeId)}/messages';
    return _getMapList(
      Uri.parse('${ApiConfig.storeApiBaseUrl}$path'),
      'mensagens da solicitação',
    );
  }

  Future<Map<String, dynamic>> sendStoreServiceRequestMessage({
    required String requestId,
    required String storeId,
    required String message,
    required bool provider,
  }) async {
    final text = message.trim();
    if (text.isEmpty || text.length > 2000) {
      throw ArgumentError('A mensagem deve ter até 2.000 caracteres.');
    }
    final path = provider
        ? '/provider/stores/${Uri.encodeComponent(storeId)}'
              '/service-requests/${Uri.encodeComponent(requestId)}/messages'
        : '/client/store-service-requests/${Uri.encodeComponent(requestId)}'
              '/offers/${Uri.encodeComponent(storeId)}/messages';
    final body = await _mutate(
      'POST',
      Uri.parse('${ApiConfig.storeApiBaseUrl}$path'),
      {'message': text},
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao enviar mensagem.');
    }
    return Map<String, dynamic>.from(body);
  }

  Future<List<StoreServiceRequest>> getManagedStoreServiceRequests(
    String storeId,
  ) async => (await _getMapList(
    Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/service-requests',
    ),
    'pedidos de serviço',
  )).map(StoreServiceRequest.fromJson).toList(growable: false);

  Future<void> respondToStoreServiceRequest({
    required String storeId,
    required String requestId,
    required String decision,
    int? quotedAmountCents,
    String? note,
  }) async {
    if (!const {'QUOTE', 'ACCEPT', 'DECLINE'}.contains(decision) ||
        (decision == 'QUOTE' &&
            (quotedAmountCents == null || quotedAmountCents < 0))) {
      throw ArgumentError('Confira a resposta à solicitação.');
    }
    await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/service-requests/'
        '${Uri.encodeComponent(requestId)}/respond',
      ),
      {
        'decision': decision,
        'quotedAmountCents': ?quotedAmountCents,
        if (note case final value? when value.trim().isNotEmpty)
          'note': value.trim(),
      },
    );
  }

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

  Future<List<Map<String, dynamic>>> getStoreOnboardingCatalog() async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/store-onboarding/catalog',
      ),
    );
    if (body is! Map || body['categories'] is! List) {
      throw const FormatException(
        'Resposta inválida ao carregar os tipos de negócio.',
      );
    }

    return (body['categories'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> searchServiceProfessions(
    String query, {
    required bool provider,
  }) async {
    final path = provider
        ? '/provider/store-onboarding/professions'
        : '/client/service-professions';
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}$path',
      ).replace(queryParameters: {'q': query.trim()}),
    );
    if (body is! Map || body['professions'] is! List) {
      throw const FormatException('Resposta inválida ao buscar profissões.');
    }
    return (body['professions'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> searchServiceOfferings(
    String query,
  ) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/service-offerings',
      ).replace(queryParameters: {'q': query.trim()}),
    );
    if (body is! Map || body['services'] is! List) {
      throw const FormatException('Resposta inválida ao buscar serviços.');
    }
    return (body['services'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> discoverNearbyProfessionals({
    required double latitude,
    required double longitude,
    String? professionCode,
    String? city,
    double radiusKm = 50,
  }) async {
    final query = <String, String>{
      'lat': latitude.toString(),
      'lng': longitude.toString(),
      'radiusKm': radiusKm.toString(),
    };
    if (professionCode != null && professionCode.trim().isNotEmpty) {
      query['professionCode'] = professionCode.trim();
    }
    if (city != null && city.trim().isNotEmpty) query['city'] = city.trim();
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/service-marketplace/professionals',
      ).replace(queryParameters: query),
    );
    if (body is! Map || body['professionals'] is! List) {
      throw const FormatException(
        'Resposta inválida ao carregar profissionais próximos.',
      );
    }
    return (body['professionals'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> suggestStoreOnboardingPlaces({
    required String query,
    required String sessionToken,
  }) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/store-onboarding/places',
      ).replace(
        queryParameters: {'q': query.trim(), 'sessionToken': sessionToken},
      ),
    );
    if (body is! Map || body['suggestions'] is! List) {
      throw const FormatException('Resposta inválida ao buscar endereços.');
    }
    return (body['suggestions'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> retrieveStoreOnboardingPlace({
    required String mapboxPlaceId,
    required String sessionToken,
  }) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/store-onboarding/places/'
        '${Uri.encodeComponent(mapboxPlaceId)}',
      ).replace(queryParameters: {'sessionToken': sessionToken}),
    );
    if (body is! Map || body['place'] is! Map || body['matches'] is! List) {
      throw const FormatException('Resposta inválida ao confirmar o endereço.');
    }
    return {
      'place': Map<String, dynamic>.from(body['place'] as Map),
      'matches': (body['matches'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false),
    };
  }

  Future<StoreLinkRequest> submitManagedStoreOnboarding({
    required String storeName,
    required String storeAddress,
    required String storePhone,
    required String mapboxPlaceId,
    required double latitude,
    required double longitude,
    required String businessCategoryId,
    required List<String> capabilities,
    required Map<String, Object?> businessProfile,
    required List<String> professionCodes,
    required String? sourcePlaceId,
    required String? placeCity,
    required String? placeState,
    required String? placeNeighborhood,
    required String? placePostcode,
    required String? placeCategory,
  }) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/store-onboarding/requests',
      ),
      {
        'storeName': storeName.trim(),
        'storeAddress': storeAddress.trim(),
        'storePhone': storePhone.trim(),
        'mapboxPlaceId': mapboxPlaceId,
        'latitude': latitude,
        'longitude': longitude,
        'businessCategoryId': businessCategoryId,
        'capabilities': capabilities,
        'businessProfile': businessProfile,
        'professionCodes': professionCodes,
        'sourcePlaceId': sourcePlaceId,
        'placeCity': placeCity,
        'placeState': placeState,
        'placeNeighborhood': placeNeighborhood,
        'placePostcode': placePostcode,
        'placeCategory': placeCategory,
      },
    );
    if (body is! Map) {
      throw const FormatException(
        'Resposta inválida ao enviar o cadastro do estabelecimento.',
      );
    }
    return StoreLinkRequest.fromJson(Map<String, dynamic>.from(body));
  }

  Future<StoreLinkRequest?> getManagedStoreLinkRequest() async {
    final body = await _get(
      Uri.parse('${ApiConfig.storeApiBaseUrl}/provider/store-link-requests'),
    );
    if (body is! Map) {
      throw const FormatException(
        'Resposta inválida ao carregar a solicitação de vínculo.',
      );
    }
    final request = body['request'];
    if (request == null) return null;
    if (request is! Map) {
      throw const FormatException(
        'Resposta inválida ao carregar a solicitação de vínculo.',
      );
    }
    return StoreLinkRequest.fromJson(Map<String, dynamic>.from(request));
  }

  Future<StoreLinkRequest> submitManagedStoreLinkRequest({
    required String storeName,
    required String storeAddress,
    required String storePhone,
  }) async {
    final name = storeName.trim();
    final address = storeAddress.trim();
    final phone = storePhone.trim();
    final phoneDigits = phone.replaceAll(RegExp(r'\D'), '');
    if (name.length < 2 ||
        name.length > 120 ||
        address.length < 5 ||
        address.length > 240 ||
        phoneDigits.length < 8 ||
        phoneDigits.length > 20) {
      throw ArgumentError('Informe nome, endereço e telefone válidos da loja.');
    }
    final body = await _mutate(
      'POST',
      Uri.parse('${ApiConfig.storeApiBaseUrl}/provider/store-link-requests'),
      {'storeName': name, 'storeAddress': address, 'storePhone': phone},
    );
    if (body is! Map) {
      throw const FormatException(
        'Resposta inválida ao enviar a solicitação de vínculo.',
      );
    }
    return StoreLinkRequest.fromJson(Map<String, dynamic>.from(body));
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

  Future<void> updateDeliveryDriverLocation(
    double lat,
    double lng, {
    Map<String, dynamic>? locationMetadata,
  }) async {
    await _mutate(
      'POST',
      Uri.parse('${ApiConfig.storeApiBaseUrl}/delivery-driver/location'),
      {'lat': lat, 'lng': lng, ...?locationMetadata},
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
        '${ApiConfig.storeApiBaseUrl}/payment-accounts/me/connect'
        '?context=merchant&storeId=${Uri.encodeComponent(storeId)}',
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
        '${ApiConfig.storeApiBaseUrl}/payment-accounts/me/terminals'
        '?context=merchant&storeId=${Uri.encodeComponent(storeId)}',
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
        '${ApiConfig.storeApiBaseUrl}/payment-accounts/me/terminals/select'
        '?context=merchant&storeId=${Uri.encodeComponent(storeId)}',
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
        '${ApiConfig.storeApiBaseUrl}/payment-accounts/me/terminals/activate'
        '?context=merchant&storeId=${Uri.encodeComponent(storeId)}',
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
    required String pointTender,
    required String idempotencyKey,
  }) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/mercadopago-point/charges',
      ),
      {
        'amountCents': amountCents,
        'description': description,
        'pointTender': pointTender,
      },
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
    String assignmentId, {
    required String pointTender,
  }) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/delivery-driver/deliveries/'
        '${Uri.encodeComponent(assignmentId)}/point-payment',
      ),
      {'pointTender': pointTender},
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
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/logo-image',
    );
    final body = await _uploadManagedImage(uri, bytes, contentType);
    if (body['logoImage'] is! String) {
      throw const FormatException('Resposta inválida ao enviar a imagem.');
    }
    return StoreData.fromJson(body);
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

  Future<String> uploadManagedProductImage(
    String storeId,
    String productId, {
    required List<int> bytes,
    required String contentType,
  }) async {
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/'
      '${Uri.encodeComponent(storeId)}/products/'
      '${Uri.encodeComponent(productId)}/image',
    );
    final body = await _uploadManagedImage(uri, bytes, contentType);
    final imageUrl = body['imageUrl'];
    if (imageUrl is! String) {
      throw const FormatException('Resposta inválida ao enviar a imagem.');
    }
    return imageUrl;
  }

  Future<StoreProductMedia> uploadManagedProductMedia(
    String storeId,
    String productId, {
    required String mediaType,
    required String contentType,
    required int sizeBytes,
    required Stream<List<int>> Function(int start, int end) openRead,
    void Function(int transferredBytes, int totalBytes)? onProgress,
  }) async {
    final productPath =
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/products/'
        '${Uri.encodeComponent(productId)}';
    final sessionBody = await _mutate(
      'POST',
      Uri.parse('$productPath/media/uploads'),
      {
        'mediaType': mediaType,
        'contentType': contentType,
        'sizeBytes': sizeBytes,
      },
    );
    if (sessionBody is! Map ||
        sessionBody['sessionId'] is! String ||
        sessionBody['partSizeBytes'] is! num) {
      throw const FormatException(
        'Resposta inválida ao iniciar o envio da mídia.',
      );
    }

    final sessionId = sessionBody['sessionId'] as String;
    final partSizeBytes = (sessionBody['partSizeBytes'] as num).toInt();
    final uploadPath =
        '$productPath/media/uploads/${Uri.encodeComponent(sessionId)}';
    final uploader = MediaUploadService(_client);
    try {
      for (
        var offset = 0, partNumber = 1;
        offset < sizeBytes;
        partNumber += 1
      ) {
        final chunkSize = (sizeBytes - offset).clamp(0, partSizeBytes).toInt();
        await uploader.putStream(
          url: Uri.parse('$uploadPath/parts/$partNumber'),
          sizeBytes: chunkSize,
          contentType: 'application/octet-stream',
          bytes: openRead(offset, offset + chunkSize),
          headers: _headers,
          onProgress: (sentBytes, _) =>
              onProgress?.call(offset + sentBytes, sizeBytes),
        );
        offset += chunkSize;
      }

      final completed = await _mutate(
        'POST',
        Uri.parse('$uploadPath/complete'),
        const {},
      );
      if (completed is! Map) {
        throw const FormatException(
          'Resposta inválida ao concluir o envio da mídia.',
        );
      }
      return StoreProductMedia.fromJson(Map<String, dynamic>.from(completed));
    } on Object catch (error) {
      try {
        await _mutate('DELETE', Uri.parse(uploadPath));
      } on Object catch (cleanupError) {
        throw StoreApiException(
          'Falha ao enviar a mídia: $error. '
          'Também não foi possível cancelar o envio: $cleanupError',
        );
      }
      rethrow;
    }
  }

  Future<void> saveManagedProductMediaOrder(
    String storeId,
    String productId, {
    required List<String> mediaIds,
  }) async {
    await _mutate(
      'PUT',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/products/'
        '${Uri.encodeComponent(productId)}/media',
      ),
      {'mediaIds': mediaIds},
    );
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

  Future<void> decideManagedOrderCancellation(
    String storeId,
    String orderId, {
    required bool approve,
  }) async {
    await _mutate(
      'PATCH',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/'
        '${Uri.encodeComponent(storeId)}/orders/'
        '${Uri.encodeComponent(orderId)}/cancellation',
      ),
      {'decision': approve ? 'APPROVE' : 'REJECT'},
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
    required double latitude,
    required double longitude,
  }) async {
    if (!latitude.isFinite ||
        latitude.abs() > 90 ||
        !longitude.isFinite ||
        longitude.abs() > 180) {
      throw ArgumentError('Localização inválida para calcular a entrega.');
    }
    final uri = Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/stores/${Uri.encodeComponent(slug)}'
      '/delivery-quotes',
    );
    final body = await _mutate('POST', uri, {
      'deliveryAddress': deliveryAddress.trim(),
      'deliveryLat': latitude,
      'deliveryLng': longitude,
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

  Future<StoreDiningTableResolution> resolveDiningTable(String publicId) async {
    if (publicId.trim().isEmpty) {
      throw ArgumentError('Identificador de mesa inválido.');
    }
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/dining-tables/${Uri.encodeComponent(publicId)}',
      ),
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida para o QR da mesa.');
    }
    return StoreDiningTableResolution.fromJson(Map<String, dynamic>.from(body));
  }

  Future<List<StoreDiningTableData>> getStoreDiningTables(
    String storeId,
  ) async => (await _getMapList(
    Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/${Uri.encodeComponent(storeId)}/dining-tables',
    ),
    'as mesas da loja',
  )).map(StoreDiningTableData.fromJson).toList(growable: false);

  Future<StoreDiningTableData> createStoreDiningTable({
    required String storeId,
    required String label,
  }) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/${Uri.encodeComponent(storeId)}/dining-tables',
      ),
      {'label': label},
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao criar mesa.');
    }
    return StoreDiningTableData.fromJson(Map<String, dynamic>.from(body));
  }

  Future<StoreDiningSessionData> openDiningSession({
    required String storeId,
    required String tableId,
    bool asWaiter = false,
  }) async {
    final prefix = asWaiter ? '/client/store-staff' : '/provider/stores';
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}$prefix/${Uri.encodeComponent(storeId)}/dining-tables/${Uri.encodeComponent(tableId)}/sessions',
      ),
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao abrir mesa.');
    }
    return StoreDiningSessionData.fromJson(Map<String, dynamic>.from(body));
  }

  Future<void> closeDiningSession({
    required String storeId,
    required String sessionId,
    bool asWaiter = false,
  }) async {
    final prefix = asWaiter ? '/client/store-staff' : '/provider/stores';
    await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}$prefix/${Uri.encodeComponent(storeId)}/dining-sessions/${Uri.encodeComponent(sessionId)}/close',
      ),
    );
  }

  Future<StoreStaffInviteData> createWaiterInvite(String storeId) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/${Uri.encodeComponent(storeId)}/staff-invitations',
      ),
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao gerar convite.');
    }
    return StoreStaffInviteData.fromJson(Map<String, dynamic>.from(body));
  }

  Future<List<StoreStaffMember>> getStoreStaff(
    String storeId,
  ) async => (await _getMapList(
    Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/provider/stores/${Uri.encodeComponent(storeId)}/staff',
    ),
    'os garçons da loja',
  )).map(StoreStaffMember.fromJson).toList(growable: false);

  Future<void> revokeStoreStaff({
    required String storeId,
    required String userId,
  }) async {
    await _mutate(
      'DELETE',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/provider/stores/${Uri.encodeComponent(storeId)}/staff/${Uri.encodeComponent(userId)}',
      ),
    );
  }

  Future<List<StoreWaiterStore>> getWaiterStores() async => (await _getMapList(
    Uri.parse('${ApiConfig.storeApiBaseUrl}/client/store-staff'),
    'as lojas vinculadas ao garçom',
  )).map(StoreWaiterStore.fromJson).toList(growable: false);

  Future<List<StoreDiningTableData>> getWaiterDiningTables(
    String storeId,
  ) async => (await _getMapList(
    Uri.parse(
      '${ApiConfig.storeApiBaseUrl}/client/store-staff/${Uri.encodeComponent(storeId)}/dining-tables',
    ),
    'as mesas para atendimento',
  )).map(StoreDiningTableData.fromJson).toList(growable: false);

  Future<void> acceptWaiterInvite(String code) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/client/store-staff-invitations/accept',
      ),
      {'code': code.trim()},
    );
    if (body is! Map || body['role'] != 'WAITER') {
      throw const FormatException('Resposta inválida ao aceitar convite.');
    }
  }

  Future<StoreOrderReceipt> createOrder({
    required String slug,
    required List<StoreOrderLineInput> items,
    required String deliveryMethod,
    required String idempotencyKey,
    String paymentMethod = 'CONTACT_STORE',
    String orderChannel = 'STORE',
    String? tablePublicId,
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
              if (orderChannel != 'STORE') 'orderChannel': orderChannel,
              'tablePublicId': ?tablePublicId,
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
        var message =
            'Não foi possível registrar o pedido (HTTP ${response.statusCode}).';
        try {
          final errorBody = jsonDecode(response.body);
          if (errorBody is Map && errorBody['error'] is String) {
            final serverMessage = (errorBody['error'] as String).trim();
            if (serverMessage.isNotEmpty) message = serverMessage;
          }
        } on FormatException {
          // Keep the HTTP status message when the server response is not JSON.
        }
        throw StoreApiException(message, statusCode: response.statusCode);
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
    String? guestAccessToken,
    String? guestEmail,
  }) async {
    final body = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/stores/${Uri.encodeComponent(slug)}'
        '/orders/${Uri.encodeComponent(orderId)}/payments/pix',
      ),
      {if (guestEmail != null) 'email': guestEmail.trim()},
      guestAccessToken == null
          ? null
          : {'X-Dining-Guest-Token': guestAccessToken},
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao iniciar o Pix.');
    }
    return StoreOrderReceipt.fromJson(Map<String, dynamic>.from(body));
  }

  Future<StoreOrderReceipt> getOrderPayment({
    required String slug,
    required String orderId,
    String? guestAccessToken,
  }) async {
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/stores/${Uri.encodeComponent(slug)}'
        '/orders/${Uri.encodeComponent(orderId)}/payment',
      ),
      guestAccessToken == null
          ? null
          : {'X-Dining-Guest-Token': guestAccessToken},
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

  Future<StoreOrderChatConversation> getStoreOrderChatMessages({
    required String orderId,
    required String channel,
  }) async {
    final normalizedChannel = _normalizeStoreOrderChatChannel(channel);
    final body = await _get(
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/store-orders/'
        '${Uri.encodeComponent(orderId)}/chat/$normalizedChannel/messages',
      ),
    );
    if (body is! Map) {
      throw const FormatException('Resposta inválida ao carregar a conversa.');
    }
    return StoreOrderChatConversation.fromJson(Map<String, dynamic>.from(body));
  }

  Future<StoreOrderChatMessage> sendStoreOrderChatMessage({
    required String orderId,
    required String channel,
    required String body,
  }) async {
    final normalizedChannel = _normalizeStoreOrderChatChannel(channel);
    final message = body.trim();
    if (message.isEmpty || message.length > 2000) {
      throw ArgumentError.value(
        body,
        'body',
        'A mensagem deve ter entre 1 e 2000 caracteres.',
      );
    }
    final responseBody = await _mutate(
      'POST',
      Uri.parse(
        '${ApiConfig.storeApiBaseUrl}/store-orders/'
        '${Uri.encodeComponent(orderId)}/chat/$normalizedChannel/messages',
      ),
      {'body': message},
    );
    if (responseBody is! Map) {
      throw const FormatException('Resposta inválida ao enviar a mensagem.');
    }
    return StoreOrderChatMessage.fromJson(
      Map<String, dynamic>.from(responseBody),
    );
  }

  String _normalizeStoreOrderChatChannel(String channel) {
    final normalized = channel.trim().toLowerCase();
    if (normalized != 'store' && normalized != 'courier') {
      throw ArgumentError.value(channel, 'channel', 'Canal de chat inválido.');
    }
    return normalized;
  }

  Future<StoreOrderCancellationResult> cancelCustomerStoreOrder(
    String orderId,
  ) async {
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
    return StoreOrderCancellationResult(
      status: body['status'] as String,
      storeApprovalRequired: body['cancellationApprovalRequired'] == true,
    );
  }

  Future<dynamic> _get(Uri uri, [Map<String, String>? extraHeaders]) async {
    try {
      final headers = {..._headers};
      if (extraHeaders != null) headers.addAll(extraHeaders);
      final response = await _client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogger.warn(
          'StoreService',
          'GET ${uri.path} -> HTTP ${response.statusCode}',
        );
        var message =
            'Não foi possível carregar os dados da loja (HTTP ${response.statusCode}).';
        try {
          final errorBody = jsonDecode(response.body);
          if (errorBody is Map && errorBody['error'] is String) {
            message = errorBody['error'] as String;
          }
        } on FormatException {
          // Keep the HTTP status message when the server response is not JSON.
        }
        throw StoreApiException(message, statusCode: response.statusCode);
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

  Future<Map<String, dynamic>> _uploadManagedImage(
    Uri uri,
    List<int> bytes,
    String contentType,
  ) async {
    const allowedContentTypes = {'image/jpeg', 'image/png', 'image/webp'};
    const maxBytes = 5 * 1024 * 1024;
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw ArgumentError('A imagem deve ter entre 1 byte e 5 MB.');
    }
    if (!allowedContentTypes.contains(contentType)) {
      throw ArgumentError('Use uma imagem JPG, PNG ou WEBP.');
    }

    try {
      final streamed = await MediaUploadService(_client).upload(
        url: uri,
        file: MediaUploadFile(
          contentType: contentType,
          sizeBytes: bytes.length,
          bytes: Stream.value(bytes),
        ),
        policy: const MediaUploadPolicy(
          allowedContentTypes: allowedContentTypes,
          maxBytes: maxBytes,
        ),
        headers: _headers,
      );
      final response = await http.Response.fromStream(streamed);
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
      if (body is! Map) {
        throw const FormatException('Resposta inválida ao enviar a imagem.');
      }
      return Map<String, dynamic>.from(body);
    } on StoreApiException {
      rethrow;
    } catch (error, stack) {
      AppLogger.error(
        'StoreService',
        'Falha ao enviar imagem para ${uri.path}',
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
