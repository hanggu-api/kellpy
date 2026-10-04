import 'package:shared_preferences/shared_preferences.dart';

class FormDraftStorage {
  static const String _prefix = 'form_draft_';

  static String _screenPrefix(String screenKey) => '$_prefix${screenKey.trim()}';

  static String _fieldKey(String screenKey, String fieldName) =>
      '${_screenPrefix(screenKey)}_${fieldName.trim()}';

  static Future<void> save(String screenKey, String fieldName, String value) async {
    if (screenKey.trim().isEmpty || fieldName.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_fieldKey(screenKey, fieldName), value);
  }

  static Future<String?> read(String screenKey, String fieldName) async {
    if (screenKey.trim().isEmpty || fieldName.trim().isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_fieldKey(screenKey, fieldName));
  }

  static Future<Map<String, String>> readScreen(String screenKey) async {
    if (screenKey.trim().isEmpty) return <String, String>{};
    final prefs = await SharedPreferences.getInstance();
    final prefix = _screenPrefix(screenKey);
    final result = <String, String>{};

    for (final key in prefs.getKeys()) {
      if (!key.startsWith('${prefix}_')) continue;
      final value = prefs.getString(key);
      if (value != null) {
        result[key.substring(prefix.length + 1)] = value;
      }
    }

    return result;
  }

  static Future<void> clear(String screenKey, String fieldName) async {
    if (screenKey.trim().isEmpty || fieldName.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_fieldKey(screenKey, fieldName));
  }

  static Future<void> clearScreen(String screenKey) async {
    if (screenKey.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final prefix = _screenPrefix(screenKey);

    for (final key in prefs.getKeys()) {
      if (key.startsWith('${prefix}_')) {
        await prefs.remove(key);
      }
    }
  }
}
