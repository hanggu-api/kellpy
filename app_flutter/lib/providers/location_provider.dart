import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_config.dart';
import '../services/gps_tracking_service.dart';
import '../services/maps_service.dart';
import '../services/native_client_location_sync_service.dart';
import '../utils/app_logger.dart';
import '../utils/perf_monitor.dart';

class CurrentLocationSnapshot {
  const CurrentLocationSnapshot({
    required this.position,
    this.reverseGeocodedAddress,
  });

  final Position position;
  final ReverseGeocodedAddress? reverseGeocodedAddress;

  String? get address => reverseGeocodedAddress?.address;
}

class LocationProvider with ChangeNotifier {
  static const monitoringInterval = Duration(seconds: 10);
  static const _clientLocationRetryInterval = Duration(seconds: 5);
  static const _clientLocationSyncInterval = Duration(minutes: 1);
  static const _clientLocationRequestTimeout = Duration(seconds: 10);
  static const _positionCacheKey = 'location.last_position.v1';
  static const _cachedPositionMaxAge = Duration(minutes: 2);
  static const _currentLocationRefreshInterval = Duration(minutes: 2);
  static const _reverseGeocodeDistanceMeters = 50.0;
  static const _positionPersistInterval = Duration(minutes: 1);
  static const _positionPersistDistanceMeters = 50.0;

  Position? _position;
  Position? _lastPersistedPosition;
  ReverseGeocodedAddress? _reverseGeocodedAddress;
  double? _addressLatitude;
  double? _addressLongitude;
  Future<Position?>? _cachedPositionLoad;
  Future<CurrentLocationSnapshot>? _currentLocationRefresh;
  DateTime? _lastCurrentLocationCheckAt;
  bool _loading = false;
  bool _disposed = false;
  bool _monitoring = false;
  bool _backgroundMonitoringEnabled = false;
  bool _refreshInProgress = false;
  bool _refreshRequestedAgain = false;
  bool _clientLocationSyncEnabled = false;
  bool _clientLocationSyncInProgress = false;
  bool _clientLocationSyncRequestedAgain = false;
  bool _clientLocationPermissionRequested = false;
  String? _clientLocationSessionId;
  AppLifecycleListener? _lifecycleListener;
  Timer? _monitoringTimer;
  Timer? _clientLocationSyncTimer;
  StreamSubscription<Position>? _positionSubscription;
  Future<void>? _startFuture;
  int _monitoringGeneration = 0;
  int _trackingModeGeneration = 0;
  int _clientLocationSyncGeneration = 0;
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
    _clientLocationSyncGeneration++;
    _monitoringTimer?.cancel();
    _clientLocationSyncTimer?.cancel();
    if (_usesNativeClientLocationSync && _clientLocationSyncEnabled) {
      unawaited(_stopNativeClientLocationSync());
    }
    _lifecycleListener?.dispose();
    _lifecycleListener = null;
    final subscription = _positionSubscription;
    _positionSubscription = null;
    if (_ownsGpsService) {
      unawaited(_disposeGpsService(subscription));
    } else if (subscription != null) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

  Future<void> _disposeGpsService(
    StreamSubscription<Position>? subscription,
  ) async {
    await subscription?.cancel();
    await gpsService.dispose();
  }

  String? _error;

  Position? get position => _position;
  String? get address => _reverseGeocodedAddress?.address;
  bool get loading => _loading;
  String? get error => _error;
  bool get backgroundMonitoringEnabled => _backgroundMonitoringEnabled;

  Future<CurrentLocationSnapshot?> getCachedLocation() async {
    final previous = _position;
    final previousPersistedPosition = _lastPersistedPosition;
    final position = previous ?? await _loadPersistedPosition();
    if (position == null) return null;

    if (previous == null &&
        previousPersistedPosition == null &&
        _lifecycleState == AppLifecycleState.resumed) {
      notifyListeners();
    }
    return CurrentLocationSnapshot(
      position: position,
      reverseGeocodedAddress: _reverseGeocodedAddress,
    );
  }

