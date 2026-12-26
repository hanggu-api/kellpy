import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_config.dart';
import '../utils/app_logger.dart';

class AppAssetService {
  AppAssetService._();
  static final AppAssetService _instance = AppAssetService._();
  factory AppAssetService() => _instance;

  static const String _tag = 'AppAssetService';
  static const String _prefsKey = 'app_assets_icons';
  static const String _prefsTimestampKey = 'app_assets_timestamp';
  static const String _prefsVersionKey = 'app_assets_version';
  final int _schemaVersion = 1;

  final http.Client _client = http.Client();
  Map<String, String> _iconUrls = {};
  DateTime? _lastSyncTime;
  bool _isSyncing = false;
  final StreamController<void> _updateController =
      StreamController<void>.broadcast();

  Map<String, String> get iconUrls => Map.unmodifiable(_iconUrls);
  DateTime? get lastSyncTime => _lastSyncTime;
  Stream<void> get updates => _updateController.stream;

  /// Initialize and load cached icons
  Future<void> initialize() async {
    await _loadFromCache();
    AppLogger.info(_tag, 'Initialized with ${_iconUrls.length} cached icons');
    // Background sync
    unawaited(syncIcons());
  }

  /// Get icon URL by key (e.g., 'icons/car.webp' or just 'car.webp')
  String? getIconUrl(String key) {
    final normalizedKey = key.startsWith('icons/') ? key : 'icons/$key';
    return _iconUrls[normalizedKey];
  }

  /// Get icon URL or fallback
  String getIconUrlOrFallback(String key, String fallback) {
    return getIconUrl(key) ?? fallback;
  }

  /// Sync icons from backend
  Future<SyncResult> syncIcons({bool force = false}) async {
    if (_isSyncing && !force) {
      return SyncResult(synced: 0, fromCache: true);
    }

    _isSyncing = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastSync = prefs.getString(_prefsTimestampKey);

      final queryParams = <String, String>{};
      if (!force && lastSync != null) {
        queryParams['since'] = lastSync;
      }

      final queryString = queryParams.isEmpty
          ? ''
          : '?${queryParams.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';

      final url = '${ApiConfig.baseUrl}/app-assets/sync$queryString';
      final response = await _client.post(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final assets = Map<String, String>.from(data['assets'] as Map);
        final serverTimestamp = data['timestamp'] as String?;

        int newCount = 0;
        for (final entry in assets.entries) {
          if (!_iconUrls.containsKey(entry.key) ||
              _iconUrls[entry.key] != entry.value) {
            _iconUrls[entry.key] = entry.value;
            newCount++;
          }
        }

        await _saveToCache();

        if (serverTimestamp != null) {
          _lastSyncTime = DateTime.parse(serverTimestamp);
          await prefs.setString(_prefsTimestampKey, serverTimestamp);
        }
        await prefs.setInt(_prefsVersionKey, _schemaVersion);

        AppLogger.info(
          _tag,
          'Synced icons: $newCount new/updated, ${assets.length} total',
        );
        _updateController.add(null);
        return SyncResult(
          synced: newCount,
          total: assets.length,
          fromCache: false,
        );
      } else if (response.statusCode == 304) {
        AppLogger.debug(_tag, 'Icons not modified');
        return SyncResult(synced: 0, fromCache: true);
      } else {
        AppLogger.error(
          _tag,
          'Failed to sync icons: ${response.statusCode} ${response.body}',
        );
        return SyncResult(synced: 0, error: 'HTTP ${response.statusCode}');
      }
    } catch (e, stack) {
      AppLogger.error(_tag, 'Error syncing icons', error: e, stack: stack);
      return SyncResult(synced: 0, error: e.toString());
    } finally {
      _isSyncing = false;
    }
  }

  /// Check for updates
  Future<bool> hasUpdates() async {
    try {
      final url = '${ApiConfig.baseUrl}/app-assets?prefix=icons/';
      final response = await _client.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final assets = List<Map<String, dynamic>>.from(data['assets'] as List);
        if (assets.isEmpty) return false;

        final latestUpdate = assets
            .map((a) => DateTime.parse(a['updatedAt'] as String))
            .reduce((a, b) => a.isAfter(b) ? a : b);

        if (_lastSyncTime != null) {
          return latestUpdate.isAfter(_lastSyncTime!);
        }
        return true;
      }
    } catch (e) {
      AppLogger.error(_tag, 'Error checking for updates', error: e);
    }
    return false;
  }

  Future<void> _loadFromCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = prefs.getString(_prefsKey);
      final timestamp = prefs.getString(_prefsTimestampKey);
      final version = prefs.getInt(_prefsVersionKey);

      if (jsonString != null && version == _schemaVersion) {
        _iconUrls = Map<String, String>.from(jsonDecode(jsonString) as Map);
        if (timestamp != null) {
          _lastSyncTime = DateTime.parse(timestamp);
        }
      } else {
        _iconUrls.clear();
        _lastSyncTime = null;
        if (jsonString != null) {
          await prefs.remove(_prefsKey);
          await prefs.remove(_prefsTimestampKey);
          await prefs.remove(_prefsVersionKey);
        }
      }
    } catch (e) {
      AppLogger.error(_tag, 'Error loading icons from cache', error: e);
      _iconUrls.clear();
    }
  }

  Future<void> _saveToCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(_iconUrls));
      await prefs.setInt(_prefsVersionKey, _schemaVersion);
    } catch (e) {
      AppLogger.error(_tag, 'Error saving icons to cache', error: e);
    }
  }

  /// Clear all cached icons
  Future<void> clearCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
    await prefs.remove(_prefsTimestampKey);
    await prefs.remove(_prefsVersionKey);
    _iconUrls.clear();
    _lastSyncTime = null;
  }

  void dispose() {
    _client.close();
    _updateController.close();
  }
}

class SyncResult {
  final int synced;
  final int total;
  final bool fromCache;
  final String? error;

  SyncResult({
    required this.synced,
    this.total = 0,
    this.fromCache = false,
    this.error,
  });

  bool get success => error == null;
}

/// Helper widget to load icons from R2 with fallback
class RemoteIcon extends StatelessWidget {
  final String iconKey; // e.g., 'car.webp' or 'icons/car.webp'
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? fallback;
  final Duration cacheTimeout;

  const RemoteIcon({
    super.key,
    required this.iconKey,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.fallback,
    this.cacheTimeout = const Duration(days: 30),
  });

  @override
  Widget build(BuildContext context) {
    final service = AppAssetService();
    final url = service.getIconUrl(iconKey);

    if (url == null) {
      return fallback ??
          const Icon(
            Icons.image_not_supported,
            color: AppAppearance.paletteGrey,
          );
    }

    return Image.network(
      url,
      width: width,
      height: height,
      fit: fit,
      cacheWidth: width?.toInt(),
      cacheHeight: height?.toInt(),
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        return SizedBox(
          width: width,
          height: height,
          child: Center(
            child: CircularProgressIndicator(
              value: loadingProgress.expectedTotalBytes != null
                  ? loadingProgress.cumulativeBytesLoaded /
                        loadingProgress.expectedTotalBytes!
                  : null,
              strokeWidth: 2,
            ),
          ),
        );
      },
      errorBuilder: (context, error, stackTrace) {
        return fallback ??
            const Icon(Icons.broken_image, color: AppAppearance.paletteGrey);
      },
    );
  }
}

/// Preload icons for critical UI
Future<void> preloadCriticalIcons() async {
  final service = AppAssetService();
  await service.syncIcons(force: true);
}
