import 'package:shared_preferences/shared_preferences.dart';

class ActiveServiceStorage {
  static const _keyPrefix = 'active_service_id_';

  static Future<void> save(String userId, String serviceId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_keyPrefix$userId', serviceId);
  }

  static Future<String?> read(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_keyPrefix$userId');
  }

  static Future<void> clear(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_keyPrefix$userId');
  }
}
