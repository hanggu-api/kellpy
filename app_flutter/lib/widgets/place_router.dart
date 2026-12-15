import 'package:flutter/material.dart';

import '../models/store.dart';
import '../screens/client/client_food_social_feed_screen.dart';
import '../services/maps_service.dart';
import '../services/store_service.dart';
import '../utils/food_store_policy.dart';
import 'backend_storefront_page.dart';

bool isFoodStoreType(String type) => isFoodMenuType(type);

StoreData storeDataFromPlacePrediction(PlacePrediction prediction) {
  final name = (prediction.mainText ?? prediction.description).trim();
  final address = prediction.description.trim();
  final lat = (prediction.meta?['lat'] as num?)?.toDouble();
  final lng = (prediction.meta?['lng'] as num?)?.toDouble();
  final baseSlug = name
      .toLowerCase()
      .replaceAll(RegExp(r'[àáâãäå]'), 'a')
      .replaceAll(RegExp(r'[èéêë]'), 'e')
      .replaceAll(RegExp(r'[ìíîï]'), 'i')
      .replaceAll(RegExp(r'[òóôõö]'), 'o')
      .replaceAll(RegExp(r'[ùúûü]'), 'u')
      .replaceAll(RegExp(r'[ç]'), 'c')
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final storeType = prediction.meta?['storeType'] as String?;
  final businessCategoryId = prediction.meta?['businessCategoryId'] as String?;
  final hasPreparedFoodMenu = prediction.meta?['hasPreparedFoodMenu'] == true;
  final type = storeType?.trim().isNotEmpty == true
      ? storeType!.trim()
      : switch (prediction.group) {
          PlaceGroup.food => 'restaurant',
          PlaceGroup.pharmacy => 'pharmacy',
          PlaceGroup.fuel => 'fuel',
          PlaceGroup.hotel => 'hotel',
          PlaceGroup.generic => 'generic',
        };
  final storeId = prediction.meta?['storeId'] as String?;
  final storeSlug = prediction.meta?['storeSlug'] as String?;
  return StoreData(
    id: storeId?.trim().isNotEmpty == true
        ? storeId!.trim()
        : 'place:${prediction.placeId}',
    slug: storeSlug?.trim().isNotEmpty == true
        ? storeSlug!.trim()
        : baseSlug.isEmpty
        ? 'estabelecimento'
        : baseSlug,
    name: name.isEmpty ? 'Estabelecimento' : name,
    type: type,
    categoryName: (prediction.meta?['category'] as String?) ?? type,
    businessCategoryId: businessCategoryId,
    businessCategoryName: prediction.meta?['businessCategoryName'] as String?,
    hasPreparedFoodMenu: hasPreparedFoodMenu,
    description: address,
    location: StoreLocation(lat: lat, lng: lng, address: address),
    openingHours: const [],
  );
}

/// Direciona restaurantes ao feed social e preserva as vitrines dos demais.
///
///  food = restaurante, lanchonete, padaria e outros que vendem comida → feed social
///  pharmacy = farmácia → página Farmácia
///  fuel = posto de combustível → página Posto
///  hotel = hotel → página Hotel
///  generic = demais lojas e serviços → vitrine
Route<void> placeGroupRoute({
  required PlacePrediction prediction,
  TokenProvider? tokenProvider,
  StoreService? storeService,
  String? initialProductId,
  void Function(PlacePrediction place, double lat, double lng)? onRideHere,
}) {
  return MaterialPageRoute(
    settings: RouteSettings(name: '/places/${prediction.group.name}'),
    builder: (_) {
      final store = storeDataFromPlacePrediction(prediction);
      if (prediction.group == PlaceGroup.food || isFoodMenuStore(store)) {
        return ClientFoodSocialFeedScreen(
          restaurantPlaceId: store.placeId ?? store.id,
          restaurantName: store.name,
          restaurantStore: store,
          initialProductId: initialProductId,
          storeService: storeService,
        );
      }
      return BackendStorefrontPage(
        slug: store.slug,
        initialStore: store,
        tokenProvider: tokenProvider,
      );
    },
  );
}
