import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:flowai/services/driver_interaction_guard.dart';
import 'package:sensors_plus/sensors_plus.dart';

void main() {
  test('detects abrupt acceleration changes, not ordinary movement', () {
    expect(DriverInteractionGuard.isAbruptMovement(3, 0, 0), isFalse);
    expect(DriverInteractionGuard.isAbruptMovement(14, 0, 0), isTrue);
  });

  test('proximity events temporarily lock and then release controls', () async {
    final proximityEvents = StreamController<int>.broadcast();
    final guard = DriverInteractionGuard(
      motionEvents: const Stream<AccelerometerEvent>.empty(),
      proximityEvents: proximityEvents.stream,
      proximityAvailable: () async => true,
      proximityLockDuration: const Duration(seconds: 5),
    );
    addTearDown(() async {
      guard.dispose();
      await proximityEvents.close();
    });

    await guard.start();
    proximityEvents.add(1);
    await Future<void>.delayed(Duration.zero);
    expect(guard.isLocked, isTrue);
    expect(guard.lockHint, 'Afaste o celular do sensor para liberar');

    proximityEvents.add(0);
    await Future<void>.delayed(Duration.zero);
    expect(guard.isLocked, isFalse);
  });

  test('an abrupt motion locks critical actions until sensors stop', () async {
    final motionEvents = StreamController<AccelerometerEvent>.broadcast();
    final guard = DriverInteractionGuard(
      motionEvents: motionEvents.stream,
      proximityAvailable: () async => false,
    );
    addTearDown(() async {
      guard.dispose();
      await motionEvents.close();
    });

    await guard.start();
    motionEvents.add(AccelerometerEvent(0, 0, 9.8, DateTime.now()));
    motionEvents.add(AccelerometerEvent(18, 0, 9.8, DateTime.now()));
    await Future<void>.delayed(Duration.zero);
    expect(guard.isLocked, isTrue);
    expect(guard.lockHint, 'Aguarde o celular estabilizar');

    await guard.stop();
    expect(guard.isLocked, isFalse);
  });

  test(
    'ignores the proximity plugin no-active-stream cancellation error',
    () async {
      final proximityEvents = StreamController<int>(
        onCancel: () => throw PlatformException(
          code: 'error',
          message: 'No active stream to cancel',
        ),
      );
      final guard = DriverInteractionGuard(
        motionEvents: const Stream<AccelerometerEvent>.empty(),
        proximityEvents: proximityEvents.stream,
        proximityAvailable: () async => true,
      );
      addTearDown(guard.dispose);

      await guard.start();
      await expectLater(guard.stop(), completes);
    },
  );
}
