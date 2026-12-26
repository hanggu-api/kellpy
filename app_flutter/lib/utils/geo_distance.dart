import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

const _maximumHeadingAccuracyMeters = 35.0;
const _minimumHeadingSpeedMetersPerSecond = 0.8;
const _headingSmoothingFactor = 0.25;
const rideRouteProgressSnapToleranceMeters = 30.0;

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

double? smoothReliableHeading({
  required double? currentHeading,
  required double? reportedHeading,
  required double? accuracyMeters,
  double? speedMetersPerSecond,
}) {
  if (reportedHeading == null ||
      !reportedHeading.isFinite ||
      reportedHeading < 0 ||
      reportedHeading >= 360 ||
      accuracyMeters == null ||
      !accuracyMeters.isFinite ||
      accuracyMeters < 0 ||
      accuracyMeters > _maximumHeadingAccuracyMeters ||
      (speedMetersPerSecond != null &&
          (!speedMetersPerSecond.isFinite ||
              speedMetersPerSecond < _minimumHeadingSpeedMetersPerSecond))) {
    return currentHeading;
  }

  if (currentHeading == null || !currentHeading.isFinite) {
    return reportedHeading;
  }

  final normalizedCurrent = (currentHeading % 360 + 360) % 360;
  final difference = ((reportedHeading - normalizedCurrent + 540) % 360) - 180;
  return (normalizedCurrent + difference * _headingSmoothingFactor + 360) % 360;
}

typedef RouteLocationMatch = ({
  LatLng point,
  double heading,
  double distanceMeters,
  double progressMeters,
  int segmentIndex,
});

typedef RouteProgressSplit = ({List<LatLng> completed, List<LatLng> remaining});

double? distanceAlongRouteMeters(List<LatLng> points) {
  if (points.length < 2) return null;
  var total = 0.0;
  for (var index = 1; index < points.length; index++) {
    total += distanceBetweenMeters(points[index - 1], points[index]);
  }
  return total.isFinite && total > 0 ? total : null;
}

RouteLocationMatch? matchLocationToRoute(
  LatLng position,
  List<LatLng> route, {
  double maxDistanceMeters = 40,
}) {
  if (route.length < 2 ||
      !position.latitude.isFinite ||
      !position.longitude.isFinite ||
      !maxDistanceMeters.isFinite ||
      maxDistanceMeters < 0) {
    return null;
  }

  const metersPerDegree = 111320.0;
  final latitudeRadians = position.latitude * math.pi / 180;
  final longitudeScale = math.cos(latitudeRadians);
  if (longitudeScale.abs() < 0.000001) return null;

  var nearestDistance = double.infinity;
  LatLng? nearestPoint;
  double? nearestHeading;
  var nearestProgressMeters = 0.0;
  var nearestSegmentIndex = 0;
  var routeProgressMeters = 0.0;

  for (var index = 1; index < route.length; index++) {
    final start = route[index - 1];
    final end = route[index];
    if (!start.latitude.isFinite ||
        !start.longitude.isFinite ||
        !end.latitude.isFinite ||
        !end.longitude.isFinite) {
      continue;
    }

    final startX =
        (start.longitude - position.longitude) *
        longitudeScale *
        metersPerDegree;
    final startY = (start.latitude - position.latitude) * metersPerDegree;
    final endX =
        (end.longitude - position.longitude) * longitudeScale * metersPerDegree;
    final endY = (end.latitude - position.latitude) * metersPerDegree;
    final segmentX = endX - startX;
    final segmentY = endY - startY;
    final segmentLengthSquared = segmentX * segmentX + segmentY * segmentY;
    if (segmentLengthSquared < 0.01) continue;

    final segmentLength = math.sqrt(segmentLengthSquared);
    final progress =
        (-(startX * segmentX + startY * segmentY) / segmentLengthSquared).clamp(
          0.0,
          1.0,
        );
    final point = LatLng(
      position.latitude + (startY + progress * segmentY) / metersPerDegree,
      position.longitude +
          (startX + progress * segmentX) / (metersPerDegree * longitudeScale),
    );
    final distance = distanceBetweenMeters(position, point);
    if (distance.isFinite && distance < nearestDistance) {
      final startLatitude = start.latitude * math.pi / 180;
      final endLatitude = end.latitude * math.pi / 180;
      final longitudeDelta = (end.longitude - start.longitude) * math.pi / 180;
      final y = math.sin(longitudeDelta) * math.cos(endLatitude);
      final x =
          math.cos(startLatitude) * math.sin(endLatitude) -
          math.sin(startLatitude) *
              math.cos(endLatitude) *
              math.cos(longitudeDelta);
      final heading = (math.atan2(y, x) * 180 / math.pi + 360) % 360;
      if (heading.isFinite) {
        nearestDistance = distance;
        nearestPoint = point;
        nearestHeading = heading;
        nearestProgressMeters = routeProgressMeters + progress * segmentLength;
        nearestSegmentIndex = index - 1;
      }
    }
    routeProgressMeters += segmentLength;
  }

  if (nearestPoint == null ||
      nearestHeading == null ||
      nearestDistance > maxDistanceMeters) {
    return null;
  }
  return (
    point: nearestPoint,
    heading: nearestHeading,
    distanceMeters: nearestDistance,
    progressMeters: nearestProgressMeters,
    segmentIndex: nearestSegmentIndex,
  );
}

