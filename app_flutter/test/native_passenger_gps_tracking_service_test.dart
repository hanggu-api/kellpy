import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/native_passenger_gps_tracking_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('native_passenger_gps_tracking_test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late NativePassengerGpsTrackingService service;

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    service = NativePassengerGpsTrackingService(
      methodChannel: channel,
      isAndroid: true,
    );
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'starts a client-scoped native location service for the active ride',
    () async {
      await service.start(
        serviceId: 'ride-1',
        apiBaseUrl: 'https://api.example.test/api/v1',
        accessToken: 'test-token',
      );

      expect(calls.map((call) => call.method), ['start']);
      expect(calls.single.arguments, {
        'activeTrip': true,
        'intervalSeconds': 5,
        'apiBaseUrl': 'https://api.example.test/api/v1',
        'accessToken': 'test-token',
        'role': 'CLIENT',
        'serviceId': 'ride-1',
      });
      expect(service.isTracking, isTrue);
    },
  );

  test('updates ride configuration and stops explicitly', () async {
    await service.start(
      serviceId: 'ride-1',
      apiBaseUrl: 'https://api.example.test/api/v1',
      accessToken: 'test-token',
    );
    await service.start(
      serviceId: 'ride-2',
      apiBaseUrl: 'https://api.example.test/api/v1',
      accessToken: 'test-token',
    );
    await service.stop();

    expect(calls.map((call) => call.method), ['start', 'updateMode', 'stop']);
    expect(calls[1].arguments, {
      'activeTrip': true,
      'intervalSeconds': 5,
      'apiBaseUrl': 'https://api.example.test/api/v1',
      'accessToken': 'test-token',
      'role': 'CLIENT',
      'serviceId': 'ride-2',
    });
    expect(service.isTracking, isFalse);
  });

  test(
    'tracks passenger GPS only with an assigned driver in active ride states',
    () {
      for (final status in const [
        'ACCEPTED',
        'MISSED_PICKUP',
        'ARRIVED',
        'IN_PROGRESS',
      ]) {
        expect(
          shouldTrackPassengerRideGps(hasAssignedDriver: true, status: status),
          isTrue,
        );
      }

      for (final status in const [
        'PENDING',
        'CANCELLED',
        'COMPLETED',
        'EXPIRED',
      ]) {
        expect(
          shouldTrackPassengerRideGps(hasAssignedDriver: true, status: status),
          isFalse,
        );
      }
      expect(
        shouldTrackPassengerRideGps(
          hasAssignedDriver: false,
          status: 'IN_PROGRESS',
        ),
        isFalse,
      );
    },
  );

  test(
    'does not restart native tracking for an unchanged active ride',
    () async {
      final options = {
        'serviceId': 'ride-1',
        'apiBaseUrl': 'https://api.example.test/api/v1',
        'accessToken': 'test-token',
      };

      await service.start(
        serviceId: options['serviceId']!,
        apiBaseUrl: options['apiBaseUrl']!,
        accessToken: options['accessToken']!,
      );
      await service.start(
        serviceId: options['serviceId']!,
        apiBaseUrl: options['apiBaseUrl']!,
        accessToken: options['accessToken']!,
      );

      expect(calls.map((call) => call.method), ['start']);
    },
  );
}
