import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:geolocator/geolocator.dart';

import 'permission_request_coordinator.dart';

class GpsTrackingService {
  GpsTrackingService({
    this.locationServiceEnabledFetcher,
    this.permissionFetcher,
    this.permissionRequester,
    this.currentPositionFetcher,
    this.lastKnownPositionFetcher,
    this.positionStreamFactory,
  });

  static final GpsTrackingService shared = GpsTrackingService();

  // Reasonable baselines to prevent excessive GPS polling
  static const int _minDistanceFilterMeters = 5;
  static const int _minIntervalSeconds = 5;

  final Future<bool> Function()? locationServiceEnabledFetcher;
  final Future<LocationPermission> Function()? permissionFetcher;
  final Future<LocationPermission> Function()? permissionRequester;
  final Future<Position> Function(LocationSettings settings)?
  currentPositionFetcher;
  final Future<Position?> Function()? lastKnownPositionFetcher;
  final Stream<Position> Function(LocationSettings settings)?
  positionStreamFactory;

  final Map<int, _GpsRequest> _requests = {};
  final Map<String, Future<Position>> _currentPositionRequests = {};
  final StreamController<Position> _positions =
      StreamController<Position>.broadcast();
  StreamSubscription<Position>? _nativeSubscription;
  String? _activeSettingsSignature;
  Position? _latestPosition;
  int _nextRequestId = 0;
  int _streamGeneration = 0;
  bool _reconfigureScheduled = false;
  bool _disposed = false;
  Future<LocationPermission>? _permissionRequest;

  Position? get latestPosition => _latestPosition;

  Future<bool> isLocationServiceEnabled() =>
      locationServiceEnabledFetcher?.call() ??
      Geolocator.isLocationServiceEnabled();

  Future<LocationPermission> checkPermission() =>
      permissionFetcher?.call() ?? Geolocator.checkPermission();

  Future<LocationPermission> requestPermission() {
    final pendingRequest = _permissionRequest;
    if (pendingRequest != null) return pendingRequest;

    late final Future<LocationPermission> request;
    request =
        PermissionRequestCoordinator.run(
          () => permissionRequester?.call() ?? Geolocator.requestPermission(),
        ).whenComplete(() {
          if (identical(_permissionRequest, request)) _permissionRequest = null;
        });
    _permissionRequest = request;
    return request;
  }

