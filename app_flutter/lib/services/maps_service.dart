import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../utils/address_format.dart';
import '../utils/app_logger.dart';
import '../utils/geo_distance.dart';
import 'fare_calculator.dart';
import 'package:uuid/uuid.dart';

typedef TokenProvider = String? Function();

class ReverseGeocodedAddress {
  const ReverseGeocodedAddress({
    required this.address,
    this.street,
    this.number,
    this.city,
    this.state,
    this.postalCode,
  });

  final String address;
  final String? street;
  final String? number;
  final String? city;
  final String? state;
  final String? postalCode;

  factory ReverseGeocodedAddress.fromJson(Map<String, dynamic> json) {
    final components = json['components'];
    final addressComponents = components is Map<String, dynamic>
        ? components
        : const <String, dynamic>{};
    String? value(String key) {
      final candidate = addressComponents[key];
      return candidate is String && candidate.trim().isNotEmpty
          ? candidate.trim()
          : null;
    }

    return ReverseGeocodedAddress(
      address: json['address'] as String? ?? '',
      street: value('street'),
      number: value('number'),
      city: value('city'),
      state: value('state'),
      postalCode: value('postalCode'),
    );
  }
}

/// Erro de autenticação ao buscar motoristas próximos: o token expirou ou
/// foi revogado no servidor. Quem chama deve parar o polling e pedir login.
class NearbyDriversAuthError implements Exception {
  const NearbyDriversAuthError();
}

/// Tipo de resultado retornado pelo backend com classificação da IA.
enum PlacePredictionKind { address, place, product, service }

/// Grupo do lugar (Parte 1): define qual página abrir no clique.
///  food = restaurante, lanchonete, padaria e outros que vendem comida → Cardápio
///  pharmacy = farmácia → página Farmácia
///  fuel = posto → página Posto
///  hotel = hotel → página Hotel
///  generic = resto → página genérica
/// Mesmo layout por grupo, mudando só os dados do banco.
enum PlaceGroup { food, pharmacy, fuel, hotel, generic }

