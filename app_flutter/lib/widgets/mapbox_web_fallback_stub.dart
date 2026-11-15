import 'package:flutter/material.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' show Position;

import '../constants/api_config.dart';
import '../theme/app_appearance.dart';
import 'mapbox_web_fallback.dart' show MapboxWebFallback;
import 'mapbox_map_widget.dart' show MapboxMarker, MapboxRouteLine;

// Re-exporta os tipos usados pelas telas para não precisarem importar
// o SDK nativo (que quebraria o build Web).
export 'mapbox_map_widget.dart'
    show MapboxMarker, MapboxRouteLine, MapboxVehicleMarker, positionFromLatLng;

/// Fachada de mapa multiplataforma.
///
/// - Android/iOS: SDK nativo Mapbox via `MapboxMapWidget`.
/// - Web: `MapboxWebFallback` (flutter_map + tiles raster Mapbox Streets,
///   com fallback OSM quando não há token público).
///
/// Importar *este* arquivo (e não `mapbox_maps_flutter` direto) permite
/// compilar para Web sem quebrar — o SDK nativo não tem suporte a Web e
/// seus platform views lançam `UnimplementedError` no Chrome.
class CrossPlatformMap extends StatelessWidget {
  final Position initialCenter;
  final double initialZoom;
  final List<MapboxMarker> markers;
  final List<Position> routePoints;
  final Color routeColor;
  final void Function(Position point)? onTap;
  final bool myLocationEnabled;
  final Position? myLocation;
  final List<MapboxRouteLine>? extraRoutes;
  final void Function(dynamic controller)? onMapCreated;

  const CrossPlatformMap({
    super.key,
    required this.initialCenter,
    this.initialZoom = 14,
    this.markers = const [],
    this.routePoints = const [],
    this.routeColor = AppAppearance.origem,
    this.onTap,
    this.myLocationEnabled = false,
    this.myLocation,
    this.extraRoutes,
    this.onMapCreated,
  });

  @override
  Widget build(BuildContext context) {
    return MapboxWebFallback(
      initialCenter: initialCenter,
      initialZoom: initialZoom,
      markers: markers,
      routePoints: routePoints,
      routeColor: routeColor,
      onTap: onTap,
      myLocationEnabled: myLocationEnabled,
      myLocation: myLocation,
      extraRoutes: extraRoutes,
    );
  }
}

/// Indica se o mapa vetorial nativo está disponível nesta plataforma.
/// Útil para logs/telemetria; API pública mantida para compatibilidade.
bool get isNativeMapboxAvailable => !ApiConfig.hasMapboxToken ? false : false;
