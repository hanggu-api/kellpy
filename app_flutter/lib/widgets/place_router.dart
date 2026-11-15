import 'package:flutter/material.dart';

import '../services/maps_service.dart';
import 'food_place_page.dart';
import 'fuel_place_page.dart';
import 'hotel_place_page.dart';
import 'pharmacy_place_page.dart';
import 'group_place_page.dart';

/// Roteia todas as categorias para a experiência de loja Fashion.
///
///  food = restaurante, lanchonete, padaria e outros que vendem comida → Cardápio
///  pharmacy = farmácia → página Farmácia
///  fuel = posto de combustível → página Posto
///  hotel = hotel → página Hotel
///  generic = demais lojas e serviços
///
/// Cada categoria mantém seus dados e conteúdo, usando o mesmo layout.
Route<void> placeGroupRoute({
  required PlacePrediction prediction,
  TokenProvider? tokenProvider,
  void Function(PlacePrediction place, double lat, double lng)? onRideHere,
}) {
  switch (prediction.group) {
    case PlaceGroup.food:
      return MaterialPageRoute(
        settings: RouteSettings(name: '/places/${prediction.group.name}'),
        builder: (_) => FoodPlacePage(
          prediction: prediction,
          tokenProvider: tokenProvider,
          onRideHere: onRideHere == null
              ? null
              : (lat, lng) => onRideHere(prediction, lat, lng),
        ),
      );
    case PlaceGroup.pharmacy:
      return MaterialPageRoute(
        settings: RouteSettings(name: '/places/${prediction.group.name}'),
        builder: (_) => PharmacyPlacePage(
          prediction: prediction,
          tokenProvider: tokenProvider,
          onRideHere: onRideHere == null
              ? null
              : (lat, lng) => onRideHere(prediction, lat, lng),
        ),
      );
    case PlaceGroup.fuel:
      return MaterialPageRoute(
        settings: RouteSettings(name: '/places/${prediction.group.name}'),
        builder: (_) => FuelPlacePage(
          prediction: prediction,
          tokenProvider: tokenProvider,
          onRideHere: onRideHere == null
              ? null
              : (lat, lng) => onRideHere(prediction, lat, lng),
        ),
      );
    case PlaceGroup.hotel:
      return MaterialPageRoute(
        settings: RouteSettings(name: '/places/${prediction.group.name}'),
        builder: (_) => HotelPlacePage(
          prediction: prediction,
          tokenProvider: tokenProvider,
          onRideHere: onRideHere == null
              ? null
              : (lat, lng) => onRideHere(prediction, lat, lng),
        ),
      );
    case PlaceGroup.generic:
      return MaterialPageRoute(
        settings: RouteSettings(name: '/places/${prediction.group.name}'),
        builder: (_) => GroupPlacePage(
          prediction: prediction,
          group: prediction.group,
          tokenProvider: tokenProvider,
          onRideHere: onRideHere == null
              ? null
              : (lat, lng) => onRideHere(prediction, lat, lng),
        ),
      );
  }
}
