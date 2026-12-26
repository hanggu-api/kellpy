import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/native_client_location_sync_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('native_client_location_sync_service_test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late NativeClientLocationSyncService service;
  late StreamController<Object?> syncEvents;

  setUp(() {
    calls.clear();
    syncEvents = StreamController<Object?>.broadcast();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    service = NativeClientLocationSyncService(
      methodChannel: channel,
      isAndroid: true,
      syncEventStream: syncEvents.stream,
    );
  });

  tearDown(() async {
    await service.stop();
    await syncEvents.close();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('starts native client sync without passing an access token', () async {
    await service.start(apiBaseUrl: 'https://api.example.test/api/v1/');
    await service.start(apiBaseUrl: 'https://api.example.test/api/v1');

    expect(calls.map((call) => call.method), ['startClientLocationSync']);
    expect(calls.single.arguments, {
      'activeTrip': false,
      'intervalSeconds': 5,
      'apiBaseUrl': 'https://api.example.test/api/v1',
    });
    expect(service.isTracking, isTrue);
  });

  test(
    'publishes the client payload and backend response from native sync',
    () async {
      await service.start(apiBaseUrl: 'https://api.example.test/api/v1');

      syncEvents.add({
        'event': 'sync_result',
        'role': 'CLIENT_COMMON',
        'timestamp': 1797600000000,
        'accepted': true,
        'locationStatePersisted': true,
        'retryable': false,
        'sentPayload': '{"lat":-23.55,"lng":-46.63}',
        'backendResponse': '{"accepted":true,"updated":true}',
        'httpStatusCode': 200,
      });
      await Future<void>.delayed(Duration.zero);

      final result = service.latestResult.value;
      expect(result, isNotNull);
      expect(result!.accepted, isTrue);
      expect(result.sentPayload, {'lat': -23.55, 'lng': -46.63});
      expect(result.backendResponse, {'accepted': true, 'updated': true});
      expect(result.httpStatusCode, 200);
    },
  );

  test(
    'publishes passenger sync results on the client diagnostics stream',
    () async {
      await service.start(apiBaseUrl: 'https://api.example.test/api/v1');

      syncEvents.add({
        'event': 'sync_result',
        'role': 'CLIENT',
        'timestamp': 1797600000000,
        'accepted': true,
        'locationStatePersisted': true,
        'retryable': false,
        'sentPayload': '{"lat":-23.55,"lng":-46.63}',
        'backendResponse': '{"accepted":true}',
        'httpStatusCode': 200,
      });
      await Future<void>.delayed(Duration.zero);

      expect(service.latestResult.value?.accepted, isTrue);
      expect(service.latestResult.value?.sentPayload, {
        'lat': -23.55,
        'lng': -46.63,
      });
    },
  );

  test('ignores sync results from other location roles', () async {
    await service.start(apiBaseUrl: 'https://api.example.test/api/v1');

    syncEvents.add({
      'event': 'sync_result',
      'role': 'PROVIDER',
      'timestamp': 1797600000000,
      'accepted': true,
      'locationStatePersisted': true,
      'retryable': false,
    });
    await Future<void>.delayed(Duration.zero);

    expect(service.latestResult.value, isNull);
  });

  test('clears the last result when the client session changes', () {
    service.recordResult(ClientLocationSyncResult.failure('previous session'));

    service.clearResult();

    expect(service.latestResult.value, isNull);
  });

  test(
    'serializes pause and resume operations and stops only client sync',
    () async {
      final starting = service.start(
        apiBaseUrl: 'https://api.example.test/api/v1',
      );
      final stopping = service.stop();
      await Future.wait([starting, stopping]);

      expect(calls.map((call) => call.method), [
        'startClientLocationSync',
        'stopClientLocationSync',
      ]);
      expect(service.isTracking, isFalse);
    },
  );

  test('rejects non-HTTPS API URLs', () {
    expect(
      () => service.start(apiBaseUrl: 'http://api.example.test/api/v1'),
      throwsArgumentError,
    );
    expect(calls, isEmpty);
  });
}
