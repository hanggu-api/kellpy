import 'dart:math' as math;

import 'maps_service.dart';

class FareEstimate {
  final double distanceKm;
  final double price;

  const FareEstimate({required this.distanceKm, required this.price});
}

/// Tarifa inicial do app. Valores devem ser ajustados por cidade e categoria.
class FareCalculator {
  static const base = 5.50;
  static const perKm = 1.65;
  static const minimum = 8.00;

  static FareEstimate calculate({
    required PlaceLocation origin,
    required PlaceLocation destination,
    required String category,
    List<MapPoint> route = const [],
  }) {
    final distanceKm = route.length > 1
        ? _routeDistance(route)
        : _haversine(origin.lat, origin.lng, destination.lat, destination.lng);
    final multiplier = category == 'moto' ? 0.85 : 1.0;
    final rawPrice = (base + distanceKm * perKm) * multiplier;
    return FareEstimate(
      distanceKm: distanceKm,
      price: math.max(minimum, rawPrice),
    );
  }

  static double _routeDistance(List<MapPoint> route) {
    var total = 0.0;
    for (var i = 1; i < route.length; i++) {
      total += _haversine(
        route[i - 1].lat,
        route[i - 1].lng,
        route[i].lat,
        route[i].lng,
      );
    }
    return total;
  }

  static double _haversine(double lat1, double lng1, double lat2, double lng2) {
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

  static double _radians(double degrees) => degrees * math.pi / 180;
}
