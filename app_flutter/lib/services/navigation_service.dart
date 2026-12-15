import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:url_launcher/url_launcher.dart';

import 'provider_api.dart';

enum NavigationApp { inApp, googleMaps, waze, appleMaps, system }

extension NavigationAppLabel on NavigationApp {
  String get label => switch (this) {
    NavigationApp.inApp => 'Navegação do app',
    NavigationApp.googleMaps => 'Google Maps',
    NavigationApp.waze => 'Waze',
    NavigationApp.appleMaps => 'Apple Maps',
    NavigationApp.system => 'Mapas do dispositivo',
  };
}

Uri buildNavigationUri({
  required NavigationApp app,
  required double latitude,
  required double longitude,
  required String label,
  TargetPlatform platform = TargetPlatform.android,
}) {
  final destination = '$latitude,$longitude';
  return switch (app) {
    NavigationApp.googleMaps =>
      platform == TargetPlatform.iOS
          ? Uri.parse(
              'comgooglemaps://?daddr=${Uri.encodeQueryComponent(destination)}&directionsmode=driving',
            )
          : Uri.parse('google.navigation:q=$destination&mode=d'),
    NavigationApp.waze => Uri.parse(
      'waze://?ll=${Uri.encodeQueryComponent(destination)}&navigate=yes',
    ),
    NavigationApp.appleMaps => Uri.https('maps.apple.com', '/', {
      'daddr': destination,
      'dirflg': 'd',
    }),
    NavigationApp.system =>
      platform == TargetPlatform.iOS
          ? Uri.https('maps.apple.com', '/', {
              'daddr': destination,
              'dirflg': 'd',
            })
          : Uri.parse(
              'geo:$destination?q=$destination(${Uri.encodeComponent(label)})',
            ),
    NavigationApp.inApp => throw ArgumentError.value(
      app,
      'app',
      'In-app navigation does not open an external URL',
    ),
  };
}

class NavigationService {
  NavigationService(this._api, {Future<bool> Function(Uri uri)? canLaunch})
    : _canLaunch = canLaunch ?? canLaunchUrl;

  final ProviderApi _api;
  final Future<bool> Function(Uri uri) _canLaunch;

  static NavigationApp? parsePreference(Object? value) {
    if (value == null) return null;
    if (value is String) {
      for (final app in NavigationApp.values) {
        if (app != NavigationApp.system && app.name == value) return app;
      }
    }
    throw const FormatException('Preferência de navegação inválida no perfil.');
  }

  Future<NavigationApp?> preference() async {
    final response = await _api.request('GET', '/providers/me');
    if (response is! Map) {
      throw StateError('O servidor não retornou a preferência de navegação.');
    }
    if (!response.containsKey('navigationApp')) return null;
    return parsePreference(response['navigationApp']);
  }

  Future<void> savePreference(NavigationApp? app) async {
    if (app == NavigationApp.system) {
      throw ArgumentError.value(app, 'app', 'Opção de navegação inválida.');
    }
    final response = await _api.request('PUT', '/providers/me', {
      'navigationApp': app?.name,
    });
    if (response is! Map ||
        !response.containsKey('navigationApp') ||
        parsePreference(response['navigationApp']) != app) {
      throw StateError(
        'Não foi possível confirmar a preferência de navegação.',
      );
    }
  }

  Future<List<NavigationApp>> availableApps({
    TargetPlatform? platform,
    bool includeInApp = true,
  }) async {
    final resolvedPlatform = platform ?? defaultTargetPlatform;
    final apps = <NavigationApp>[if (includeInApp) NavigationApp.inApp];
    if (resolvedPlatform == TargetPlatform.android) {
      for (final entry in [
        (NavigationApp.googleMaps, Uri.parse('google.navigation:q=0,0&mode=d')),
        (NavigationApp.waze, Uri(scheme: 'waze')),
      ]) {
        if (await _canLaunch(entry.$2)) apps.add(entry.$1);
      }
    } else if (resolvedPlatform == TargetPlatform.iOS) {
      for (final entry in [
        (NavigationApp.googleMaps, Uri(scheme: 'comgooglemaps')),
        (NavigationApp.waze, Uri(scheme: 'waze')),
      ]) {
        if (await _canLaunch(entry.$2)) apps.add(entry.$1);
      }
      apps.add(NavigationApp.appleMaps);
    }
    return apps;
  }

  Future<bool> navigate({
    required NavigationApp app,
    required double latitude,
    required double longitude,
    required String label,
    TargetPlatform? platform,
  }) async {
    if (app == NavigationApp.inApp) return true;
    final resolvedPlatform = platform ?? defaultTargetPlatform;
    if (app == NavigationApp.appleMaps &&
        resolvedPlatform != TargetPlatform.iOS) {
      throw ArgumentError.value(
        app,
        'app',
        'Apple Maps está disponível somente no iOS.',
      );
    }
    final uri = buildNavigationUri(
      app: app,
      latitude: latitude,
      longitude: longitude,
      label: label,
      platform: resolvedPlatform,
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
