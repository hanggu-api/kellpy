import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/providers/location_provider.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/services/native_client_location_sync_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('surfaces the GPS timeout after one attempt', () async {
    var attempts = 0;
    final provider = LocationProvider(
      currentPositionFetcher: () async {
        attempts++;
        throw TimeoutException('GPS fix timed out');
      },
    );
    addTearDown(provider.dispose);

    await expectLater(
      provider.getCurrentPosition(),
      throwsA(isA<TimeoutException>()),
    );

    expect(attempts, 1);
  });

  testWidgets('keeps monitoring active when the initial GPS fix times out', (
    _,
  ) async {
    var attempts = 0;
    final provider = LocationProvider(
      currentPositionFetcher: () async {
        attempts++;
        throw TimeoutException('GPS fix timed out');
      },
      permissionFetcher: () async => LocationPermission.whileInUse,
    );
    addTearDown(() async {
      await provider.stopMonitoring();
      provider.dispose();
    });

    await provider.startMonitoring();

    expect(attempts, 1);
    expect(provider.position, isNull);
    await provider.startMonitoring();
    expect(attempts, 1);

    await provider.stopMonitoring();
  });

  test(
    'persists and publishes the latest position while fresh GPS is pending',
    () async {
      final cachedPosition = _position(-5.5, -47.4, timestamp: DateTime.now());
      final freshPosition = _position(-5.51, -47.41, timestamp: DateTime.now());
      final initialProvider = LocationProvider(
        currentPositionFetcher: () async => cachedPosition,
      );
      addTearDown(initialProvider.dispose);

      await initialProvider.getCurrentPosition();
      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getString('location.last_position.v1'),
        contains('"latitude":-5.5'),
      );

      final freshPositionCompleter = Completer<Position>();
      final provider = LocationProvider(
        currentPositionFetcher: () => freshPositionCompleter.future,
      );
      addTearDown(provider.dispose);
      final receivedCachedPositions = <Position>[];

      final currentPositionFuture = provider.getCurrentPosition(
        onRecentCachedPosition: receivedCachedPositions.add,
      );
      await Future<void>.delayed(Duration.zero);

      expect(receivedCachedPositions, [cachedPosition]);
      expect(provider.position, cachedPosition);

      freshPositionCompleter.complete(freshPosition);
      expect(await currentPositionFuture, freshPosition);
      expect(provider.position, freshPosition);
    },
  );

  test('uses the recent local position when fresh GPS times out', () async {
    final cachedPosition = _position(-5.5, -47.4, timestamp: DateTime.now());
    final cacheWriter = LocationProvider(
      currentPositionFetcher: () async => cachedPosition,
    );
    addTearDown(cacheWriter.dispose);
    await cacheWriter.getCurrentPosition();

    var attempts = 0;
    final provider = LocationProvider(
      currentPositionFetcher: () async {
        attempts++;
        throw TimeoutException('GPS fix timed out');
      },
    );
    addTearDown(provider.dispose);

    final position = await provider.getCurrentPosition();

    expect(position.latitude, cachedPosition.latitude);
    expect(position.longitude, cachedPosition.longitude);
    expect(attempts, 1);
  });

  test(
    'shows persisted address while refreshing GPS and reuses it within 50 meters',
    () async {
      final savedAt = DateTime.now().subtract(const Duration(hours: 1));
      SharedPreferences.setMockInitialValues({
        'location.last_position.v1': jsonEncode({
          'latitude': -5.5,
          'longitude': -47.4,
          'timestamp': savedAt.toIso8601String(),
          'addressLatitude': -5.5,
          'addressLongitude': -47.4,
          'reverseGeocodedAddress': {
            'address': 'Rua salva',
            'components': {'street': 'Rua salva'},
          },
        }),
      });

      final freshPosition = Completer<Position>();
      var gpsCalls = 0;
      var reverseGeocodeCalls = 0;
      final provider = LocationProvider(
        currentPositionFetcher: () {
          gpsCalls++;
          return freshPosition.future;
        },
      );
      addTearDown(provider.dispose);
      final cachedLocations = <CurrentLocationSnapshot>[];

      final currentLocationFuture = provider.getCurrentLocation(
        onCachedLocation: cachedLocations.add,
        reverseGeocode: (_, _) async {
          reverseGeocodeCalls++;
          return const ReverseGeocodedAddress(address: 'Rua nova');
        },
      );
      await Future<void>.delayed(Duration.zero);

      expect(cachedLocations.single.address, 'Rua salva');
      expect(gpsCalls, 1);

      freshPosition.complete(
        _position(-5.5002, -47.4, timestamp: DateTime.now()),
      );
      final currentLocation = await currentLocationFuture;

      expect(currentLocation.address, 'Rua salva');
      expect(reverseGeocodeCalls, 0);
      await provider.getCurrentLocation(
        reverseGeocode: (_, _) async {
          reverseGeocodeCalls++;
          return const ReverseGeocodedAddress(address: 'Rua nova');
        },
      );
      expect(gpsCalls, 1);
      expect(reverseGeocodeCalls, 0);
    },
  );

  test(
    'reuses a persisted GPS fix that is less than two minutes old',
    () async {
      final cachedPosition = _position(
        -5.5,
        -47.4,
        timestamp: DateTime.now().subtract(const Duration(seconds: 30)),
      );
      final cacheWriter = LocationProvider(
        currentPositionFetcher: () async => cachedPosition,
      );
      addTearDown(cacheWriter.dispose);
      await cacheWriter.getCurrentPosition();

      var gpsCalls = 0;
      final provider = LocationProvider(
        currentPositionFetcher: () async {
          gpsCalls++;
          return _position(-5.51, -47.41);
        },
      );
      addTearDown(provider.dispose);

      final location = await provider.getCurrentLocation();

      expect(gpsCalls, 0);
      expect(location.position.latitude, cachedPosition.latitude);
      expect(location.position.longitude, cachedPosition.longitude);
    },
  );

  test('uses a recent platform fix without requesting a new GPS fix', () async {
    final lastKnownPosition = _position(
      -5.5,
      -47.4,
      timestamp: DateTime.now().subtract(const Duration(seconds: 30)),
    );
    var gpsCalls = 0;
    var lastKnownCalls = 0;
    final provider = LocationProvider(
      currentPositionFetcher: () async {
        gpsCalls++;
        return _position(-5.51, -47.41);
      },
      lastKnownPositionFetcher: () async {
        lastKnownCalls++;
        return lastKnownPosition;
      },
    );
    addTearDown(provider.dispose);

    final location = await provider.getCurrentLocation();

    expect(gpsCalls, 0);
    expect(lastKnownCalls, 1);
    expect(location.position.latitude, lastKnownPosition.latitude);
    expect(location.position.longitude, lastKnownPosition.longitude);
  });

  test(
    'refreshes and persists address after moving at least 50 meters',
    () async {
      final savedAt = DateTime.now().subtract(const Duration(minutes: 5));
      SharedPreferences.setMockInitialValues({
        'location.last_position.v1': jsonEncode({
          'latitude': -5.5,
          'longitude': -47.4,
          'timestamp': savedAt.toIso8601String(),
          'addressLatitude': -5.5,
          'addressLongitude': -47.4,
          'reverseGeocodedAddress': {
            'address': 'Rua antiga',
            'components': {'street': 'Rua antiga'},
          },
        }),
      });

      final freshPosition = _position(
        -5.5006,
        -47.4,
        timestamp: DateTime.now(),
      );
      var reverseGeocodeCalls = 0;
      final provider = LocationProvider(
        currentPositionFetcher: () async => freshPosition,
      );
      addTearDown(provider.dispose);

      final location = await provider.getCurrentLocation(
        reverseGeocode: (_, _) async {
          reverseGeocodeCalls++;
          return const ReverseGeocodedAddress(
            address: 'Rua atualizada',
            street: 'Rua atualizada',
          );
        },
      );

      expect(reverseGeocodeCalls, 1);
      expect(location.address, 'Rua atualizada');
      final preferences = await SharedPreferences.getInstance();
      final saved =
          jsonDecode(preferences.getString('location.last_position.v1')!)
              as Map<String, dynamic>;
      expect(saved['latitude'], freshPosition.latitude);
      expect(
        (saved['reverseGeocodedAddress'] as Map)['address'],
        'Rua atualizada',
      );
    },
  );

  testWidgets(
    'retries client location after five seconds and syncs every minute after success',
    (tester) async {
      var uploadAttempts = 0;
      final provider = LocationProvider(
        isAndroid: false,
        currentPositionFetcher: () async =>
            _position(-5.5, -47.4, timestamp: DateTime.now().toUtc()),
        permissionFetcher: () async => LocationPermission.whileInUse,
        clientLocationUploader: (_) async {
          uploadAttempts++;
          if (uploadAttempts == 1) {
            throw StateError('Network unavailable');
          }
        },
      );
      addTearDown(provider.dispose);

      provider.synchronizeClientLocation(enabled: true, sessionId: 'client-1');
      await tester.pumpAndSettle();
      expect(uploadAttempts, 1);

      await tester.pump(const Duration(seconds: 4));
      expect(uploadAttempts, 1);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(uploadAttempts, 2);

      await tester.pump(const Duration(seconds: 59));
      expect(uploadAttempts, 2);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(uploadAttempts, 3);

      provider.synchronizeClientLocation(enabled: false);
    },
  );

  testWidgets(
    'pauses client location sync in background and retries immediately on resume',
    (tester) async {
      var uploadAttempts = 0;
      final provider = LocationProvider(
        isAndroid: false,
        currentPositionFetcher: () async =>
            _position(-5.5, -47.4, timestamp: DateTime.now().toUtc()),
        permissionFetcher: () async => LocationPermission.whileInUse,
        clientLocationUploader: (_) async {
          uploadAttempts++;
        },
      );
      addTearDown(provider.dispose);

      provider.synchronizeClientLocation(enabled: true, sessionId: 'client-1');
      await tester.pumpAndSettle();
      expect(uploadAttempts, 1);

      provider.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(minutes: 2));
      expect(uploadAttempts, 1);

      provider.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(uploadAttempts, 2);
      provider.synchronizeClientLocation(enabled: false);
    },
  );

  testWidgets(
    'delegates Android client location capture and upload to the native service',
    (tester) async {
      const channel = MethodChannel('native_client_location_sync_test');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      final syncEvents = StreamController<Object?>.broadcast();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(syncEvents.close);

      var gpsCalls = 0;
      var uploadCalls = 0;
      final provider = LocationProvider(
        isAndroid: true,
        nativeClientLocationSyncService: NativeClientLocationSyncService(
          methodChannel: channel,
          isAndroid: true,
          syncEventStream: syncEvents.stream,
        ),
        currentPositionFetcher: () async {
          gpsCalls++;
          return _position(-5.5, -47.4);
        },
        permissionFetcher: () async => LocationPermission.whileInUse,
        clientLocationUploader: (_) async {
          uploadCalls++;
        },
      );
      addTearDown(provider.dispose);

      provider.synchronizeClientLocation(enabled: true, sessionId: 'client-1');
      await tester.pumpAndSettle();

      expect(calls.map((call) => call.method), ['startClientLocationSync']);
      expect(calls.single.arguments, {
        'activeTrip': false,
        'intervalSeconds': 5,
        'apiBaseUrl': 'https://uber-backend.carrobomebarato.workers.dev/api/v1',
      });
      expect(gpsCalls, 0);
      expect(uploadCalls, 0);

      provider.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(calls.map((call) => call.method), [
        'startClientLocationSync',
        'stopClientLocationSync',
      ]);

      provider.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(calls.map((call) => call.method), [
        'startClientLocationSync',
        'stopClientLocationSync',
        'startClientLocationSync',
      ]);
      expect(gpsCalls, 0);
      expect(uploadCalls, 0);

      provider.synchronizeClientLocation(enabled: false);
      await tester.pumpAndSettle();
      expect(calls.last.method, 'stopClientLocationSync');
    },
  );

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

  testWidgets('keeps foreground updates with while-in-use permission', (
    tester,
  ) async {
    final initialPosition = _position(-5.5, -47.4);
    final refreshedPosition = _position(-5.51, -47.41);
    var positionFetchCount = 0;
    final provider = LocationProvider(
      currentPositionFetcher: () async {
        positionFetchCount++;
        return positionFetchCount == 1 ? initialPosition : refreshedPosition;
      },
      permissionFetcher: () async => LocationPermission.whileInUse,
    );
    addTearDown(() async {
      await provider.stopMonitoring();
      provider.dispose();
    });

    await provider.startMonitoring();
    expect(provider.backgroundMonitoringEnabled, isFalse);

    await tester.pump(const Duration(seconds: 10));
    await tester.pump();

    expect(positionFetchCount, 2);
    expect(provider.position, refreshedPosition);
    await provider.stopMonitoring();
    await tester.pump();
  });
}

Position _position(double latitude, double longitude, {DateTime? timestamp}) =>
    Position(
      latitude: latitude,
      longitude: longitude,
      timestamp: timestamp ?? DateTime.utc(2026, 11, 15),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