  Future<LocationPermission> requestPermissionIfDenied() async {
    var permission = await checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await requestPermission();
    }
    return permission;
  }

  Future<Position?> getLastKnownPosition() =>
      lastKnownPositionFetcher?.call() ?? Geolocator.getLastKnownPosition();

  Future<Position> getCurrentPosition({
    LocationSettings settings = const LocationSettings(),
  }) {
    if (_disposed) {
      return Future.error(StateError('GPS tracking service is disposed.'));
    }

    final signature = _settingsSignature(settings);
    final existing = _currentPositionRequests[signature];
    if (existing != null) return existing;

    late final Future<Position> request;
    request =
        (currentPositionFetcher?.call(settings) ??
                Geolocator.getCurrentPosition(locationSettings: settings))
            .whenComplete(() {
              if (identical(_currentPositionRequests[signature], request)) {
                _currentPositionRequests.remove(signature);
              }
            });
    _currentPositionRequests[signature] = request;
    return request;
  }

  Stream<Position> watch({
    required LocationSettings settings,
    bool allowBackgroundUpdates = false,
  }) {
    if (_disposed) {
      return Stream<Position>.error(
        StateError('GPS tracking service is disposed.'),
      );
    }

    return Stream<Position>.multi((controller) {
      final forwardedSubscription = _positions.stream.listen(
        controller.add,
        onError: (Object error, StackTrace stackTrace) {
          controller.addError(error, stackTrace);
        },
        onDone: controller.close,
      );
      final requestId = _nextRequestId++;
      _requests[requestId] = _GpsRequest(
        settings: settings,
        allowBackgroundUpdates: allowBackgroundUpdates,
      );
      _scheduleReconfigure();

      controller
        ..onPause = forwardedSubscription.pause
        ..onResume = forwardedSubscription.resume
        ..onCancel = () async {
          await forwardedSubscription.cancel();
          _requests.remove(requestId);
          await _reconfigure();
        };
    });
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _streamGeneration++;
    final subscription = _nativeSubscription;
    _nativeSubscription = null;
    await subscription?.cancel();
    await _positions.close();
  }

  void _scheduleReconfigure() {
    if (_reconfigureScheduled || _disposed) return;
    _reconfigureScheduled = true;
    scheduleMicrotask(() {
      _reconfigureScheduled = false;
      unawaited(_reconfigure());
    });
  }

  Future<void> _reconfigure() async {
    if (_disposed) return;
    final settings = _combinedSettings();
    final signature = settings == null ? null : _settingsSignature(settings);
    if (signature == _activeSettingsSignature) return;

    final generation = ++_streamGeneration;
    final previousSubscription = _nativeSubscription;
    _nativeSubscription = null;
    await previousSubscription?.cancel();
    if (_disposed || generation != _streamGeneration) return;

    _activeSettingsSignature = signature;
    if (settings == null) return;

    try {
      final stream =
          positionStreamFactory?.call(settings) ??
          Geolocator.getPositionStream(locationSettings: settings);
      _nativeSubscription = stream.listen(
        (position) {
          _latestPosition = position;
          _positions.add(position);
        },
        onError: (Object error, StackTrace stackTrace) {
          _positions.addError(error, stackTrace);
        },
      );
    } catch (error, stackTrace) {
      _activeSettingsSignature = null;
      _positions.addError(error, stackTrace);
    }
  }

  LocationSettings? _combinedSettings() {
    if (_requests.isEmpty) return null;

    final settings = _requests.values
        .map((request) => request.settings)
        .toList();
    final accuracy = settings
        .map((setting) => setting.accuracy)
        .reduce(
          (current, candidate) =>
              _accuracyRank(candidate) > _accuracyRank(current)
              ? candidate
              : current,
        );
    // Use maximum distanceFilter (least frequent) but enforce minimum for battery
    final distanceFilter = settings
        .map((setting) => setting.distanceFilter)
        .reduce(
          (current, candidate) => current > candidate ? current : candidate,
        ).clamp(_minDistanceFilterMeters, 100);
    final timeLimit = _shortestDuration(
      settings.map((setting) => setting.timeLimit),
    );

    if (defaultTargetPlatform == TargetPlatform.android &&
        settings.any((setting) => setting is AndroidSettings)) {
      final androidSettings = settings.whereType<AndroidSettings>().toList();
      final hasBackgroundRequest = _requests.values.any(
        (request) => request.allowBackgroundUpdates,
      );
      final notificationConfigs = androidSettings
          .map((setting) => setting.foregroundNotificationConfig)
          .whereType<ForegroundNotificationConfig>()
          .toList();
      final intervals = <Duration>[
        ...androidSettings
            .map((setting) => setting.intervalDuration)
            .whereType<Duration>(),
        if (settings.any((setting) => setting is! AndroidSettings))
          const Duration(seconds: _minIntervalSeconds),
      ];
      return AndroidSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        timeLimit: timeLimit,
        // Use longest interval (least frequent) but enforce minimum for battery
        intervalDuration: _clampDuration(
          _longestDuration(intervals),
          Duration(seconds: _minIntervalSeconds),
          const Duration(seconds: 60),
        ),
        forceLocationManager: androidSettings.any(
          (setting) => setting.forceLocationManager,
        ),
        foregroundNotificationConfig:
            hasBackgroundRequest && notificationConfigs.isNotEmpty
            ? notificationConfigs.first
            : null,
        useMSLAltitude: androidSettings.any(
          (setting) => setting.useMSLAltitude,
        ),
      );
    }

    if (defaultTargetPlatform == TargetPlatform.iOS &&
        settings.any((setting) => setting is AppleSettings)) {
      final appleSettings = settings.whereType<AppleSettings>().toList();
      final hasBackgroundRequest = _requests.values.any(
        (request) => request.allowBackgroundUpdates,
      );
      return AppleSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        timeLimit: timeLimit,
        activityType: appleSettings.first.activityType,
        pauseLocationUpdatesAutomatically: appleSettings.every(
          (setting) => setting.pauseLocationUpdatesAutomatically,
        ),
        allowBackgroundLocationUpdates:
            hasBackgroundRequest &&
            appleSettings.any(
              (setting) => setting.allowBackgroundLocationUpdates,
            ),
        showBackgroundLocationIndicator:
            hasBackgroundRequest &&
            appleSettings.any(
              (setting) => setting.showBackgroundLocationIndicator,
            ),
      );
    }

    return LocationSettings(
      accuracy: accuracy,
      distanceFilter: distanceFilter,
      timeLimit: timeLimit,
    );
  }

  static int _accuracyRank(LocationAccuracy accuracy) => switch (accuracy) {
    LocationAccuracy.reduced => 0,
    LocationAccuracy.lowest => 1,
    LocationAccuracy.low => 2,
    LocationAccuracy.medium => 3,
    LocationAccuracy.high => 4,
    LocationAccuracy.best => 5,
    LocationAccuracy.bestForNavigation => 6,
  };

  static Duration? _shortestDuration(Iterable<Duration?> durations) {
    Duration? shortest;
    for (final duration in durations.whereType<Duration>()) {
      if (shortest == null || duration < shortest) shortest = duration;
    }
    return shortest;
  }

  static Duration _longestDuration(Iterable<Duration> durations) {
    Duration? longest;
    for (final duration in durations) {
      if (longest == null || duration > longest) longest = duration;
    }
    return longest ?? Duration(seconds: _minIntervalSeconds);
  }

  static Duration _clampDuration(Duration value, Duration min, Duration max) {
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }

  static String _settingsSignature(LocationSettings settings) => jsonEncode({
    ...settings.toJson(),
    'runtimeType': settings.runtimeType.toString(),
    'timeLimit': settings.timeLimit?.inMilliseconds,
  });
}

class _GpsRequest {
  const _GpsRequest({
    required this.settings,
    required this.allowBackgroundUpdates,
  });

  final LocationSettings settings;
  final bool allowBackgroundUpdates;
}