PlaceGroup placeGroupFromJson(
  dynamic value, {
  List<String> types = const [],
  String? category,
}) {
  switch (value) {
    case 'food':
      return PlaceGroup.food;
    case 'pharmacy':
      return PlaceGroup.pharmacy;
    case 'fuel':
      return PlaceGroup.fuel;
    case 'hotel':
      return PlaceGroup.hotel;
    case 'generic':
      break;
    default:
      break;
  }
  // Fallback local (backend antigo sem `group`): mesma regra do backend.
  final hay = [...types, ?category].join(' ').toLowerCase();
  if (hay.contains('pharmac') ||
      hay.contains('farmacia') ||
      hay.contains('farmácia') ||
      hay.contains('drogaria') ||
      hay.contains('remedio') ||
      hay.contains('medicamento')) {
    return PlaceGroup.pharmacy;
  }
  if (hay.contains('gas_station') ||
      hay.contains('fuel') ||
      hay.contains('posto') ||
      hay.contains('gasolina') ||
      hay.contains('combust')) {
    return PlaceGroup.fuel;
  }
  if (hay.contains('hotel') ||
      hay.contains('lodging') ||
      hay.contains('hostel') ||
      hay.contains('motel') ||
      hay.contains('pousada')) {
    return PlaceGroup.hotel;
  }
  final foodHay = hay
      .replaceAll(RegExp(r'[àáâãä]'), 'a')
      .replaceAll(RegExp(r'[èéêë]'), 'e')
      .replaceAll(RegExp(r'[ìíîï]'), 'i')
      .replaceAll(RegExp(r'[òóôõö]'), 'o')
      .replaceAll(RegExp(r'[ùúûü]'), 'u')
      .replaceAll('ç', 'c')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
  if (RegExp(
    r'\brestaurant\b|\bfood\b|\bcafe\b|\bcoffee\b|\bbakery\b|\bpizza\b|'
    r'\bburger\b|\bsandwich\b|\bsteak\b|\bdessert\b|\bdonut\b|\bbar\b|'
    r'\btea\s+house\b|\bsnack\s+bar\b|\bjuice\s+bar\b|\bmeal\b|'
    r'\bfast\s+food\b|\bice\s+cream\b|\bfood\s+court\b|\bbrunch\b|'
    r'\bbreakfast\b|\bsushi\b|\bseafood\b|'
    r'\bacai\b|\bespetinho\b|\blanchonete\b|\brestaurante\b|\bpadaria\b|'
    r'\bcafeteria\b|\bpizzaria\b|\bsorveteria\b|\bchurrascaria\b|'
    r'\bpastelaria\b|\bmarmitaria\b|\bfood\s+truck\b',
  ).hasMatch(foodHay)) {
    return PlaceGroup.food;
  }
  return PlaceGroup.generic;
}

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

  /// Grupo (Parte 1): food | pharmacy | fuel | hotel | generic — define a página.
  final PlaceGroup group;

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
    this.group = PlaceGroup.generic,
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
    final rawTypes = (json['types'] as List? ?? const [])
        .whereType<String>()
        .toList();
    return PlacePrediction(
      placeId: json['place_id'] as String,
      description: json['description'] as String,
      mainText:
          (json['structured_formatting'] as Map?)?['main_text'] as String?,
      secondaryText:
          (json['structured_formatting'] as Map?)?['secondary_text'] as String?,
      distanceMeters: (json['distance_meters'] as num?)?.round(),
      types: rawTypes,
      kind: kind,
      group: metaMap?['hasPreparedFoodMenu'] == true
          ? PlaceGroup.food
          : placeGroupFromJson(metaMap?['group'], types: rawTypes),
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
      addressForDisplay: description,
      placeName: kind == PlacePredictionKind.place ? mainText : null,
      businessType: kind == PlacePredictionKind.place ? category : null,
      city: extractAddressCity(description),
    );
  }

  String get category {
    if (types.any((type) => type.contains('restaurant') || type == 'food')) {
      return 'Restaurante';
    }
    if (types.any((type) => type.contains('pharmacy'))) return 'Farmácia';
    if (types.any((type) => type.contains('gas_station') || type == 'fuel')) {
      return 'Posto de combustível';
    }
    if (types.any(
      (type) =>
          type.contains('lodging') ||
          type.contains('hotel') ||
          type.contains('hostel'),
    )) {
      return 'Hotel';
    }
    if (types.any((type) => type.contains('gym') || type.contains('fitness'))) {
      return 'Academia';
    }
    if (types.any(
      (type) =>
          type.contains('hospital') ||
          type.contains('clinic') ||
          type.contains('doctor') ||
          type.contains('dentist'),
    )) {
      return 'Clínica médica';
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
    return formatDistanceMeters(meters.toDouble());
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

class PublicPlaceLinkData {
  const PublicPlaceLinkData({
    required this.slug,
    required this.placeId,
    required this.name,
    required this.address,
    required this.group,
    required this.types,
    this.category,
    this.lat,
    this.lng,
  });

  final String slug;
  final String placeId;
  final String name;
  final String address;
  final PlaceGroup group;
  final List<String> types;
  final String? category;
  final double? lat;
  final double? lng;

  factory PublicPlaceLinkData.fromJson(Map<String, dynamic> json) {
    final types = (json['types'] as List? ?? const [])
        .whereType<String>()
        .toList();
    final category = json['category'] as String?;
    return PublicPlaceLinkData(
      slug: json['slug'] as String? ?? '',
      placeId: json['placeId'] as String? ?? '',
      name: json['name'] as String? ?? '',
      address: json['address'] as String? ?? '',
      group: placeGroupFromJson(
        json['group'],
        types: types,
        category: category,
      ),
      types: types,
      category: category,
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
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
      'group': group.name,
      'kind': 'place',
      'category': category,
      'lat': lat,
      'lng': lng,
    },
  );
}

class PlaceLocation {
  final double lat;
  final double lng;
  final String? formattedAddress;
  final String? addressForDisplay;
  final String? placeName;
  final String? businessType;
  final String? city;

  const PlaceLocation({
    required this.lat,
    required this.lng,
    this.formattedAddress,
    this.addressForDisplay,
    this.placeName,
    this.businessType,
    this.city,
  });
}

/// Redes sociais e contatos vindos do catálogo local (scraper/enrich).
class PlaceSocialData {
  final String? instagram;
  final String? facebook;
  final String? whatsapp;
  final String? email;
  final String? orderUrl;

  const PlaceSocialData({
    this.instagram,
    this.facebook,
    this.whatsapp,
    this.email,
    this.orderUrl,
  });

  factory PlaceSocialData.fromJson(Map<String, dynamic> json) =>
      PlaceSocialData(
        instagram: json['instagram'] as String?,
        facebook: json['facebook'] as String?,
        whatsapp: json['whatsapp'] as String?,
        email: json['email'] as String?,
        orderUrl: json['orderUrl'] as String?,
      );

  bool get hasAny =>
      instagram != null ||
      facebook != null ||
      whatsapp != null ||
      email != null ||
      orderUrl != null;
}

/// Perfil completo do local (página/micro-site): mescla Google Places (nota,
/// fotos, horários) com o catálogo local (redes sociais, pedido online).
class PlaceProfileData {
  final String placeId;
  final String name;
  final String address;
  final double? lat;
  final double? lng;
  final double? rating;
  final int? userRatingsTotal;
  final String? category;
  final String? editorial;
  final String? phone;
  final String? website;
  final bool? openNow;
  final List<String> openingHours;
  final String? mapsUri;
  final String directionsUrl;
  final String? streetViewUrl;
  final String? profileImageUrl;
  final List<String> photos;
  final PlaceSocialData social;
  final String source;

  const PlaceProfileData({
    required this.placeId,
    required this.name,
    required this.address,
    required this.social,
    required this.source,
    this.lat,
    this.lng,
    this.rating,
    this.userRatingsTotal,
    this.category,
    this.editorial,
    this.phone,
    this.website,
    this.openNow,
    this.openingHours = const [],
    this.mapsUri,
    this.directionsUrl = '',
    this.streetViewUrl,
    this.profileImageUrl,
    this.photos = const [],
  });

  factory PlaceProfileData.fromJson(Map<String, dynamic> json) {
    final socialRaw = json['social'];
    return PlaceProfileData(
      placeId: json['placeId'] as String? ?? '',
      name: json['name'] as String? ?? '',
      address: json['address'] as String? ?? '',
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
      rating: (json['rating'] as num?)?.toDouble(),
      userRatingsTotal: (json['userRatingsTotal'] as num?)?.toInt(),
      category: json['category'] as String?,
      editorial: json['editorial'] as String?,
      phone: json['phone'] as String?,
      website: json['website'] as String?,
      openNow: json['openNow'] as bool?,
      openingHours: (json['openingHours'] as List? ?? const [])
          .whereType<String>()
          .toList(),
      mapsUri: json['mapsUri'] as String?,
      directionsUrl: json['directionsUrl'] as String? ?? '',
      streetViewUrl: json['streetViewUrl'] as String?,
      profileImageUrl: json['profileImageUrl'] as String?,
      photos: (json['photos'] as List? ?? const [])
          .whereType<Map>()
          .map((p) => p['uri'] as String?)
          .whereType<String>()
          .toList(),
      social: socialRaw is Map
          ? PlaceSocialData.fromJson(Map<String, dynamic>.from(socialRaw))
          : const PlaceSocialData(),
      source: json['source'] as String? ?? 'none',
    );
  }

  /// Capa: primeira foto do Google; fallback Street View quando não há fotos.
  String? get coverUrl {
    final profileImage = profileImageUrl?.trim();
    if (profileImage != null && profileImage.isNotEmpty) {
      if (Uri.tryParse(profileImage)?.hasScheme ?? false) return profileImage;
      final separator = profileImage.startsWith('/') ? '' : '/';
      final baseUrl = ApiConfig.baseUrl;
      return '$baseUrl$separator$profileImage';
    }
    return photos.isNotEmpty ? photos.first : streetViewUrl;
  }

  /// Nota formatada "4,5" (pt-BR) ou null.
  String? get ratingLabel {
    final r = rating;
    if (r == null) return null;
    return r.toStringAsFixed(1).replaceAll('.', ',');
  }

  String? get openStatusLabel {
    if (openNow == null) return null;
    return openNow! ? 'Aberto agora' : 'Fechado';
  }
}

/// Item do cardápio de um estabelecimento (place page / marketplace).
Map<String, String> _stringImageVariants(dynamic value) {
  if (value is! Map) return const {};
  final variants = <String, String>{};
  for (final entry in value.entries) {
    if (entry.key is String && entry.value is String) {
      variants[entry.key as String] = entry.value as String;
    }
  }
  return variants;
}

class PlaceMenuItemData {
  final String productKey;
  final String name;
  final String description;
  final String price;
  final int? priceCents;
  final String? priceOriginal;
  final List<PlaceMenuOptionGroupData> optionGroups;

  /// URL absoluta da imagem média registrada no catálogo D1.
  final String? imageUrl;
  final Map<String, String> imageVariants;

  const PlaceMenuItemData({
    this.productKey = '',
    required this.name,
    required this.price,
    this.priceCents,
    this.description = '',
    this.priceOriginal,
    this.optionGroups = const [],
    this.imageUrl,
    this.imageVariants = const {},
  });

  String? imageUrlForVariant(String variant) =>
      imageVariants[variant] ?? imageUrl;

  factory PlaceMenuItemData.fromJson(Map<String, dynamic> json) {
    final imageVariants = _stringImageVariants(json['imageVariants']);
    return PlaceMenuItemData(
      productKey: json['productKey'] as String? ?? '',
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      price: json['price'] as String? ?? '',
      priceCents: (json['priceCents'] as num?)?.toInt(),
      priceOriginal: json['priceOriginal'] as String?,
      imageUrl: json['imageUrl'] as String? ?? imageVariants['medium'],
      imageVariants: imageVariants,
      optionGroups: (json['optionGroups'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (group) => PlaceMenuOptionGroupData.fromJson(
              Map<String, dynamic>.from(group),
            ),
          )
          .toList(),
    );
  }
}

class PlaceMenuOptionGroupData {
  final String id;
  final String name;
  final bool required;
  final int maxSelections;
  final List<PlaceMenuOptionData> options;

  const PlaceMenuOptionGroupData({
    required this.id,
    required this.name,
    required this.required,
    required this.maxSelections,
    required this.options,
  });

  bool get isIngredientRemovalGroup {
    final normalizedName = name.trim().toLowerCase();
    return normalizedName == 'ingrediente' ||
        normalizedName == 'ingredientes' ||
        normalizedName.contains('retirar') ||
        normalizedName.contains('tirar') ||
        normalizedName.contains('remover') ||
        normalizedName.startsWith('sem ');
  }

  factory PlaceMenuOptionGroupData.fromJson(
    Map<String, dynamic> json,
  ) => PlaceMenuOptionGroupData(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    required: json['required'] as bool? ?? false,
    maxSelections: (json['maxSelections'] as num?)?.toInt() ?? 1,
    options: (json['options'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (option) =>
              PlaceMenuOptionData.fromJson(Map<String, dynamic>.from(option)),
        )
        .toList(),
  );
}

class PlaceMenuOptionData {
  final String id;
  final String name;
  final int priceCents;

  const PlaceMenuOptionData({
    required this.id,
    required this.name,
    required this.priceCents,
  });

  factory PlaceMenuOptionData.fromJson(Map<String, dynamic> json) =>
      PlaceMenuOptionData(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        priceCents: (json['priceCents'] as num?)?.toInt() ?? 0,
      );
}

/// Categoria do cardápio (ex.: "Bebidas") com seus itens.
class PlaceMenuCategoryData {
  final String name;
  final List<PlaceMenuItemData> items;

  const PlaceMenuCategoryData({required this.name, required this.items});

  factory PlaceMenuCategoryData.fromJson(Map<String, dynamic> json) =>
      PlaceMenuCategoryData(
        name: json['name'] as String? ?? '',
        items: (json['items'] as List? ?? const [])
            .whereType<Map>()
            .map(
              (i) => PlaceMenuItemData.fromJson(Map<String, dynamic>.from(i)),
            )
            .toList(),
      );
}

/// Cardápio completo do local. `placeKey == null` (ou `categories` vazio)
/// significa "este local não tem cardápio cadastrado".
class PlaceMenuData {
  final String? placeKey;
  final String? sourceLabel;
  final List<PlaceMenuCategoryData> categories;
  final int itemCount;

  const PlaceMenuData({
    this.placeKey,
    this.sourceLabel,
    this.categories = const [],
    this.itemCount = 0,
  });

  bool get isEmpty => categories.isEmpty;

  factory PlaceMenuData.fromJson(Map<String, dynamic> json) => PlaceMenuData(
    placeKey: json['placeKey'] as String?,
    sourceLabel: json['sourceLabel'] as String?,
    categories: (json['categories'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (c) => PlaceMenuCategoryData.fromJson(Map<String, dynamic>.from(c)),
        )
        .toList(),
    itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
  );
}

/// Ponto geográfico simples (latitude/longitude).
class MapPoint {
  final double lat;
  final double lng;

  const MapPoint(this.lat, this.lng);
}

class MapRouteResult {
  const MapRouteResult({
    required this.points,
    this.distanceMeters,
    this.durationSeconds,
  });

  final List<MapPoint> points;
  final double? distanceMeters;
  final double? durationSeconds;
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
    return formatDistanceMeters(distanceM.toDouble());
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

enum MapRouteProfile { driving, walking }

/// Serviço de mapas do Killpy.
///
/// Endereços usam Mapbox Search Box; buscas de estabelecimentos priorizam o
/// catálogo local e podem usar Google Places, com OpenStreetMap como fallback.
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
  String? _lastSearchError;
  String? get lastSearchError => _lastSearchError;
  bool _lastHasMorePlaces = false;
  bool get lastHasMorePlaces => _lastHasMorePlaces;
  int _lastPlaceOffset = 0;
  int get lastPlaceOffset => _lastPlaceOffset;
  int _lastPlaceCount = 0;
  int get lastPlaceCount => _lastPlaceCount;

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

  // A busca de endereços passa pelo backend Mapbox; a chave não sai do app.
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

  /// Autocomplete via backend: TomTom como único provedor externo e catálogo
  /// local para estabelecimentos.
  Future<List<PlacePrediction>> searchPlaces(
    String input, {
    String? language,
    String? region,
    double? biasLat,
    double? biasLng,
    double radiusMeters = defaultSearchRadiusMeters,
    int placeOffset = 0,
    bool addressOnly = false,
  }) async {
    if (input.trim().length < 3) {
      _lastHasMorePlaces = false;
      _lastPlaceOffset = 0;
      _lastPlaceCount = 0;
      return [];
    }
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
      placeOffset: placeOffset,
      addressOnly: addressOnly,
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

  Future<PublicPlaceLinkData> createPublicPlaceLink(
    PlacePrediction prediction,
  ) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) {
      throw StateError('Faça login para criar o link público da loja.');
    }
    final location = prediction.location;
    final response = await _client
        .post(
          Uri.parse('${ApiConfig.baseUrl}/geo/places/public-links'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'placeId': prediction.placeId,
            'name': prediction.mainText ?? prediction.description,
            'address': prediction.description,
            'group': prediction.group.name,
            'category': prediction.category,
            'types': prediction.types,
            'lat': location?.lat,
            'lng': location?.lng,
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw StateError(
        'Não foi possível criar o link público (HTTP ${response.statusCode}).',
      );
    }
    return PublicPlaceLinkData.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  Future<PublicPlaceLinkData?> getPublicPlaceLink(String slug) async {
    final response = await _client
        .get(
          Uri.parse(
            '${ApiConfig.baseUrl}/geo/places/public-links/${Uri.encodeComponent(slug)}',
          ),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw StateError(
        'Não foi possível carregar o estabelecimento (HTTP ${response.statusCode}).',
      );
    }
    return PublicPlaceLinkData.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  /// Perfil completo do local para a "página do lugar" (nota, fotos, redes,
  /// horários, direção). Combina Google Places + catálogo local no backend.
  Future<PlaceProfileData?> getPlaceProfile({
    required String placeId,
    String? name,
    String? address,
    double? lat,
    double? lng,
    String? publicSlug,
  }) async {
    final token = tokenProvider?.call();
    if (publicSlug == null && (token == null || token.isEmpty)) return null;
    final params = <String, String>{
      if (publicSlug == null) ...{
        'placeId': placeId,
        if (name != null && name.isNotEmpty) 'name': name,
        if (address != null && address.isNotEmpty) 'address': address,
        if (lat != null) 'lat': '$lat',
        if (lng != null) 'lng': '$lng',
      },
    };
    final uri = Uri.parse(
      publicSlug == null
          ? '${ApiConfig.edgeApiBaseUrl}/geo/places/profile'
          : '${ApiConfig.baseUrl}/geo/places/public-links/${Uri.encodeComponent(publicSlug)}/profile',
    ).replace(queryParameters: params);
    try {
      final response = await _client
          .get(uri, headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        AppLogger.warn('PlaceProfile', 'HTTP ${response.statusCode}');
        return null;
      }
      return PlaceProfileData.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } catch (err) {
      AppLogger.warn('PlaceProfile', 'Erro ao buscar perfil: $err');
      return null;
    }
  }

  /// Cardápio do local para a "lojinha" da place page (categorias + itens com
  /// preço/descrição/foto). Local sem cardápio → categories vazio; falha de
  /// rede → null. As fotos são caminhos relativos à mesma base da API.
  Future<PlaceMenuData?> getPlaceMenu({
    required String placeId,
    String? name,
    double? lat,
    double? lng,
    String? publicSlug,
  }) async {
    final token = tokenProvider?.call();
    if (publicSlug == null && (token == null || token.isEmpty)) return null;
    final params = <String, String>{
      if (publicSlug == null) ...{
        'placeId': placeId,
        if (name != null && name.isNotEmpty) 'name': name,
        if (lat != null) 'lat': '$lat',
        if (lng != null) 'lng': '$lng',
      },
    };
    final uri = Uri.parse(
      publicSlug == null
          ? '${ApiConfig.edgeApiBaseUrl}/geo/places/menu'
          : '${ApiConfig.baseUrl}/geo/places/public-links/${Uri.encodeComponent(publicSlug)}/menu',
    ).replace(queryParameters: params);
    try {
      final response = await _client
          .get(uri, headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        AppLogger.warn('PlaceMenu', 'HTTP ${response.statusCode}');
        throw StateError('HTTP ${response.statusCode}');
      }
      return PlaceMenuData.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } catch (err) {
      AppLogger.warn('PlaceMenu', 'Erro ao buscar cardápio: $err');
      rethrow;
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
    int placeOffset = 0,
    bool addressOnly = false,
  }) async {
    _lastHasMorePlaces = false;
    _lastPlaceOffset = placeOffset;
    _lastPlaceCount = 0;
    _lastSearchError = null;
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) {
      _lastPlaceOffset = 0;
      _lastSearchError = 'Entre na sua conta para buscar endereços.';
      return [];
    }
    // Garante que bias e radius são sempre enviados — sem isso o backend
    // retorna resultados de qualquer lugar do Brasil.
    final lat = biasLat ?? _imperiatrizLat;
    final lng = biasLng ?? _imperiatrizLng;

    // Suggestions belong to one session and are never persisted.
    final session = _sessionForSearch();
    final sw = Stopwatch()..start();

    try {
      final response = await _client.get(
        Uri.parse(
          '${ApiConfig.autocompleteBaseUrl}/geo/places/autocomplete',
        ).replace(
          queryParameters: {
            'input': input,
            'sessionToken': session,
            'language': language ?? 'pt-BR',
            'region': region ?? 'br',
            'lat': '$lat',
            'lng': '$lng',
            'radius': '${radiusMeters.round()}',
            'placeOffset': '$placeOffset',
            if (addressOnly) 'kind': 'address',
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      sw.stop();
      if (response.statusCode != 200) {
        _lastSearchError = switch (response.statusCode) {
          401 => 'Sua sessão expirou. Entre novamente para buscar endereços.',
          403 => 'Você não tem autorização para fazer esta busca.',
          502 || 503 || 504 =>
            'A busca de endereços está temporariamente indisponível. Tente novamente.',
          _ =>
            'Não foi possível buscar endereços (HTTP ${response.statusCode}).',
        };
        AppLogger.warn(
          'SMART_SEARCH',
          'HTTP ${response.statusCode} para query "$input" (${sw.elapsedMilliseconds}ms)',
        );
        return [];
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final rawPagination = data['pagination'];
      final pagination = rawPagination is Map
          ? Map<String, dynamic>.from(rawPagination)
          : null;
      _lastHasMorePlaces = pagination?['hasMorePlaces'] as bool? ?? false;
      _lastPlaceOffset = (pagination?['placeOffset'] as num?)?.toInt() ?? 0;
      final provider = data['provider'] as String? ?? 'desconhecido';
      final isCatalog = provider == 'catalog';
      final providerLabel = isCatalog
          ? '💚 BANCO LOCAL (Custo Zero)'
          : provider.startsWith('catalog+')
          ? '💚 BANCO LOCAL + BUSCA ONLINE'
          : provider == 'google'
          ? '🌐 GOOGLE PLACES API'
          : provider == 'osm'
          ? '🗺️ OPENSTREETMAP'
          : provider == 'tomtom'
          ? '🗺️ TOMTOM'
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
      final allPredictions = predictionsJson
          .map((item) => PlacePrediction.fromJson(item as Map<String, dynamic>))
          .toList();
      _lastPlaceCount = allPredictions
          .where((prediction) => prediction.kind == PlacePredictionKind.place)
          .length;
      final predictions = pagination == null
          ? allPredictions.take(10).toList()
          : allPredictions;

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
      _lastSearchError =
          'Não foi possível conectar à busca de endereços. Verifique sua internet e tente novamente.';
      _lastNlp = null;
      _lastHasMorePlaces = false;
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
      final response = await _client
          .get(
            Uri.parse(
              '${ApiConfig.autocompleteBaseUrl}/geo/places/details',
            ).replace(
              queryParameters: {
                'placeId': placeId,
                if (sessionToken != null && sessionToken.isNotEmpty)
                  'sessionToken': sessionToken,
              },
            ),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        AppLogger.warn(
          'MapsService',
          'Place details HTTP ${response.statusCode}',
        );
        return null;
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return PlaceLocation(
        lat: (data['lat'] as num).toDouble(),
        lng: (data['lng'] as num).toDouble(),
        formattedAddress: data['address'] as String?,
      );
    } catch (error, stack) {
      AppLogger.warn(
        'MapsService',
        'Place details falhou.',
        error: error,
        stack: stack,
      );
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
    return (await reverseGeocodeDetails(lat, lng))?.address;
  }

  Future<ReverseGeocodedAddress?> reverseGeocodeDetails(
    double lat,
    double lng,
  ) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return null;
    try {
      final response = await _client.get(
        Uri.parse(
          '${ApiConfig.baseUrl}/geo/reverse',
        ).replace(queryParameters: {'lat': '$lat', 'lng': '$lng'}),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) {
        AppLogger.warn(
          'MapsService',
          'Reverse geocoding HTTP ${response.statusCode}',
        );
        return null;
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final result = ReverseGeocodedAddress.fromJson(data);
      return result.address.isEmpty ? null : result;
    } catch (error) {
      AppLogger.warn('MapsService', 'Reverse geocoding falhou: $error');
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
    MapRouteProfile profile = MapRouteProfile.driving,
  }) async {
    final route = await getRouteDetails(
      originLat: originLat,
      originLng: originLng,
      destLat: destLat,
      destLng: destLng,
      profile: profile,
    );
    return route?.points ?? const [];
  }

  Future<MapRouteResult?> getRouteDetails({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
    MapRouteProfile profile = MapRouteProfile.driving,
  }) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return null;
    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/directions').replace(
          queryParameters: {
            'originLat': '$originLat',
            'originLng': '$originLng',
            'destLat': '$destLat',
            'destLng': '$destLng',
            if (profile != MapRouteProfile.driving) 'profile': profile.name,
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) {
        AppLogger.warn(
          'MapsService',
          'Directions HTTP ${response.statusCode}: ${response.body}',
        );
        return null;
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
        return null;
      }

      final distanceMeters = _readPositiveRouteMetric(data['distanceM']);
      final durationSeconds = _readPositiveRouteMetric(data['durationS']);
      if (data.containsKey('distanceM') && distanceMeters == null ||
          data.containsKey('durationS') && durationSeconds == null) {
        AppLogger.warn(
          'MapsService',
          'Directions response has invalid metrics',
        );
      }

      return MapRouteResult(
        points: points,
        distanceMeters: distanceMeters,
        durationSeconds: durationSeconds,
      );
    } catch (error, stackTrace) {
      AppLogger.warn(
        'MapsService',
        'Directions request failed',
        error: error,
        stack: stackTrace,
      );
      return null;
    }
  }

  double? _readPositiveRouteMetric(dynamic value) {
    if (value is! num || !value.isFinite || value <= 0) return null;
    return value.toDouble();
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
