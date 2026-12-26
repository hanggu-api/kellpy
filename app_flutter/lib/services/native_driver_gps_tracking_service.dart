import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

class NativeDriverGpsSyncResult {
  const NativeDriverGpsSyncResult({
    required this.timestampMilliseconds,
    required this.accepted,
    required this.locationStatePersisted,
    required this.retryable,
    this.error,
    this.nativeSyncIntervalSeconds,
    this.sentPayload,
    this.backendResponse,
    this.httpStatusCode,
  });

  final int timestampMilliseconds;
  final bool accepted;
  final bool locationStatePersisted;
  final bool retryable;
  final String? error;
  final int? nativeSyncIntervalSeconds;
  final Map<String, Object?>? sentPayload;
  final Object? backendResponse;
  final int? httpStatusCode;
}

class NativeDriverGpsTrackingService {
  NativeDriverGpsTrackingService({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    Stream<Object?> Function()? positionEventStream,
    this.fixTimeout = const Duration(seconds: 20),
  }) : _methodChannel =
           methodChannel ??
           const MethodChannel('com.flowai.app/driver_location'),
       _positionEventStream =
           positionEventStream?.call() ??
           (eventChannel ??
                   const EventChannel('com.flowai.app/driver_location/events'))
               .receiveBroadcastStream()
               .cast<Object?>();

  final MethodChannel _methodChannel;
  final Stream<Object?> _positionEventStream;
  final Duration fixTimeout;
  final StreamController<Position> _positions =
      StreamController<Position>.broadcast();
  final StreamController<NativeDriverGpsSyncResult> _syncResults =
      StreamController<NativeDriverGpsSyncResult>.broadcast();
  final Map<int, NativeDriverGpsSyncResult> _recentSyncResults =
      <int, NativeDriverGpsSyncResult>{};

  StreamSubscription<Object?>? _eventSubscription;
  Future<void>? _startFuture;
  Position? _latestPosition;
  String? _apiBaseUrl;
  String? _accessToken;
  bool? _activeTripMode;
  int? _trackingIntervalSeconds;
  bool _started = false;
  bool _disposed = false;

  static const _maximumFixAge = Duration(seconds: 45);

  Stream<Position> get positions => _positions.stream;
  Stream<NativeDriverGpsSyncResult> get syncResults => _syncResults.stream;
  Position? get latestPosition => _latestPosition;
  bool get isTracking => _started;

  Future<void> start({
    required bool activeTrip,
    int intervalSeconds = 10,
    required String apiBaseUrl,
    required String accessToken,
  }) async {
    if (_disposed) {
      throw StateError('Native driver GPS service is disposed.');
    }
    _validateApiConfiguration(apiBaseUrl, accessToken);

    final pendingStart = _startFuture;
    if (pendingStart != null) {
      await pendingStart;
      if (_started) {
        await updateTrackingMode(
          activeTrip: activeTrip,
          intervalSeconds: intervalSeconds,
          apiBaseUrl: apiBaseUrl,
          accessToken: accessToken,
        );
      }
      return;
    }

    if (_started) {
      await updateTrackingMode(
        activeTrip: activeTrip,
        intervalSeconds: intervalSeconds,
        apiBaseUrl: apiBaseUrl,
        accessToken: accessToken,
      );
      return;
    }

    final startFuture = _start(
      activeTrip: activeTrip,
      intervalSeconds: intervalSeconds,
      apiBaseUrl: apiBaseUrl,
      accessToken: accessToken,
    );
    _startFuture = startFuture;
    try {
      await startFuture;
    } finally {
      if (identical(_startFuture, startFuture)) _startFuture = null;
    }
  }

  Future<Position> startAndWaitForFix({
    required bool activeTrip,
    int intervalSeconds = 10,
    required String apiBaseUrl,
    required String accessToken,
  }) async {
    await start(
      activeTrip: activeTrip,
      intervalSeconds: intervalSeconds,
      apiBaseUrl: apiBaseUrl,
      accessToken: accessToken,
    );
    return getCurrentPosition();
  }

