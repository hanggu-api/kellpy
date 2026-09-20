import 'package:flutter/foundation.dart';

class ApiConfig {
  // NOTA: String.fromEnvironment só funciona em contexto `const`
  // (quebra em debug no Chrome/DDC se chamado em runtime).
  // Por isso os valores de --dart-define são capturados como const
  // e a escolha por plataforma acontece fora, nos getters.

  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String _envWsUrl = String.fromEnvironment('WS_BASE_URL');

  // Backend único compartilhado por Web, Android e iOS.
  // O ambiente local ainda pode sobrescrever estes valores com dart-define.
  // Backend local apontando para a máquina física (192.168.101.229:3001) para o celular físico (moto g34 5G)
  static const String _baseUrlRemote = 'https://flowi.101service.com.br/api/v1';
  static const String _wsUrlRemote = 'wss://flowi.101service.com.br/ws';

  /// Backend local para Web, Emulador Android e Celular Físico.
  static String get baseUrl {
    if (_envBaseUrl.isNotEmpty) return _envBaseUrl;
    if (kIsWeb) {
      final host = Uri.base.host;
      if (host == 'localhost' || host == '127.0.0.1' || host.isEmpty) {
        return 'http://localhost:3001/api/v1';
      }
    }
    return _baseUrlRemote;
  }

  static String get wsUrl {
    if (_envWsUrl.isNotEmpty) return _envWsUrl;
    if (kIsWeb) {
      final host = Uri.base.host;
      if (host == 'localhost' || host == '127.0.0.1' || host.isEmpty) {
        return 'ws://localhost:3001/ws';
      }
    }
    return _wsUrlRemote;
  }


  // ── Mapbox (obrigatório) ──
  static const String _envMapboxToken =
      String.fromEnvironment('MAPBOX_PUBLIC_TOKEN');
  static const String _defaultMapboxToken =
      '[REDACTED_MAPBOX_TOKEN]';

  static const String _envMapboxStyle = String.fromEnvironment(
    'MAPBOX_STYLE',
    defaultValue: 'mapbox://styles/mapbox/streets-v12',
  );

  static String get mapboxPublicToken =>
      _envMapboxToken.isNotEmpty ? _envMapboxToken : _defaultMapboxToken;
  static bool get hasMapboxToken => mapboxPublicToken.startsWith('pk.');
  static String get mapboxStyle => _envMapboxStyle;


  // Busca de endereços e rotas passam pelo backend Mapbox (/geo/*).
}
