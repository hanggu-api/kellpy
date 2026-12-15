import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

/// Tipos compartilhados entre o MapboxMapWidget nativo e o stub Web,
/// sem importar o SDK (que não compila para Web).
class MapboxMarker {
  final Object position;
  final bool isDestination; // true = vermelho, false = roxo
  final String? id;
  final String? title;

  const MapboxMarker({
    required this.position,
    this.isDestination = false,
    this.id,
    this.title,
  });
}

/// Linha de rota extra (ex: motorista->passageiro em azul, viagem em verde).
class MapboxRouteLine {
  final List<Object> points;
  final Color color;
  final double width;

  const MapboxRouteLine({
    required this.points,
    required this.color,
    this.width = 5.0,
  });
}

/// Marcador de veículo (carro/moto) com suporte a caminho do asset e direção (heading).
class MapboxVehicleMarker extends MapboxMarker {
  final String assetPath;
  final double? heading;
  final bool pulsing;
  final bool keepUpright;
  final DateTime? positionUpdatedAt;
  final List<LatLng>? routePointsForSnapping;

  const MapboxVehicleMarker({
    required super.position,
    required this.assetPath,
    this.heading,
    this.pulsing = false,
    this.keepUpright = false,
    this.positionUpdatedAt,
    this.routePointsForSnapping,
    super.id,
    super.title,
  });
}
