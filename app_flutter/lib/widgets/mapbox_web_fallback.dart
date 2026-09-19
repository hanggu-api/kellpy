import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' show Position;

import '../constants/api_config.dart';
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
    this.routeColor = const Color(0xFF8F00FF),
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

  String get _tileUrl {
    // mapboxStyle = 'mapbox://styles/mapbox/streets-v12' -> id 'mapbox/streets-v12'
    var styleId = ApiConfig.mapboxStyle.replaceFirst('mapbox://styles/', '');
    if (styleId.isEmpty) styleId = 'mapbox/streets-v12';
    final token = ApiConfig.mapboxPublicToken;
    return 'https://api.mapbox.com/styles/v1/$styleId'
        '/tiles/256/{z}/{x}/{y}@2x?access_token=$token';
  }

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
        if (ApiConfig.hasMapboxToken)
          TileLayer(
            urlTemplate: _tileUrl,
            userAgentPackageName: 'com.velodireto.app',
            maxZoom: 19,
          )
        else
          const ColoredBox(
            color: Color(0xFFEDE7F6),
            child: Center(child: Text('Configure MAPBOX_PUBLIC_TOKEN')),
          ),
        if (routePoints.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: routePoints.map(_ll).toList(),
                color: routeColor,
                strokeWidth: 5,
                borderColor: Colors.white.withValues(alpha: 0.4),
                borderStrokeWidth: 2,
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
                    strokeWidth: 5,
                    borderColor: Colors.white.withValues(alpha: 0.4),
                    borderStrokeWidth: 2,
                  ),
            ],
          ),
        MarkerLayer(
          markers: [
            if (myLocationEnabled && myLocation != null)
              _dot(point: _ll(myLocation!), color: const Color(0xFF8F00FF)),
            for (final m in markers)
              _dot(
                point: _ll(m.position),
                color: m.isDestination
                    ? Colors.red
                    : const Color(0xFF8F00FF),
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

  Marker _dot({required LatLng point, required Color color}) => Marker(
        point: point,
        width: 28,
        height: 28,
        child: Container(
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [
              BoxShadow(color: Colors.black26, blurRadius: 4),
            ],
          ),
        ),
      );
}