  Future<void> updateTrackingMode({
    required bool activeTrip,
    int intervalSeconds = 10,
    required String apiBaseUrl,
    required String accessToken,
  }) async {
    if (_disposed) {
      throw StateError('Native driver GPS service is disposed.');
    }
    _validateApiConfiguration(apiBaseUrl, accessToken);
    final interval = _clampInterval(intervalSeconds);
    if (!_started) {
      await start(
        activeTrip: activeTrip,
        intervalSeconds: interval,
        apiBaseUrl: apiBaseUrl,
        accessToken: accessToken,
      );
      return;
    }
    final normalizedApiBaseUrl = _normalizeApiBaseUrl(apiBaseUrl);
    if (_activeTripMode == activeTrip &&
        _trackingIntervalSeconds == interval &&
        _apiBaseUrl == normalizedApiBaseUrl &&
        _accessToken == accessToken) {
      return;
    }
    await _methodChannel.invokeMethod<void>('updateMode', {
      'activeTrip': activeTrip,
      'intervalSeconds': interval,
      'apiBaseUrl': normalizedApiBaseUrl,
      'accessToken': accessToken,
    });
    _activeTripMode = activeTrip;
    _trackingIntervalSeconds = interval;
    _apiBaseUrl = normalizedApiBaseUrl;
    _accessToken = accessToken;
  }

  Future<NativeDriverGpsSyncResult> waitForSync(
    Position position, {
    required bool requireLocationStatePersisted,
  }) {
    if (_disposed) {
      return Future.error(StateError('Native driver GPS service is disposed.'));
    }
    final timestamp = position.timestamp.millisecondsSinceEpoch;
    final cachedResult = _recentSyncResults.values
        .where((result) => result.timestampMilliseconds >= timestamp)
        .fold<NativeDriverGpsSyncResult?>(
          null,
          (latest, result) =>
              latest == null ||
                  result.timestampMilliseconds > latest.timestampMilliseconds
              ? result
              : latest,
        );
    if (cachedResult != null && !cachedResult.retryable) {
      return _completeSyncWait(cachedResult, requireLocationStatePersisted);
    }

    final result = Completer<NativeDriverGpsSyncResult>();
    late final StreamSubscription<NativeDriverGpsSyncResult> subscription;
    final timer = Timer(fixTimeout, () {
      if (!result.isCompleted) {
        result.completeError(
          TimeoutException(
            'Tempo limite para confirmar o envio da localização.',
            fixTimeout,
          ),
        );
      }
    });
    subscription = _syncResults.stream.listen((syncResult) {
      if (syncResult.timestampMilliseconds < timestamp ||
          syncResult.retryable ||
          result.isCompleted) {
        return;
      }
      _completeSyncWait(
        syncResult,
        requireLocationStatePersisted,
      ).then(result.complete, onError: result.completeError);
    });
    return result.future.whenComplete(() async {
      timer.cancel();
      await subscription.cancel();
    });
  }

