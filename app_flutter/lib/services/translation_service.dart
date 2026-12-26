import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_config.dart';
import '../utils/app_logger.dart';
import 'package:flowai/l10n/generated/app_localizations.dart';

class TranslationService {
  TranslationService._();
  static final TranslationService _instance = TranslationService._();
  factory TranslationService() => _instance;

  static const String _tag = 'TranslationService';
  static const String _prefsKeyPrefix = 'translations_';
  static const String _prefsTimestampKey = 'translations_timestamp_';
  static const String _prefsVersionKey = 'translations_version_';

  // Supported locales
  static const List<String> supportedLocales = [
    'en',
    'pt_BR',
    'pt_PT',
    'es',
    'fr',
  ];

  final http.Client _client = http.Client();
  String _currentLocale = 'pt_BR';
  Map<String, String> _cachedTranslations = {};
  DateTime? _lastSyncTime;
  final int _schemaVersion = 1;
  bool _isSyncing = false;
  final StreamController<String> _localeChangeController = StreamController<String>.broadcast();

  String get currentLocale => _currentLocale;
  Map<String, String> get cachedTranslations => Map.unmodifiable(_cachedTranslations);
  DateTime? get lastSyncTime => _lastSyncTime;
  Stream<String> get localeChanges => _localeChangeController.stream;

  /// Initialize the service, load cached translations
  Future<void> initialize({String locale = 'pt_BR'}) async {
    _currentLocale = locale;
    await _loadFromCache(locale);
    AppLogger.info(_tag, 'Initialized with locale: $_currentLocale, ${_cachedTranslations.length} cached translations');
  }

  /// Change locale and load translations
  Future<void> setLocale(String locale) async {
    if (!supportedLocales.contains(locale)) {
      AppLogger.warn(_tag, 'Unsupported locale: $locale, falling back to pt_BR');
      locale = 'pt_BR';
    }

    if (_currentLocale == locale) return;

    _currentLocale = locale;
    await _loadFromCache(locale);
    _localeChangeController.add(locale);

    // Trigger background sync
    unawaited(syncTranslations());
  }

  /// Get translation for a key, with fallback chain:
  /// 1. Remote cache (from backend)
  /// 2. Local ARB (generated AppLocalizations)
  /// 3. Key itself
  String translate(String key, {List<String>? args}) {
    // 1. Try remote cache
    if (_cachedTranslations.containsKey(key)) {
      return _interpolate(_cachedTranslations[key]!, args);
    }

    // 2. Try ARB fallback (would need AppLocalizations instance)
    // This is handled by the extension method below

    // 3. Return key as fallback
    return key;
  }

  /// Translate with AppLocalizations fallback
  String translateWithFallback(String key, AppLocalizations arb, {List<String>? args}) {
    // 1. Remote cache
    if (_cachedTranslations.containsKey(key)) {
      return _interpolate(_cachedTranslations[key]!, args);
    }

    // 2. ARB fallback using reflection-like approach
    final arbValue = _getArbValue(arb, key);
    if (arbValue != null) {
      return _interpolate(arbValue, args);
    }

    // 3. Key itself
    return key;
  }

  String? _getArbValue(AppLocalizations arb, String key) {
    // Use a try-catch to handle missing keys gracefully
    try {
      // This uses the generated delegate's internal map
      return (arb as dynamic)._localizedStrings[key] as String?;
    } catch (_) {
      return null;
    }
  }

  String _interpolate(String template, List<String>? args) {
    if (args == null || args.isEmpty) return template;
    String result = template;
    for (int i = 0; i < args.length; i++) {
      result = result.replaceAll('{$i}', args[i]);
      result = result.replaceAll('{count}', args[i]); // Common ICU pattern
    }
    return result;
  }

