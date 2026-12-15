import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:latlong2/latlong.dart';

import 'geo_distance.dart';

const rideRadarLocationMaxAge = Duration(seconds: 30);
const rideRadarCloseRangeMeters = 20.0;
const rideRadarAlignmentToleranceDegrees = 12.0;
const rideRadarMaxCompassToleranceDegrees = 22.0;
const rideRadarAlignmentHysteresisDegrees = 6.0;
const rideRadarAlignmentMaxGpsAccuracyMeters = 30.0;
const rideRadarMapMinimumZoom = 5.0;
const rideRadarMapMaximumZoom = 20.0;

DateTime? parseRideRadarLocationTimestamp(Map<String, dynamic> data) {
  final timestamp = data['updatedAt'] ?? data['capturedAt'];
  return timestamp is String ? DateTime.tryParse(timestamp) : null;
}

bool canOfferDeliveryRadar({
  required String deliveryMethod,
  required String status,
}) {
  return deliveryMethod.trim().toUpperCase() == 'DELIVERY' &&
      status.trim().toUpperCase() == 'OUT_FOR_DELIVERY';
}

String rideRadarTargetLabel({String? category, bool isDelivery = false}) {
  if (isDelivery) return 'entregador';
  return (category ?? '').toLowerCase().contains('moto') ? 'moto' : 'carro';
}

String rideRadarFindLabel({String? category, bool isDelivery = false}) {
  final normalizedCategory = (category ?? '').toLowerCase();
  if (isDelivery ||
      normalizedCategory.contains('entreg') ||
      normalizedCategory.contains('delivery')) {
    return 'entrega';
  }
  return rideRadarTargetLabel(category: category);
}

double rideRadarAlignmentTolerance({double? compassAccuracyDegrees}) {
  if (compassAccuracyDegrees == null || !compassAccuracyDegrees.isFinite) {
    return rideRadarAlignmentToleranceDegrees;
  }
  return math.max(
    rideRadarAlignmentToleranceDegrees,
    math.min(compassAccuracyDegrees, rideRadarMaxCompassToleranceDegrees),
  );
}

bool isRideRadarTargetAligned(
  double? relativeBearing, {
  double? compassAccuracyDegrees,
  double? passengerGpsAccuracyMeters,
  bool previouslyAligned = false,
}) {
  if (relativeBearing == null || !relativeBearing.isFinite) return false;
  if (passengerGpsAccuracyMeters != null &&
      (!passengerGpsAccuracyMeters.isFinite ||
          passengerGpsAccuracyMeters < 0 ||
          passengerGpsAccuracyMeters >
              rideRadarAlignmentMaxGpsAccuracyMeters)) {
    return false;
  }
  final tolerance = rideRadarAlignmentTolerance(
    compassAccuracyDegrees: compassAccuracyDegrees,
  );
  final allowedTolerance = previouslyAligned
      ? math.min(
          tolerance + rideRadarAlignmentHysteresisDegrees,
          rideRadarMaxCompassToleranceDegrees +
              rideRadarAlignmentHysteresisDegrees,
        )
      : tolerance;
  return relativeBearing.abs() <= allowedTolerance;
}

bool isRideRadarGpsAlignmentUncertain({
  required double? relativeBearing,
  required double? compassAccuracyDegrees,
  required double? passengerGpsAccuracyMeters,
}) {
  if (relativeBearing == null || !relativeBearing.isFinite) return false;
  final gpsAccuracy = passengerGpsAccuracyMeters;
  if (gpsAccuracy == null ||
      (gpsAccuracy.isFinite &&
          gpsAccuracy >= 0 &&
          gpsAccuracy <= rideRadarAlignmentMaxGpsAccuracyMeters)) {
    return false;
  }
  return relativeBearing.abs() <=
      rideRadarAlignmentTolerance(
        compassAccuracyDegrees: compassAccuracyDegrees,
      );
}

LatLng rideRadarMapCenter(LatLng first, LatLng second) {
  if (!_isValidLocation(first) || !_isValidLocation(second)) {
    throw ArgumentError('Map locations must contain valid coordinates.');
  }
  final longitudeDelta =
      ((second.longitude - first.longitude + 540) % 360) - 180;
  final longitude = ((first.longitude + longitudeDelta / 2 + 540) % 360) - 180;
  return LatLng((first.latitude + second.latitude) / 2, longitude);
}

