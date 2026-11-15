import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

double distanceBetweenMeters(LatLng first, LatLng second) {
  const earthRadiusMeters = 6371000.0;
  final firstLatitude = first.latitude * math.pi / 180;
  final secondLatitude = second.latitude * math.pi / 180;
  final latitudeDelta = (second.latitude - first.latitude) * math.pi / 180;
  final longitudeDelta = (second.longitude - first.longitude) * math.pi / 180;
  final haversine =
      math.sin(latitudeDelta / 2) * math.sin(latitudeDelta / 2) +
      math.cos(firstLatitude) *
          math.cos(secondLatitude) *
          math.sin(longitudeDelta / 2) *
          math.sin(longitudeDelta / 2);
  return 2 *
      earthRadiusMeters *
      math.asin(math.sqrt(haversine.clamp(0.0, 1.0)));
}

bool isWithinDistanceMeters(LatLng first, LatLng second, double radiusMeters) =>
    distanceBetweenMeters(first, second) <= radiusMeters;

String formatDistanceMeters(double distanceMeters) {
  if (distanceMeters < 1000) {
    final kilometers = (distanceMeters / 1000)
        .toStringAsFixed(3)
        .replaceAll('.', ',');
    return '${distanceMeters.round()} m · $kilometers km';
  }
  return '${(distanceMeters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
}
