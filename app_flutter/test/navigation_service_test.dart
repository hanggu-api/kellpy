import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/navigation_service.dart';

void main() {
  group('buildNavigationUri', () {
    const latitude = -5.52;
    const longitude = -47.49;

    test('builds driving routes for Google Maps and Waze', () {
      final google = buildNavigationUri(
        app: NavigationApp.googleMaps,
        latitude: latitude,
        longitude: longitude,
        label: 'Destino',
      );
      final waze = buildNavigationUri(
        app: NavigationApp.waze,
        latitude: latitude,
        longitude: longitude,
        label: 'Destino',
      );

      expect(google.host, 'www.google.com');
      expect(google.queryParameters['destination'], '$latitude,$longitude');
      expect(google.queryParameters['travelmode'], 'driving');
      expect(waze.host, 'waze.com');
      expect(waze.queryParameters['ll'], '$latitude,$longitude');
      expect(waze.queryParameters['navigate'], 'yes');
    });

    test('uses Apple Maps URL for Apple Maps and iOS system navigation', () {
      final appleMaps = buildNavigationUri(
        app: NavigationApp.appleMaps,
        latitude: latitude,
        longitude: longitude,
        label: 'Destino',
      );
      final system = buildNavigationUri(
        app: NavigationApp.system,
        latitude: latitude,
        longitude: longitude,
        label: 'Destino',
        platform: TargetPlatform.iOS,
      );

      expect(appleMaps.host, 'maps.apple.com');
      expect(appleMaps.queryParameters['dirflg'], 'd');
      expect(system.host, 'maps.apple.com');
      expect(system.queryParameters['daddr'], '$latitude,$longitude');
    });

    test('uses the Android system geo intent', () {
      final uri = buildNavigationUri(
        app: NavigationApp.system,
        latitude: latitude,
        longitude: longitude,
        label: 'Praça central',
      );

      expect(uri.scheme, 'geo');
      expect(uri.path, '$latitude,$longitude');
      expect(uri.queryParameters['q'], '$latitude,$longitude(Praça central)');
    });
  });
}