double rideRadarMapZoomForDistance({
  required double distanceMeters,
  required double latitude,
  required double viewportWidth,
  required double viewportHeight,
  double markerWidth = 112,
  double markerHeight = 180,
}) {
  if (!distanceMeters.isFinite ||
      distanceMeters < 0 ||
      !latitude.isFinite ||
      latitude < -90 ||
      latitude > 90 ||
      !viewportWidth.isFinite ||
      viewportWidth <= 0 ||
      !viewportHeight.isFinite ||
      viewportHeight <= 0 ||
      !markerWidth.isFinite ||
      markerWidth <= 0 ||
      !markerHeight.isFinite ||
      markerHeight <= 0) {
    throw ArgumentError(
      'Map distance, latitude, viewport, and marker size must be valid.',
    );
  }
  final availableWidth = viewportWidth - markerWidth;
  final availableHeight = viewportHeight - markerHeight;
  if (availableWidth <= 0 || availableHeight <= 0) {
    return rideRadarMapMinimumZoom;
  }
  if (distanceMeters == 0) return rideRadarMapMaximumZoom;

  const equatorialMetersPerPixelAtZoomZero = 156543.03392;
  final availablePixels = math.min(availableWidth, availableHeight);
  final metersPerPixel = distanceMeters / availablePixels;
  final latitudeScale = math.cos(latitude * math.pi / 180).abs();
  final zoom =
      math.log(
        equatorialMetersPerPixelAtZoomZero * latitudeScale / metersPerPixel,
      ) /
      math.ln2;
  return zoom
      .clamp(rideRadarMapMinimumZoom, rideRadarMapMaximumZoom)
      .toDouble();
}

enum RideRadarDirectionState {
  waitingForDriverLocation,
  staleDriverLocation,
  waitingForPassengerLocation,
  tooCloseToDriver,
  compassUnavailable,
  ready,
}

bool isRideRadarLocationFresh(DateTime? updatedAt, {required DateTime now}) {
  if (updatedAt == null) return false;
  final age = now.toUtc().difference(updatedAt.toUtc());
  return !age.isNegative && age <= rideRadarLocationMaxAge;
}

bool canOfferRideRadar({
  required String status,
  required bool hasAssignedDriver,
}) {
  return hasAssignedDriver &&
      const {'ACCEPTED', 'MISSED_PICKUP', 'ARRIVED'}.contains(status);
}

double? bearingBetweenLocations(LatLng from, LatLng to) {
  if (!_isValidLocation(from) || !_isValidLocation(to)) return null;
  if (distanceBetweenMeters(from, to) < 0.1) return null;

  final fromLatitude = from.latitude * math.pi / 180;
  final toLatitude = to.latitude * math.pi / 180;
  final longitudeDelta = (to.longitude - from.longitude) * math.pi / 180;
  final y = math.sin(longitudeDelta) * math.cos(toLatitude);
  final x =
      math.cos(fromLatitude) * math.sin(toLatitude) -
      math.sin(fromLatitude) * math.cos(toLatitude) * math.cos(longitudeDelta);
  return _normalizeDegrees(math.atan2(y, x) * 180 / math.pi);
}

LatLng? rideRadarHeadingLineEndPoint({
  required LatLng? passengerLocation,
  required double? deviceHeading,
  required double? distanceMeters,
}) {
  if (passengerLocation == null ||
      !_isValidLocation(passengerLocation) ||
      deviceHeading == null ||
      !deviceHeading.isFinite ||
      distanceMeters == null ||
      !distanceMeters.isFinite ||
      distanceMeters <= 0) {
    return null;
  }

  return const Distance().offset(
    passengerLocation,
    distanceMeters,
    deviceHeading,
  );
}

double? relativeBearingDegrees(double bearing, double deviceHeading) {
  if (!bearing.isFinite || !deviceHeading.isFinite) return null;
  return _normalizeDegrees(bearing - deviceHeading + 180) - 180;
}

double? rideRadarCameraMarkerHorizontalAlignment({
  required double? relativeBearing,
  required bool targetAligned,
  double halfFieldOfViewDegrees = 45,
}) {
  if (relativeBearing == null ||
      !relativeBearing.isFinite ||
      !halfFieldOfViewDegrees.isFinite ||
      halfFieldOfViewDegrees <= 0) {
    return null;
  }
  if (targetAligned) return 0;
  return (relativeBearing / halfFieldOfViewDegrees).clamp(-1.0, 1.0).toDouble();
}

