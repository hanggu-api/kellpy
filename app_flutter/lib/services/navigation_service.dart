import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

enum NavigationApp { inApp, googleMaps, waze, system }

class NavigationService {
  static const _preferenceKey = 'driver_navigation_app';

  Future<NavigationApp> preference() async {
    final prefs = await SharedPreferences.getInstance();
    return NavigationApp.values.where((app) => app.name == prefs.getString(_preferenceKey)).firstOrNull ?? NavigationApp.inApp;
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
    final query = Uri.encodeComponent(label);
    final uri = switch (app) {
      NavigationApp.googleMaps => Uri.parse('google.navigation:q=$latitude,$longitude&mode=d'),
      NavigationApp.waze => Uri.parse('waze://?ll=$latitude,$longitude&navigate=yes'),
      NavigationApp.system => Uri.parse('geo:$latitude,$longitude?q=$latitude,$longitude($query)'),
      NavigationApp.inApp => throw StateError('Navegação interna não abre URL'),
    };
    if (await canLaunchUrl(uri)) {
      return launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    // Waze pode não estar instalado; o navegador resolve a página de rota.
    if (app == NavigationApp.waze) {
      return launchUrl(
        Uri.parse('https://waze.com/ul?ll=$latitude%2C$longitude&navigate=yes'),
        mode: LaunchMode.externalApplication,
      );
    }
    return false;
  }
}
