import 'package:shared_preferences/shared_preferences.dart';

class RouteRecoveryStorage {
  static const _key = 'pending_route_after_external_flow';

  static Future<void> save(String route) async {
    if (route.trim().isEmpty || !route.startsWith('/')) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, route);
  }

  static Future<String?> read() async {
    final prefs = await SharedPreferences.getInstance();
    final route = prefs.getString(_key);
    if (route == null) return null;

    final uri = Uri.tryParse(route);
    final segments = uri?.pathSegments;
    if (uri == null ||
        segments == null ||
        segments.length != 3 ||
        segments[0] != 'client' ||
        segments[1] != 'card-payment') {
      return route;
    }

    final migratedRoute = uri
        .replace(
          path: '/client/ride-details/${Uri.encodeComponent(segments[2])}',
        )
        .toString();
    await prefs.setString(_key, migratedRoute);
    return migratedRoute;
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