RideRadarDirectionState evaluateRideRadarDirection({
  required LatLng? driverLocation,
  required DateTime? driverLocationUpdatedAt,
  bool driverLocationIsStable = false,
  required LatLng? passengerLocation,
  required double? deviceHeading,
  required DateTime now,
}) {
  if (driverLocation == null || !_isValidLocation(driverLocation)) {
    return RideRadarDirectionState.waitingForDriverLocation;
  }
  if (!driverLocationIsStable &&
      !isRideRadarLocationFresh(driverLocationUpdatedAt, now: now)) {
    return RideRadarDirectionState.staleDriverLocation;
  }
  if (passengerLocation == null || !_isValidLocation(passengerLocation)) {
    return RideRadarDirectionState.waitingForPassengerLocation;
  }
  final distance = distanceBetweenMeters(passengerLocation, driverLocation);
  if (distance <= rideRadarCloseRangeMeters) {
    return RideRadarDirectionState.tooCloseToDriver;
  }
  if (deviceHeading == null || !deviceHeading.isFinite) {
    return RideRadarDirectionState.compassUnavailable;
  }
  return RideRadarDirectionState.ready;
}

String formatRideRadarDistance(double distanceMeters) {
  if (!distanceMeters.isFinite || distanceMeters < 0) {
    throw ArgumentError.value(distanceMeters, 'distanceMeters');
  }
  if (distanceMeters < 1000) return '${distanceMeters.round()} m';
  return '${(distanceMeters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
}

String formatRideRadarRouteDistance(double distanceMeters) {
  if (!distanceMeters.isFinite || distanceMeters < 0) {
    throw ArgumentError.value(distanceMeters, 'distanceMeters');
  }
  if (distanceMeters < 100) return '${distanceMeters.round()} m';
  return '${(distanceMeters / 1000).toStringAsFixed(1)} km';
}

String formatRideRadarEta(double? durationSeconds) {
  if (durationSeconds == null ||
      !durationSeconds.isFinite ||
      durationSeconds <= 0) {
    return '—';
  }
  final minutes = math.max(1, (durationSeconds / 60).ceil());
  final hours = minutes ~/ 60;
  final remainingMinutes = minutes % 60;
  if (hours == 0) return '$minutes min';
  return remainingMinutes == 0 ? '$hours h' : '$hours h $remainingMinutes min';
}

Color rideRadarGuidanceColor({
  required double? relativeBearing,
  required Color alignedColor,
  required Color warningColor,
  required Color offCourseColor,
  double? compassAccuracyDegrees,
  bool locationIsReliable = true,
}) {
  return rideRadarGuidanceColorForState(
    rideRadarGuidanceState(
      relativeBearing: relativeBearing,
      locationIsReliable: locationIsReliable,
      compassAccuracyDegrees: compassAccuracyDegrees,
    ),
    alignedColor: alignedColor,
    warningColor: warningColor,
    offCourseColor: offCourseColor,
  );
}

Color rideRadarGuidanceColorForState(
  RideRadarGuidanceState state, {
  required Color alignedColor,
  required Color warningColor,
  required Color offCourseColor,
}) {
  return switch (state) {
    RideRadarGuidanceState.green => alignedColor,
    RideRadarGuidanceState.yellow => warningColor,
    RideRadarGuidanceState.red => offCourseColor,
  };
}

enum RideRadarGuidanceState { green, yellow, red }

RideRadarGuidanceState rideRadarGuidanceState({
  required double? relativeBearing,
  required bool locationIsReliable,
  double? compassAccuracyDegrees,
}) {
  if (!locationIsReliable) return RideRadarGuidanceState.yellow;
  if (relativeBearing == null || !relativeBearing.isFinite) {
    return RideRadarGuidanceState.red;
  }

  final deviation = relativeBearing.abs();
  if (deviation <=
      rideRadarAlignmentTolerance(
        compassAccuracyDegrees: compassAccuracyDegrees,
      )) {
    return RideRadarGuidanceState.green;
  }
  if (deviation <= 45) return RideRadarGuidanceState.yellow;
  return RideRadarGuidanceState.red;
}

bool _isValidLocation(LatLng location) =>
    location.latitude.isFinite &&
    location.longitude.isFinite &&
    location.latitude >= -90 &&
    location.latitude <= 90 &&
    location.longitude >= -180 &&
    location.longitude <= 180;

double _normalizeDegrees(double degrees) {
  final normalized = degrees % 360;
  return normalized < 0 ? normalized + 360 : normalized;
}
