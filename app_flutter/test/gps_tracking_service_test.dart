import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flowai/services/gps_tracking_service.dart';
import 'package:flowai/services/permission_request_coordinator.dart';

void main() {
  test('serializes concurrent permission requests', () async {
    final firstRequestGate = Completer<void>();
    final events = <String>[];
    final firstRequest = PermissionRequestCoordinator.run(() async {
      events.add('first-started');
      await firstRequestGate.future;
      events.add('first-finished');
      return 1;
    });
    final secondRequest = PermissionRequestCoordinator.run(() async {
      events.add('second-started');
      return 2;
    });

    await Future<void>.delayed(Duration.zero);
    expect(events, ['first-started']);

    firstRequestGate.complete();
    expect(await firstRequest, 1);
    expect(await secondRequest, 2);
    expect(events, ['first-started', 'first-finished', 'second-started']);
  });

  test('coalesces concurrent location permission prompts', () async {
    final permissionResult = Completer<LocationPermission>();
    var permissionRequestCount = 0;
    final service = GpsTrackingService(
      permissionFetcher: () async => LocationPermission.denied,
      permissionRequester: () {
        permissionRequestCount++;
        return permissionResult.future;
      },
    );
    addTearDown(service.dispose);

    final firstRequest = service.requestPermissionIfDenied();
    final secondRequest = service.requestPermissionIfDenied();
    await Future<void>.delayed(Duration.zero);

    expect(permissionRequestCount, 1);
    permissionResult.complete(LocationPermission.whileInUse);
    expect(await firstRequest, LocationPermission.whileInUse);
    expect(await secondRequest, LocationPermission.whileInUse);
  });

  test(
    'shares one native stream and merges active accuracy requests',
    () async {
      final openedSettings = <LocationSettings>[];
      final streamControllers = <StreamController<Position>>[];
      var activeNativeStreams = 0;
      var peakNativeStreams = 0;
      final service = GpsTrackingService(
        positionStreamFactory: (settings) {
          openedSettings.add(settings);
          activeNativeStreams++;
          if (activeNativeStreams > peakNativeStreams) {
            peakNativeStreams = activeNativeStreams;
          }
          final controller = StreamController<Position>(
            onCancel: () => activeNativeStreams--,
          );
          streamControllers.add(controller);
          return controller.stream;
        },
      );
      addTearDown(service.dispose);

      final firstPositions = <Position>[];
      final secondPositions = <Position>[];
      final firstSubscription = service
          .watch(
            settings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 3,
            ),
          )
          .listen(firstPositions.add);
      final secondSubscription = service
          .watch(
            settings: const LocationSettings(
              accuracy: LocationAccuracy.bestForNavigation,
              distanceFilter: 2,
            ),
          )
          .listen(secondPositions.add);

      await Future<void>.delayed(Duration.zero);
      expect(openedSettings, hasLength(1));
      expect(
        openedSettings.single.accuracy,
        LocationAccuracy.bestForNavigation,
      );
      expect(openedSettings.single.distanceFilter, 5);

      final position = _position();
      streamControllers.single.add(position);
      await Future<void>.delayed(Duration.zero);
      expect(firstPositions, [position]);
      expect(secondPositions, [position]);

      await secondSubscription.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(openedSettings, hasLength(2));
      expect(openedSettings.last.accuracy, LocationAccuracy.high);
      expect(openedSettings.last.distanceFilter, 5);

      await firstSubscription.cancel();
      expect(activeNativeStreams, 0);
      expect(peakNativeStreams, 1);
    },
  );

  test('coalesces concurrent fixes with identical settings', () async {
    final result = Completer<Position>();
    var fetchCount = 0;
    final service = GpsTrackingService(
      currentPositionFetcher: (_) {
        fetchCount++;
        return result.future;
      },
    );
    addTearDown(service.dispose);

    const settings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
    );
    final firstRequest = service.getCurrentPosition(settings: settings);
    final secondRequest = service.getCurrentPosition(settings: settings);
    expect(fetchCount, 1);

    final position = _position();
    result.complete(position);
    expect(await firstRequest, position);
    expect(await secondRequest, position);
  });
}

Position _position() => Position(
  latitude: -5.5,
  longitude: -47.4,
  timestamp: DateTime.utc(2026, 11, 15),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);