  Future<Position> getCurrentPosition({bool forceRefresh = false}) {
    if (_disposed) {
      return Future.error(StateError('Native driver GPS service is disposed.'));
    }
    final latest = _latestPosition;
    if (!forceRefresh && latest != null && _isFresh(latest)) {
      return Future<Position>.value(latest);
    }
    final result = Completer<Position>();
    Object? lastError;
    StackTrace? lastErrorStack;
    late final StreamSubscription<Position> subscription;
    final timer = Timer(fixTimeout, () {
      if (result.isCompleted) return;
      if (lastError == null) {
        result.completeError(
          TimeoutException(
            'Tempo limite para obter uma posição GPS.',
            fixTimeout,
          ),
        );
      } else {
        result.completeError(lastError!, lastErrorStack);
      }
    });
    subscription = _positions.stream.listen(
      (position) {
        if (!result.isCompleted && _isFresh(position)) {
          result.complete(position);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (error is! FormatException && !result.isCompleted) {
          result.completeError(error, stackTrace);
          return;
        }
        lastError = error;
        lastErrorStack = stackTrace;
      },
      onDone: () {
        if (!result.isCompleted) {
          result.completeError(
            StateError('O fluxo de localização nativa foi encerrado.'),
          );
        }
      },
    );
    return result.future.whenComplete(() async {
      timer.cancel();
      await subscription.cancel();
    });
  }

  Future<void> stop() async {
    if (_disposed) return;
    final pendingStart = _startFuture;
    if (pendingStart != null) await pendingStart;
    if (!_started) return;
    await _methodChannel.invokeMethod<void>('stop');
    _started = false;
    _activeTripMode = null;
    _trackingIntervalSeconds = null;
    _latestPosition = null;
    _apiBaseUrl = null;
    _accessToken = null;
    _recentSyncResults.clear();
    final subscription = _eventSubscription;
    _eventSubscription = null;
    await subscription?.cancel();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    try {
      await stop();
    } finally {
      _disposed = true;
      await _positions.close();
      await _syncResults.close();
    }
  }

  Future<void> _start({
    required bool activeTrip,
    required int intervalSeconds,
    required String apiBaseUrl,
    required String accessToken,
  }) async {
    _eventSubscription ??= _positionEventStream.listen(
      _handlePositionEvent,
      onError: (Object error, StackTrace stackTrace) {
        _positions.addError(error, stackTrace);
      },
    );
    try {
      await _methodChannel.invokeMethod<void>('start', {
        'activeTrip': activeTrip,
        'intervalSeconds': _clampInterval(intervalSeconds),
        'apiBaseUrl': _normalizeApiBaseUrl(apiBaseUrl),
        'accessToken': accessToken,
      });
      _started = true;
      _activeTripMode = activeTrip;
      _trackingIntervalSeconds = _clampInterval(intervalSeconds);
      _apiBaseUrl = _normalizeApiBaseUrl(apiBaseUrl);
      _accessToken = accessToken;
    } catch (_) {
      final subscription = _eventSubscription;
      _eventSubscription = null;
      await subscription?.cancel();
      rethrow;
    }
  }

  void _handlePositionEvent(Object? event) {
    try {
      if (event is! Map) {
        throw const FormatException('Evento de GPS nativo inválido.');
      }
      final data = event.map<String, Object?>(
        (key, value) => MapEntry(key.toString(), value),
      );
      if (data['event'] == 'sync_result') {
        _handleSyncResult(data);
        return;
      }
      final timestampValue = data['timestamp'];
      if (timestampValue is! num || !timestampValue.isFinite) {
        throw const FormatException('Horário do GPS nativo inválido.');
      }
      final position = Position(
        latitude: _number(data, 'latitude'),
        longitude: _number(data, 'longitude'),
        timestamp: DateTime.fromMillisecondsSinceEpoch(
          timestampValue.toInt(),
          isUtc: true,
        ),
        accuracy: _number(data, 'accuracy'),
        altitude: _number(data, 'altitude'),
        altitudeAccuracy: _number(data, 'altitudeAccuracy'),
        heading: _number(data, 'heading'),
        headingAccuracy: _number(data, 'headingAccuracy'),
        speed: _number(data, 'speed'),
        speedAccuracy: _number(data, 'speedAccuracy'),
      );
      if (position.latitude < -90 ||
          position.latitude > 90 ||
          position.longitude < -180 ||
          position.longitude > 180 ||
          position.accuracy < 0 ||
          !_isFresh(position)) {
        throw const FormatException(
          'A localização nativa está inválida ou desatualizada.',
        );
      }
      _latestPosition = position;
      _positions.add(position);
    } catch (error, stackTrace) {
      _positions.addError(error, stackTrace);
    }
  }

  void _handleSyncResult(Map<String, Object?> data) {
    final timestampValue = data['timestamp'];
    final acceptedValue = data['accepted'];
    final persistedValue = data['locationStatePersisted'];
    final retryableValue = data['retryable'];
    final intervalValue = data['nativeSyncIntervalSeconds'];
    final errorValue = data['error'];
    final httpStatusValue = data['httpStatusCode'];
    if (timestampValue is! num ||
        !timestampValue.isFinite ||
        acceptedValue is! bool ||
        persistedValue is! bool ||
        retryableValue is! bool ||
        (intervalValue != null &&
            (intervalValue is! num ||
                !intervalValue.isFinite ||
                intervalValue < 1 ||
                intervalValue > 60)) ||
        (errorValue != null && errorValue is! String) ||
        (httpStatusValue != null &&
            (httpStatusValue is! num ||
                !httpStatusValue.isFinite ||
                httpStatusValue < 100 ||
                httpStatusValue > 599 ||
                httpStatusValue.toInt() != httpStatusValue))) {
      throw const FormatException('Confirmação de sincronização inválida.');
    }
    final syncResult = NativeDriverGpsSyncResult(
      timestampMilliseconds: timestampValue.toInt(),
      accepted: acceptedValue,
      locationStatePersisted: persistedValue,
      retryable: retryableValue,
      error: errorValue as String?,
      nativeSyncIntervalSeconds: intervalValue is num
          ? intervalValue.toInt()
          : null,
      sentPayload: _decodeJsonObject(data['sentPayload'], 'sentPayload'),
      backendResponse: _decodeJsonValue(data['backendResponse']),
      httpStatusCode: httpStatusValue is num ? httpStatusValue.toInt() : null,
    );
    _recentSyncResults[syncResult.timestampMilliseconds] = syncResult;
    while (_recentSyncResults.length > 32) {
      _recentSyncResults.remove(_recentSyncResults.keys.first);
    }
    final serverInterval = syncResult.nativeSyncIntervalSeconds;
    if (serverInterval != null) {
      _trackingIntervalSeconds = serverInterval;
    }
    _syncResults.add(syncResult);
  }

  Future<NativeDriverGpsSyncResult> _completeSyncWait(
    NativeDriverGpsSyncResult result,
    bool requireLocationStatePersisted,
  ) {
    if (!result.accepted ||
        (requireLocationStatePersisted && !result.locationStatePersisted)) {
      return Future<NativeDriverGpsSyncResult>.error(
        StateError(
          result.error ??
              'O servidor não confirmou a persistência da localização.',
        ),
      );
    }
    return Future<NativeDriverGpsSyncResult>.value(result);
  }

  static double _number(Map<String, Object?> data, String key) {
    final value = data[key];
    if (value is! num || !value.isFinite) {
      throw FormatException('Campo $key ausente ou inválido no GPS nativo.');
    }
    return value.toDouble();
  }

  static Map<String, Object?>? _decodeJsonObject(Object? value, String field) {
    if (value == null) return null;
    final decoded = _decodeJsonValue(value);
    if (decoded is! Map) {
      throw FormatException('Campo $field inválido na confirmação de GPS.');
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  static Object? _decodeJsonValue(Object? value) {
    if (value is! String) return value;
    try {
      return jsonDecode(value);
    } on FormatException {
      return value;
    }
  }

  static bool _isFresh(Position position) {
    final age = DateTime.now().toUtc().difference(position.timestamp.toUtc());
    return !age.isNegative && age <= _maximumFixAge;
  }

  static int _clampInterval(int seconds) => seconds.clamp(1, 60).toInt();

  static void _validateApiConfiguration(String apiBaseUrl, String accessToken) {
    if (apiBaseUrl.trim().isEmpty || accessToken.isEmpty) {
      throw ArgumentError(
        'API base URL e token de autenticação são obrigatórios.',
      );
    }
  }

  static String _normalizeApiBaseUrl(String apiBaseUrl) =>
      apiBaseUrl.replaceFirst(RegExp(r'/+$'), '');
}
