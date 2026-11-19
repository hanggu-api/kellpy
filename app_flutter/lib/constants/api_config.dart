import 'package:flutter_dotenv/flutter_dotenv.dart';

import '../theme/app_appearance.dart';

class ApiConfig {
  static const String _apiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String _wsBaseUrl = String.fromEnvironment('WS_BASE_URL');
  static const bool serverDrivenLayoutsEnabled = bool.fromEnvironment(
    'ENABLE_SERVER_DRIVEN_LAYOUTS',
    defaultValue: true,
  );
  static const bool _forceDatabaseLayouts = bool.fromEnvironment(
    'SDUI_REQUIRE_DATABASE_LAYOUTS',
  );

  static const String productionApiBaseUrl =
      'https://uber-backend.carrobomebarato.workers.dev/api/v1';
  static const String productionEdgeApiBaseUrl =
      'https://velodireto-store-autocomplete.carrobomebarato.workers.dev/api/v1';
  static const String productionWsUrl =
      'wss://uber-backend.carrobomebarato.workers.dev/ws';
  static const String publicWebBaseUrl =
      'https://velodireto-passageiro.pages.dev';

  /// Requires database layouts only when explicitly enabled for a build.
  static bool get requireDatabaseLayouts =>
      serverDrivenLayoutsEnabled &&
      _forceDatabaseLayouts &&
      !_debugBypassDatabaseLayouts;

  /// Bypasses the database requirement; SDUI can still load unless explicitly disabled.
  static const bool _debugBypassDatabaseLayouts = bool.fromEnvironment(
    'SDUI_DEBUG_BYPASS',
  );

  static String? _runtimeEnv(String name) =>
      dotenv.isInitialized ? dotenv.env[name] : null;

  static String get baseUrl =>
      _apiBaseUrl.isEmpty ? productionApiBaseUrl : _apiBaseUrl;
  static String get storeApiBaseUrl => baseUrl;
  static String get edgeApiBaseUrl => productionEdgeApiBaseUrl;
  static String get autocompleteBaseUrl => productionEdgeApiBaseUrl;
  static String get wsUrl => _wsBaseUrl.isEmpty ? productionWsUrl : _wsBaseUrl;

  // ── Mapbox (obrigatório) ──
  static const String _envMapboxToken = String.fromEnvironment(
    'MAPBOX_PUBLIC_TOKEN',
  );
  static const String _defaultMapboxToken =
      '[REDACTED_MAPBOX_TOKEN]';

  static String get mapboxPublicToken => _envMapboxToken.isNotEmpty
      ? _envMapboxToken
      : (_runtimeEnv('MAPBOX_PUBLIC_TOKEN') ?? _defaultMapboxToken);
  static bool get hasMapboxToken => mapboxPublicToken.startsWith('pk.');
  static String get mapboxStyle => AppAppearance.mapboxStyle;

  // Busca de endereços e rotas passam pelo backend Mapbox (/geo/*).
}
