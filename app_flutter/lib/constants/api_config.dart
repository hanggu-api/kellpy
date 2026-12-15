import 'package:flutter_dotenv/flutter_dotenv.dart';

import '../theme/app_appearance.dart';

class ApiConfig {
  static const String _apiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String _wsBaseUrl = String.fromEnvironment('WS_BASE_URL');
  static const String _edgeApiBaseUrl = String.fromEnvironment(
    'EDGE_API_BASE_URL',
  );
  static const bool serverDrivenLayoutsEnabled = bool.fromEnvironment(
    'ENABLE_SERVER_DRIVEN_LAYOUTS',
    defaultValue: true,
  );
  static const bool _forceDatabaseLayouts = bool.fromEnvironment(
    'SDUI_REQUIRE_DATABASE_LAYOUTS',
  );

  static const String productionApiBaseUrl =
      'https://uber-backend.carrobomebarato.workers.dev/api/v1';
  static const String stagingApiBaseUrl =
      'https://uber-backend-staging.carrobomebarato.workers.dev/api/v1';
  static const String productionEdgeApiBaseUrl =
      'https://velodireto-store-autocomplete.carrobomebarato.workers.dev/api/v1';
  static const String productionWsUrl =
      'wss://uber-backend.carrobomebarato.workers.dev/ws';
  static const String stagingWsUrl =
      'wss://uber-backend-staging.carrobomebarato.workers.dev/ws';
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
      _apiBaseUrl.isNotEmpty ? _apiBaseUrl : productionApiBaseUrl;
  static String get storeApiBaseUrl => baseUrl;
  static String get edgeApiBaseUrl => _edgeApiBaseUrl.isNotEmpty
      ? _edgeApiBaseUrl
      : productionEdgeApiBaseUrl;
  static String get autocompleteBaseUrl => baseUrl;
  static String get wsUrl => _wsBaseUrl.isNotEmpty
      ? _wsBaseUrl
      : productionWsUrl;

  // ── Mapbox (obrigatório) ──
  static const String _envMapboxToken = String.fromEnvironment(
    'MAPBOX_PUBLIC_TOKEN',
  );
  static const String _defaultMapboxToken = '';

  static String get mapboxPublicToken => _envMapboxToken.isNotEmpty
      ? _envMapboxToken
      : (_runtimeEnv('MAPBOX_PUBLIC_TOKEN') ?? _defaultMapboxToken);
  static bool get hasMapboxToken => mapboxPublicToken.startsWith('pk.');
  static String get mapboxStyle => AppAppearance.mapboxStyle;

  // O autocomplete usa TomTom no backend; rotas e demais serviços de mapa seguem
  // seus fluxos próprios.
}
