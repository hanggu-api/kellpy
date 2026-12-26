import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ClientLocationSyncResult {
  const ClientLocationSyncResult({
    required this.timestampMilliseconds,
    required this.accepted,
    required this.locationStatePersisted,
    required this.retryable,
    this.error,
    this.sentPayload,
    this.backendResponse,
    this.httpStatusCode,
  });

  final int timestampMilliseconds;
  final bool accepted;
  final bool locationStatePersisted;
  final bool retryable;
  final String? error;
  final Map<String, Object?>? sentPayload;
  final Object? backendResponse;
  final int? httpStatusCode;

  factory ClientLocationSyncResult.failure(
    Object error, {
    Map<String, Object?>? sentPayload,
    int? httpStatusCode,
  }) => ClientLocationSyncResult(
    timestampMilliseconds: DateTime.now().toUtc().millisecondsSinceEpoch,
    accepted: false,
    locationStatePersisted: false,
    retryable: true,
    error: error.toString(),
    sentPayload: sentPayload,
    httpStatusCode: httpStatusCode,
  );
}

class NativeClientLocationSyncService {
  NativeClientLocationSyncService({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    Stream<Object?>? syncEventStream,
    bool? isAndroid,
  }) : _methodChannel =
           methodChannel ??
           const MethodChannel('com.flowai.app/driver_location'),
       _syncEventStream =
           syncEventStream ??
           (eventChannel ??
                   const EventChannel('com.flowai.app/client_location/events'))
               .receiveBroadcastStream()
               .cast<Object?>(),
       _isAndroid =
           isAndroid ??
           (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  static final NativeClientLocationSyncService instance =
      NativeClientLocationSyncService();

  final MethodChannel _methodChannel;
  final Stream<Object?> _syncEventStream;
  final bool _isAndroid;
  final ValueNotifier<ClientLocationSyncResult?> _latestResult =
      ValueNotifier<ClientLocationSyncResult?>(null);
  Future<void> _pendingOperation = Future<void>.value();
  StreamSubscription<Object?>? _eventSubscription;
  String? _apiBaseUrl;
  bool _started = false;

  bool get isTracking => _started;
  ValueListenable<ClientLocationSyncResult?> get latestResult => _latestResult;

  Future<void> start({required String apiBaseUrl}) {
    if (!_isAndroid) return Future<void>.value();

    final apiUri = Uri.tryParse(apiBaseUrl);
    if (apiUri == null || apiUri.scheme != 'https' || apiUri.host.isEmpty) {
      throw ArgumentError.value(
        apiBaseUrl,
        'apiBaseUrl',
        'Deve ser uma URL HTTPS válida.',
      );
    }

    final normalizedApiBaseUrl = apiBaseUrl.trim().replaceFirst(
      RegExp(r'/+$'),
      '',
    );
    return _serialize(() async {
      if (_started && _apiBaseUrl == normalizedApiBaseUrl) return;

      _eventSubscription ??= _syncEventStream.listen(
        _handleSyncEvent,
        onError: (Object error, StackTrace _) {
          recordResult(ClientLocationSyncResult.failure(error));
        },
      );
      try {
        await _methodChannel.invokeMethod<void>(
          _started ? 'updateClientLocationSync' : 'startClientLocationSync',
          {
            'activeTrip': false,
            'intervalSeconds': 5,
            'apiBaseUrl': normalizedApiBaseUrl,
          },
        );
        _started = true;
        _apiBaseUrl = normalizedApiBaseUrl;
      } catch (error) {
        recordResult(ClientLocationSyncResult.failure(error));
        rethrow;
      }
    });
  }

  Future<void> stop() {
    if (!_isAndroid) return Future<void>.value();
    return _serialize(() async {
      if (!_started) return;
      try {
        await _methodChannel.invokeMethod<void>('stopClientLocationSync');
      } finally {
        _started = false;
        _apiBaseUrl = null;
      }
    });
  }

  void recordResult(ClientLocationSyncResult result) {
    _latestResult.value = result;
  }

  void clearResult() {
    _latestResult.value = null;
  }

  void _handleSyncEvent(Object? event) {
    try {
      if (event is! Map) {
        throw const FormatException('Evento de sincronização GPS inválido.');
      }
      final data = event.map<String, Object?>(
        (key, value) => MapEntry(key.toString(), value),
      );
      if (data['event'] != 'sync_result' ||
          !const {'CLIENT', 'CLIENT_COMMON'}.contains(data['role'])) {
        return;
      }

      final timestamp = data['timestamp'];
      final accepted = data['accepted'];
      final persisted = data['locationStatePersisted'];
      final retryable = data['retryable'];
      final httpStatusCode = data['httpStatusCode'];
      final error = data['error'];
      if (timestamp is! num ||
          !timestamp.isFinite ||
          accepted is! bool ||
          persisted is! bool ||
          retryable is! bool ||
          (httpStatusCode != null &&
              (httpStatusCode is! num ||
                  !httpStatusCode.isFinite ||
                  httpStatusCode < 100 ||
                  httpStatusCode > 599 ||
                  httpStatusCode.toInt() != httpStatusCode)) ||
          (error != null && error is! String)) {
        throw const FormatException(
          'Confirmação de sincronização GPS inválida.',
        );
      }

      recordResult(
        ClientLocationSyncResult(
          timestampMilliseconds: timestamp.toInt(),
          accepted: accepted,
          locationStatePersisted: persisted,
          retryable: retryable,
          error: error as String?,
          sentPayload: _decodeJsonObject(data['sentPayload']),
          backendResponse: _decodeJsonValue(data['backendResponse']),
          httpStatusCode: httpStatusCode is num ? httpStatusCode.toInt() : null,
        ),
      );
    } on FormatException catch (error) {
      recordResult(ClientLocationSyncResult.failure(error));
    }
  }

  static Map<String, Object?>? _decodeJsonObject(Object? value) {
    if (value == null) return null;
    final decoded = _decodeJsonValue(value);
    if (decoded is! Map) {
      throw const FormatException('Payload enviado de GPS inválido.');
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

  Future<void> _serialize(Future<void> Function() operation) {
    final result = _pendingOperation.then((_) => operation());
    _pendingOperation = result.catchError((Object _) {});
    return result;
  }
}
