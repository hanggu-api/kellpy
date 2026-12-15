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

double? distanceAlongRouteMeters(List<LatLng> points) {
  if (points.length < 2) return null;
  var total = 0.0;
  for (var index = 1; index < points.length; index++) {
    total += distanceBetweenMeters(points[index - 1], points[index]);
  }
  return total.isFinite && total > 0 ? total : null;
}

List<LatLng> trimRouteFromPosition(
  List<LatLng> route,
  LatLng position, {
  double snapToleranceMeters = 20,
}) {
  if (route.length < 2) return route;

  var nearestIndex = 0;
  var nearestDistance = double.infinity;
  for (var index = 0; index < route.length; index++) {
    final distance = distanceBetweenMeters(route[index], position);
    if (distance < nearestDistance) {
      nearestDistance = distance;
      nearestIndex = index;
    }
  }

  final remainingRoute = route.sublist(nearestIndex);
  if (distanceBetweenMeters(remainingRoute.first, position) >
      snapToleranceMeters) {
    return [position, ...remainingRoute];
  }
  return remainingRoute;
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
