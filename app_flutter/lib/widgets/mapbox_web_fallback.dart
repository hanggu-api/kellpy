import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' show Position;

import '../constants/api_config.dart';
import '../theme/app_appearance.dart';
import 'mapbox_map_widget.dart' show MapboxMarker, MapboxRouteLine;

/// Fallback Web do mapa Mapbox (raster tiles).
///
/// O mapbox_maps_flutter nao tem suporte a Web, entao aqui usamos
/// flutter_map com tiles Mapbox Streets (mesmo estilo do SDK nativo).
/// API intencionalmente igual a [MapboxMapWidget] nativo.
class MapboxWebFallback extends StatelessWidget {
  final Position initialCenter;
  final double initialZoom;
  final List<MapboxMarker> markers;
  final List<Position> routePoints;
  final Color routeColor;
  final void Function(Position point)? onTap;
  final bool myLocationEnabled;
  final Position? myLocation;
  final List<MapboxRouteLine>? extraRoutes;

  const MapboxWebFallback({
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
  });

  static LatLng _ll(Object p) {
    if (p is Position) return LatLng(p.lat.toDouble(), p.lng.toDouble());
    final lat = (p as dynamic).latitude as num;
    final lng = (p as dynamic).longitude as num;
    return LatLng(lat.toDouble(), lng.toDouble());
  }

  String get _tileUrl =>
      AppAppearance.mapboxTilesUrl(ApiConfig.mapboxPublicToken);

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      options: MapOptions(
        initialCenter: _ll(initialCenter),
        initialZoom: initialZoom,
        maxZoom: 19,
        minZoom: 3,
        onTap: onTap == null
            ? null
            : (_, ll) => onTap!(Position(ll.longitude, ll.latitude)),
      ),
      children: [
        TileLayer(
          urlTemplate: ApiConfig.hasMapboxToken
              ? _tileUrl
              : AppAppearance.mapFallbackTilesUrl,
          userAgentPackageName: 'com.flowai.app',
          maxZoom: 19,
        ),
        if (routePoints.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: routePoints.map(_ll).toList(),
                color: routeColor,
                strokeWidth: AppAppearance.mapRouteWidth,
                borderColor: AppAppearance.mapRouteBorderColor,
                borderStrokeWidth: AppAppearance.mapRouteBorderWidth,
              ),
            ],
          ),
        if ((extraRoutes ?? const []).any((r) => r.points.length >= 2))
          PolylineLayer(
            polylines: [
              for (final r in extraRoutes!)
                if (r.points.length >= 2)
                  Polyline(
                    points: r.points.map(_ll).toList(),
                    color: r.color,
                    strokeWidth: AppAppearance.mapRouteWidth,
                    borderColor: AppAppearance.mapExtraRouteBorderColor,
                    borderStrokeWidth: AppAppearance.mapRouteBorderWidth,
                  ),
            ],
          ),
        MarkerLayer(
          markers: [
            if (myLocationEnabled && myLocation != null)
              _dot(
                point: _ll(myLocation!),
                color: AppAppearance.mapMarkerBackgroundColor,
              ),
            for (final m in markers)
              _dot(
                point: _ll(m.position),
                color: m.isDestination
                    ? AppAppearance.destino
                    : AppAppearance.mapMarkerBackgroundColor,
              ),
          ],
        ),
        RichAttributionWidget(
          attributions: [
            if (ApiConfig.hasMapboxToken)
              const TextSourceAttribution('© Mapbox')
            else
              const TextSourceAttribution('© CARTO'),
            const TextSourceAttribution('© OpenStreetMap contributors'),
          ],
        ),
      ],
    );
  }

  Marker _dot({required LatLng point, required Color color}) => Marker(
    point: point,
    width: AppAppearance.mapMarkerSize,
    height: AppAppearance.mapMarkerSize,
    child: Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: AppAppearance.mapMarkerBorderColor,
          width: AppAppearance.mapMarkerBorderWidth,
        ),
        boxShadow: const [AppAppearance.componentShadow17],
      ),
    ),
  );
}
