import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

enum NavigationApp { inApp, googleMaps, waze, appleMaps, system }

Uri buildNavigationUri({
  required NavigationApp app,
  required double latitude,
  required double longitude,
  required String label,
  TargetPlatform platform = TargetPlatform.android,
}) {
  final destination = '$latitude,$longitude';
  return switch (app) {
    NavigationApp.googleMaps => Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': destination,
      'travelmode': 'driving',
    }),
    NavigationApp.waze => Uri.https('waze.com', '/ul', {
      'll': destination,
      'navigate': 'yes',
    }),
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
  static const _preferenceKey = 'driver_navigation_app';

  Future<NavigationApp> preference() async {
    final prefs = await SharedPreferences.getInstance();
    return NavigationApp.values
            .where((app) => app.name == prefs.getString(_preferenceKey))
            .firstOrNull ??
        NavigationApp.inApp;
  }

  Future<void> savePreference(NavigationApp app) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_preferenceKey, app.name);
  }

  Future<bool> navigate({
    required NavigationApp app,
    required double latitude,
    required double longitude,
    required String label,
  }) async {
    if (app == NavigationApp.inApp) return true;
    final uri = buildNavigationUri(
      app: app,
      latitude: latitude,
      longitude: longitude,
      label: label,
      platform: defaultTargetPlatform,
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
