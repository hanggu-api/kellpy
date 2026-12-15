class RideGpsDiagnostics {
  static const _rateWindow = Duration(seconds: 10);
  static const _maxLatency = Duration(minutes: 2);
  static const _maxSamples = 60;

  final List<DateTime> _receivedSamples = [];
  final List<int> _gpsIntervalsMs = [];
  String? _streamId;
  int? _lastSequence;
  DateTime? _lastCapturedAt;
  DateTime? _lastReceivedAt;
  Duration? _estimatedServerLatency;
  bool _clockSkewDetected = false;

  int receivedUpdates = 0;
  int totalPayloadBytes = 0;
  int sequenceGaps = 0;
  int outOfOrderUpdates = 0;
  int invalidGpsSamples = 0;
  double? lastAccuracyMeters;
  double? lastHeadingDegrees;
  double? lastSpeedMetersPerSecond;
  int? recommendedIntervalSeconds;

  int get averagePayloadBytes =>
      receivedUpdates == 0 ? 0 : (totalPayloadBytes / receivedUpdates).round();

  double? get receivedRateHz {
    if (_receivedSamples.length < 2) return null;
    final cutoff = _receivedSamples.last.subtract(_rateWindow);
    final samples = _receivedSamples
        .where((sample) => !sample.isBefore(cutoff))
        .toList(growable: false);
    if (samples.length < 2) return null;
    final elapsedSeconds =
        samples.last.difference(samples.first).inMicroseconds /
        Duration.microsecondsPerSecond;
    return elapsedSeconds <= 0 ? null : (samples.length - 1) / elapsedSeconds;
  }

  Duration? get averageGpsInterval {
    if (_gpsIntervalsMs.isEmpty) return null;
    final average =
        _gpsIntervalsMs.reduce((total, interval) => total + interval) /
        _gpsIntervalsMs.length;
    return Duration(milliseconds: average.round());
  }

  Duration? get estimatedServerLatency => _estimatedServerLatency;

  bool get clockSkewDetected => _clockSkewDetected;

  Duration? lastPacketAge(DateTime now) {
    final lastReceivedAt = _lastReceivedAt;
    if (lastReceivedAt == null) return null;
    final age = now.toUtc().difference(lastReceivedAt);
    return age.isNegative ? Duration.zero : age;
  }

  void record(
    Map<String, dynamic> data, {
    required DateTime receivedAt,
    required int payloadBytes,
  }) {
    receivedUpdates++;
    totalPayloadBytes += payloadBytes < 0 ? 0 : payloadBytes;
    final arrivalTime = receivedAt.toUtc();
    _receivedSamples.add(arrivalTime);
    if (_receivedSamples.length > _maxSamples) {
      _receivedSamples.removeAt(0);
    }
    _lastReceivedAt = arrivalTime;

    final streamId = data['streamId'];
    final currentStreamId = streamId is String && streamId.isNotEmpty
        ? streamId
        : null;
    final streamChanged =
        currentStreamId != null && currentStreamId != _streamId;
    if (streamChanged) {
      _streamId = currentStreamId;
      _lastSequence = null;
      _lastCapturedAt = null;
    }

    final capturedAt = _parseTimestamp(data['capturedAt']);
    var outOfOrder = false;
    if (capturedAt != null) {
      final previousCapturedAt = _lastCapturedAt;
      if (previousCapturedAt != null &&
          !capturedAt.isAfter(previousCapturedAt)) {
        outOfOrder = true;
      } else {
        if (previousCapturedAt != null) {
          _gpsIntervalsMs.add(
            capturedAt.difference(previousCapturedAt).inMilliseconds,
          );
          if (_gpsIntervalsMs.length > 30) _gpsIntervalsMs.removeAt(0);
        }
        _lastCapturedAt = capturedAt;
      }

      final serverReceivedAt = _parseTimestamp(data['receivedAt']);
      if (serverReceivedAt == null) {
        _estimatedServerLatency = null;
        _clockSkewDetected = false;
      } else {
        final latency = serverReceivedAt.difference(capturedAt);
        _clockSkewDetected = latency.isNegative || latency > _maxLatency;
        _estimatedServerLatency = _clockSkewDetected ? null : latency;
      }
    } else {
      _estimatedServerLatency = null;
      _clockSkewDetected = false;
    }

    final sequence = _parseSequence(data['sequence']);
    if (currentStreamId != null && sequence != null) {
      if (_lastSequence == null) {
        _lastSequence = sequence;
      } else if (sequence > _lastSequence!) {
        sequenceGaps += sequence - _lastSequence! - 1;
        _lastSequence = sequence;
      } else {
        outOfOrder = true;
      }
    }
    if (outOfOrder) outOfOrderUpdates++;

    final lat = _finiteNumber(data['lat']);
    final lng = _finiteNumber(data['lng']);
    if (lat == null ||
        lng == null ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180) {
      invalidGpsSamples++;
    }
    lastAccuracyMeters = _nonNegativeNumber(data['accuracyM']);
    final heading = _finiteNumber(data['headingDeg']);
    lastHeadingDegrees = heading != null && heading >= 0 && heading < 360
        ? heading
        : null;
    lastSpeedMetersPerSecond = _nonNegativeNumber(data['speedMps']);
    final interval = _finiteNumber(data['recommendedIntervalSeconds']);
    recommendedIntervalSeconds =
        interval != null && interval >= 1 && interval <= 60
        ? interval.round()
        : null;
  }

  static DateTime? _parseTimestamp(Object? value) {
    if (value is! String) return null;
    return DateTime.tryParse(value)?.toUtc();
  }

  static int? _parseSequence(Object? value) {
    if (value is! num ||
        !value.isFinite ||
        value < 0 ||
        value != value.truncateToDouble()) {
      return null;
    }
    return value.toInt();
  }

  static double? _finiteNumber(Object? value) {
    if (value is! num || !value.isFinite) return null;
    return value.toDouble();
  }

  static double? _nonNegativeNumber(Object? value) {
    final number = _finiteNumber(value);
    return number != null && number >= 0 ? number : null;
  }
}