  /// Sync translations from backend
  Future<SyncResult> syncTranslations({
    bool force = false,
    String? context,
    List<String>? keys,
  }) async {
    if (_isSyncing && !force) {
      return SyncResult(synced: 0, fromCache: true);
    }

    _isSyncing = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastSync = prefs.getString('$_prefsTimestampKey$_currentLocale');

      // Build query parameters
      final queryParams = <String, String>{};
      if (!force && lastSync != null) {
        queryParams['since'] = lastSync;
      }
      if (context != null) {
        queryParams['context'] = context;
      }
      if (keys != null && keys.isNotEmpty) {
        queryParams['keys'] = keys.join(',');
      }

      final queryString = queryParams.isEmpty
          ? ''
          : '?${queryParams.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';

      final url = '${ApiConfig.baseUrl}/translations/$_currentLocale$queryString';
      final response = await _client.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final translations = Map<String, String>.from(data['translations'] as Map);
        final serverTimestamp = data['timestamp'] as String?;

        // Merge with existing cache (server wins)
        int newCount = 0;
        for (final entry in translations.entries) {
          if (!_cachedTranslations.containsKey(entry.key) ||
              _cachedTranslations[entry.key] != entry.value) {
            _cachedTranslations[entry.key] = entry.value;
            newCount++;
          }
        }

        // Save to cache
        await _saveToCache();

        if (serverTimestamp != null) {
          _lastSyncTime = DateTime.parse(serverTimestamp);
          await prefs.setString('$_prefsTimestampKey$_currentLocale', serverTimestamp);
        }
        await prefs.setInt('$_prefsVersionKey$_currentLocale', _schemaVersion);

        AppLogger.info(_tag, 'Synced $_currentLocale: $newCount new/updated, ${translations.length} total');
        return SyncResult(synced: newCount, total: translations.length, fromCache: false);
      } else if (response.statusCode == 304) {
        // Not modified
        AppLogger.debug(_tag, 'Translations not modified for $_currentLocale');
        return SyncResult(synced: 0, fromCache: true);
      } else {
        AppLogger.error(_tag, 'Failed to sync translations: ${response.statusCode} ${response.body}');
        return SyncResult(synced: 0, error: 'HTTP ${response.statusCode}');
      }
    } catch (e, stack) {
      AppLogger.error(_tag, 'Error syncing translations', error: e, stack: stack);
      return SyncResult(synced: 0, error: e.toString());
    } finally {
      _isSyncing = false;
    }
  }

  /// Full sync for all supported locales (background)
  Future<void> syncAllLocales() async {
    final originalLocale = _currentLocale;
    for (final locale in supportedLocales) {
      _currentLocale = locale;
      await _loadFromCache(locale);
      await syncTranslations();
    }
    _currentLocale = originalLocale;
    await _loadFromCache(originalLocale);
  }

  /// Batch sync endpoint for offline-first apps
  Future<SyncResult> batchSync({
    required Map<String, String> localTranslations,
    String? lastSync,
  }) async {
    try {
      final url = '${ApiConfig.baseUrl}/translations/sync';
      final response = await _client.post(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'locale': _currentLocale,
          'translations': localTranslations,
          if (lastSync != null) 'lastSync': lastSync,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final synced = data['synced'] as int;
        final conflicts = List<String>.from(data['conflicts'] as List);

        if (conflicts.isNotEmpty) {
          AppLogger.warn(_tag, 'Sync conflicts for keys: $conflicts');
        }

        await syncTranslations(force: true); // Refresh local cache
        return SyncResult(synced: synced, conflicts: conflicts);
      } else {
        AppLogger.error(_tag, 'Batch sync failed: ${response.statusCode} ${response.body}');
        return SyncResult(synced: 0, error: 'HTTP ${response.statusCode}');
      }
    } catch (e, stack) {
      AppLogger.error(_tag, 'Error in batch sync', error: e, stack: stack);
      return SyncResult(synced: 0, error: e.toString());
    }
  }

  /// Check for updates without full sync
  Future<bool> hasUpdates() async {
    try {
      final url = '${ApiConfig.baseUrl}/translations/$_currentLocale/manifest';
      final response = await _client.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final lastUpdated = data['lastUpdated'] as String?;

        if (lastUpdated != null && _lastSyncTime != null) {
          final serverTime = DateTime.parse(lastUpdated);
          return serverTime.isAfter(_lastSyncTime!);
        }
        return true; // No local sync time, assume updates
      }
    } catch (e) {
      AppLogger.error(_tag, 'Error checking for updates', error: e);
    }
    return false;
  }

  Future<void> _loadFromCache(String locale) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = prefs.getString('$_prefsKeyPrefix$locale');
      final timestamp = prefs.getString('$_prefsTimestampKey$locale');
      final version = prefs.getInt('$_prefsVersionKey$locale');

      if (jsonString != null && version == _schemaVersion) {
        _cachedTranslations = Map<String, String>.from(jsonDecode(jsonString) as Map);
        if (timestamp != null) {
          _lastSyncTime = DateTime.parse(timestamp);
        }
      } else {
        _cachedTranslations.clear();
        _lastSyncTime = null;
        // Clear old version cache
        if (jsonString != null) {
          await prefs.remove('$_prefsKeyPrefix$locale');
          await prefs.remove('$_prefsTimestampKey$locale');
          await prefs.remove('$_prefsVersionKey$locale');
        }
      }
    } catch (e) {
      AppLogger.error(_tag, 'Error loading translations from cache', error: e);
      _cachedTranslations.clear();
    }
  }

  Future<void> _saveToCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_prefsKeyPrefix$_currentLocale',
        jsonEncode(_cachedTranslations),
      );
      await prefs.setInt('$_prefsVersionKey$_currentLocale', _schemaVersion);
    } catch (e) {
      AppLogger.error(_tag, 'Error saving translations to cache', error: e);
    }
  }

  /// Clear all cached translations
  Future<void> clearCache() async {
    final prefs = await SharedPreferences.getInstance();
    for (final locale in supportedLocales) {
      await prefs.remove('$_prefsKeyPrefix$locale');
      await prefs.remove('$_prefsTimestampKey$locale');
      await prefs.remove('$_prefsVersionKey$locale');
    }
    _cachedTranslations.clear();
    _lastSyncTime = null;
  }

  void dispose() {
    _client.close();
    _localeChangeController.close();
  }
}

class SyncResult {
  final int synced;
  final int total;
  final bool fromCache;
  final String? error;
  final List<String> conflicts;

  SyncResult({
    required this.synced,
    this.total = 0,
    this.fromCache = false,
    this.error,
    this.conflicts = const [],
  });

  bool get success => error == null;
  bool get hasConflicts => conflicts.isNotEmpty;
}

/// Extension for easy translation access in widgets
extension TranslationExtension on BuildContext {
  TranslationService get translations => TranslationService();

  String tr(String key, {List<String>? args}) {
    final arb = AppLocalizations.of(this);
    if (arb != null) {
      return translations.translateWithFallback(key, arb, args: args);
    }
    return translations.translate(key, args: args);
  }
}

/// Convenience function for non-widget contexts
String tr(String key, {List<String>? args, AppLocalizations? arb}) {
  final service = TranslationService();
  if (arb != null) {
    return service.translateWithFallback(key, arb, args: args);
  }
  return service.translate(key, args: args);
}