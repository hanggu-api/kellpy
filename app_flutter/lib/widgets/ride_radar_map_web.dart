import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';

import 'osm_map.dart';

class RideRadarMap extends StatelessWidget {
  const RideRadarMap({
    super.key,
    required this.controller,
    required this.initialCenter,
    required this.initialZoom,
    required this.cameraCenter,
    required this.cameraHeading,
    required this.cameraUpdatedAt,
    required this.cameraPadding,
    required this.routePoints,
    required this.routeColor,
    required this.targetMarkerColor,
    required this.targetMarkerAsset,
    required this.passengerLocation,
    required this.targetLocation,
    required this.passengerMarkerBuilder,
    required this.targetMarkerBuilder,
    this.passengerMarkerAsset = 'assets/icon/icone2/ride_radar_pedestrian.webp',
    required this.showMap,
    required this.isDelivery,
    required this.isMotorcycle,
    required this.pitch,
  });

  final MapController controller;
  final LatLng initialCenter;
  final double initialZoom;
  final LatLng? cameraCenter;
  final double? cameraHeading;
  final DateTime? cameraUpdatedAt;
  final EdgeInsets cameraPadding;
  final List<LatLng> routePoints;
  final Color routeColor;
  final Color targetMarkerColor;
  final String targetMarkerAsset;
  final LatLng? passengerLocation;
  final LatLng? targetLocation;
  final Widget Function(LatLng location) passengerMarkerBuilder;
  final Widget Function(LatLng location) targetMarkerBuilder;
  final String passengerMarkerAsset;
  final bool showMap;
  final bool isDelivery;
  final bool isMotorcycle;
  final double pitch;

  @override
  Widget build(BuildContext context) {
    final rasterZoom = initialZoom.clamp(3.0, homeMapMaxZoom).toDouble();
    final markers = <Marker>[
      if (passengerLocation case final location?)
        Marker(
          point: location,
          width: 112,
          height: 180,
          alignment: const Alignment(0, .3),
          child: passengerMarkerBuilder(location),
        ),
      if (targetLocation case final location?)
        Marker(
          point: location,
          width: isDelivery || isMotorcycle ? 140 : 112,
          height: isDelivery || isMotorcycle ? 96 : 224,
          alignment: isDelivery || isMotorcycle
              ? Alignment.center
              : const Alignment(0, .3),
          child: targetMarkerBuilder(location),
        ),
    ];
    final polylines = routePoints.length < 2
        ? const <Polyline>[]
        : [
            Polyline(
              points: routePoints,
              color: routeColor.withValues(alpha: .2),
              strokeWidth: 16,
            ),
            Polyline(
              points: routePoints,
              color: AppAppearance.paletteWhite,
              strokeWidth: 10,
            ),
            Polyline(points: routePoints, color: routeColor, strokeWidth: 6),
          ];

    return OsmMap(
      controller: controller,
      initialCenter: initialCenter,
      initialZoom: rasterZoom,
      pitch: pitch,
      cameraFollowPosition: cameraCenter,
      cameraFollowHeading: cameraHeading,
      cameraFollowUpdatedAt: cameraUpdatedAt,
      cameraFollowZoom: rasterZoom,
      cameraFollowDuration: const Duration(milliseconds: 120),
      cameraFollowPadding: cameraPadding,
      markers: markers,
      extraPolylines: polylines,
      showTiles: showMap,
      showZoomControls: false,
    );
  }
}