RouteProgressSplit? splitRouteAtPosition(
  List<LatLng> route,
  LatLng position, {
  double maxDistanceMeters = rideRouteProgressSnapToleranceMeters,
}) {
  if (route.length < 2 ||
      route.any(
        (point) => !point.latitude.isFinite || !point.longitude.isFinite,
      )) {
    return null;
  }

  final match = matchLocationToRoute(
    position,
    route,
    maxDistanceMeters: maxDistanceMeters,
  );
  if (match == null) return null;

  final completed = route.take(match.segmentIndex + 1).toList();
  if (distanceBetweenMeters(completed.last, match.point) > 0.5) {
    completed.add(match.point);
  }

  final remaining = <LatLng>[match.point];
  for (final point in route.skip(match.segmentIndex + 1)) {
    if (distanceBetweenMeters(remaining.last, point) > 0.5) {
      remaining.add(point);
    }
  }

  return (completed: completed, remaining: remaining);
}

double? remainingDistanceAlongRouteMeters(
  List<LatLng> route,
  LatLng position, {
  double maxDistanceMeters = rideRouteProgressSnapToleranceMeters,
}) {
  final split = splitRouteAtPosition(
    route,
    position,
    maxDistanceMeters: maxDistanceMeters,
  );
  if (split == null || split.remaining.isEmpty) return null;

  var remainingMeters = distanceBetweenMeters(position, split.remaining.first);
  for (var index = 1; index < split.remaining.length; index++) {
    remainingMeters += distanceBetweenMeters(
      split.remaining[index - 1],
      split.remaining[index],
    );
  }
  return remainingMeters.isFinite ? remainingMeters : null;
}

List<List<LatLng>> appendRouteProgressSegment(
  List<List<LatLng>> completedSegments,
  List<LatLng> nextSegment, {
  double joinToleranceMeters = 30,
}) {
  if (nextSegment.length < 2) return completedSegments;
  final segments = completedSegments
      .map((segment) => List<LatLng>.of(segment))
      .toList();
  if (segments.isEmpty ||
      segments.last.isEmpty ||
      distanceBetweenMeters(segments.last.last, nextSegment.first) >
          joinToleranceMeters) {
    segments.add(List<LatLng>.of(nextSegment));
    return segments;
  }

  final lastSegment = segments.last;
  for (final point in nextSegment) {
    if (distanceBetweenMeters(lastSegment.last, point) > 0.5) {
      lastSegment.add(point);
    }
  }
  return segments;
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
