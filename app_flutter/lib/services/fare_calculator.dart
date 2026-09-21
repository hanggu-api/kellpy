import 'dart:math' as math;
import 'maps_service.dart';

class FareEstimate {
  final double distanceKm;
  final double durationMinutes;
  final double price;
  final double platformFee;
  final double estimatedFuelCost;
  final double netDriverProfit;

  const FareEstimate({
    required this.distanceKm,
    required this.durationMinutes,
    required this.price,
    required this.platformFee,
    required this.estimatedFuelCost,
    required this.netDriverProfit,
  });
}

/// Calculadora de tarifa padrão Uber / 99 com detalhamento de custos e lucro líquido para o prestador.
class FareCalculator {
  // Configurações Carro
  static const double baseCar = 5.50;
  static const double perKmCar = 2.20;
  static const double perMinCar = 0.30;
  static const double minFareCar = 9.50;

  // Configurações Moto
  static const double baseMoto = 3.80;
  static const double perKmMoto = 1.40;
  static const double perMinMoto = 0.18;
  static const double minFareMoto = 6.50;

  // Taxa da plataforma (2.5%)
  static const double platformFeeRate = 0.025;

  // Estimativa de combustível (R$ 5,80/L, consumo médio 12 km/L no carro e 35 km/L na moto)
  static const double fuelPricePerLiter = 5.80;

  static FareEstimate calculate({
    required PlaceLocation origin,
    required PlaceLocation destination,
    required String category,
    List<MapPoint> route = const [],
    double surgeMultiplier = 1.0,
  }) {
    final distanceKm = route.length > 1
        ? _routeDistance(route)
        : _haversine(origin.lat, origin.lng, destination.lat, destination.lng);

    // Estimativa de tempo baseada na distância (velocidade média urbana de ~30 km/h)
    final durationMinutes = (distanceKm / 30.0) * 60.0;

    final isMoto = category.toLowerCase() == 'moto';
    final base = isMoto ? baseMoto : baseCar;
    final perKm = isMoto ? perKmMoto : perKmCar;
    final perMin = isMoto ? perMinMoto : perMinCar;
    final minFare = isMoto ? minFareMoto : minFareCar;
    final kmPerLiter = isMoto ? 35.0 : 12.0;

    final rawPrice = (base + (distanceKm * perKm) + (durationMinutes * perMin)) * surgeMultiplier;
    final finalPrice = math.max(minFare, rawPrice);

    final platformFee = finalPrice * platformFeeRate;
    final estimatedFuelCost = (distanceKm / kmPerLiter) * fuelPricePerLiter;
    final netDriverProfit = math.max(0.0, finalPrice - platformFee - estimatedFuelCost);

    return FareEstimate(
      distanceKm: distanceKm,
      durationMinutes: durationMinutes,
      price: finalPrice,
      platformFee: platformFee,
      estimatedFuelCost: estimatedFuelCost,
      netDriverProfit: netDriverProfit,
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

