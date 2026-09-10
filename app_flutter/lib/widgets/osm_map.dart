import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Mapa OpenStreetMap (custo zero, sem chave) usado no lugar do Google Maps.
///
/// Renderiza tiles OSM com atribuicao obrigatoria e expoe marcadores,
/// linha de rota e toque no mapa na mesma linguagem da tela do cliente.
/// O controle de camera e feito via [MapController] (mover/zoom).
class OsmMap extends StatelessWidget {
  final MapController controller;
  final LatLng initialCenter;
  final double initialZoom;
  final List<Marker> markers;
  final List<LatLng> routePoints;
  final Color routeColor;
  final void Function(LatLng point)? onTap;
  final bool myLocationEnabled;
  final LatLng? myLocation;

  const OsmMap({
    super.key,
    required this.controller,
    required this.initialCenter,
    this.initialZoom = 15,
    this.markers = const [],
    this.routePoints = const [],
    this.routeColor = const Color(0xFF1455D9),
    this.onTap,
    this.myLocationEnabled = false,
    this.myLocation,
  });

  @override
  Widget build(BuildContext context) {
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
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.velodireto.app',
          maxZoom: 19,
        ),
        if (routePoints.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: routePoints,
                color: routeColor,
                strokeWidth: 5,
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            if (myLocationEnabled && myLocation != null)
              Marker(
                point: myLocation!,
                width: 44,
                height: 44,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF1455D9).withValues(alpha: .18),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.my_location_rounded,
                      color: Color(0xFF1455D9),
                      size: 22,
                    ),
                  ),
                ),
              ),
            ...markers,
          ],
        ),
        const RichAttributionWidget(
          attributions: [
            TextSourceAttribution(
              '© OpenStreetMap contributors',
            ),
          ],
        ),
      ],
    );
  }
}

/// Marcador simples com icone Material (origem/destino).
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
    child: Image.asset(assetPath, width: size, height: size),
  );
}
