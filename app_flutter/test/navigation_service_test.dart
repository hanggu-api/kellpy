import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/navigation_service.dart';
import 'package:flowai/services/provider_api.dart';

void main() {
  group('buildNavigationUri', () {
    const latitude = -5.52;
    const longitude = -47.49;

    test('builds platform-specific routes for Google Maps and Waze', () {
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

      expect(google.scheme, 'google.navigation');
      expect(google.path, 'q=$latitude,$longitude&mode=d');
      expect(waze.scheme, 'waze');
      expect(waze.queryParameters['ll'], '$latitude,$longitude');
      expect(waze.queryParameters['navigate'], 'yes');
    });

    test('uses Apple Maps URL for Apple Maps and iOS system navigation', () {
      final appleMaps = buildNavigationUri(
        app: NavigationApp.appleMaps,
        latitude: latitude,
        longitude: longitude,
        label: 'Destino',
        platform: TargetPlatform.iOS,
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

    test('uses the Google Maps URL scheme on iOS', () {
      final uri = buildNavigationUri(
        app: NavigationApp.googleMaps,
        latitude: latitude,
        longitude: longitude,
        label: 'Destino',
        platform: TargetPlatform.iOS,
      );

      expect(uri.scheme, 'comgooglemaps');
      expect(uri.queryParameters['daddr'], '$latitude,$longitude');
      expect(uri.queryParameters['directionsmode'], 'driving');
    });
  });

  group('NavigationService', () {
    test(
      'loads and saves preference through the provider profile API',
      () async {
        final api = _FakeProviderApi();
        addTearDown(api.dispose);
        final service = NavigationService(api);

        expect(await service.preference(), NavigationApp.waze);
        await service.savePreference(null);

        expect(api.lastMethod, 'PUT');
        expect(api.lastBody, {'navigationApp': null});
      },
    );

    test(
      'asks on each navigation when the server has no saved preference field',
      () async {
        final api = _FakeProviderApi()..profile = {};
        addTearDown(api.dispose);
        final service = NavigationService(api);

        expect(await service.preference(), isNull);
      },
    );

    test(
      'lists only installed external apps for the current platform',
      () async {
        final api = _FakeProviderApi();
        addTearDown(api.dispose);
        final service = NavigationService(
          api,
          canLaunch: (uri) async => uri.scheme == 'waze',
        );

        final apps = await service.availableApps(
          platform: TargetPlatform.android,
        );

        expect(apps, [NavigationApp.inApp, NavigationApp.waze]);
      },
    );
  });
}

class _FakeProviderApi extends ProviderApi {
  _FakeProviderApi() : super(token: () => null);

  String? lastMethod;
  Map<String, dynamic>? lastBody;
  Map<String, dynamic> profile = {'navigationApp': 'waze'};

  @override
  Future<dynamic> request(
    String method,
    String path, [
    Map<String, dynamic>? body,
    Map<String, String>? headers,
  ]) async {
    lastMethod = method;
    lastBody = body;
    if (method == 'PUT') {
      profile = {'navigationApp': body?['navigationApp']};
    }
    return profile;
  }
}
