import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import 'package:uuid/uuid.dart';

import '../utils/geo_distance.dart';

class LiveLocationSession {
  static const Uuid _uuid = Uuid();

  final String streamId;
  int _sequence = 0;

  LiveLocationSession({String? streamId}) : streamId = streamId ?? _uuid.v4();

  Map<String, dynamic> createSample({
    required double lat,
    required double lng,
    required DateTime capturedAt,
    double accuracyM = 100,
    double? speedMps,
    double? headingDeg,
  }) {
    _sequence += 1;
    return {
      'lat': lat,
      'lng': lng,
      'streamId': streamId,
      'sequence': _sequence,
      'capturedAt': capturedAt.toUtc().toIso8601String(),
      'accuracyM': accuracyM,
      if (speedMps != null && speedMps.isFinite && speedMps >= 0)
        'speedMps': speedMps,
      if (headingDeg != null && headingDeg.isFinite && headingDeg >= 0)
        'headingDeg': headingDeg % 360,
    };
  }
}

bool hasMeaningfulLocationMovement({
  required double previousLat,
  required double previousLng,
  required double currentLat,
  required double currentLng,
  required double accuracyM,
}) {
  final reportedAccuracy = accuracyM.isFinite
      ? accuracyM.clamp(0.0, 15.0).toDouble()
      : 0.0;
  final thresholdM = math.max(5.0, reportedAccuracy);
  return distanceBetweenMeters(
        LatLng(previousLat, previousLng),
        LatLng(currentLat, currentLng),
      ) >=
      thresholdM;
}
