import 'package:flutter/material.dart';

import '../services/maps_service.dart';
import 'food_place_page.dart';
import 'fuel_place_page.dart';
import 'hotel_place_page.dart';
import 'pharmacy_place_page.dart';
import 'place_page.dart';

/// Roteador da Parte 2: cada grupo abre uma página diferente.
///
///  food = restaurante, lanchonete, padaria e outros que vendem comida → Cardápio
///  pharmacy = farmácia → página Farmácia
///  fuel = posto de combustível → página Posto
///  hotel = hotel → página Hotel
///  generic = resto → PlacePage atual
///
/// Farmácia A e Farmácia B usam o MESMO layout, mudando só o banco.
/// O mesmo vale para comida: restaurante e lanchonete usam o layout Cardápio.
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
        builder: (_) => PlacePage(
          prediction: prediction,
          tokenProvider: tokenProvider,
          onRideHere: onRideHere == null
              ? null
              : () {
                  final loc = prediction.location;
                  if (loc != null) onRideHere(prediction, loc.lat, loc.lng);
                },
        ),
      );
  }
}
