import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../constants/api_config.dart';
import 'mapbox_map_widget_types.dart';

export 'mapbox_map_widget_types.dart';

/// Tipos stub que replicam a API do `mapbox_maps_flutter` para Web.
///
/// O plugin `mapbox_maps_flutter` não tem suporte a Web, então criamos
/// versões leves destes tipos para que o mesmo código compile tanto
/// no mobile (SDK nativo) quanto na Web (FlutterMap).
///
/// - [Position] — coordenada Mapbox (ordem GeoJSON: lng, lat).
/// - [MapboxMap] — wrapper sobre [MapController] com método
///   [flyTo] compatível com a SDK nativa.
/// - [Point], [CameraOptions], [MapAnimationOptions] — suportam apenas
///   os campos usados pelo app (`center` / `zoom` / `duration`).
class Position {
  final num lng;
  final num lat;
  Position(this.lng, this.lat);
}

class Point {
  final Position coordinates;
  const Point({required this.coordinates});
}

class CameraOptions {
  final Point? center;
  final double? zoom;
  const CameraOptions({this.center, this.zoom});
}

class MapAnimationOptions {
  final double? duration;
  const MapAnimationOptions({this.duration});
}

/// Stub de controlador de mapa para Web.
///
/// Envolve um [MapController] do flutter_map e expõe [flyTo],
/// compatível com a assinatura do SDK nativo.
class MapboxMap {
  final MapController controller;
  MapboxMap(this.controller);

  /// Move a câmera — espelha `MapboxMap.flyTo`.
  Future<void> flyTo(
    CameraOptions options, [
    MapAnimationOptions? animationOptions,
  ]) async {
    final center = options.center?.coordinates;
    if (center == null) return;
    final target = LatLng(center.lat.toDouble(), center.lng.toDouble());
    final zoom = options.zoom ?? controller.camera.zoom;
    controller.move(target, zoom);
  }
}

/// Web fallback real do [MapboxMapWidget] nativo.
///
/// Renderiza um `FlutterMap` com tiles raster do Mapbox Streets
/// (mesmo estilo do SDK nativo). Quando não há token público,
/// usa tiles OpenStreetMap como fallback de custo zero.
class MapboxMapWidget extends StatefulWidget {
  final Position initialCenter;
  final double initialZoom;
  final List<MapboxMarker> markers;
  final List<Position> routePoints;
  final Color routeColor;
  final void Function(Position point)? onTap;
  final bool myLocationEnabled;
  final Position? myLocation;
  final void Function(MapboxMap controller)? onMapCreated;
  final List<MapboxRouteLine>? extraRoutes;

  const MapboxMapWidget({
    super.key,
    required this.initialCenter,
    this.initialZoom = 14,
    this.markers = const [],
    this.routePoints = const [],
    this.routeColor = Colors.white,
    this.onTap,
    this.myLocationEnabled = false,
    this.myLocation,
    this.onMapCreated,
    this.extraRoutes,
  });

  @override
  State<MapboxMapWidget> createState() => _MapboxMapWidgetWebState();
}

class _MapboxMapWidgetWebState extends State<MapboxMapWidget> {
  late final MapController _controller = MapController();

  @override
  void initState() {
    super.initState();
    widget.onMapCreated?.call(MapboxMap(_controller));
  }

  String _tileUrl() {
    final styleId = ApiConfig.mapboxStyle.replaceFirst('mapbox://styles/', '');
    final token = ApiConfig.mapboxPublicToken;
    return 'https://api.mapbox.com/styles/v1/$styleId'
        '/tiles/256/{z}/{x}/{y}@2x?access_token=$token';
  }

  LatLng _ll(Object p) {
    if (p is Position) return LatLng(p.lat.toDouble(), p.lng.toDouble());
    final lat = (p as dynamic).latitude as num;
    final lng = (p as dynamic).longitude as num;
    return LatLng(lat.toDouble(), lng.toDouble());
  }

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: _controller,
      options: MapOptions(
        initialCenter: _ll(widget.initialCenter),
        initialZoom: widget.initialZoom,
        maxZoom: 19,
        minZoom: 3,
        onTap: widget.onTap == null
            ? null
            : (_, point) =>
                  widget.onTap!(Position(point.longitude, point.latitude)),
      ),
      children: [
        if (ApiConfig.hasMapboxToken)
          TileLayer(
            urlTemplate: _tileUrl(),
            userAgentPackageName: 'com.velodireto.app',
            maxZoom: 19,
          )
        else
          const ColoredBox(
            color: Colors.white,
            child: Center(child: Text('Configure MAPBOX_PUBLIC_TOKEN')),
          ),
        if (widget.routePoints.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: widget.routePoints.map(_ll).toList(),
                color: widget.routeColor,
                strokeWidth: 5,
                borderColor: const Color(0xCC202124),
                borderStrokeWidth: 2,
              ),
            ],
          ),
        if ((widget.extraRoutes ?? const []).any((r) => r.points.length >= 2))
          PolylineLayer(
            polylines: [
              for (final r in widget.extraRoutes!)
                if (r.points.length >= 2)
                  Polyline(
                    points: r.points.map(_ll).toList(),
                    color: r.color,
                    strokeWidth: 5,
                    borderColor: Colors.white.withValues(alpha: 0.4),
                    borderStrokeWidth: 2,
                  ),
            ],
          ),
        if (widget.markers.isNotEmpty ||
            (widget.myLocationEnabled && widget.myLocation != null))
          MarkerLayer(
            markers: [
              if (widget.myLocationEnabled && widget.myLocation != null)
                _dot(
                  point: _ll(widget.myLocation!),
                  color: Colors.white,
                  size: 28,
                  borderWidth: 3,
                  borderColor: const Color(0xFF202124),
                ),
              for (final m in widget.markers)
                _dot(
                  point: _ll(m.position),
                  color: m is MapboxVehicleMarker
                      ? Colors.white
                      : (m.isDestination ? Colors.red : Colors.white),
                  backgroundOpacity: m is MapboxVehicleMarker ? 0.70 : 0.95,
                  size: m is MapboxVehicleMarker ? 34 : 28,
                  borderWidth: 3,
                  borderColor: const Color(0xFF202124),
                  child: m is MapboxVehicleMarker
                      ? Image.asset(m.assetPath, width: 28, height: 28)
                      : const Icon(
                          Icons.location_on,
                          color: Color(0xFF202124),
                          size: 16,
                        ),
                ),
            ],
          ),
        RichAttributionWidget(
          attributions: [
            if (ApiConfig.hasMapboxToken)
              const TextSourceAttribution('© Mapbox'),
          ],
        ),
      ],
    );
  }

  Marker _dot({
    required LatLng point,
    required Color color,
    double size = 28,
    double borderWidth = 3,
    Color borderColor = const Color(0xFF202124),
    double backgroundOpacity = 0.95,
    Widget? child,
  }) => Marker(
    point: point,
    width: size,
    height: size,
    child: Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: backgroundOpacity),
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child:
          child ??
          const Center(
            child: Icon(Icons.location_on, color: Color(0xFF202124), size: 16),
          ),
    ),
  );
}

/// Converte [LatLng] (latlong2) em [Position] (stub Mapbox Web).
Position positionFromLatLng(dynamic point) {
  final p = point as LatLng;
  return Position(p.longitude, p.latitude);
}
