import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

// Web usa flutter_map (mapbox_maps_flutter não tem suporte a Web).
// Mobile (Android/iOS) usa o SDK nativo via MapboxMapWidget.
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../constants/api_config.dart';
import 'mapbox_map_widget.dart'
    if (dart.library.js_interop) 'mapbox_map_widget_web.dart';

export 'package:flutter_map/flutter_map.dart'
    show MapController, Marker, Polyline;
export 'package:latlong2/latlong.dart' show LatLng;
export 'mapbox_map_widget_types.dart'
    show MapboxMarker, MapboxRouteLine, MapboxVehicleMarker;

/// Mapa Mapbox.
///
/// - Android/iOS: SDK nativo via [MapboxMapWidget].
/// - Web: fallback raster com tiles Mapbox Streets (mapbox_maps_flutter
///   não tem suporte a Web), mesma API de marcadores/rota/toque.
class OsmMap extends StatelessWidget {
  final MapController controller;
  final LatLng initialCenter;
  final double initialZoom;
  final List<Marker> markers;
  final List<MapboxVehicleMarker> vehicleMarkers;
  final List<LatLng> routePoints;
  final Color routeColor;
  final void Function(LatLng point)? onTap;
  final bool myLocationEnabled;
  final LatLng? myLocation;
  final List<Polyline> extraPolylines;

  const OsmMap({
    super.key,
    required this.controller,
    required this.initialCenter,
    this.initialZoom = 15,
    this.markers = const [],
    this.vehicleMarkers = const [],
    this.routePoints = const [],
    this.extraPolylines = const [],
    this.routeColor = const Color(0xFF8F00FF),
    this.onTap,
    this.myLocationEnabled = false,
    this.myLocation,
  });

  @override
  Widget build(BuildContext context) {
    // Nativo: SDK Mapbox oficial.
    if (!kIsWeb) {
      return MapboxMapWidget(
        initialCenter: positionFromLatLng(initialCenter),
        initialZoom: initialZoom,
        markers: [
          if (myLocationEnabled && myLocation != null)
            MapboxMarker(
              position: positionFromLatLng(myLocation!),
              isDestination: false,
            ),
          for (final m in markers)
            MapboxMarker(
              position: positionFromLatLng(m.point),
              isDestination: false,
            ),
          ...vehicleMarkers,
        ],
        routePoints: [
          ...routePoints.map(positionFromLatLng),
          for (final p in extraPolylines) ...p.points.map(positionFromLatLng),
        ],
        routeColor: routeColor,
        myLocationEnabled: false,
        onTap: onTap == null
            ? null
            : (pos) => onTap!(LatLng(pos.lat.toDouble(), pos.lng.toDouble())),
      );
    }

    // Estilo visual de alta resolução com fallback limpo (Mapbox ou OpenStreetMap)
    final token = ApiConfig.mapboxPublicToken;
    final bool useMapbox = ApiConfig.hasMapboxToken && token.length > 30;
    final tileUrl = useMapbox
        ? 'https://api.mapbox.com/styles/v1/mapbox/streets-v12/tiles/256/{z}/{x}/{y}@2x?access_token=$token'
        : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';




    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: initialCenter,
        initialZoom: initialZoom,
        maxZoom: 19,
        minZoom: 3,
        onTap: onTap == null ? null : (_, point) => onTap!(point),
      ),
      children: [
        // ── Tile Layer Elegante (Mapbox Streets com token, Carto Voyager HD de alta estética) ──
        TileLayer(
          urlTemplate: tileUrl,
          userAgentPackageName: 'com.velodireto.app',
          maxZoom: 19,
        ),

        // ── Polylines extra (tracking) ──
        if (extraPolylines.isNotEmpty) PolylineLayer(polylines: extraPolylines),

        // ── Rota principal ──
        if (routePoints.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: routePoints,
                color: routeColor,
                strokeWidth: 5,
                borderColor: Colors.white.withValues(alpha: 0.4),
                borderStrokeWidth: 2,
              ),
            ],
          ),

        // ── Marcadores ──
        MarkerLayer(
          markers: [
            if (myLocationEnabled && myLocation != null)
              Marker(
                point: myLocation!,
                width: 48,
                height: 48,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF8F00FF).withValues(alpha: .18),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFF8F00FF),
                      width: 2,
                    ),
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.my_location_rounded,
                      color: Color(0xFF8F00FF),
                      size: 22,
                    ),
                  ),
                ),
              ),
            ...markers,
            ...vehicleMarkers.map(
              (vehicle) => Marker(
                point: vehicle.position is LatLng
                    ? vehicle.position as LatLng
                    : initialCenter,
                width: 42,
                height: 42,
                child: Image.asset(vehicle.assetPath, width: 36, height: 36),
              ),
            ),
          ],
        ),

        // ── Atribuição obrigatória ──
        RichAttributionWidget(
          attributions: [
            const TextSourceAttribution('© Mapbox'),
            const TextSourceAttribution('© OpenStreetMap contributors'),
          ],
        ),

      ],
    );
  }
}

/// Marcador de endereço no estilo Uber/99 (balão com texto de endereço + pino).
Marker osmRouteAddressPin({
  required LatLng point,
  required String label,
  required String addressText,
  required bool isOrigin,
  VoidCallback? onTap,
}) {
  return Marker(
    point: point,
    width: 220,
    height: 70,
    alignment: Alignment.topCenter,
    child: GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 6,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: isOrigin ? Colors.black : Colors.black,
                    shape: isOrigin ? BoxShape.circle : BoxShape.rectangle,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$label ',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Colors.black54,
                        ),
                      ),
                      Text(
                        addressText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: Colors.black87,
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: isOrigin ? Colors.black : Colors.black,
              shape: isOrigin ? BoxShape.circle : BoxShape.rectangle,
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 4),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Marcador simples com ícone Material.
Marker osmPin({
  required LatLng point,
  required IconData icon,
  required Color color,
  double size = 40,
}) {
  return Marker(
    point: point,
    width: size,
    height: size,
    child: Icon(icon, color: color, size: size),
  );
}

/// Marcador de veiculo com imagem do asset (carro/moto).
/// No nativo vira anotação circular; na Web usa a imagem do asset.
Marker osmVehiclePin({
  required String id,
  required LatLng point,
  required String assetPath,
  double size = 34,
}) {
  return Marker(
    point: point,
    width: size,
    height: size,
    child: Image.asset(
      assetPath,
      width: size,
      height: size,
      errorBuilder: (context, error, stackTrace) => Icon(
        assetPath.contains('motorcycle')
            ? Icons.two_wheeler_rounded
            : Icons.directions_car_filled_rounded,
        color: const Color(0xFF252936),
        size: size,
      ),
    ),
  );
}
