import 'package:flutter/foundation.dart' show kIsWeb;

class ApiConfig {
  // NOTA: String.fromEnvironment só funciona em contexto `const`
  // (quebra em debug no Chrome/DDC se chamado em runtime).
  // Por isso os valores de --dart-define são capturados como const
  // e a escolha por plataforma acontece fora, nos getters.

  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String _envWsUrl = String.fromEnvironment('WS_BASE_URL');

  static const String _baseUrlWeb = 'http://localhost:3001/api/v1';
  // No emulador Android, 10.0.2.2 aponta para o computador host.
  static const String _baseUrlAndroid = 'http://10.0.2.2:3001/api/v1';
  static const String _wsUrlWeb = 'ws://localhost:3001/ws';
  static const String _wsUrlAndroid = 'ws://10.0.2.2:3001/ws';

  /// Backend local para Web e emulador Android.
  /// - No celular físico, use `--dart-define=API_BASE_URL=http://SEU_IP:3001/api/v1`
  /// - Para produção, use uma URL HTTPS com `--dart-define`.
  static String get baseUrl => _envBaseUrl.isNotEmpty
      ? _envBaseUrl
      : (kIsWeb ? _baseUrlWeb : _baseUrlAndroid);

  static String get wsUrl =>
      _envWsUrl.isNotEmpty ? _envWsUrl : (kIsWeb ? _wsUrlWeb : _wsUrlAndroid);

  // Mapas: OpenStreetMap via flutter_map (custo zero, sem chave).
  // Busca de enderecos e rotas passam pelo backend (/geo/*, provedor OSM/OSRM).
}
