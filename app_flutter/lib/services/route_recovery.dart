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
    return prefs.getString(_key);
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