  Future<CurrentLocationSnapshot> getCurrentLocation({
    bool forceRefresh = false,
    void Function(CurrentLocationSnapshot snapshot)? onCachedLocation,
    Future<ReverseGeocodedAddress?> Function(double latitude, double longitude)?
    reverseGeocode,
  }) async {
    final cached = await PerfMonitor.measure(
      'gps_cache_read',
      getCachedLocation,
      category: PerfCategory.location,
    );
    if (cached != null) onCachedLocation?.call(cached);

    final inProgress = _currentLocationRefresh;
    if (inProgress != null) return inProgress;

    final currentPosition = _position;
    final lastCheck = _lastCurrentLocationCheckAt;
    final now = DateTime.now();
    final positionAge = currentPosition == null
        ? null
        : now.difference(currentPosition.timestamp);
    final hasRecentPosition =
        positionAge != null &&
        !positionAge.isNegative &&
        positionAge < _currentLocationRefreshInterval;
    final hasRecentCheck =
        lastCheck != null &&
        now.difference(lastCheck) < _currentLocationRefreshInterval;
    if (!forceRefresh &&
        currentPosition != null &&
        (hasRecentPosition || hasRecentCheck)) {
      await _refreshAddressForPosition(
        currentPosition,
        reverseGeocode ?? reverseGeocodeFetcher,
      );
      return CurrentLocationSnapshot(
        position: currentPosition,
        reverseGeocodedAddress: _reverseGeocodedAddress,
      );
    }

    final pendingRefresh = _currentLocationRefresh;
    if (pendingRefresh != null) return pendingRefresh;

    final refresh = _refreshCurrentLocation(
      reverseGeocode ?? reverseGeocodeFetcher,
      allowRecentCachedFix: !forceRefresh,
    );
    _currentLocationRefresh = refresh;
    try {
      return await refresh;
    } finally {
      if (identical(_currentLocationRefresh, refresh)) {
        _currentLocationRefresh = null;
      }
    }
  }

  Future<Position?> getCachedPosition() async {
    final previous = _position;
    final position = previous ?? await _loadPersistedPosition();
    if (position == null ||
        DateTime.now().difference(position.timestamp) > _cachedPositionMaxAge) {
      return null;
    }
    if (previous == null && _lifecycleState == AppLifecycleState.resumed) {
      notifyListeners();
    }
    return position;
  }

  final String? Function()? tokenProvider;
  final Future<Position> Function()? currentPositionFetcher;
  final Future<Position?> Function()? lastKnownPositionFetcher;
  final Future<LocationPermission> Function()? permissionFetcher;
  final Future<void> Function(Position position)? clientLocationUploader;
  final Stream<Position> Function(LocationSettings settings)?
  positionStreamFactory;
  final Future<ReverseGeocodedAddress?> Function(
    double latitude,
    double longitude,
  )?
  reverseGeocodeFetcher;
  final NativeClientLocationSyncService _nativeClientLocationSyncService;
  final bool _usesNativeClientLocationSync;
  final GpsTrackingService gpsService;
  final bool _ownsGpsService;

  LocationProvider({
    GpsTrackingService? gpsService,
    this.tokenProvider,
    this.currentPositionFetcher,
    this.lastKnownPositionFetcher,
    this.permissionFetcher,
    this.clientLocationUploader,
    this.positionStreamFactory,
    this.reverseGeocodeFetcher,
    NativeClientLocationSyncService? nativeClientLocationSyncService,
    bool? isAndroid,
  }) : _nativeClientLocationSyncService =
           nativeClientLocationSyncService ??
           NativeClientLocationSyncService.instance,
       _usesNativeClientLocationSync =
           isAndroid ??
           (!kIsWeb && defaultTargetPlatform == TargetPlatform.android),
       _ownsGpsService =
           gpsService == null &&
           (currentPositionFetcher != null ||
               lastKnownPositionFetcher != null ||
               permissionFetcher != null ||
               positionStreamFactory != null),
       gpsService =
           gpsService ??
           ((currentPositionFetcher != null ||
                   lastKnownPositionFetcher != null ||
                   permissionFetcher != null ||
                   positionStreamFactory != null)
               ? GpsTrackingService(
                   permissionFetcher: permissionFetcher,
                   positionStreamFactory: positionStreamFactory,
                 )
               : GpsTrackingService.shared);

