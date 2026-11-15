import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../utils/app_logger.dart';

class LocationProvider with ChangeNotifier {
  static const monitoringInterval = Duration(seconds: 10);

  Position? _position;
  bool _loading = false;
  bool _disposed = false;
  bool _monitoring = false;
  bool _backgroundMonitoringEnabled = false;
  bool _refreshInProgress = false;
  bool _refreshRequestedAgain = false;
  AppLifecycleListener? _lifecycleListener;
  Timer? _monitoringTimer;
  StreamSubscription<Position>? _positionSubscription;
  Future<void>? _startFuture;
  int _monitoringGeneration = 0;
  int _trackingModeGeneration = 0;
  AppLifecycleState _lifecycleState =
      WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _monitoringGeneration++;
    _trackingModeGeneration++;
    _monitoringTimer?.cancel();
    _lifecycleListener?.dispose();
    _lifecycleListener = null;
    final subscription = _positionSubscription;
    _positionSubscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    super.dispose();
  }

  String? _error;

  Position? get position => _position;
  bool get loading => _loading;
  String? get error => _error;
  bool get backgroundMonitoringEnabled => _backgroundMonitoringEnabled;

  final String? Function()? tokenProvider;
  final Future<Position> Function()? currentPositionFetcher;
  final Future<LocationPermission> Function()? permissionFetcher;
  final Stream<Position> Function(LocationSettings settings)?
  positionStreamFactory;

  LocationProvider({
    this.tokenProvider,
    this.currentPositionFetcher,
    this.permissionFetcher,
    this.positionStreamFactory,
  });

  Future<Position> getCurrentPosition() async {
    final positionFetcher = currentPositionFetcher;
    if (positionFetcher != null) {
      _position = await positionFetcher();
      _error = null;
      if (_lifecycleState == AppLifecycleState.resumed) notifyListeners();
      return _position!;
    }

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception('Localização desativada');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw Exception('Permissão de localização negada');
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw Exception('Permissão negada permanentemente');
    }

    // Geolocator Web does not implement getLastKnownPosition; use cached fixes
    // only on native platforms and request the browser's current GPS position.
    final lastKnown = kIsWeb ? null : await Geolocator.getLastKnownPosition();
    try {
      _position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 0,
          timeLimit: Duration(seconds: 8),
        ),
      );
    } on TimeoutException {
      if (lastKnown == null ||
          DateTime.now().difference(lastKnown.timestamp) >
              const Duration(minutes: 2)) {
        rethrow;
      }
      _position = lastKnown;
    } catch (_) {
      if (lastKnown == null ||
          DateTime.now().difference(lastKnown.timestamp) >
              const Duration(minutes: 2)) {
        rethrow;
      }
      _position = lastKnown;
    }
    _error = null;
    if (_lifecycleState == AppLifecycleState.resumed) notifyListeners();
    return _position!;
  }

  Future<void> startMonitoring() async {
    if (_monitoring || _disposed) return;
    final inProgress = _startFuture;
    if (inProgress != null) return inProgress;

    final startFuture = _startMonitoring();
    _startFuture = startFuture;
    try {
      await startFuture;
    } finally {
      if (identical(_startFuture, startFuture)) _startFuture = null;
    }
  }

  Future<void> _startMonitoring() async {
    final generation = ++_monitoringGeneration;
    await getCurrentPosition();
    if (_disposed || generation != _monitoringGeneration) return;

    final permission =
        await (permissionFetcher?.call() ?? Geolocator.checkPermission());
    if (_disposed || generation != _monitoringGeneration) return;
    _backgroundMonitoringEnabled =
        !kIsWeb && permission == LocationPermission.always;
    if (!kIsWeb && !_backgroundMonitoringEnabled) {
      AppLogger.warn(
        'LocationProvider',
        'A localização em segundo plano não está autorizada; '
            'as atualizações serão retomadas quando o app voltar ao primeiro plano.',
      );
    }

    _monitoring = true;
    _lifecycleListener = AppLifecycleListener(
      onStateChange: didChangeAppLifecycleState,
    );
    await _updateTrackingMode();
  }

  Future<void> stopMonitoring() async {
    _monitoringGeneration++;
    _trackingModeGeneration++;
    _startFuture = null;
    _monitoring = false;
    _backgroundMonitoringEnabled = false;
    _monitoringTimer?.cancel();
    _monitoringTimer = null;
    _lifecycleListener?.dispose();
    _lifecycleListener = null;
    final subscription = _positionSubscription;
    _positionSubscription = null;
    await subscription?.cancel();
  }

  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (!_monitoring) return;

    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshMonitoredPosition());
      unawaited(_updateTrackingMode());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_updateTrackingMode());
    } else {
      _monitoringTimer?.cancel();
      _monitoringTimer = null;
    }
  }

  Future<void> _updateTrackingMode() async {
    final generation = ++_trackingModeGeneration;
    _monitoringTimer?.cancel();
    _monitoringTimer = null;
    final previousSubscription = _positionSubscription;
    _positionSubscription = null;
    await previousSubscription?.cancel();
    if (!_monitoring || _disposed || generation != _trackingModeGeneration) {
      return;
    }

    if (_lifecycleState == AppLifecycleState.resumed) {
      _monitoringTimer = Timer.periodic(
        monitoringInterval,
        (_) => unawaited(_refreshMonitoredPosition()),
      );
      return;
    }

    if (!_backgroundMonitoringEnabled) return;
    try {
      final stream =
          positionStreamFactory?.call(_backgroundLocationSettings) ??
          Geolocator.getPositionStream(
            locationSettings: _backgroundLocationSettings,
          );
      _positionSubscription = stream.listen(
        (position) {
          _position = position;
          _error = null;
        },
        onError: (Object error, StackTrace stack) {
          _recordMonitoringError(error, stack);
        },
      );
    } catch (error, stack) {
      _recordMonitoringError(error, stack);
    }
  }

  LocationSettings get _backgroundLocationSettings {
    if (kIsWeb) {
      return const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
      );
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        intervalDuration: monitoringInterval,
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Localização em atualização',
          notificationText:
              'O Killpy atualiza sua localização em segundo plano.',
          notificationChannelName: 'Localização em segundo plano',
          setOngoing: true,
        ),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        activityType: ActivityType.otherNavigation,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: true,
        showBackgroundLocationIndicator: true,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
    );
  }

  Future<void> _refreshMonitoredPosition() async {
    if (!_monitoring || _disposed) return;
    if (_refreshInProgress) {
      _refreshRequestedAgain = true;
      return;
    }

    _refreshInProgress = true;
    try {
      do {
        _refreshRequestedAgain = false;
        try {
          await getCurrentPosition();
        } catch (error, stack) {
          _recordMonitoringError(error, stack);
        }
      } while (_refreshRequestedAgain && _monitoring && !_disposed);
    } finally {
      _refreshInProgress = false;
    }
  }

  void _recordMonitoringError(Object error, StackTrace stack) {
    _error = error.toString();
    AppLogger.warn(
      'LocationProvider',
      'Não foi possível atualizar a localização monitorada.',
      error: error,
      stack: stack,
    );
    if (_lifecycleState == AppLifecycleState.resumed) notifyListeners();
  }

  Future<void> updateLocation(double lat, double lng) =>
      updateProviderLocation(lat: lat, lng: lng);

  Future<void> updateProviderLocation({
    required double lat,
    required double lng,
    double? heading,
    double? speedKmh,
  }) async {
    _loading = true;
    notifyListeners();

    try {
      final token = tokenProvider?.call();
      if (token == null || token.isEmpty) throw Exception('Sessão expirada');
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/providers/location'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'lat': lat,
          'lng': lng,
          'heading': ?heading,
          'speedKmh': ?speedKmh,
        }),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Falha ao atualizar localização');
      }
    } finally {
      _loading = false;
      notifyListeners();
    }
  }
}
