import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flowai/providers/location_provider.dart';

void main() {
  testWidgets(
    'polls every ten seconds and resumes background location updates',
    (tester) async {
      final backgroundPositions = StreamController<Position>();
      final initialPosition = _position(-5.5, -47.4);
      final refreshedPosition = _position(-5.51, -47.41);
      final backgroundPosition = _position(-5.52, -47.42);
      var positionFetchCount = 0;
      final provider = LocationProvider(
        currentPositionFetcher: () async {
          positionFetchCount++;
          return positionFetchCount == 1 ? initialPosition : refreshedPosition;
        },
        permissionFetcher: () async => LocationPermission.always,
        positionStreamFactory: (_) => backgroundPositions.stream,
      );
      addTearDown(() async {
        await provider.stopMonitoring();
        provider.dispose();
        await backgroundPositions.close();
      });

      await provider.startMonitoring();
      expect(positionFetchCount, 1);
      expect(provider.position, initialPosition);

      await tester.pump(const Duration(seconds: 9));
      expect(positionFetchCount, 1);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(positionFetchCount, 2);
      expect(provider.position, refreshedPosition);

      provider.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump();
      backgroundPositions.add(backgroundPosition);
      await tester.pump();
      expect(provider.position, backgroundPosition);

      provider.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(positionFetchCount, 3);
      expect(provider.position, refreshedPosition);
    },
  );
}

Position _position(double latitude, double longitude) => Position(
  latitude: latitude,
  longitude: longitude,
  timestamp: DateTime.utc(2026, 11, 15),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);