  Future<CurrentLocationSnapshot> _refreshCurrentLocation(
    Future<ReverseGeocodedAddress?> Function(double latitude, double longitude)?
    reverseGeocode, {
    required bool allowRecentCachedFix,
  }) async {
    try {
      final position = await getCurrentPosition(
        allowRecentCachedFix: allowRecentCachedFix,
      );
      await _refreshAddressForPosition(position, reverseGeocode);
      try {
        await _persistPosition(position);
        _lastPersistedPosition = position;
      } catch (error, stack) {
        AppLogger.warn(
          'LocationProvider',
          'Não foi possível salvar o último GPS local.',
          error: error,
          stack: stack,
        );
      }
      return CurrentLocationSnapshot(
        position: position,
        reverseGeocodedAddress: _reverseGeocodedAddress,
      );
    } finally {
      _lastCurrentLocationCheckAt = DateTime.now();
    }
  }

  Future<void> _refreshAddressForPosition(
    Position position,
    Future<ReverseGeocodedAddress?> Function(double latitude, double longitude)?
    reverseGeocode,
  ) async {
    if (reverseGeocode == null) return;

    final latitude = _addressLatitude;
    final longitude = _addressLongitude;
    if (_reverseGeocodedAddress != null &&
        latitude != null &&
        longitude != null &&
        Geolocator.distanceBetween(
              latitude,
              longitude,
              position.latitude,
              position.longitude,
            ) <
            _reverseGeocodeDistanceMeters) {
      return;
    }

    try {
      final address = await PerfMonitor.measure(
        'reverse_geocode',
        () => reverseGeocode(position.latitude, position.longitude),
        category: PerfCategory.location,
      );
      if (address == null || address.address.trim().isEmpty) return;

      _reverseGeocodedAddress = address;
      _addressLatitude = position.latitude;
      _addressLongitude = position.longitude;
      await _persistPosition(position);
      if (_lifecycleState == AppLifecycleState.resumed) notifyListeners();
    } catch (error, stack) {
      AppLogger.warn(
        'LocationProvider',
        'Não foi possível atualizar o endereço reverso; mantendo o último salvo.',
        error: error,
        stack: stack,
      );
    }
  }

  Future<Position> getCurrentPositionTransient() async {
    final fetcher = currentPositionFetcher;
    if (fetcher == null) return getCurrentPosition();
    final position = await PerfMonitor.measure(
      'gps_fix',
      fetcher,
      category: PerfCategory.location,
    );
    _position = position;
    _error = null;
    if (_lifecycleState == AppLifecycleState.resumed) notifyListeners();
    return position;
  }

