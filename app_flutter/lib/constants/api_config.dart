import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;

class ApiConfig {
  static const bool _forceDatabaseLayouts = bool.fromEnvironment(
    'SDUI_REQUIRE_DATABASE_LAYOUTS',
  );

  static const String productionApiBaseUrl =
      'https://api-flowai.101service.com.br/api/v1';
  static const String productionWsUrl = 'wss://api-flowai.101service.com.br/ws';
  static const String productionEdgeApiBaseUrl =
      'https://velodireto-store-autocomplete.carrobomebarato.workers.dev/api/v1';
  static const String publicWebBaseUrl =
      'https://velodireto-passageiro.pages.dev';

  static const String _apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: productionApiBaseUrl,
  );
  static const String _edgeApiBaseUrl = String.fromEnvironment(
    'EDGE_API_BASE_URL',
  );
  static const String _autocompleteApiBaseUrl = String.fromEnvironment(
    'AUTOCOMPLETE_API_BASE_URL',
  );
  static const String _wsBaseUrl = String.fromEnvironment(
    'WS_BASE_URL',
    defaultValue: productionWsUrl,
  );

  /// Builds can point to an isolated environment; production remains the default.
  /// Debug builds render the bundled layout while the server layout loads,
  /// so a missing/slow backend never leaves Home blank.
  static bool get requireDatabaseLayouts => _forceDatabaseLayouts
      ? true
      : kReleaseMode && !_debugBypassDatabaseLayouts;

  /// Debug-only bypass: `flutter run --dart-define=SDUI_DEBUG_BYPASS=true`
  /// renders the bundled Home even in profile/release-like builds.
  static const bool _debugBypassDatabaseLayouts = bool.fromEnvironment(
    'SDUI_DEBUG_BYPASS',
  );

  static String? _runtimeEnv(String name) =>
      dotenv.isInitialized ? dotenv.env[name] : null;

  static String get baseUrl => _apiBaseUrl;
  static String get edgeApiBaseUrl {
    if (_edgeApiBaseUrl.isNotEmpty) return _edgeApiBaseUrl;
    if (_autocompleteApiBaseUrl.isNotEmpty) return _autocompleteApiBaseUrl;
    return productionEdgeApiBaseUrl;
  }

  static String get autocompleteBaseUrl => edgeApiBaseUrl;
  static String get wsUrl => _wsBaseUrl;

  // ── Mapbox (obrigatório) ──
  static const String _envMapboxToken = String.fromEnvironment(
    'MAPBOX_PUBLIC_TOKEN',
  );
  static const String _defaultMapboxToken =
      '[REDACTED_MAPBOX_TOKEN]';

  // `streets-v12` e' o estilo que mais se aproxima do mapa nativo do iPhone:
  // fundo bege quente, ruas brancas com contorno cinza, rodovia em amarelo e
  // areas verdes em verde suave. `light-v11` foi descartado porque lava as ruas
  // (quase invisiveis) e nao da a hierarquia de vias. Sobrescreva para testar
  // outros: --dart-define=MAPBOX_STYLE=mapbox://styles/mapbox/outdoors-v12
  static const String _envMapboxStyle = String.fromEnvironment(
    'MAPBOX_STYLE',
    defaultValue: 'mapbox://styles/mapbox/streets-v12',
  );

  static String get mapboxPublicToken => _envMapboxToken.isNotEmpty
      ? _envMapboxToken
      : (_runtimeEnv('MAPBOX_PUBLIC_TOKEN') ?? _defaultMapboxToken);
  static bool get hasMapboxToken => mapboxPublicToken.startsWith('pk.');
  static String get mapboxStyle => _envMapboxStyle;

  // Busca de endereços e rotas passam pelo backend Mapbox (/geo/*).
}
