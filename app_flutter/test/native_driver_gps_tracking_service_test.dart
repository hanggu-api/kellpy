import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/native_driver_gps_tracking_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('native_driver_gps_tracking_test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late StreamController<Object?> locationEvents;
  late NativeDriverGpsTrackingService service;
  final calls = <MethodCall>[];

  setUp(() {
    locationEvents = StreamController<Object?>.broadcast();
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    service = NativeDriverGpsTrackingService(
      methodChannel: channel,
      positionEventStream: () => locationEvents.stream,
    );
  });

  tearDown(() async {
    await service.dispose();
    await locationEvents.close();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('starts native tracking and maps a fresh event into Position', () async {
    final fixFuture = service.startAndWaitForFix(
      activeTrip: true,
      intervalSeconds: 1,
      apiBaseUrl: 'https://api.example.test/api/v1',
      accessToken: 'test-token',
    );
    await Future<void>.delayed(Duration.zero);
    locationEvents.add(_locationEvent());

    final position = await fixFuture;

    expect(calls.map((call) => call.method), ['start']);
    expect(calls.single.arguments, {
      'activeTrip': true,
      'intervalSeconds': 1,
      'apiBaseUrl': 'https://api.example.test/api/v1',
      'accessToken': 'test-token',
    });
    expect(position.latitude, -5.5);
    expect(position.longitude, -47.4);
    expect(position.speed, 4.2);
    expect(position.heading, 90);
    expect(service.latestPosition, position);
  });

  test('reconfigures the active service and stops it explicitly', () async {
    await service.start(
      activeTrip: false,
      intervalSeconds: 10,
      apiBaseUrl: 'https://api.example.test/api/v1',
      accessToken: 'test-token',
    );
    await service.updateTrackingMode(
      activeTrip: true,
      intervalSeconds: 0,
      apiBaseUrl: 'https://api.example.test/api/v1',
      accessToken: 'test-token',
    );
    await service.stop();

    expect(calls.map((call) => call.method), ['start', 'updateMode', 'stop']);
    expect(calls[1].arguments, {
      'activeTrip': true,
      'intervalSeconds': 1,
      'apiBaseUrl': 'https://api.example.test/api/v1',
      'accessToken': 'test-token',
    });
    expect(service.isTracking, isFalse);
    expect(service.latestPosition, isNull);
  });

  test('rejects invalid coordinates instead of publishing them', () async {
    await service.start(
      activeTrip: false,
      apiBaseUrl: 'https://api.example.test/api/v1',
      accessToken: 'test-token',
    );
    final errors = <Object>[];
    final subscription = service.positions.listen((_) {}, onError: errors.add);
    locationEvents.add(_locationEvent(latitude: 91));
    await Future<void>.delayed(Duration.zero);

    expect(errors, hasLength(1));
    expect(errors.single, isA<FormatException>());
    await subscription.cancel();
  });

  test('waits past a stale fix for the next current position', () async {
    await service.start(
      activeTrip: false,
      apiBaseUrl: 'https://api.example.test/api/v1',
      accessToken: 'test-token',
    );
    final fixFuture = service.getCurrentPosition(forceRefresh: true);
    locationEvents
      ..add(
        _locationEvent(
          timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      )
      ..add(_locationEvent());

    final position = await fixFuture;
    expect(
      position.timestamp.isAfter(
        DateTime.now().subtract(const Duration(seconds: 5)),
      ),
      isTrue,
    );
  });

  test('matches a native sync result to its GPS fix', () async {
    await service.start(
      activeTrip: true,
      intervalSeconds: 1,
      apiBaseUrl: 'https://api.example.test/api/v1',
      accessToken: 'test-token',
    );
    final fixFuture = service.getCurrentPosition(forceRefresh: true);
    locationEvents.add(_locationEvent());
    final position = await fixFuture;

    final syncFuture = service.waitForSync(
      position,
      requireLocationStatePersisted: true,
    );
    locationEvents.add(
      _syncEvent(position.timestamp.millisecondsSinceEpoch + 1000),
    );

    final result = await syncFuture;
    expect(result.accepted, isTrue);
    expect(result.locationStatePersisted, isTrue);
  });

  test('exposes the sent GPS payload and backend response', () async {
    await service.start(
      activeTrip: false,
      apiBaseUrl: 'https://api.example.test/api/v1',
      accessToken: 'test-token',
    );
    final resultFuture = service.syncResults.first;
    locationEvents.add(
      _syncEvent(
        DateTime.now().millisecondsSinceEpoch,
        sentPayload: jsonEncode({
          'lat': -5.5,
          'lng': -47.4,
          'sequence': 3,
          'streamId': 'native-driver-test',
        }),
        backendResponse: jsonEncode({
          'lat': -5.5,
          'lng': -47.4,
          'locationSyncAccepted': true,
          'locationStatePersisted': true,
        }),
        httpStatusCode: 200,
      ),
    );

    final result = await resultFuture;

    expect(result.sentPayload, {
      'lat': -5.5,
      'lng': -47.4,
      'sequence': 3,
      'streamId': 'native-driver-test',
    });
    expect(result.backendResponse, {
      'lat': -5.5,
      'lng': -47.4,
      'locationSyncAccepted': true,
      'locationStatePersisted': true,
    });
    expect(result.httpStatusCode, 200);
  });

  test(
    'waits for a retryable sync failure to be followed by persisted state',
    () async {
      await service.start(
        activeTrip: true,
        intervalSeconds: 1,
        apiBaseUrl: 'https://api.example.test/api/v1',
        accessToken: 'test-token',
      );
      final fixFuture = service.getCurrentPosition(forceRefresh: true);
      locationEvents.add(_locationEvent());
      final position = await fixFuture;
      final syncFuture = service.waitForSync(
        position,
        requireLocationStatePersisted: true,
      );

      locationEvents.add(
        _syncEvent(
          position.timestamp.millisecondsSinceEpoch,
          accepted: false,
          persisted: false,
          retryable: true,
          error: 'Servidor temporariamente indisponível.',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      locationEvents.add(
        _syncEvent(position.timestamp.millisecondsSinceEpoch + 1000),
      );

      final result = await syncFuture;
      expect(result.accepted, isTrue);
      expect(result.locationStatePersisted, isTrue);
    },
  );

  test(
    'reports a non-persisted location instead of treating it as success',
    () async {
      await service.start(
        activeTrip: true,
        intervalSeconds: 1,
        apiBaseUrl: 'https://api.example.test/api/v1',
        accessToken: 'test-token',
      );
      final fixFuture = service.getCurrentPosition(forceRefresh: true);
      locationEvents.add(_locationEvent());
      final position = await fixFuture;
      locationEvents.add(
        _syncEvent(
          position.timestamp.millisecondsSinceEpoch,
          accepted: true,
          persisted: false,
          retryable: false,
          error: 'O servidor não confirmou a persistência da localização.',
        ),
      );

      await expectLater(
        service.waitForSync(position, requireLocationStatePersisted: true),
        throwsA(isA<StateError>()),
      );
    },
  );
}

Map<String, Object> _locationEvent({
  double latitude = -5.5,
  DateTime? timestamp,
}) => {
  'latitude': latitude,
  'longitude': -47.4,
  'timestamp': (timestamp ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
  'accuracy': 4.5,
  'altitude': 0.0,
  'altitudeAccuracy': 0.0,
  'heading': 90.0,
  'headingAccuracy': 0.0,
  'speed': 4.2,
  'speedAccuracy': 0.0,
};

Map<String, Object?> _syncEvent(
  int timestamp, {
  bool accepted = true,
  bool persisted = true,
  bool retryable = false,
  String? error,
  String? sentPayload,
  String? backendResponse,
  int? httpStatusCode,
}) => {
  'event': 'sync_result',
  'timestamp': timestamp,
  'accepted': accepted,
  'locationStatePersisted': persisted,
  'retryable': retryable,
  'error': error,
  'sentPayload': sentPayload,
  'backendResponse': backendResponse,
  'httpStatusCode': httpStatusCode,
};