  Future<Position> getCurrentPosition({
    void Function(Position position)? onRecentCachedPosition,
    bool allowRecentCachedFix = false,
  }) async {
    final positionFetcher = currentPositionFetcher;
    if (positionFetcher != null) {
      final persisted = await PerfMonitor.measure(
        'gps_cached_position_read',
        getCachedPosition,
        category: PerfCategory.location,
      );
      _publishRecentCachedPosition(persisted, onRecentCachedPosition);
      final cachedFetcher = lastKnownPositionFetcher;
      Position? lastKnown;
      if (cachedFetcher != null) {
        lastKnown = await PerfMonitor.measure(
          'gps_last_known',
          cachedFetcher,
          category: PerfCategory.location,
        );
        if (lastKnown != null &&
            (persisted == null ||
                lastKnown.timestamp.isAfter(persisted.timestamp))) {
          _publishRecentCachedPosition(lastKnown, onRecentCachedPosition);
        }
      }
      final fallbackPosition = _recentPosition(
        _newerPosition(_newerPosition(persisted, lastKnown), _position),
      );
      if (allowRecentCachedFix && fallbackPosition != null) {
        _error = null;
        if (_lifecycleState == AppLifecycleState.resumed) notifyListeners();
        return fallbackPosition;
      }
      try {
        await _recordPosition(
          await PerfMonitor.measure(
            'gps_fix',
            positionFetcher,
            category: PerfCategory.location,
          ),
        );
      } on TimeoutException {
        if (fallbackPosition == null) rethrow;
        await _recordPosition(fallbackPosition);
      } catch (_) {
        if (fallbackPosition == null) rethrow;
        await _recordPosition(fallbackPosition);
      }
      _error = null;
      if (_lifecycleState == AppLifecycleState.resumed) notifyListeners();
      return _position!;
    }

    final serviceEnabled = await PerfMonitor.measure(
      'gps_service_check',
      gpsService.isLocationServiceEnabled,
      category: PerfCategory.location,
    );
    if (!serviceEnabled) {
      throw Exception('Localização desativada');
    }

    final permission = await PerfMonitor.measure(
      'gps_permission_check',
      () async {
        var currentPermission = await gpsService.checkPermission();
        if (currentPermission == LocationPermission.denied) {
          currentPermission = await gpsService.requestPermission();
        }
        return currentPermission;
      },
      category: PerfCategory.location,
    );
    if (permission == LocationPermission.denied) {
      throw Exception('Permissão de localização negada');
    }

    if (permission == LocationPermission.deniedForever) {
      throw Exception('Permissão negada permanentemente');
    }

    // Geolocator Web does not implement getLastKnownPosition; use cached fixes
    // only on native platforms and request the browser's current GPS position.
    final persisted = await PerfMonitor.measure(
      'gps_cached_position_read',
      getCachedPosition,
      category: PerfCategory.location,
    );
    _publishRecentCachedPosition(persisted, onRecentCachedPosition);
    final lastKnown = kIsWeb
        ? null
        : await PerfMonitor.measure(
            'gps_last_known',
            () =>
                lastKnownPositionFetcher?.call() ??
                gpsService.getLastKnownPosition(),
            category: PerfCategory.location,
          );
    final fallbackPosition = _recentPosition(
      _newerPosition(persisted, lastKnown),
    );
    if (lastKnown != null &&
        (persisted == null ||
            lastKnown.timestamp.isAfter(persisted.timestamp))) {
      _publishRecentCachedPosition(lastKnown, onRecentCachedPosition);
    }
    if (allowRecentCachedFix && fallbackPosition != null) {
      _error = null;
      if (_lifecycleState == AppLifecycleState.resumed) notifyListeners();
      return fallbackPosition;
    }
    try {
      _position = await PerfMonitor.measure(
        'gps_fix',
        () => gpsService.getCurrentPosition(
          settings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            distanceFilter: 25,
            timeLimit: Duration(seconds: 8),
          ),
        ),
        category: PerfCategory.location,
      );
    } on TimeoutException {
      if (fallbackPosition == null) rethrow;
      _position = fallbackPosition;
    } catch (_) {
      if (fallbackPosition == null) rethrow;
      _position = fallbackPosition;
    }
    await PerfMonitor.measure(
      'gps_position_persist',
      () => _recordPosition(_position!),
      category: PerfCategory.location,
    );
    _error = null;
    if (_lifecycleState == AppLifecycleState.resumed) notifyListeners();
    return _position!;
  }

  Position? _newerPosition(Position? first, Position? second) {
    if (first == null) return second;
    if (second == null || !second.timestamp.isAfter(first.timestamp)) {
      return first;
    }
    return second;
  }

  Position? _recentPosition(Position? position) {
    if (position == null ||
        DateTime.now().difference(position.timestamp) > _cachedPositionMaxAge) {
      return null;
    }
    return position;
  }

  void _publishRecentCachedPosition(
    Position? position,
    void Function(Position)? onRecentCachedPosition,
  ) {
    if (position == null ||
        DateTime.now().difference(position.timestamp) > _cachedPositionMaxAge) {
      return;
    }

    final previous = _position;
    final changed =
        previous == null ||
        previous.latitude != position.latitude ||
        previous.longitude != position.longitude ||
        previous.timestamp != position.timestamp;
    _position = position;
    _error = null;
    if (changed && _lifecycleState == AppLifecycleState.resumed) {
      notifyListeners();
    }
    onRecentCachedPosition?.call(position);
    unawaited(_recordPosition(position));
  }

  Future<Position?> _loadPersistedPosition() async {
    final previous = _lastPersistedPosition;
    if (previous != null) return previous;

    final inProgress = _cachedPositionLoad;
    if (inProgress != null) return inProgress;

    final load = _readPersistedPosition();
    _cachedPositionLoad = load;
    try {
      return await load;
    } finally {
      if (identical(_cachedPositionLoad, load)) _cachedPositionLoad = null;
    }
  }

  Future<Position?> _readPersistedPosition() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final encoded = preferences.getString(_positionCacheKey);
      if (encoded == null) return null;

      try {
        final decoded = jsonDecode(encoded);
        if (decoded is! Map) throw const FormatException('Formato inválido');
        final data = Map<String, dynamic>.from(decoded);
        final latitude = data['latitude'];
        final longitude = data['longitude'];
        final timestamp = DateTime.tryParse(data['timestamp'] as String? ?? '');
        if (latitude is! num ||
            longitude is! num ||
            timestamp == null ||
            !latitude.toDouble().isFinite ||
            !longitude.toDouble().isFinite ||
            latitude < -90 ||
            latitude > 90 ||
            longitude < -180 ||
            longitude > 180) {
          throw const FormatException('Coordenadas inválidas');
        }

        final position = Position(
          latitude: latitude.toDouble(),
          longitude: longitude.toDouble(),
          timestamp: timestamp,
          accuracy: (data['accuracy'] as num?)?.toDouble() ?? 0,
          altitude: (data['altitude'] as num?)?.toDouble() ?? 0,
          altitudeAccuracy: (data['altitudeAccuracy'] as num?)?.toDouble() ?? 0,
          heading: (data['heading'] as num?)?.toDouble() ?? 0,
          headingAccuracy: (data['headingAccuracy'] as num?)?.toDouble() ?? 0,
          speed: (data['speed'] as num?)?.toDouble() ?? 0,
          speedAccuracy: (data['speedAccuracy'] as num?)?.toDouble() ?? 0,
        );

        final rawAddress = data['reverseGeocodedAddress'];
        if (rawAddress is Map) {
          _reverseGeocodedAddress = ReverseGeocodedAddress.fromJson(
            Map<String, dynamic>.from(rawAddress),
          );
        } else {
          _reverseGeocodedAddress = null;
        }
        final addressLatitude = data['addressLatitude'];
        final addressLongitude = data['addressLongitude'];
        if (addressLatitude is num &&
            addressLongitude is num &&
            addressLatitude.toDouble().isFinite &&
            addressLongitude.toDouble().isFinite &&
            addressLatitude >= -90 &&
            addressLatitude <= 90 &&
            addressLongitude >= -180 &&
            addressLongitude <= 180) {
          _addressLatitude = addressLatitude.toDouble();
          _addressLongitude = addressLongitude.toDouble();
        } else {
          _addressLatitude = null;
          _addressLongitude = null;
        }

        if (DateTime.now().difference(timestamp) <= _cachedPositionMaxAge) {
          _position = position;
        }
        _lastPersistedPosition = position;
        return position;
      } catch (error, stack) {
        AppLogger.warn(
          'LocationProvider',
          'Cache local de GPS inválido; removendo.',
          error: error,
          stack: stack,
        );
        await preferences.remove(_positionCacheKey);
        return null;
      }
    } catch (error, stack) {
      AppLogger.warn(
        'LocationProvider',
        'Não foi possível ler o cache local de GPS.',
        error: error,
        stack: stack,
      );
      return null;
    }
  }

  Future<void> _recordPosition(Position position) async {
    PerfMonitor.countEvent('gps.location_provider.position_recorded');
    _position = position;
    final previous = _lastPersistedPosition;
    final shouldPersist =
        previous == null ||
        DateTime.now().difference(previous.timestamp) >=
            _positionPersistInterval ||
        Geolocator.distanceBetween(
              previous.latitude,
              previous.longitude,
              position.latitude,
              position.longitude,
            ) >=
            _positionPersistDistanceMeters;
    if (!shouldPersist) return;

    _lastPersistedPosition = position;
    try {
      await _persistPosition(position);
    } catch (error, stack) {
      if (identical(_lastPersistedPosition, position)) {
        _lastPersistedPosition = previous;
      }
      AppLogger.warn(
        'LocationProvider',
        'Não foi possível salvar a posição GPS local.',
        error: error,
        stack: stack,
      );
    }
  }

  Future<void> _persistPosition(Position position) async {
    final address = _reverseGeocodedAddress;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _positionCacheKey,
      jsonEncode({
        'latitude': position.latitude,
        'longitude': position.longitude,
        'timestamp': position.timestamp.toIso8601String(),
        'accuracy': position.accuracy,
        'altitude': position.altitude,
        'altitudeAccuracy': position.altitudeAccuracy,
        'heading': position.heading,
        'headingAccuracy': position.headingAccuracy,
        'speed': position.speed,
        'speedAccuracy': position.speedAccuracy,
        'addressLatitude': _addressLatitude,
        'addressLongitude': _addressLongitude,
        'reverseGeocodedAddress': address == null
            ? null
            : {
                'address': address.address,
                'components': {
                  'street': address.street,
                  'number': address.number,
                  'city': address.city,
                  'state': address.state,
                  'postalCode': address.postalCode,
                },
              },
      }),
    );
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
    try {
      await getCurrentLocation();
    } on TimeoutException catch (error, stack) {
      AppLogger.warn(
        'LocationProvider',
        'O primeiro fix GPS demorou; o monitoramento continuará tentando.',
        error: error,
        stack: stack,
      );
    }
    if (_disposed || generation != _monitoringGeneration) return;

    final permission =
        await (permissionFetcher?.call() ?? gpsService.checkPermission());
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
    _ensureLifecycleListener();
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
    _releaseLifecycleListenerIfIdle();
    final subscription = _positionSubscription;
    _positionSubscription = null;
    await subscription?.cancel();
  }

  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (_clientLocationSyncEnabled) {
      if (state == AppLifecycleState.resumed) {
        _clientLocationSyncTimer?.cancel();
        _clientLocationSyncTimer = null;
        unawaited(_syncClientLocation(_clientLocationSyncGeneration));
      } else {
        _clientLocationSyncTimer?.cancel();
        _clientLocationSyncTimer = null;
        if (_usesNativeClientLocationSync) {
          unawaited(_stopNativeClientLocationSync());
        }
      }
    }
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
      _monitoringTimer = Timer.periodic(monitoringInterval, (_) {
        PerfMonitor.countEvent('timer.location_provider.monitor_tick');
        unawaited(_refreshMonitoredPosition());
      });
      return;
    }

    if (!_backgroundMonitoringEnabled) return;
    try {
      _positionSubscription = gpsService
          .watch(
            settings: _backgroundLocationSettings,
            allowBackgroundUpdates: true,
          )
          .listen(
            (position) {
              PerfMonitor.countEvent('gps.location_provider.stream_update');
              unawaited(_recordPosition(position));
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

  void synchronizeClientLocation({required bool enabled, String? sessionId}) {
    if (_disposed) return;
    final shouldEnable = enabled && sessionId != null && sessionId.isNotEmpty;
    final nextSessionId = shouldEnable ? sessionId : null;
    if (_clientLocationSyncEnabled == shouldEnable &&
        _clientLocationSessionId == nextSessionId) {
      return;
    }

    final sessionChanged = _clientLocationSessionId != nextSessionId;
    final generation = ++_clientLocationSyncGeneration;
    _clientLocationSyncTimer?.cancel();
    _clientLocationSyncTimer = null;
    _clientLocationSyncEnabled = shouldEnable;
    _clientLocationSessionId = nextSessionId;
    _clientLocationPermissionRequested = false;

    if (sessionChanged || !shouldEnable) {
      _nativeClientLocationSyncService.clearResult();
    }

    if (!shouldEnable) {
      if (_usesNativeClientLocationSync) {
        unawaited(_stopNativeClientLocationSync());
      }
      _releaseLifecycleListenerIfIdle();
      return;
    }

    _ensureLifecycleListener();
    if (_lifecycleState == AppLifecycleState.resumed) {
      unawaited(_syncClientLocation(generation));
    }
  }

  Future<void> _syncClientLocation(int generation) async {
    if (!_clientLocationSyncEnabled ||
        _disposed ||
        _lifecycleState != AppLifecycleState.resumed ||
        generation != _clientLocationSyncGeneration) {
      return;
    }
    if (_clientLocationSyncInProgress) {
      _clientLocationSyncRequestedAgain = true;
      return;
    }

    _clientLocationSyncInProgress = true;
    Duration? nextDelay = _clientLocationRetryInterval;
    try {
      var permission =
          await (permissionFetcher?.call() ?? gpsService.checkPermission());
      if (!_isCurrentClientLocationSync(generation)) return;

      if (permission == LocationPermission.denied &&
          !_clientLocationPermissionRequested) {
        _clientLocationPermissionRequested = true;
        permission = await gpsService.requestPermission();
        if (!_isCurrentClientLocationSync(generation)) return;
      } else {
        _clientLocationPermissionRequested = true;
      }

      if (permission == LocationPermission.deniedForever) {
        AppLogger.warn(
          'LocationProvider',
          'A permissão de localização foi negada permanentemente; '
              'ative-a nas configurações para sincronizar a posição.',
        );
        nextDelay = null;
        return;
      }
      if (permission == LocationPermission.denied) {
        AppLogger.warn(
          'LocationProvider',
          'Permissão de localização negada; aguardando nova tentativa.',
        );
        return;
      }

      if (_usesNativeClientLocationSync) {
        await _nativeClientLocationSyncService.start(
          apiBaseUrl: ApiConfig.baseUrl,
        );
        if (!_isCurrentClientLocationSync(generation)) {
          await _nativeClientLocationSyncService.stop();
          return;
        }
        PerfMonitor.countEvent(
          'gps.location_provider.native_client_sync_started',
        );
        nextDelay = null;
        return;
      }

      final position = await getCurrentPosition();
      if (!_isCurrentClientLocationSync(generation)) return;
      await (clientLocationUploader?.call(position) ??
          _uploadClientLocation(position));
      if (!_isCurrentClientLocationSync(generation)) return;

      PerfMonitor.countEvent('gps.location_provider.client_sync_success');
      nextDelay = _clientLocationSyncInterval;
    } catch (error, stack) {
      AppLogger.warn(
        'LocationProvider',
        'Não foi possível sincronizar a localização do cliente.',
        error: error,
        stack: stack,
      );
    } finally {
      _clientLocationSyncInProgress = false;
      final shouldRunAgain = _clientLocationSyncRequestedAgain;
      _clientLocationSyncRequestedAgain = false;
      if (shouldRunAgain &&
          _isCurrentClientLocationSync(_clientLocationSyncGeneration)) {
        unawaited(_syncClientLocation(_clientLocationSyncGeneration));
      } else if (nextDelay != null) {
        _scheduleClientLocationSync(generation, nextDelay);
      }
    }
  }

  bool _isCurrentClientLocationSync(int generation) =>
      !_disposed &&
      _clientLocationSyncEnabled &&
      _lifecycleState == AppLifecycleState.resumed &&
      generation == _clientLocationSyncGeneration;

  void _scheduleClientLocationSync(int generation, Duration delay) {
    if (!_isCurrentClientLocationSync(generation)) return;
    _clientLocationSyncTimer?.cancel();
    _clientLocationSyncTimer = Timer(delay, () {
      _clientLocationSyncTimer = null;
      unawaited(_syncClientLocation(generation));
    });
  }

  Future<void> _stopNativeClientLocationSync() async {
    try {
      await _nativeClientLocationSyncService.stop();
    } catch (error, stack) {
      AppLogger.warn(
        'LocationProvider',
        'Não foi possível encerrar a sincronização nativa da localização.',
        error: error,
        stack: stack,
      );
    }
  }

  Future<void> _uploadClientLocation(Position position) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) {
      final error = StateError(
        'Sessão do cliente indisponível para sincronizar GPS.',
      );
      _nativeClientLocationSyncService.recordResult(
        ClientLocationSyncResult.failure(error),
      );
      throw error;
    }

    final payload = <String, Object?>{
      'lat': position.latitude,
      'lng': position.longitude,
      'accuracyM': position.accuracy,
      'capturedAt': position.timestamp.toUtc().toIso8601String(),
    };
    var resultRecorded = false;
    try {
      final response = await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/users/me/location'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(payload),
          )
          .timeout(_clientLocationRequestTimeout);
      final decoded = jsonDecode(response.body);
      final accepted =
          response.statusCode == 200 &&
          decoded is Map &&
          decoded['accepted'] == true;
      final persisted =
          accepted &&
          (decoded['updated'] is bool ? decoded['updated'] as bool : true);
      final error = response.statusCode != 200
          ? 'O servidor recusou a localização do cliente '
                '(HTTP ${response.statusCode}).'
          : accepted
          ? null
          : 'O servidor não confirmou a localização do cliente.';
      _nativeClientLocationSyncService.recordResult(
        ClientLocationSyncResult(
          timestampMilliseconds: position.timestamp.millisecondsSinceEpoch,
          accepted: accepted,
          locationStatePersisted: persisted,
          retryable: !accepted,
          error: error,
          sentPayload: payload,
          backendResponse: decoded,
          httpStatusCode: response.statusCode,
        ),
      );
      resultRecorded = true;

      if (response.statusCode != 200) {
        throw StateError(error!);
      }
      if (!accepted) {
        throw const FormatException(
          'Resposta inválida ao sincronizar localização do cliente.',
        );
      }
    } catch (error) {
      if (!resultRecorded) {
        _nativeClientLocationSyncService.recordResult(
          ClientLocationSyncResult.failure(error, sentPayload: payload),
        );
      }
      rethrow;
    }
  }

  void _ensureLifecycleListener() {
    _lifecycleListener ??= AppLifecycleListener(
      onStateChange: didChangeAppLifecycleState,
    );
  }

  void _releaseLifecycleListenerIfIdle() {
    if (_monitoring || _clientLocationSyncEnabled) return;
    _lifecycleListener?.dispose();
    _lifecycleListener = null;
  }

  LocationSettings get _backgroundLocationSettings {
    if (kIsWeb) {
      return const LocationSettings(
        accuracy: LocationAccuracy.medium,
        distanceFilter: 50,
      );
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.medium,
        distanceFilter: 50,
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
        accuracy: LocationAccuracy.medium,
        distanceFilter: 50,
        activityType: ActivityType.otherNavigation,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: true,
        showBackgroundLocationIndicator: true,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.medium,
      distanceFilter: 50,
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
