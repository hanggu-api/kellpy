import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter/foundation.dart' show kIsWeb, kReleaseMode;

class ApiConfig {
  static const bool _forceDatabaseLayouts = bool.fromEnvironment(
    'SDUI_REQUIRE_DATABASE_LAYOUTS',
  );

  static const String productionApiBaseUrl =
      'https://api-flowai.101service.com.br/api/v1';
  static const String productionWsUrl = 'wss://api-flowai.101service.com.br/ws';
  static const String stagingApiBaseUrl =
      'https://uber-backend-staging.carrobomebarato.workers.dev/api/v1';
  static const String stagingWsUrl =
      'wss://uber-backend-staging.carrobomebarato.workers.dev/ws';

  /// Release builds require layouts published in the selected backend's DB.
  /// Debug builds can opt in with --dart-define=SDUI_REQUIRE_DATABASE_LAYOUTS=true.
  static bool get requireDatabaseLayouts =>
      kReleaseMode || _forceDatabaseLayouts;

  static String? _runtimeEnv(String name) =>
      dotenv.isInitialized ? dotenv.env[name] : null;

  // NOTA: String.fromEnvironment só funciona em contexto `const`
  // (quebra em debug no Chrome/DDC se chamado em runtime).
  // Por isso os valores de --dart-define são capturados como const
  // e a escolha por plataforma acontece fora, nos getters.

  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String _envWsUrl = String.fromEnvironment('WS_BASE_URL');

  static const String _debugBaseUrl = stagingApiBaseUrl;
  static const String _debugWsUrl = stagingWsUrl;

  /// Release always uses production; debug builds may target a local backend.
  static String get baseUrl {
    if (kIsWeb && _envBaseUrl.isNotEmpty) return _envBaseUrl;
    if (kReleaseMode) return productionApiBaseUrl;
    if (_envBaseUrl.isNotEmpty) return _envBaseUrl;
    final envUrl = _runtimeEnv('API_BASE_URL');
    if (envUrl != null && envUrl.isNotEmpty) return envUrl;
    return _debugBaseUrl;
  }

  static String get wsUrl {
    if (kReleaseMode) return productionWsUrl;
    if (_envWsUrl.isNotEmpty) return _normalizeWsUrl(_envWsUrl);
    final envUrl = _runtimeEnv('WS_BASE_URL');
    if (envUrl != null && envUrl.isNotEmpty) return _normalizeWsUrl(envUrl);
    return _debugWsUrl;
  }

  static String _normalizeWsUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || uri.host.isEmpty) return value;
    final scheme = uri.scheme == 'https'
        ? 'wss'
        : uri.scheme == 'http'
        ? 'ws'
        : uri.scheme;
    return uri
        .replace(scheme: scheme, port: uri.port == 0 ? null : uri.port)
        .toString();
  }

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
