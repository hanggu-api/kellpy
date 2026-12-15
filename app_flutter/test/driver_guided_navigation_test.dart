import 'package:flowai/services/driver_guided_navigation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('guided_navigation_test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final service = DriverGuidedNavigationService(methodChannel: channel);

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'starts the requested pickup route with validated public token',
    () async {
      MethodCall? receivedCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        receivedCall = call;
        return true;
      });

      await service.start(
        tripId: 'trip-42',
        stage: DriverGuidedNavigationStage.pickup,
        originLatitude: -23.55,
        originLongitude: -46.63,
        destinationLatitude: -23.56,
        destinationLongitude: -46.64,
        accessToken: 'pk.test_public_token',
      );

      expect(receivedCall?.method, 'start');
      expect(receivedCall?.arguments, {
        'tripId': 'trip-42',
        'stage': 'pickup',
        'originLatitude': -23.55,
        'originLongitude': -46.63,
        'destinationLatitude': -23.56,
        'destinationLongitude': -46.64,
        'accessToken': 'pk.test_public_token',
      });
    },
  );

  test(
    'rejects invalid coordinates before calling the native bridge',
    () async {
      var methodWasCalled = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        methodWasCalled = true;
        return true;
      });

      await expectLater(
        service.start(
          tripId: 'trip-42',
          stage: DriverGuidedNavigationStage.destination,
          originLatitude: 91,
          originLongitude: -46.63,
          destinationLatitude: -23.56,
          destinationLongitude: -46.64,
          accessToken: 'pk.test_public_token',
        ),
        throwsArgumentError,
      );

      expect(methodWasCalled, isFalse);
    },
  );

  test(
    'starts Mapbox route replay at the requested simulation speed',
    () async {
      MethodCall? receivedCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        receivedCall = call;
        return true;
      });

      await service.startSimulation(speedKmh: 240);

      expect(receivedCall?.method, 'startSimulation');
      expect(receivedCall?.arguments, {'speedKmh': 240.0});
    },
  );

  test(
    'rejects invalid simulation speeds before calling the native bridge',
    () async {
      var methodWasCalled = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        methodWasCalled = true;
        return true;
      });

      await expectLater(
        service.startSimulation(speedKmh: double.infinity),
        throwsArgumentError,
      );

      expect(methodWasCalled, isFalse);
    },
  );
}
