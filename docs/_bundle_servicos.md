This file is a merged representation of a subset of the codebase, containing specifically included files and files not matching ignore patterns, combined into a single document by Repomix.

# File Summary

## Purpose
This file contains a packed representation of a subset of the repository's contents that is considered the most important context.
It is designed to be easily consumable by AI systems for analysis, code review,
or other automated processes.

## File Format
The content is organized as follows:
1. This summary section
2. Repository information
3. Directory structure
4. Repository files (if enabled)
5. Multiple file entries, each consisting of:
  a. A header with the file path (## File: path/to/file)
  b. The full contents of the file in a code block

## Usage Guidelines
- This file should be treated as read-only. Any changes should be made to the
  original repository files, not this packed version.
- When processing this file, use the file path to distinguish
  between different files in the repository.
- Be aware that this file may contain sensitive information. Handle it with
  the same level of security as you would the original repository.

## Notes
- Some files may have been excluded based on .gitignore rules and Repomix's configuration
- Binary files are not included in this packed representation. Please refer to the Repository Structure section for a complete list of file paths, including binary files
- Only files matching these patterns are included: lib/services/**, lib/repositories/**
- Files matching these patterns are excluded: build/**, **/*.g.dart
- Files matching patterns in .gitignore are excluded
- Files matching default ignore patterns are excluded
- Files are sorted by Git change count (files with more changes are at the bottom)

# Directory Structure
```
lib/
  services/
    active_service_storage.dart
    api_client.dart
    auth_service.dart
    face_liveness_native.dart
    fare_calculator.dart
    food_service.dart
    layout_service.dart
    learning_service.dart
    maps_service.dart
    navigation_service.dart
    nlp_service.dart
    pharmacy_service.dart
    provider_api.dart
    push_service.dart
    ride_location_sync.dart
    search_cache_service.dart
    spell_checker_service.dart
    support_service.dart
    verification_service.dart
    ws_service.dart
```

# Files

## File: lib/services/active_service_storage.dart
```dart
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
```

## File: lib/services/api_client.dart
```dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';
import '../utils/app_logger.dart';

class ApiClient {
  static const String _tag = 'ApiClient';
  final http.Client _client;
  final String? Function()? _tokenProvider;

  ApiClient(this._client, {this._tokenProvider});

  Map<String, String> get _headers {
    final token = _tokenProvider?.call();
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Map<String, dynamic>? _safeBody(Map<String, dynamic>? body) {
    if (body == null) return null;
    return body.map(
      (key, value) => MapEntry(
        key,
        RegExp(
              r'password|token|secret|authorization',
              caseSensitive: false,
            ).hasMatch(key)
            ? '[REDACTED]'
            : value,
      ),
    );
  }

  /// Executa a requisição com log verboso: método, URL, latência,
  /// status e body (completo em caso de erro, truncado em sucesso no modo debug).
  Future<http.Response> _send(
    String method,
    String path,
    Future<http.Response> Function(Uri, {Object? body}) fn, {
    Map<String, dynamic>? body,
  }) {
    final url = '${ApiConfig.baseUrl}$path';
    final sw = Stopwatch()..start();
    final safeBody = _safeBody(body);
    AppLogger.debug(
      _tag,
      '→ $method $url ${safeBody != null ? 'body=$safeBody' : ''}',
    );

    return fn(Uri.parse(url), body: body != null ? jsonEncode(body) : null)
        .then((resp) {
          sw.stop();
          final ms = sw.elapsedMilliseconds;
          if (resp.statusCode >= 400) {
            AppLogger.error(
              _tag,
              '← $method $url → ${resp.statusCode} (${ms}ms)',
            );
          } else {
            AppLogger.debug(
              _tag,
              '← $method $url → ${resp.statusCode} (${ms}ms)',
            );
          }
          return resp;
        })
        .catchError((e, stack) {
          sw.stop();
          AppLogger.error(
            _tag,
            '← $method $url → EXCEÇÃO após ${sw.elapsedMilliseconds}ms',
            error: e,
            stack: stack,
          );
          throw e;
        });
  }

  Future<http.Response> get(String path) =>
      _send('GET', path, (uri, {body}) => _client.get(uri, headers: _headers));

  Future<http.Response> post(String path, {Map<String, dynamic>? body}) =>
      _send(
        'POST',
        path,
        (uri, {body}) => _client.post(uri, headers: _headers, body: body),
        body: body,
      );

  Future<http.Response> patch(String path, {Map<String, dynamic>? body}) =>
      _send(
        'PATCH',
        path,
        (uri, {body}) => _client.patch(uri, headers: _headers, body: body),
        body: body,
      );

  Future<http.Response> put(String path, {Map<String, dynamic>? body}) => _send(
    'PUT',
    path,
    (uri, {body}) => _client.put(uri, headers: _headers, body: body),
    body: body,
  );

  Future<http.Response> delete(String path) => _send(
    'DELETE',
    path,
    (uri, {body}) => _client.delete(uri, headers: _headers),
  );
}
```

## File: lib/services/auth_service.dart
```dart
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_config.dart';
import '../models/user_model.dart';

class AuthService {
  final SharedPreferences _prefs;
  static const _tokenKey = 'cloudflare_auth_token';

  AuthService(this._prefs);

  String? get token => _prefs.getString(_tokenKey);

  User? get user {
    final value = _prefs.getString('auth_user');
    if (value == null) return null;
    try { return User.fromJson(Map<String, dynamic>.from(jsonDecode(value))); } catch (_) { return null; }
  }

  Future<Map<String, dynamic>> _request(String method, String path, [Map<String, dynamic>? body]) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (token != null) headers['Authorization'] = 'Bearer $token';
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final payload = jsonEncode(body ?? {});
    final response = switch (method) {
      'GET' => await http.get(uri, headers: headers),
      'PATCH' => await http.patch(uri, headers: headers, body: payload),
      _ => await http.post(uri, headers: headers, body: payload),
    };
    final decoded = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(decoded is Map && decoded['error'] != null ? decoded['error'] : 'Falha de comunicação com o backend');
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<User> register({required String name, required String phone, required String email, required String password}) async {
    final data = await _request('POST', '/auth/register', {'name': name.trim(), 'phone': phone.trim(), 'email': email.trim(), 'password': password});
    return _save(data);
  }

  Future<User> login({required String identifier, required String password}) async {
    if (!identifier.contains('@')) throw Exception('Use o e-mail para entrar');
    final data = await _request('POST', '/auth/login', {'email': identifier.trim(), 'password': password});
    return _save(data);
  }

  Future<User?> loadCurrentUser() async {
    if (token == null) return null;
    try { return _save(await _request('GET', '/users/me')); } catch (_) { await logout(); return null; }
  }

  Future<User> updateProfile({required String name, String? phone, String? email}) async {
    final data = await _request('PATCH', '/users/me', {'name': name, if (phone != null) 'phone': phone, if (email != null) 'email': email});
    return _save(data);
  }

  Future<void> updateFcmToken(String value) async => _request('PATCH', '/users/me', {'fcmToken': value});
  Future<void> clearFcmToken() async => _request('PATCH', '/users/me', {'fcmToken': null});
  Future<void> becomeProvider() async { await _request('POST', '/providers/become'); }
  Future<void> changePassword({required String currentPassword, required String newPassword}) => throw UnsupportedError('Troca de senha será disponibilizada na próxima versão');
  Future<void> deleteAccount(String password) => throw UnsupportedError('Exclusão de conta requer fluxo administrativo');
  Future<User> loginWithGoogle({required String googleId, required String email, required String name, String? avatarUrl}) => throw UnsupportedError('OAuth Google ainda não está habilitado no Worker');
  Future<User> loginWithApple({required String appleId, required String email, required String name}) => throw UnsupportedError('OAuth Apple ainda não está habilitado no Worker');

  Future<void> logout() async { await _prefs.remove(_tokenKey); await _prefs.remove('auth_user'); }

  Future<User> _save(Map<String, dynamic> data) async {
    if (data['token'] != null) await _prefs.setString(_tokenKey, data['token'] as String);
    final raw = data['user'] ?? data;
    final user = User.fromJson(Map<String, dynamic>.from(raw as Map));
    await _prefs.setString('auth_user', jsonEncode(user.toJson()));
    return user;
  }
}
```

## File: lib/services/face_liveness_native.dart
```dart
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'verification_service.dart';

/// Ponte para o SDK nativo oficial da AWS Rekognition Face Liveness.
///
/// A captura de liveness NUNCA é substituída por uma selfie simples: ou o
/// desafio oficial (anti-spoofing) roda no dispositivo, ou o fluxo permanece
/// "pendente" com mensagem clara. Em Web/desktop não há suporte nativo.
class FaceLivenessNative {
  static const MethodChannel _channel =
      MethodChannel('com.velodireto.app/face_liveness');

  /// Indica se o desafio nativo está disponível (Android/iOS com SDK embutido).
  static Future<bool> isSupported() async {
    if (kIsWeb) return false;
    try {
      final supported = await _channel.invokeMethod<bool>('isSupported');
      return supported ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Inicia o desafio de liveness com a sessão criada no backend (Rekognition).
  ///
  /// Lança [FaceLivenessUnavailableException] quando o SDK nativo não está
  /// configurado no app (ex.: falta de credenciais Cognito/IAM no dispositivo).
  static Future<void> start({
    required String sessionId,
    required TemporaryAwsCredentials credentials,
  }) async {
    if (kIsWeb) {
      throw const FaceLivenessUnavailableException(
        'Verificação facial por liveness está disponível apenas no app Android/iOS.',
      );
    }
    try {
      await _channel.invokeMethod<void>('start', {
        'sessionId': sessionId,
        'accessKeyId': credentials.accessKeyId,
        'secretAccessKey': credentials.secretAccessKey,
        'sessionToken': credentials.sessionToken,
        'region': credentials.region,
      });
    } on MissingPluginException {
      throw const FaceLivenessUnavailableException(
        'SDK nativo de liveness não está embutido nesta build.',
      );
    } on PlatformException catch (e) {
      if (e.code == 'unavailable') {
        throw FaceLivenessUnavailableException(e.message ?? 'Liveness indisponível');
      }
      rethrow;
    }
  }
}

/// Erro de indisponibilidade do SDK nativo (não é falha de rede do usuário).
class FaceLivenessUnavailableException implements Exception {
  final String message;
  const FaceLivenessUnavailableException(this.message);

  @override
  String toString() => message;
}
```

## File: lib/services/fare_calculator.dart
```dart
import 'dart:math' as math;
import 'maps_service.dart';

class FareEstimate {
  final double distanceKm;
  final double durationMinutes;
  final double price;
  final double platformFee;
  final double estimatedFuelCost;
  final double netDriverProfit;

  const FareEstimate({
    required this.distanceKm,
    required this.durationMinutes,
    required this.price,
    required this.platformFee,
    required this.estimatedFuelCost,
    required this.netDriverProfit,
  });
}

/// Calculadora de tarifa padrão Uber / 99 com detalhamento de custos e lucro líquido para o prestador.
class FareCalculator {
  // Configurações Carro
  static const double baseCar = 5.50;
  static const double perKmCar = 2.20;
  static const double perMinCar = 0.30;
  static const double minFareCar = 9.50;

  // Configurações Moto
  static const double baseMoto = 3.80;
  static const double perKmMoto = 1.40;
  static const double perMinMoto = 0.18;
  static const double minFareMoto = 6.50;

  // Taxa da plataforma (2.5%)
  static const double platformFeeRate = 0.025;

  // Estimativa de combustível (R$ 5,80/L, consumo médio 12 km/L no carro e 35 km/L na moto)
  static const double fuelPricePerLiter = 5.80;

  static FareEstimate calculate({
    required PlaceLocation origin,
    required PlaceLocation destination,
    required String category,
    List<MapPoint> route = const [],
    double surgeMultiplier = 1.0,
  }) {
    final distanceKm = route.length > 1
        ? _routeDistance(route)
        : _haversine(origin.lat, origin.lng, destination.lat, destination.lng);

    // Estimativa de tempo baseada na distância (velocidade média urbana de ~30 km/h)
    final durationMinutes = (distanceKm / 30.0) * 60.0;

    final isMoto = category.toLowerCase() == 'moto';
    final base = isMoto ? baseMoto : baseCar;
    final perKm = isMoto ? perKmMoto : perKmCar;
    final perMin = isMoto ? perMinMoto : perMinCar;
    final minFare = isMoto ? minFareMoto : minFareCar;
    final kmPerLiter = isMoto ? 35.0 : 12.0;

    final rawPrice = (base + (distanceKm * perKm) + (durationMinutes * perMin)) * surgeMultiplier;
    final finalPrice = math.max(minFare, rawPrice);

    final platformFee = finalPrice * platformFeeRate;
    final estimatedFuelCost = (distanceKm / kmPerLiter) * fuelPricePerLiter;
    final netDriverProfit = math.max(0.0, finalPrice - platformFee - estimatedFuelCost);

    return FareEstimate(
      distanceKm: distanceKm,
      durationMinutes: durationMinutes,
      price: finalPrice,
      platformFee: platformFee,
      estimatedFuelCost: estimatedFuelCost,
      netDriverProfit: netDriverProfit,
    );
  }

  static double _routeDistance(List<MapPoint> route) {
    var total = 0.0;
    for (var i = 1; i < route.length; i++) {
      total += _haversine(
        route[i - 1].lat,
        route[i - 1].lng,
        route[i].lat,
        route[i].lng,
      );
    }
    return total;
  }

  static double _haversine(double lat1, double lng1, double lat2, double lng2) {
    const earthRadiusKm = 6371.0;
    final dLat = _radians(lat2 - lat1);
    final dLng = _radians(lng2 - lng1);
    final a =
        math.pow(math.sin(dLat / 2), 2) +
        math.pow(math.sin(dLng / 2), 2) *
            math.cos(_radians(lat1)) *
            math.cos(_radians(lat2));
    return 2 * earthRadiusKm * math.asin(math.sqrt(a));
  }

  static double _radians(double degrees) => degrees * math.pi / 180;
}
```

## File: lib/services/food_service.dart
```dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';

const foodCategories = <String, String>{
  '': 'Todos',
  'pizza': 'Pizzarias',
  'burger': 'Hamburguerias',
  'espetinho': 'Espetinhos',
  'acai': 'Açaí',
  'ice_cream': 'Sorveterias',
  'fast_food': 'Lanchonetes',
  'restaurant': 'Restaurantes',
  'cafe': 'Cafeterias',
  'bakery': 'Padarias',
  'pub': 'Bares',
  'food_court': 'Praças de alimentação',
};

class FoodPlace {
  final Map<String, dynamic> data;
  FoodPlace.fromJson(this.data);
  String get name => data['name'] as String;
  String get categoryKey => data['category'] as String? ?? '';
  String get category => foodCategories[categoryKey] ?? 'Alimentação';
  String? text(String key) => data[key] as String?;
  double get distanceKm => (data['distanceKm'] as num).toDouble();
  String get distanceLabel => distanceKm < 1
      ? '${(distanceKm * 1000).round()} m'
      : '${distanceKm.toStringAsFixed(1).replaceAll('.', ',')} km';
}

class FoodService {
  FoodService({required this.tokenProvider, http.Client? client})
    : _client = client ?? http.Client();
  final String? Function() tokenProvider;
  final http.Client _client;

  Future<List<FoodPlace>> nearby({
    required double lat,
    required double lng,
    String category = '',
    String query = '',
  }) async {
    final token = tokenProvider();
    if (token == null || token.isEmpty) {
      throw Exception('Entre novamente para consultar.');
    }
    final uri = Uri.parse('${ApiConfig.baseUrl}/food/nearby').replace(
      queryParameters: {
        'lat': '$lat',
        'lng': '$lng',
        'radiusKm': '30',
        'q': query.trim(),
        if (category.isNotEmpty) 'category': category,
      },
    );
    final response = await _client
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('Não foi possível carregar os estabelecimentos.');
    }
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .map((e) => FoodPlace.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  void dispose() => _client.close();
}
```

## File: lib/services/layout_service.dart
```dart
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../models/home_layout.dart';
import '../utils/app_logger.dart';

/// Busca o layout da Home (Server-Driven UI).
///
/// O backend nunca falha aqui: se a tabela de blocos estiver vazia ou a chamada
/// der erro, ele responde com o layout padrão. Ainda assim o app tem um
/// fallback local para ficar com a Home visível offline.
class LayoutService {
  static const String _tag = 'LayoutService';
  static const Duration _cacheTtl = Duration(seconds: 60);
  static const Map<String, String> _screenTitles = {
    'login': 'Entrar na sua conta',
    'register': 'Cadastro',
    'client_profile': 'Perfil',
    'client_history': 'Histórico de viagens',
    'client_verification': 'Verificação de identidade',
    'client_ride_status': 'Acompanhar viagem',
    'client_food': 'Comer em Imperatriz',
    'client_pharmacies': 'Farmácias',
    'client_rating': 'Avaliar serviço',
    'client_wallet': 'Carteira',
    'client_card_registration': 'Cadastrar cartão',
    'client_notifications': 'Notificações',
    'provider_wallet': 'Carteira do motorista',
    'provider_activity': 'Atividade do motorista',
    'provider_settings': 'Ajustes do motorista',
    'provider_verification': 'Verificação do prestador',
    'provider_profile': 'Perfil e veículo',
  };

  final http.Client _client;
  final String? Function() _tokenProvider;

  LayoutService(
    this._client, {
    String? Function()? tokenProvider,
    bool? requireDatabaseLayouts,
  }) : _tokenProvider = tokenProvider ?? (() => null),
       requireDatabaseLayouts =
           requireDatabaseLayouts ?? ApiConfig.requireDatabaseLayouts;

  final bool requireDatabaseLayouts;
  final Map<String, HomeLayout> _cache = {};
  final Map<String, DateTime> _cachedAt = {};

  /// Carrega o layout da Home do passageiro/motorista.
  Future<HomeLayout> loadHome(String audience) async {
    final normalizedAudience = audience == 'PROVIDER' ? 'PROVIDER' : 'CLIENT';
    return _load(
      Uri.parse(
        '${ApiConfig.baseUrl}/layout/home',
      ).replace(queryParameters: {'audience': normalizedAudience}),
      normalizedAudience,
      normalizedAudience == 'CLIENT' ? _clientBlocks : _providerBlocks,
    );
  }

  /// Carrega o layout de uma tela pelo `key` (perfil, carteira, login...).
  /// Sem layout no banco o backend devolve `source: 'none'` e o app segue no
  /// código fixo em Dart — nenhum bloco é inventado aqui.
  Future<HomeLayout> loadScreen(String key) async {
    return _load(
      Uri.parse(
        '${ApiConfig.baseUrl}/layout/screen',
      ).replace(queryParameters: {'key': key}),
      key,
      [
        LayoutBlock(
          id: 'default-$key-title',
          type: 'screen_title',
          order: 10,
          title: _screenTitles[key] ?? key,
          props: const {},
          visibleWhen: const {},
        ),
        LayoutBlock(
          id: 'default-$key-content',
          type: 'native_content',
          order: 20,
          props: const {},
          visibleWhen: const {},
        ),
      ],
    );
  }

  Future<HomeLayout> _load(
    Uri uri,
    String cacheKey,
    List<LayoutBlock> fallback,
  ) async {
    final cached = _cache[cacheKey];
    final cachedAt = _cachedAt[cacheKey];
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _cacheTtl) {
      return cached;
    }

    try {
      final token = _tokenProvider();
      final response = await _client
          .get(
            uri,
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode != 200) {
        AppLogger.warn(_tag, 'layout $cacheKey -> HTTP ${response.statusCode}');
        return cached?.fromDatabase == true
            ? cached!
            : (requireDatabaseLayouts
                  ? _unavailable(cacheKey)
                  : (cached ?? _fallback(cacheKey, fallback)));
      }

      final layout = HomeLayout.fromJson(
        Map<String, dynamic>.from(jsonDecode(response.body) as Map),
      );
      if (requireDatabaseLayouts && !layout.fromDatabase) {
        return _unavailable(cacheKey);
      }
      // `none` = tela sem layout cadastrado. Guardamos o vazio para nao
      // consultar a cada build; a tela usa a versao fixa em Dart.
      _cache[cacheKey] = layout;
      _cachedAt[cacheKey] = DateTime.now();
      if (layout.blocks.isEmpty) return layout;

      AppLogger.debug(
        _tag,
        'layout $cacheKey v${layout.version} (${layout.source}) blocos=${layout.blocks.length}',
      );
      return layout;
    } catch (error) {
      AppLogger.warn(_tag, 'falha ao carregar layout $cacheKey: $error');
      return cached?.fromDatabase == true
          ? cached!
          : (requireDatabaseLayouts
                ? _unavailable(cacheKey)
                : (cached ?? _fallback(cacheKey, fallback)));
    }
  }

  void clearCache() {
    _cache.clear();
    _cachedAt.clear();
  }

  void dispose() => _client.close();

  /// Espelha o layout padrão do backend para o app não depender da rede.
  HomeLayout _fallback(String key, List<LayoutBlock> blocks) {
    final isClient = key == 'CLIENT';
    return HomeLayout(
      key: isClient
          ? 'client_home'
          : (key == 'PROVIDER' ? 'provider_home' : key),
      title: isClient
          ? 'Home do passageiro'
          : (key == 'PROVIDER'
            ? 'Home do motorista'
            : (_screenTitles[key] ?? key)),
      version: 0,
      source: 'default',
      blocks: blocks,
    );
  }

  HomeLayout _unavailable(String key) {
    final isClient = key == 'CLIENT';
    final screenKey = isClient
        ? 'client_home'
        : (key == 'PROVIDER' ? 'provider_home' : key);
    return HomeLayout(
      key: screenKey,
      title: isClient
          ? 'Home do passageiro'
          : (key == 'PROVIDER'
                ? 'Home do motorista'
                : (_screenTitles[key] ?? key)),
      version: 0,
      source: 'none',
      blocks: const [],
    );
  }

  static List<LayoutBlock> get _clientBlocks => [
    const LayoutBlock(
      id: 'default-destination',
      type: 'destination',
      order: 10,
      title: 'Para onde vamos?',
      props: {'placeholder': 'Digite o destino', 'cta': 'Buscar locais'},
      visibleWhen: {},
    ),
    const LayoutBlock(
      id: 'default-route-summary',
      type: 'route_summary',
      order: 20,
      title: 'Resumo da rota',
      props: {'showDistance': true, 'showDuration': true},
      visibleWhen: {'requiresDestination': true},
    ),
    const LayoutBlock(
      id: 'default-ride-options',
      type: 'ride_options',
      order: 30,
      title: 'Escolha seu meio de transporte',
      props: {
        'options': [
          {
            'key': 'carro',
            'label': 'Carro',
            'icon': 'directions_car',
            'color': '#1565C0',
            'enabled': true,
          },
          {
            'key': 'moto',
            'label': 'Moto',
            'icon': 'two_wheeler',
            'color': '#0B8F72',
            'enabled': true,
          },
        ],
        'selectionHint': 'Preço calculado pela rota',
      },
      visibleWhen: {'requiresDestination': true},
    ),
    const LayoutBlock(
      id: 'default-payment-selector',
      type: 'payment_selector',
      order: 40,
      title: 'Forma de pagamento',
      props: {
        'methods': [
          {'key': 'DIRECT', 'label': 'Direto', 'icon': 'cash', 'enabled': true},
          {'key': 'PIX', 'label': 'Pix', 'icon': 'pix', 'enabled': true},
          {
            'key': 'CARD',
            'label': 'Cartão',
            'icon': 'credit_card',
            'enabled': true,
          },
          {'key': 'CASH', 'label': 'Dinheiro', 'icon': 'cash', 'enabled': true},
        ],
        'defaultMethod': 'PIX',
      },
      visibleWhen: {'requiresDestination': true},
    ),
  ];

  static const List<LayoutBlock> _providerBlocks = [
    LayoutBlock(
      id: 'default-status-toggle',
      type: 'availability_toggle',
      order: 10,
      title: 'Disponibilidade',
      props: {
        'onlineLabel': 'VOCÊ ESTÁ ONLINE',
        'offlineLabel': 'VOCÊ ESTÁ OFFLINE',
      },
      visibleWhen: {},
    ),
    LayoutBlock(
      id: 'default-earnings',
      type: 'earnings_summary',
      order: 20,
      title: 'Ganhos de hoje',
      props: {'showTrips': true, 'showAverage': true},
      visibleWhen: {},
    ),
    LayoutBlock(
      id: 'default-offers',
      type: 'offer_feed',
      order: 30,
      title: 'Chamadas por perto',
      props: {'pollSeconds': 10, 'radiusKm': 20},
      visibleWhen: {'requiresAvailable': true},
    ),
    LayoutBlock(
      id: 'default-offer-modal',
      type: 'offer_modal',
      order: 40,
      title: 'Modal de oferta',
      props: {
        'mapFlex': 5,
        'cardFlex': 1,
        'cardAtTop': false,
        'declineWidth': 110,
        'buttonHeight': 54,
        'showFareCard': true,
        'showFinancialSummary': true,
      },
      visibleWhen: {},
    ),
  ];
}
```

## File: lib/services/learning_service.dart
```dart
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../utils/app_logger.dart';

typedef LearningTokenProvider = String? Function();

class LearningService {
  LearningService._();

  static final LearningService instance = LearningService._();

  static const Duration _timeout = Duration(seconds: 10);

  Future<Map<String, String>> _headers(LearningTokenProvider? tokenProvider) async {
    final token = tokenProvider?.call();
    return {
      'Content-Type': 'application/json',
      if (token?.isNotEmpty ?? false) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> sendFeedback({
    required String query,
    String? selectedId,
    required bool useful,
  }) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/feedback');
      final payload = <String, dynamic>{
        'query': query,
        'useful': useful,
      };
      if (selectedId != null && selectedId.isNotEmpty) {
        payload['selectedId'] = selectedId;
      }

      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ).timeout(_timeout);

      if (response.statusCode != 204 && response.statusCode != 200) {
        AppLogger.warn(
          'LearningService',
          'Feedback HTTP ${response.statusCode}: ${response.body}',
        );
      }
    } catch (e, s) {
      AppLogger.error('LearningService', 'Falha ao enviar feedback', error: e, stack: s);
    }
  }

  Future<void> registerSelection({
    required String query,
    required String intent,
    required String label,
    LearningTokenProvider? tokenProvider,
  }) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/select');
      final response = await http.post(
        uri,
        headers: await _headers(tokenProvider),
        body: jsonEncode({
          'query': query,
          'intent': intent,
          'label': label,
        }),
      ).timeout(_timeout);

      if (response.statusCode != 204 && response.statusCode != 200) {
        AppLogger.warn(
          'LearningService',
          'Select HTTP ${response.statusCode}: ${response.body}',
        );
      }
    } catch (e, s) {
      AppLogger.error(
        'LearningService',
        'Falha ao registrar seleção', error: e, stack: s,
      );
    }
  }

  Future<Map<String, dynamic>?> getIndexStats() async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/index/stats');
      final response = await http.get(
        uri,
        headers: {'Content-Type': 'application/json'},
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e, s) {
      AppLogger.error(
        'LearningService',
        'Falha ao obter stats', error: e, stack: s,
      );
      return null;
    }
  }

  Future<Map<String, dynamic>?> getTopIndex() async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/index/top');
      final response = await http.get(
        uri,
        headers: {'Content-Type': 'application/json'},
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e, s) {
      AppLogger.error(
        'LearningService',
        'Falha ao obter índice', error: e, stack: s,
      );
      return null;
    }
  }

  Future<void> retrainModel() async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/retrain');
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
      ).timeout(_timeout);

      if (response.statusCode != 200) {
        AppLogger.warn(
          'LearningService',
          'Retrain HTTP ${response.statusCode}: ${response.body}',
        );
      } else {
        AppLogger.debug(
          'LearningService',
          'Retrain concluído: ${response.body}',
        );
      }
    } catch (e, s) {
      AppLogger.error(
        'LearningService',
        'Falha ao retreinar modelo', error: e, stack: s,
      );
    }
  }
}
```

## File: lib/services/maps_service.dart
```dart
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../utils/app_logger.dart';
import 'fare_calculator.dart';
import 'package:uuid/uuid.dart';


typedef TokenProvider = String? Function();

/// Erro de autenticação ao buscar motoristas próximos: o token expirou ou
/// foi revogado no servidor. Quem chama deve parar o polling e pedir login.
class NearbyDriversAuthError implements Exception {
  const NearbyDriversAuthError();
}

/// Tipo de resultado retornado pelo backend com classificação da IA.
enum PlacePredictionKind { address, place, product, service }

/// Ações disponíveis para cada resultado (construídas pelo backend).
class PredictionActions {
  final bool rideHere;       // Pode pedir corrida até aqui
  final String? whatsapp;    // Link wa.me/<número>
  final String? phone;       // Número para ligar
  final String? orderUrl;    // Link de pedido online
  final String? websiteUrl;  // Site do estabelecimento

  const PredictionActions({
    this.rideHere = false,
    this.whatsapp,
    this.phone,
    this.orderUrl,
    this.websiteUrl,
  });

  factory PredictionActions.fromJson(Map<String, dynamic> json) {
    return PredictionActions(
      rideHere: json['rideHere'] as bool? ?? false,
      whatsapp: json['whatsapp'] as String?,
      phone: json['phone'] as String?,
      orderUrl: json['orderUrl'] as String?,
      websiteUrl: json['websiteUrl'] as String?,
    );
  }

  bool get hasAnyAction =>
      rideHere || whatsapp != null || phone != null || orderUrl != null || websiteUrl != null;
}

/// Modelos simples para os resultados do Google Maps Platform.
class PlacePrediction {
  final String placeId;
  final String description;
  final String? mainText;
  final String? secondaryText;
  final int? distanceMeters;
  final List<String> types;

  /// Classificação da IA: address | place | product | service
  final PlacePredictionKind kind;

  /// Status de funcionamento (null = desconhecido)
  final bool? openNow;

  /// Ações contextuais disponíveis para este resultado
  final PredictionActions actions;

  /// Metadados opcionais (ex: lat/lng de resultado da busca por IA).
  final Map<String, dynamic>? meta;

  const PlacePrediction({
    required this.placeId,
    required this.description,
    this.mainText,
    this.secondaryText,
    this.distanceMeters,
    this.types = const [],
    this.kind = PlacePredictionKind.address,
    this.openNow,
    this.actions = const PredictionActions(),
    this.meta,
  });

  factory PlacePrediction.fromJson(Map<String, dynamic> json) {
    final metaMap = json['meta'] is Map
        ? Map<String, dynamic>.from(json['meta'] as Map)
        : null;
    final rawKind = metaMap?['kind'] as String? ?? 'address';
    final kind = switch (rawKind) {
      'place'   => PlacePredictionKind.place,
      'product' => PlacePredictionKind.product,
      'service' => PlacePredictionKind.service,
      _         => PlacePredictionKind.address,
    };
    return PlacePrediction(
      placeId: json['place_id'] as String,
      description: json['description'] as String,
      mainText:
          (json['structured_formatting'] as Map?)?['main_text'] as String?,
      secondaryText:
          (json['structured_formatting'] as Map?)?['secondary_text'] as String?,
      distanceMeters: (json['distance_meters'] as num?)?.round(),
      types: (json['types'] as List? ?? const []).whereType<String>().toList(),
      kind: kind,
      openNow: metaMap?['openNow'] as bool?,
      actions: json['actions'] is Map
          ? PredictionActions.fromJson(
              Map<String, dynamic>.from(json['actions'] as Map))
          : const PredictionActions(),
      meta: metaMap,
    );
  }

  /// Coordenadas fornecidas pelo provedor, sem resolver seu ID em outro serviço.
  PlaceLocation? get location {
    final lat = meta?['lat'];
    final lng = meta?['lng'];
    if (lat is! num || lng is! num ||
        !lat.isFinite || !lng.isFinite ||
        lat.abs() > 90 || lng.abs() > 180) {
      return null;
    }
    return PlaceLocation(
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      formattedAddress: description,
    );
  }

  String get category {
    if (types.any((type) => type.contains('restaurant') || type == 'food')) {
      return 'Restaurante';
    }
    if (types.any((type) => type.contains('pharmacy'))) return 'Farmácia';
    if (types.any((type) => type.contains('hospital') || type == 'doctor')) {
      return 'Saúde';
    }
    if (types.any(
      (type) =>
          type.contains('supermarket') || type == 'grocery_or_supermarket',
    )) {
      return 'Mercado';
    }
    if (types.any((type) => type.contains('bank') || type.contains('store'))) {
      return 'Comércio';
    }
    return '';
  }

  String get distanceLabel {

    final meters = distanceMeters;
    if (meters == null) return '';
    if (meters < 1000) return '${meters}m';
    return '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  int? get durationMinutes {
    final meters = distanceMeters;
    if (meters == null || meters <= 0) return null;
    final km = meters / 1000.0;
    // Média de velocidade urbana no trânsito de Imperatriz (~30 km/h) + 2 min embarque/sinais
    return math.max(2, ((km / 30.0) * 60).round() + 2);
  }

  String get durationLabel {
    final mins = durationMinutes;
    if (mins == null) return '';
    if (mins >= 60) {
      final hours = mins ~/ 60;
      final remMins = mins % 60;
      return remMins > 0 ? '~${hours}h ${remMins}min' : '~${hours}h';
    }
    return '~$mins min';
  }

  /// Ícone e cor do status de abertura para exibição no card.
  String? get openStatusLabel {
    if (openNow == null) return null;
    return openNow! ? 'Aberto agora' : 'Fechado';
  }

  String get metaLabel {
    final parts = [
      if (category.isNotEmpty) category,
      if (distanceLabel.isNotEmpty) distanceLabel,
      if (durationLabel.isNotEmpty) durationLabel,
    ];
    return parts.join('  •  ');
  }


  String fareLabel({required bool motorcycle}) {
    final km = (distanceMeters ?? 0) / 1000.0;
    // FareCalculator trabalha com graus geográficos. O código anterior
    // passava `km` como latitude, transformando 3 km em milhares de km e
    // gerando tarifas absurdamente altas nos cards do autocomplete.
    final destinationLat = km / 111.32;
    final estimate = FareCalculator.calculate(
      origin: const PlaceLocation(lat: 0, lng: 0),
      destination: PlaceLocation(lat: destinationLat, lng: 0),
      category: motorcycle ? 'moto' : 'carro',
      route: [
        const MapPoint(0, 0),
        MapPoint(destinationLat, 0),
      ],
    );
    final prefix = distanceMeters == null ? 'a partir de ' : '';
    return '${prefix}R\$ ${estimate.price.toStringAsFixed(2).replaceAll('.', ',')}';
  }
}

class PlaceLocation {
  final double lat;
  final double lng;
  final String? formattedAddress;

  const PlaceLocation({
    required this.lat,
    required this.lng,
    this.formattedAddress,
  });
}

/// Ponto geográfico simples (latitude/longitude).
class MapPoint {
  final double lat;
  final double lng;

  const MapPoint(this.lat, this.lng);
}

class NearbyDriver {
  final String id;
  final String name;
  final String vehicle;
  final double lat;
  final double lng;

  const NearbyDriver({
    required this.id,
    required this.name,
    required this.vehicle,
    required this.lat,
    required this.lng,
  });

  factory NearbyDriver.fromJson(Map<String, dynamic> json) => NearbyDriver(
    id: json['id'] as String,
    name: json['name'] as String? ?? 'Motorista',
    vehicle: json['vehicle'] as String? ?? 'carro',
    lat: (json['lat'] as num).toDouble(),
    lng: (json['lng'] as num).toDouble(),
  );
}

/// Negócio/ponto de interesse real retornado pela Overpass API (OSM).
/// Gratuito, sem chave API.
class PoiResult {
  final String id;
  final String name;
  final String category;
  final String osmType;
  final double lat;
  final double lng;
  final int distanceM;
  final String address;
  final String? phone;
  final String? openingHours;
  final String? website;
  final bool? isOpenNow;

  const PoiResult({
    required this.id,
    required this.name,
    required this.category,
    required this.osmType,
    required this.lat,
    required this.lng,
    required this.distanceM,
    required this.address,
    this.phone,
    this.openingHours,
    this.website,
    this.isOpenNow,
  });

  factory PoiResult.fromJson(Map<String, dynamic> json) => PoiResult(
    id: json['id'] as String,
    name: json['name'] as String,
    category: json['category'] as String? ?? '',
    osmType: json['osmType'] as String? ?? 'place',
    lat: (json['lat'] as num).toDouble(),
    lng: (json['lng'] as num).toDouble(),
    distanceM: (json['distanceM'] as num).round(),
    address: json['address'] as String? ?? '',
    phone: json['phone'] as String?,
    openingHours: json['openingHours'] as String?,
    website: json['website'] as String?,
    isOpenNow: json['isOpenNow'] as bool?,
  );

  String get distanceLabel {
    if (distanceM < 1000) return '${distanceM}m';
    return '${(distanceM / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  String get emoji {
    switch (osmType) {
      case 'restaurant': return '🍽️';
      case 'fast_food': return '🍔';
      case 'cafe': return '☕';
      case 'bakery': return '🥖';
      case 'pharmacy': return '💊';
      case 'hospital': return '🏥';
      case 'clinic':
      case 'doctors': return '🩺';
      case 'dentist': return '🦷';
      case 'clothes':
      case 'fashion':
      case 'boutique': return '👗';
      case 'shoes': return '👟';
      case 'supermarket': return '🛒';
      case 'convenience':
      case 'grocery': return '🛍️';
      case 'bank': return '🏦';
      case 'atm': return '💳';
      case 'fuel': return '⛽';
      default: return '📍';
    }
  }
}

/// Serviço de mapas do VeloDireto (custo zero por padrão).
///
/// Toda busca passa pelo backend (`/geo/...`), que usa OpenStreetMap
/// (Nominatim + OSRM) sem chave nem cobrança. O Google Maps é apenas
/// renderização no aparelho (SDK nativo) e fallback de servidor
/// opt-in via `MAPS_PROVIDER=google` no backend.
class MapsService {
  /// Coordenadas do centro de Imperatriz, MA — usadas como fallback
  /// quando a localização real do usuário não está disponível.
  static const double _imperiatrizLat = -5.5266;
  static const double _imperiatrizLng = -47.4777;

  /// Raio padrão de busca em metros (50 km cobre Imperatriz e região).
  static const double defaultSearchRadiusMeters = 50000.0;

  MapsService({http.Client? client, this.tokenProvider})
    : _client = client ?? http.Client();

  final http.Client _client;
  final TokenProvider? tokenProvider;
  String? _searchSession;
  DateTime? _sessionStarted;
  int _sessionRequests = 0;
  DateTime? _nearbyUnavailableUntil;
  bool _nearbyNetworkWarningLogged = false;

  /// Última resposta NLP do backend (salva para o widget consumir após searchPlaces).
  Map<String, dynamic>? _lastNlp;
  Map<String, dynamic>? get lastNlp => _lastNlp;

  String _sessionForSearch() {
    if (_searchSession == null || _sessionRequests >= 49 ||
        DateTime.now().difference(_sessionStarted!).inSeconds >= 170) {
      _searchSession = const Uuid().v4();
      _sessionStarted = DateTime.now();
      _sessionRequests = 0;
    }
    _sessionRequests++;
    return _searchSession!;
  }

  void endSearchSession() {
    _searchSession = null;
    _sessionStarted = null;
    _sessionRequests = 0;
  }

  // As buscas de endereco/rota passam pelo backend OSM (custo zero)
  // e nao exigem chave de servidor no app.
  bool get isConfigured => true;

  Future<List<NearbyDriver>> getNearbyDrivers({
    required double lat,
    required double lng,
  }) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    final unavailableUntil = _nearbyUnavailableUntil;
    if (unavailableUntil != null && DateTime.now().isBefore(unavailableUntil)) {
      return [];
    }
    try {
      final response = await _client
          .get(
            Uri.parse('${ApiConfig.baseUrl}/geo/providers/nearby').replace(
              queryParameters: {'lat': '$lat', 'lng': '$lng', 'radiusKm': '10'},
            ),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 401) {
        // Token expirou no servidor (producao): força re-login em vez de
        // repetir a chamada a cada 5s.
        throw const NearbyDriversAuthError();
      }
      if (response.statusCode != 200) {
        AppLogger.warn(
          'MapsService',
          'NearbyDrivers HTTP ${response.statusCode}: ${response.body}',
        );
        return [];
      }
      _nearbyUnavailableUntil = null;
      _nearbyNetworkWarningLogged = false;
      final data = jsonDecode(response.body) as List;
      return data
          .map((item) => NearbyDriver.fromJson(item as Map<String, dynamic>))
          .toList();
    } on NearbyDriversAuthError {
      rethrow;
    } catch (error) {
      _nearbyUnavailableUntil = DateTime.now().add(const Duration(seconds: 30));
      if (!_nearbyNetworkWarningLogged) {
        AppLogger.warn('MapsService', 'NearbyDrivers indisponível; nova tentativa em 30s: $error');
        _nearbyNetworkWarningLogged = true;
      }
      return [];
    }
  }

  /// Autocomplete Mapbox Search Box via backend, com fallback Geocoding.
  /// Resultados temporários; chamadas sujeitas à cobrança da Mapbox.
  Future<List<PlacePrediction>> searchPlaces(
    String input, {
    String? language,
    String? region,
    double? biasLat,
    double? biasLng,
    double radiusMeters = defaultSearchRadiusMeters,
  }) async {
    if (input.trim().length < 3) return [];
    // Usa Imperatriz como fallback quando não há localização real disponível,
    // garantindo que resultados sempre sejam relevantes para a cidade.
    final effectiveLat = biasLat ?? _imperiatrizLat;
    final effectiveLng = biasLng ?? _imperiatrizLng;
    return _searchPlacesOnBackend(
      input,
      language: language,
      region: region,
      biasLat: effectiveLat,
      biasLng: effectiveLng,
      radiusMeters: radiusMeters,
    );
  }

  /// Resolve a seleção com a sessão que produziu a sugestão.
  Future<PlaceLocation?> getPlaceDetails(String placeId, {String? sessionToken}) async {
    try {
      return await _getPlaceDetailsOnBackend(placeId, sessionToken: sessionToken);
    } finally {
      endSearchSession();
    }
  }

  /// Busca negócios reais (restaurantes, farmácias, lojas, etc.) via
  /// Overpass API — 100% gratuita, sem chave API.
  ///
  /// Só retorna resultados quando o texto tem intenção de negócio
  /// detectável (ex: "farmácia", "restaurante", "roupa").
  Future<List<PoiResult>> searchPOIs(
    String input, {
    double? lat,
    double? lng,
    double radiusMeters = defaultSearchRadiusMeters,
  }) async {
    if (input.trim().length < 3) return [];
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    final effectiveLat = lat ?? _imperiatrizLat;
    final effectiveLng = lng ?? _imperiatrizLng;
    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/pois').replace(
          queryParameters: {
            'input': input,
            'lat': '$effectiveLat',
            'lng': '$effectiveLng',
            'radius': '${radiusMeters.round()}',
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) return [];
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return (data['pois'] as List? ?? [])
          .map((item) => PoiResult.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

    Future<List<PlacePrediction>> _searchPlacesOnBackend(
    String input, {
    String? language,
    String? region,
    double? biasLat,
    double? biasLng,
    double radiusMeters = defaultSearchRadiusMeters,
  }) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    // Garante que bias e radius são sempre enviados — sem isso o backend
    // retorna resultados de qualquer lugar do Brasil.
    final lat = biasLat ?? _imperiatrizLat;
    final lng = biasLng ?? _imperiatrizLng;

    // Suggestions belong to one session and are never persisted.
    final session = _sessionForSearch();
    final sw = Stopwatch()..start();

    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/places/autocomplete').replace(
          queryParameters: {
            'input': input,
            'sessionToken': session,
            'language': language ?? 'pt-BR',
            'region': region ?? 'br',
            'lat': '$lat',
            'lng': '$lng',
            'radius': '${radiusMeters.round()}',
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      sw.stop();
      if (response.statusCode != 200) {
        AppLogger.warn(
          'SMART_SEARCH',
          'HTTP ${response.statusCode} para query "$input" (${sw.elapsedMilliseconds}ms)',
        );
        return [];
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final provider = data['provider'] as String? ?? 'desconhecido';
      final isCatalog = provider == 'catalog';
      final providerLabel = isCatalog
          ? '💚 BANCO LOCAL (Custo Zero)'
          : provider == 'google'
              ? '🌐 GOOGLE PLACES API'
              : '🗺️ MAPBOX';

      // Salva o NLP do backend para o widget exibir chip de intenção
      if (data['nlp'] is Map) {
        _lastNlp = Map<String, dynamic>.from(data['nlp'] as Map);
      } else {
        _lastNlp = null;
      }

      // Workers antigos retornam `suggestions`; versões novas retornam
      // `predictions`. Aceitar ambos evita que o autocomplete fique vazio
      // enquanto o worker publicado é atualizado.
      final rawPredictions = data['predictions'] as List?;
      final rawSuggestions = data['suggestions'] as List?;
      final predictionsJson = rawPredictions ?? (rawSuggestions ?? []).map((item) {
        final suggestion = Map<String, dynamic>.from(item as Map);
        return {
          'place_id': 'osm:${suggestion['placeId']}',
          'description': suggestion['description'] ?? '',
          'structured_formatting': {
            'main_text': suggestion['description'] ?? '',
            'secondary_text': '',
          },
          'types': ['geocode'],
          'source': 'mapbox',
          'meta': {
            'lat': suggestion['lat'],
            'lng': suggestion['lng'],
            'kind': 'address',
          },
        };
      }).toList();
      final predictions = predictionsJson
          .map((item) => PlacePrediction.fromJson(item as Map<String, dynamic>))
          .take(10)
          .toList();

      final nlpKind = _lastNlp?['kind'] ?? 'desconhecido';
      final nlpCategory = _lastNlp?['category'] ?? '-';
      final nlpSource = _lastNlp?['source'] ?? '-';

      AppLogger.info(
        'SMART_SEARCH',
        'Query: "$input" | Provedor: $providerLabel | Resultados: ${predictions.length} | NLP: {kind: $nlpKind, cat: $nlpCategory, src: $nlpSource} | Latência: ${sw.elapsedMilliseconds}ms',
      );

      return predictions;
    } catch (error) {
      sw.stop();
      AppLogger.warn(
        'SMART_SEARCH',
        'Falha na busca para "$input" (${sw.elapsedMilliseconds}ms): $error',
      );
      _lastNlp = null;
      return [];
    }
  }

  Future<PlaceLocation?> _getPlaceDetailsOnBackend(String placeId, {String? sessionToken}) async {
    final token = tokenProvider?.call();
    if (token?.isEmpty ?? true) return null;
    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/places/details').replace(
          queryParameters: {
            'placeId': placeId,
            if (sessionToken != null && sessionToken.isNotEmpty)
              'sessionToken': sessionToken,
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return PlaceLocation(
        lat: (data['lat'] as num).toDouble(),
        lng: (data['lng'] as num).toDouble(),
        formattedAddress: data['address'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  /// Converte um endereço em coordenadas (Geocoding).
  Future<PlaceLocation?> geocodeAddress(String address) async {
    if (address.trim().isEmpty) return null;
    final predictions = await _searchPlacesOnBackend(address);
    if (predictions.isEmpty) return null;
    final prediction = predictions.first;
    if (prediction.location != null) {
      endSearchSession();
      return prediction.location;
    }
    return getPlaceDetails(prediction.placeId,
        sessionToken: prediction.meta?['sessionToken'] as String?);
  }

  /// Converte coordenadas em endereço (Geocoding reverso).
  Future<String?> reverseGeocode(double lat, double lng) async {
    return _reverseGeocodeOnBackend(lat, lng);
  }

  Future<String?> _reverseGeocodeOnBackend(double lat, double lng) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return null;
    try {
      final response = await _client.get(
        Uri.parse(
          '${ApiConfig.baseUrl}/geo/reverse',
        ).replace(queryParameters: {'lat': '$lat', 'lng': '$lng'}),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return data['address'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Busca a rota entre dois pontos (OSRM via backend, custo zero).
  /// Retorna a lista de pontos decodificados da polilinha.
  Future<List<MapPoint>> getRoute({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
  }) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/directions').replace(
          queryParameters: {
            'originLat': '$originLat',
            'originLng': '$originLng',
            'destLat': '$destLat',
            'destLng': '$destLng',
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) {
        AppLogger.warn(
          'MapsService',
          'Directions HTTP ${response.statusCode}: ${response.body}',
        );
        return [];
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final encoded = data['encoded'] as String?;
      if (encoded != null) return decodePolyline(encoded);
      final points = data['points'] as List?;
      return (points ?? const []).whereType<Map>().map((point) => MapPoint(
        (point['lat'] as num).toDouble(),
        (point['lng'] as num).toDouble(),
      )).toList();
    } catch (_) {
      return [];
    }
  }

  /// Decodifica polilinha (mesmo algoritmo Google/OSRM).
  static List<MapPoint> decodePolyline(String encoded) {
    final points = <MapPoint>[];
    var index = 0;
    var lat = 0;
    var lng = 0;

    while (index < encoded.length) {
      var b = 0;
      var shift = 0;
      var result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      points.add(MapPoint(lat / 1e5, lng / 1e5));
    }

    return points;
  }

  void dispose() {
    _client.close();
  }
}
```

## File: lib/services/navigation_service.dart
```dart
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

enum NavigationApp { inApp, googleMaps, waze, appleMaps, system }

Uri buildNavigationUri({
  required NavigationApp app,
  required double latitude,
  required double longitude,
  required String label,
  TargetPlatform platform = TargetPlatform.android,
}) {
  final destination = '$latitude,$longitude';
  return switch (app) {
    NavigationApp.googleMaps => Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': destination,
      'travelmode': 'driving',
    }),
    NavigationApp.waze => Uri.https('waze.com', '/ul', {
      'll': destination,
      'navigate': 'yes',
    }),
    NavigationApp.appleMaps => Uri.https('maps.apple.com', '/', {
      'daddr': destination,
      'dirflg': 'd',
    }),
    NavigationApp.system =>
      platform == TargetPlatform.iOS
          ? Uri.https('maps.apple.com', '/', {
              'daddr': destination,
              'dirflg': 'd',
            })
          : Uri.parse(
              'geo:$destination?q=$destination(${Uri.encodeComponent(label)})',
            ),
    NavigationApp.inApp => throw ArgumentError.value(
      app,
      'app',
      'In-app navigation does not open an external URL',
    ),
  };
}

class NavigationService {
  static const _preferenceKey = 'driver_navigation_app';

  Future<NavigationApp> preference() async {
    final prefs = await SharedPreferences.getInstance();
    return NavigationApp.values
            .where((app) => app.name == prefs.getString(_preferenceKey))
            .firstOrNull ??
        NavigationApp.inApp;
  }

  Future<void> savePreference(NavigationApp app) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_preferenceKey, app.name);
  }

  Future<bool> navigate({
    required NavigationApp app,
    required double latitude,
    required double longitude,
    required String label,
  }) async {
    if (app == NavigationApp.inApp) return true;
    final uri = buildNavigationUri(
      app: app,
      latitude: latitude,
      longitude: longitude,
      label: label,
      platform: defaultTargetPlatform,
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
```

## File: lib/services/nlp_service.dart
```dart
import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../utils/app_logger.dart';
import '../constants/api_config.dart';
import 'maps_service.dart';

/// Resultado da análise NLP da query do usuário.
class NlpAnalysis {
  final String originalQuery;
  final String correctedQuery;
  final String intent;
  final String category;
  final List<String> suggestions;
  final double confidence;
  final List<Map<String, dynamic>> addresses;

  /// Raio (m) usado na busca geolocalizada no backend.
  final double radius;

  const NlpAnalysis({
    required this.originalQuery,
    required this.correctedQuery,
    required this.intent,
    required this.suggestions,
    required this.confidence,
    this.addresses = const [],
    this.category = '',
    this.radius = 0,
  });

  factory NlpAnalysis.fromJson(Map<String, dynamic> json) => NlpAnalysis(
        originalQuery: json['originalQuery'] as String? ?? '',
        correctedQuery: json['correctedQuery'] as String? ?? '',
        intent: json['intent'] as String? ?? '',
        category: json['category'] as String? ?? '',
        suggestions:
            (json['suggestions'] as List? ?? []).whereType<String>().toList(),
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
        addresses: (json['addresses'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
        radius: (json['radius'] as num?)?.toDouble() ?? 0,
      );
}

/// Serviço de NLP com Cloudflare AI (Workers AI).
///
/// Usa os endpoints `/api/v1/ai/analyze` e `/api/v1/ai/search` para:
/// 1. Corrigir consultas mal escritas (ex: "sorvete portem" → "sorveteria")
/// 2. Mapear intenções do usuário (ex: "quero sorvete" → categoria "food")
/// 3. Entender contexto em linguagem natural via LLM (Llama 3.2)
/// 4. Retornar endereços REAIS (OpenStreetMap) onde o serviço está disponível
class NlpService {
  NlpService({http.Client? client, this.tokenProvider, this.userLat, this.userLng})
      : _client = client ?? http.Client();

  final http.Client _client;
  final TokenProvider? tokenProvider;

  /// Posição do usuário para ordenar endereços por distância (opcional;
  /// fallback: centro de Imperatriz, MA).
  final double? userLat;
  final double? userLng;

  void dispose() => _client.close();

  static const Duration _timeout = Duration(seconds: 10);

  Map<String, String> _authHeaders() {
    final token = tokenProvider?.call();
    return (token == null || token.isEmpty)
        ? const {}
        : {'Authorization': 'Bearer $token'};
  }

  /// Análise NLP da consulta (correção + intenção) via Cloudflare AI.
  /// Sem token válido o backend responde 401 → cai para análise local.
  Future<NlpAnalysis> analyzeQuery(String query) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/ai/analyze')
          .replace(queryParameters: {'q': query});
      final response = await _client
          .get(uri, headers: _authHeaders())
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return NlpAnalysis.fromJson(data);
      }

      AppLogger.warn('NlpService', 'HTTP ${response.statusCode}: ${response.body}');
      return fallbackAnalysis(query);
    } catch (e, s) {
      AppLogger.error('NlpService', 'Falha ao analisar query', error: e, stack: s);
      return fallbackAnalysis(query);
    }
  }

  /// Busca endereços REAIS onde há o serviço pedido, via IA no backend
  /// (`/ai/search`): LLM classifica a consulta + Overpass/OSM devolve
  /// estabelecimentos reais com coordenadas (nada é inventado pelo modelo).
  ///
  /// `originLat/Lng`: posição do usuário, usada para ordenar por distância.
  Future<List<PlacePrediction>> searchAiPlaces(
    String query, {
    double? originLat,
    double? originLng,
  }) async {
    try {
      final lat = originLat ?? userLat ?? -5.5266;
      final lng = originLng ?? userLng ?? -47.4777;
      final uri = Uri.parse('${ApiConfig.baseUrl}/ai/search')
          .replace(queryParameters: {
        'q': query,
        'lat': '$lat',
        'lng': '$lng',
        'radius': '30000',
      });
      final response = await _client
          .get(uri, headers: _authHeaders())
          .timeout(_timeout);

      if (response.statusCode != 200) {
        AppLogger.warn(
            'NlpService', 'Search HTTP ${response.statusCode}: ${response.body}');
        return [];
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final addresses = (data['addresses'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      return addresses.map<PlacePrediction>((addr) {
        final name = (addr['name'] as String?) ?? '';
        final address = (addr['address'] as String?) ?? '';
        final addrLat = (addr['lat'] as num?)?.toDouble();
        final addrLng = (addr['lng'] as num?)?.toDouble();
        final category = (addr['category'] as String?) ?? 'other';

        // Distância real até o usuário (haversine) para exibir/ordenar.
        int? distanceM;
        if (addrLat != null && addrLng != null) {
          distanceM = _haversineMeters(lat, lng, addrLat, addrLng);
        }

        final meta = <String, dynamic>{'category': category};
        if (addrLat != null) meta['lat'] = addrLat;
        if (addrLng != null) meta['lng'] = addrLng;

        return PlacePrediction(
          placeId: 'ai:${addrLat ?? 0}:${addrLng ?? 0}:$name',
          description: address.isNotEmpty ? address : name,
          mainText: name.isNotEmpty ? name : address,
          secondaryText: address,
          distanceMeters: distanceM,
          types: [category],
          meta: meta,
        );
      }).toList();
    } catch (e, s) {
      AppLogger.error('NlpService', 'Falha ao buscar lugares (IA)', error: e, stack: s);
      return [];
    }
  }

  /// Distância haversine em metros (sem depender do backend).
  static int _haversineMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const r = 6371000.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLng = _degToRad(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degToRad(lat1)) *
            math.cos(_degToRad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return (r * c).round();
  }

  static double _degToRad(double deg) => deg * math.pi / 180.0;

  NlpAnalysis fallbackAnalysis(String query) {
    final lower = query.toLowerCase();
    String intent = '';
    final suggestions = <String>[];

    if (lower.contains('sorvete') || lower.contains('gelado')) {
      intent = 'busca_sorveteria';
      suggestions.addAll(['sorveteria', 'geladaria', 'doces']);
    } else if (lower.contains('farm')) {
      intent = 'busca_farmacia';
      suggestions.addAll(['farmácia', 'drograria', '24h']);
    } else if (lower.contains('shop') || lower.contains('compra')) {
      intent = 'busca_shopping';
      suggestions.addAll(['shopping', 'centro comercial', 'lojas']);
    } else if (lower.contains('restau') || lower.contains('comer')) {
      intent = 'busca_restaurante';
      suggestions.addAll(['restaurante', 'lanchonete', 'comida']);
    } else if (lower.contains('posto') || lower.contains('gaso')) {
      intent = 'busca_posto';
      suggestions.addAll(['posto de gasolina', 'combustível', 'gasolina']);
    }

    return NlpAnalysis(
      originalQuery: query,
      correctedQuery: query,
      intent: intent,
      suggestions: suggestions,
      confidence: intent.isNotEmpty ? 0.7 : 0.4,
      addresses: [],
    );
  }
}
```

## File: lib/services/pharmacy_service.dart
```dart
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../utils/app_logger.dart';
import 'maps_service.dart' show TokenProvider;

/// Farmácia com distância calculada no backend (haversine).
class Pharmacy {
  final String id;
  final String name;
  final String address;
  final String? neighborhood;
  final String city;
  final String? zipCode;
  final String? phone;
  final String? website;
  final String? instagram;
  final String? logoUrl;
  final String? imageUrl;
  final double lat;
  final double lng;
  final double? distanceKm;
  final bool is24h;

  const Pharmacy({
    required this.id,
    required this.name,
    required this.address,
    this.neighborhood,
    required this.city,
    this.zipCode,
    this.phone,
    this.website,
    this.instagram,
    this.logoUrl,
    this.imageUrl,
    required this.lat,
    required this.lng,
    this.distanceKm,
    this.is24h = false,
  });

  factory Pharmacy.fromJson(Map<String, dynamic> json) => Pharmacy(
        id: json['id'] as String,
        name: json['name'] as String,
        address: json['address'] as String? ?? '',
        neighborhood: json['neighborhood'] as String?,
        city: json['city'] as String? ?? 'Imperatriz',
        zipCode: json['zipCode'] as String?,
        phone: json['phone'] as String?,
        website: json['website'] as String?,
        instagram: json['instagram'] as String?,
        logoUrl: json['logoUrl'] as String?,
        imageUrl: json['imageUrl'] as String?,
        lat: (json['lat'] as num).toDouble(),
        lng: (json['lng'] as num).toDouble(),
        distanceKm: (json['distanceKm'] as num?)?.toDouble(),
        is24h: json['is24h'] as bool? ?? false,
      );

  String get distanceLabel {
    final km = distanceKm;
    if (km == null) return '';
    if (km < 1) return '${(km * 1000).round()}m';
    return '${km.toStringAsFixed(1).replaceAll('.', ',')} km';
  }
}

/// Remédio do catálogo.
class Medicine {
  final String id;
  final String name;
  final String? dosage;
  final String category;

  const Medicine({
    required this.id,
    required this.name,
    this.dosage,
    required this.category,
  });

  factory Medicine.fromJson(Map<String, dynamic> json) => Medicine(
        id: json['id'] as String,
        name: json['name'] as String,
        dosage: json['dosage'] as String?,
        category: json['category'] as String? ?? 'geral',
      );
}

/// Farmácia + preço do remédio clicado + distância.
class MedicineOffer {
  final Pharmacy pharmacy;
  final double? price;

  const MedicineOffer({required this.pharmacy, this.price});

  String get priceLabel =>
      price == null ? 'Preço e disponibilidade a consultar' : 'R\$ ${price!.toStringAsFixed(2)}';
}

/// Cliente HTTP do módulo farmácia (`/pharmacies/*` no backend).
class PharmacyService {
  PharmacyService({http.Client? client, this.tokenProvider})
      : _client = client ?? http.Client();

  final http.Client _client;
  final TokenProvider? tokenProvider;

  Map<String, String>? get _auth {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return null;
    return {'Authorization': 'Bearer $token'};
  }

  /// Farmácias próximas ordenadas por distância.
  Future<List<Pharmacy>> nearby({
    required double lat,
    required double lng,
    double radiusKm = 30,
  }) async {
    final auth = _auth;
    if (auth == null) return [];
    try {
      final resp = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/pharmacies/nearby').replace(
          queryParameters: {
            'lat': '$lat',
            'lng': '$lng',
            'radiusKm': '$radiusKm',
          },
        ),
        headers: auth,
      );
      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body) as List;
      return data
          .map((e) => Pharmacy.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      AppLogger.warn('PharmacyService', 'nearby falhou: $e');
      return [];
    }
  }

  /// Autocomplete de remédios.
  Future<List<Medicine>> searchMedicines(String q) async {
    final auth = _auth;
    if (auth == null || q.trim().length < 2) return [];
    try {
      final resp = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/pharmacies/medicines').replace(
          queryParameters: {'q': q.trim()},
        ),
        headers: auth,
      );
      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body) as List;
      return data
          .map((e) => Medicine.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// ⭐ Ao clicar no remédio: farmácias com estoque, por distância.
  Future<List<MedicineOffer>> pharmaciesForMedicine({
    required String medicineId,
    required double lat,
    required double lng,
    double radiusKm = 30,
  }) async {
    final auth = _auth;
    if (auth == null) return [];
    try {
      final resp = await _client.get(
        Uri.parse(
          '${ApiConfig.baseUrl}/pharmacies/medicines/$medicineId/nearby',
        ).replace(
          queryParameters: {
            'lat': '$lat',
            'lng': '$lng',
            'radiusKm': '$radiusKm',
          },
        ),
        headers: auth,
      );
      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final list = data['pharmacies'] as List? ?? const [];
      return list.map((e) {
        final m = e as Map<String, dynamic>;
        return MedicineOffer(
          pharmacy:
              Pharmacy.fromJson(m['pharmacy'] as Map<String, dynamic>),
          price: (m['price'] as num?)?.toDouble(),
        );
      }).toList();
    } catch (e) {
      AppLogger.warn('PharmacyService', 'pharmaciesForMedicine falhou: $e');
      return [];
    }
  }

  void dispose() => _client.close();
}
```

## File: lib/services/provider_api.dart
```dart
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';

class ProviderApi {
  final http.Client _client;
  final String? Function() token;
  ProviderApi({required this.token, http.Client? client}) : _client = client ?? http.Client();

  Future<dynamic> request(String method, String path, [Map<String, dynamic>? body]) async {
    final req = http.Request(method, Uri.parse('${ApiConfig.baseUrl}$path'));
    req.headers['Content-Type'] = 'application/json';
    final value = token();
    if (value != null) req.headers['Authorization'] = 'Bearer $value';
    if (body != null) req.body = jsonEncode(body);
    try {
      final response = await (() async {
        return http.Response.fromStream(await _client.send(req));
      })().timeout(const Duration(seconds: 15));
      dynamic data;
      try { data = response.body.isEmpty ? null : jsonDecode(response.body); }
      catch (_) { throw Exception('Resposta inválida do servidor (${response.statusCode}).'); }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(data is Map ? data['error'] ?? 'Falha na solicitação' : 'Falha na solicitação');
      }
      return data;
    } on TimeoutException {
      throw Exception('O servidor demorou para responder. Tente novamente.');
    } on http.ClientException {
      throw Exception('Sem conexão com o servidor. Verifique sua conexão.');
    }
  }

  void dispose() => _client.close();
}
```

## File: lib/services/push_service.dart
```dart
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import '../utils/app_logger.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  AppLogger.info(
    'PushService',
    'Push em background: ${message.notification?.title} data=${message.data}',
  );
}

class PushService {
  static const String _tag = 'PushService';
  static const String _channelId = 'rides';
  static const String _channelName = 'Corridas';
  static bool _initialized = false;
  static GoRouter? _router;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  /// Retorna o token FCM atual (ou null). Usado pelo AuthProvider para
  /// reenviar o token apos login/registro sem duplicar logica de permissao.
  static Future<String?> getTokenForSync() async {
    try {
      return await FirebaseMessaging.instance.getToken();
    } catch (e) {
      AppLogger.warn(_tag, 'getToken falhou: $e');
      return null;
    }
  }

  static Future<void> init({
    required GoRouter router,
    required Future<void> Function(String token) syncToken,
  }) async {
    if (_initialized) return;
    _initialized = true;
    _router = router;
    await _initLocalNotifications();
    final messaging = FirebaseMessaging.instance;
    try {
      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
    } catch (e) {
      AppLogger.warn(_tag, 'Falha foreground options: $e');
    }
    try {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    } catch (e) {
      AppLogger.warn(_tag, 'Falha background handler: $e');
    }
    NotificationSettings settings;
    try {
      settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      AppLogger.info(_tag, 'Permissao push: ${settings.authorizationStatus}');
    } catch (e) {
      AppLogger.warn(_tag, 'Falha permissao push: $e');
      return;
    }
    if (settings.authorizationStatus == AuthorizationStatus.denied) {
      AppLogger.warn(_tag, 'Push negado pelo usuario — inativo');
      return;
    }
    try {
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        AppLogger.info(_tag, 'FCM token ok (${token.substring(0, 10)}...)');
        await syncToken(token);
      }
    } catch (e) {
      AppLogger.warn(_tag, 'Falha token inicial: $e');
    }
    messaging.onTokenRefresh.listen((newToken) async {
      try {
        await syncToken(newToken);
      } catch (e) {
        AppLogger.warn(_tag, 'Falha token rotacionado: $e');
      }
    });
    FirebaseMessaging.onMessage.listen((message) {
      AppLogger.info(_tag, 'Push foreground: ${message.notification?.title}');
      _showSystemNotification(message);
    });
    FirebaseMessaging.onMessageOpenedApp.listen(_handleTap);
    try {
      final initial = await messaging.getInitialMessage();
      if (initial != null) _handleTap(initial);
    } catch (e) {
      AppLogger.warn(_tag, 'Falha getInitialMessage: $e');
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        final apns = await messaging.getAPNSToken();
        AppLogger.info(_tag, 'APNs token: ${apns != null ? "ok" : "pendente"}');
      } catch (e) {
        AppLogger.warn(_tag, 'APNs indisponivel: $e');
      }
    }
  }

  static Future<void> _initLocalNotifications() async {
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: android);
    await _localNotifications.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) {
        final serviceId = response.payload;
        if (serviceId == null || serviceId.isEmpty) return;
        _handleTapData({'serviceId': serviceId});
      },
    );
    final androidPlugin = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: 'Alertas de corridas e atualizações do serviço',
        importance: Importance.max,
        playSound: true,
      ),
    );
    await androidPlugin?.requestNotificationsPermission();
  }

  static Future<void> _showSystemNotification(RemoteMessage message) async {
    final title = message.notification?.title ?? 'Nova atualizacao';
    final body = message.notification?.body ?? '';
    try {
      await _localNotifications.show(
        message.hashCode,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: 'Alertas de corridas e atualizações do serviço',
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
            icon: '@mipmap/ic_launcher',
          ),
        ),
        payload: message.data['serviceId']?.toString(),
      );
    } catch (e) {
      AppLogger.warn(_tag, 'Falha ao mostrar notificacao do sistema: $e');
    }
  }

  static void _handleTap(RemoteMessage message) {
    _handleTapData(message.data);
  }

  static void _handleTapData(Map<String, dynamic> data) {
    final router = _router;
    final serviceId = data['serviceId']?.toString();
    if (router == null || serviceId == null || serviceId.isEmpty) {
      AppLogger.warn(_tag, 'Tap push sem serviceId — ignorado');
      return;
    }
    AppLogger.info(_tag, 'Tap push vai para corrida $serviceId');
    try {
      final type = data['type']?.toString() ?? '';
      final providerNotification =
          type == 'DISPATCH' ||
          type == 'OFFER_ACCEPTED' ||
          type == 'RIDE_CANCELLED_COMPENSATION';
      router.go(providerNotification ? '/provider/home' : '/client/home');
    } catch (e) {
      AppLogger.warn(_tag, 'Falha navegar tap push: $e');
    }
  }
}
```

## File: lib/services/ride_location_sync.dart
```dart
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../constants/api_config.dart';

class RideLocationSync {
  static const _queueLimit = 500;
  static const _batchLimit = 100;
  static const _uuid = Uuid();

  final String? Function() tokenProvider;
  final http.Client _client;
  final Map<String, Future<void>> _flushes = {};

  RideLocationSync({
    required this.tokenProvider,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Future<void> record({
    required String serviceId,
    required String userId,
    required String role,
    required double lat,
    required double lng,
    required DateTime capturedAt,
  }) async {
    final key = _queueKey(serviceId, userId, role);
    final prefs = await SharedPreferences.getInstance();
    final pending = _readQueue(prefs.getString(key));
    pending.add({
      'id': _uuid.v4(),
      'lat': lat,
      'lng': lng,
      'capturedAt': capturedAt.toUtc().toIso8601String(),
    });
    if (pending.length > _queueLimit) {
      pending.removeRange(0, pending.length - _queueLimit);
    }
    await prefs.setString(key, jsonEncode(pending));
    await flush(serviceId: serviceId, userId: userId, role: role);
  }

  Future<void> flush({
    required String serviceId,
    required String userId,
    required String role,
  }) async {
    final key = _queueKey(serviceId, userId, role);
    final active = _flushes[key];
    if (active != null) return active;
    final operation = _flushQueue(key, serviceId);
    _flushes[key] = operation;
    try {
      await operation;
    } finally {
      if (identical(_flushes[key], operation)) _flushes.remove(key);
    }
  }

  Future<void> _flushQueue(String key, String serviceId) async {
    final token = tokenProvider();
    if (token == null || token.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    while (true) {
      final pending = _readQueue(prefs.getString(key));
      if (pending.isEmpty) return;
      final batch = pending.take(_batchLimit).toList(growable: false);
      http.Response response;
      try {
        response = await _client
            .post(
              Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/locations'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: jsonEncode({'points': batch}),
            )
            .timeout(const Duration(seconds: 8));
      } catch (_) {
        return;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) return;

      final uploadedIds = batch.map((point) => point['id']).toSet();
      final remaining = _readQueue(prefs.getString(key))
        ..removeWhere((point) => uploadedIds.contains(point['id']));
      if (remaining.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setString(key, jsonEncode(remaining));
      }
    }
  }

  List<Map<String, dynamic>> _readQueue(String? value) {
    if (value == null || value.isEmpty) return [];
    try {
      return (jsonDecode(value) as List)
          .whereType<Map>()
          .map((point) => Map<String, dynamic>.from(point))
          .toList();
    } catch (_) {
      return [];
    }
  }

  String _queueKey(String serviceId, String userId, String role) =>
      'ride_location_outbox_${role}_${userId}_$serviceId';

  void dispose() => _client.close();
}
```

## File: lib/services/search_cache_service.dart
```dart
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/maps_service.dart';
import '../utils/app_logger.dart';

/// Serviço para cache local de buscas de localização.
///
/// Grava localmente no dispositivo (shared_preferences) os resultados das
/// buscas via API paga (Nominatim/Mapbox), de modo que buscas repetidas por
/// qualquer usuário do app sejam atendidas do cache sem consumir quota da API.
class SearchCacheService {
  // v2 invalida resultados antigos que não tinham as coordenadas do Mapbox.
  // Sem meta.lat/meta.lng, selecionar um item exigia uma consulta de detalhes
  // e deixava a tela de autocomplete aberta.
  static const String _cacheKey = 'search_cache_v2';

  /// Salva uma busca e seus resultados no cache local.
  Future<void> saveSearch(String query, List<PlacePrediction> results) async {
    if (query.trim().isEmpty || results.isEmpty) return;

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<dynamic> raw = jsonDecode(prefs.getString(_cacheKey) ?? '[]');

    final Map<String, dynamic> entry = {
      'query': query,
      'results': results.map((r) => _predictionToJson(r)).toList(),
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'hits': 0,
    };

    // Se já existe uma entrada para essa query, atualiza (reativa TTL e reordena).
    bool found = false;
    for (int i = 0; i < raw.length; i++) {
      final item = Map<String, dynamic>.from(raw[i] as Map);
      if ((item['query'] as String?)?.toLowerCase() == query.toLowerCase()) {
        // Incrementa hits, mantém resultados mais recentes.
        entry['hits'] = (item['hits'] as int? ?? 0) + 1;
        raw[i] = entry;
        found = true;
        break;
      }
    }
    if (!found) {
      raw.add(entry);
    }

    await prefs.setString(_cacheKey, jsonEncode(raw));
    AppLogger.debug('SearchCache', 'Gravado no cache: "$query" (${results.length} resultados)');
  }

  /// Recupera os resultados cacheados para uma query.
  /// Retorna `null` se não houver cache ou se a entrada expirou (TTL 7 dias).
  Future<List<PlacePrediction>?> getCachedResults(String query) async {
    if (query.trim().isEmpty) return null;

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<dynamic> raw = jsonDecode(prefs.getString(_cacheKey) ?? '[]');

    const ttlMs = 7 * 24 * 60 * 60 * 1000; // 7 dias

    for (final item in raw) {
      final data = Map<String, dynamic>.from(item as Map);
      if ((data['query'] as String?)?.toLowerCase() == query.toLowerCase()) {
        final createdAtMs = data['createdAt'] as int? ?? 0;
        if (DateTime.now().millisecondsSinceEpoch - createdAtMs > ttlMs) {
          AppLogger.debug('SearchCache', 'Cache expirado para "$query" (>7 dias)');
          // Remove entrada expirada em background (não aguarda).
          removeSearch(query);
          return null;
        }
        final hits = data['hits'] as int? ?? 0;
        AppLogger.debug('SearchCache', 'Cache HIT para "$query" (hits=$hits)');
        return (data['results'] as List)
            .map((e) => PlacePrediction.fromJson(e as Map<String, dynamic>))
            .toList();
      }
    }
    AppLogger.debug('SearchCache', 'Cache MISS para "$query"');
    return null;
  }

  /// Remove uma entrada específica do cache.
  Future<void> removeSearch(String query) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<dynamic> raw = jsonDecode(prefs.getString(_cacheKey) ?? '[]');
    raw.removeWhere(
      (item) =>
          (Map<String, dynamic>.from(item as Map)['query'] as String?)?.toLowerCase() ==
          query.toLowerCase(),
    );
    await prefs.setString(_cacheKey, jsonEncode(raw));
  }

  /// Limpa entradas mais antigas que o TTL (manutenção periódica).
  Future<int> cleanupExpired() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<dynamic> raw = jsonDecode(prefs.getString(_cacheKey) ?? '[]');
    const ttlMs = 7 * 24 * 60 * 60 * 1000;
    final before = raw.length;
    raw.removeWhere((item) {
      final data = Map<String, dynamic>.from(item as Map);
      final createdAtMs = data['createdAt'] as int? ?? 0;
      return DateTime.now().millisecondsSinceEpoch - createdAtMs > ttlMs;
    });
    if (raw.length != before) {
      await prefs.setString(_cacheKey, jsonEncode(raw));
    }
    return before - raw.length;
  }

  /// Serializa um PlacePrediction para JSON (para gravar no cache).
  static Map<String, dynamic> _predictionToJson(PlacePrediction p) => {
      'place_id': p.placeId,
      'description': p.description,
      'structured_formatting': {
        'main_text': p.mainText,
        'secondary_text': p.secondaryText,
      },
        'distance_meters': p.distanceMeters,
        'types': p.types,
        if (p.meta != null) 'meta': p.meta,
      };
}
```

## File: lib/services/spell_checker_service.dart
```dart
import '../utils/app_logger.dart';

/// Serviço de correção ortográfica para autocompletar corrigindo
/// erros comuns de digitação em buscas de localização.
///
/// Exemplo: "intme" -> "interme", "shoppig" -> "shopping"
class SpellCheckerService {
  SpellCheckerService._();

  static final SpellCheckerService instance = SpellCheckerService._();

    /// Dicionário de correções comuns (palavras relacionadas a localização
  /// e estabelecimentos). Map: erro -> correção.
  static const Map<String, String> _commonFixes = {
    'inte': 'interme',
    'intem': 'intime',
    'intima': 'intime',
    'shoppig': 'shopping',
    'shoping': 'shopping',
    'shoppin': 'shopping',
    'shooping': 'shopping',
    'farmacia': 'farmácia',
    'restorante': 'restaurante',
    'resto': 'restaurante',
    'restarau': 'restaurante',
    'suermercado': 'supermercado',
    'supermercado': 'supermercado',
    'mercado': 'mercado',
    'merkado': 'mercado',
    'estacionamento': 'estacionamento',
    'estaciona': 'estacionamento',
    'gas': 'gasolina',
    'posto': 'posto',
    'postinho': 'posto',
    'farmácia24h': 'farmácia',
    'farmacia24': 'farmácia',
    'banco': 'banco',
    'banko': 'banco',
    'cinema': 'cinema',
    'teatro': 'teatro',
    'centro': 'centro',
    'centru': 'centro',
    'universidade': 'universidade',
    'univ': 'universidade',
    'escola': 'escola',
    'colegio': 'colégio',
    'hospital': 'hospital',
    'hospial': 'hospital',
    'clinica': 'clínica',
    'clínica': 'clínica',
    'lojinha': 'loja',
    'loja': 'loja',
    'construção': 'construção',
    'construçao': 'construção',
    'material': 'material',
    'padaria': 'padaria',
    'marche': 'marche',
    'marcene': 'marcenaria',
    'marcenaria': 'marcenaria',
    'imperatriz': 'imperatriz',
  };

  /// Corrige uma query inteira (ex: "shoppig imperatriz" -> "shopping imperatriz").
  /// Aplica correções no nível de palavra individual, preservando o espaçamento.
  String correctSentence(String input) {
    if (input.trim().isEmpty) return input;
    final words = input.split(' ');
    final corrected = words.map((word) => _correctWord(word)).toList();
    final result = corrected.join(' ');
    if (result != input) {
      AppLogger.debug('SpellChecker', 'Corrigido: "$input" → "$result"');
    }
    return result;
  }

  /// Corrige uma única palavra usando distância de ediição (Levenshtein).
  /// Se a palavra estiver no dicionário de correções exatas, usa ela direto.
  /// Caso contrário, tenta encontrar o match mais próximo dentro de um "threshold".
  String _correctWord(String word) {
    if (word.isEmpty) return word;

    // 1. Correção exata (case-insensitive).
    final lower = word.toLowerCase();
    final exactMatch = _commonFixes.entries.firstWhere(
      (entry) => entry.key == lower,
      orElse: () => const MapEntry('', ''),
    );
    if (exactMatch.key.isNotEmpty) {
      return _preserveCase(word, exactMatch.value);
    }

    // 2. Correção por distância de ediição (para erros de digitação).
    var bestMatch = '';
    var bestDistance = 999;
    for (final fixed in _commonFixes.values.toSet()) {
      final distance = _levenshtein(lower, fixed.toLowerCase());
      // Threshold dinâmico: aceita distância 1 para palavras <5 chars, 2 caso contrário.
      final threshold = fixed.length < 5 ? 1 : 2;
      if (distance <= threshold && distance < bestDistance) {
        bestDistance = distance;
        bestMatch = fixed;
      }
    }
    if (bestMatch.isNotEmpty) {
      return _preserveCase(word, bestMatch);
    }

    return word;
  }

  /// Preserva a capitalização original da palavra corrigida.
  String _preserveCase(String original, String corrected) {
    if (original.isEmpty) return corrected;
    if (original[0].toUpperCase() == original[0]) {
      // Primeira letra maiúscula: "Shopping"
      return corrected[0].toUpperCase() + corrected.substring(1);
    }
    return corrected.toLowerCase();
  }

  /// Algoritmo de distância de Levenshtein (número mínimo de edições:
  /// inserção, remoção ou substituição) entre duas strings.
  static int _levenshtein(String s, String t) {
    if (s == t) return 0;
    if (s.isEmpty) return t.length;
    if (t.isEmpty) return s.length;

    final m = s.length;
    final n = t.length;
    final dp = List.generate(m + 1, (_) => List.filled(n + 1, 0));

    for (var i = 0; i <= m; i++) {
      dp[i][0] = i;
    }
    for (var j = 0; j <= n; j++) {
      dp[0][j] = j;
    }

    for (var i = 1; i <= m; i++) {
      for (var j = 1; j <= n; j++) {
        if (s[i - 1] == t[j - 1]) {
          dp[i][j] = dp[i - 1][j - 1];
        } else {
          dp[i][j] = 1 + [dp[i - 1][j], dp[i][j - 1], dp[i - 1][j - 1]].reduce((a, b) => a < b ? a : b);
        }
      }
    }
    return dp[m][n];
  }
}
```

## File: lib/services/support_service.dart
```dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';

class SupportService {
  final String? Function() tokenProvider;
  SupportService(this.tokenProvider);

  Future<void> createTicket({required String subject, required String message}) async {
    final response = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/support/tickets'),
      headers: {
        'Content-Type': 'application/json',
        if ((tokenProvider() ?? '').isNotEmpty) 'Authorization': 'Bearer ${tokenProvider()}',
      },
      body: jsonEncode({'subject': subject, 'message': message}),
    );
    if (response.statusCode != 201) {
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      throw Exception(body['error'] ?? 'Não foi possível enviar a solicitação');
    }
  }
}
```

## File: lib/services/verification_service.dart
```dart
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';

typedef TokenProvider = String? Function();

/// Status da verificação de identidade/documentos/veículo do usuário.

class VerificationStatusInfo {



  final bool configured;
  final String? status; // null = nunca iniciada; PENDING/IN_REVIEW/APPROVED/REJECTED
  final DateTime? consentAt;
  final DateTime? reviewedAt;
  final String? rejectionReason;
  final List<String> assetTypes; // tipos já enviados
  final List<String> requiredAssets; // tipos obrigatórios para prestador


  final Map<String, String>? vehicle;

  const VerificationStatusInfo({
    required this.configured,
    this.status,
    this.consentAt,
    this.reviewedAt,
    this.rejectionReason,
    this.assetTypes = const [],
    this.requiredAssets = const [],
    this.vehicle,
  });

  factory VerificationStatusInfo.fromJson(Map<String, dynamic> json) {
    final v = json['vehicle'] as Map<String, dynamic>?;
    return VerificationStatusInfo(
      configured: json['configured'] as bool? ?? false,
      status: json['status'] as String?,
      consentAt: json['consentAt'] != null ? DateTime.tryParse(json['consentAt'] as String) : null,
      reviewedAt: json['reviewedAt'] != null ? DateTime.tryParse(json['reviewedAt'] as String) : null,
      rejectionReason: json['rejectionReason'] as String?,
      assetTypes: (json['assets'] as List? ?? [])
          .map((e) => (e as Map<String, dynamic>)['type'] as String)
          .toList(),
      requiredAssets: (json['requiredAssets'] as List? ?? [])
          .map((e) => e as String)
          .toList(),
      vehicle: v != null
          ? {
              'vehicleType': (v['vehicleType'] as String?) ?? '',
              'vehicleModel': (v['vehicleModel'] as String?) ?? '',
              'vehicleColor': (v['vehicleColor'] as String?) ?? '',
              'vehiclePlate': (v['vehiclePlate'] as String?) ?? '',
            }
          : null,
    );
  }

  bool get isApproved => status == 'APPROVED';
  bool get isPending => status == 'PENDING' || status == 'IN_REVIEW';
  bool hasAsset(String type) => assetTypes.contains(type);
}

/// Resultado da sessão de Face Liveness consultado no backend.

class LivenessResult {



  final String status; // APPROVED / REJECTED / PENDING
  final double? confidence;


  const LivenessResult({required this.status, this.confidence});


  factory LivenessResult.fromJson(Map<String, dynamic> json) => LivenessResult(
    status: json['status'] as String,
    confidence: (json['confidence'] as num?)?.toDouble(),
  );
}

/// Credenciais STS temporarias para o SDK nativo de Face Liveness.
/// Nunca devem ser persistidas no dispositivo ou enviadas para logs.
class TemporaryAwsCredentials {
  final String accessKeyId;
  final String secretAccessKey;
  final String sessionToken;
  final String region;
  final DateTime? expiration;

  const TemporaryAwsCredentials({
    required this.accessKeyId,
    required this.secretAccessKey,
    required this.sessionToken,
    required this.region,
    this.expiration,
  });

  factory TemporaryAwsCredentials.fromJson(Map<String, dynamic> json) => TemporaryAwsCredentials(
    accessKeyId: json['accessKeyId'] as String,
    secretAccessKey: json['secretAccessKey'] as String,
    sessionToken: json['sessionToken'] as String,
    region: json['region'] as String,
    expiration: json['expiration'] != null ? DateTime.tryParse(json['expiration'] as String) : null,
  );
}

/// Resultado do presign de upload direto para o S3 privado.


class PresignedUpload {




  final String assetId;
  final String uploadUrl;


  const PresignedUpload({required this.assetId, required this.uploadUrl});
}

/// Serviço do fluxo de verificação (cliente: Face Liveness;
/// prestador: documentos + veículo + vídeo) com AWS Rekognition/S3 via backend.
///
/// Nenhuma biometria ou documento transita pelo banco — somente status e
/// referências privadas (s3Key) que nunca saem do servidor.
class VerificationService {
  VerificationService({http.Client? client, this.tokenProvider})
      : _client = client ?? http.Client();

  final http.Client _client;
  final TokenProvider? tokenProvider;

  Map<String, String> get _headers {
    final tp = tokenProvider;
    return {
      'Content-Type': 'application/json',
      if (tp != null) 'Authorization': 'Bearer ${tp()}',
    };
  }

  /// Estado atual da verificação do usuário logado.
  Future<VerificationStatusInfo> getStatus() async {
    final resp = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/verification/me'),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao consultar verificação'));
    }
    return VerificationStatusInfo.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  /// Cliente: inicia sessão de Face Liveness (Rekognition) com consentimento explícito.
  Future<({String verificationId, String sessionId, String status})>
      startClientLiveness({required bool consent}) async {
    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/verification/client/liveness/session'),
      headers: _headers,
      body: jsonEncode({'consent': consent}),
    );
    if (resp.statusCode != 201) {
      throw Exception(_errorBody(resp, 'Falha ao iniciar verificação facial'));
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    return (
      verificationId: body['verificationId'] as String,
      sessionId: body['sessionId'] as String,
      status: body['status'] as String,
    );
  }

  /// Cliente: consulta o resultado da sessão de liveness.
  Future<LivenessResult> getLivenessResult(String sessionId) async {
    final resp = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/verification/client/liveness/$sessionId'),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao consultar resultado'));
    }
    return LivenessResult.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  /// Obtém credenciais STS de curta duração para o SDK nativo.
  Future<TemporaryAwsCredentials> getLivenessCredentials() async {
    final resp = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/verification/client/liveness/credentials'),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao obter credenciais temporarias'));
    }
    return TemporaryAwsCredentials.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  /// Prestador: gera URL pré-assinada para upload direto ao S3 privado.
  Future<PresignedUpload> presignAsset({
    required String type,
    required String contentType,
    required int sizeBytes,
  }) async {
    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/verification/provider/assets/presign'),
      headers: _headers,
      body: jsonEncode({
        'type': type,
        'contentType': contentType,
        'sizeBytes': sizeBytes,
      }),
    );
    if (resp.statusCode != 201) {
      throw Exception(_errorBody(resp, 'Falha ao preparar envio do arquivo'));
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    return PresignedUpload(
      assetId: body['assetId'] as String,
      uploadUrl: body['uploadUrl'] as String,
    );
  }

  /// Upload direto do arquivo (stream) para a URL pré-assinada do S3 privado.
  ///
  /// Usa stream para não carregar vídeos grandes (até 100MB) em memória.
  Future<void> uploadToS3({
    required String uploadUrl,
    required String contentType,
    required Stream<List<int>> bytes,
  }) async {
    final request = http.StreamedRequest('PUT', Uri.parse(uploadUrl));
    request.headers['Content-Type'] = contentType;
    final token = tokenProvider?.call();
    if (token != null && token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    final sink = request.sink;
    await sink.addStream(bytes);
    await sink.close();
    final streamed = await _client.send(request);
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw Exception('Falha no upload ao S3 (${streamed.statusCode})');
    }
    await streamed.stream.drain();
  }

  /// Prestador: envia os arquivos para análise (entra em IN_REVIEW).
  Future<String> submitProvider() async {
    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/verification/provider/submit'),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao enviar para análise'));
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    return body['status'] as String;
  }

  /// Prestador: salva dados do veículo (PUT /providers/me).
  Future<void> updateProviderVehicle({
    String? vehicleType,
    String? vehicleModel,
    String? vehicleColor,
    String? vehiclePlate,
  }) async {
    final resp = await _client.put(
      Uri.parse('${ApiConfig.baseUrl}/providers/me'),
      headers: _headers,
      body: jsonEncode({
        if (vehicleType != null && vehicleType.isNotEmpty)
          'vehicleType': vehicleType,
        if (vehicleModel != null && vehicleModel.isNotEmpty)
          'vehicleModel': vehicleModel,
        if (vehicleColor != null && vehicleColor.isNotEmpty)
          'vehicleColor': vehicleColor,
        if (vehiclePlate != null && vehiclePlate.isNotEmpty)
          'vehiclePlate': vehiclePlate,
      }),
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao salvar dados do veículo'));
    }
  }

  String _errorBody(http.Response resp, String fallback) {
    try {
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      return (body['error'] as String?) ?? fallback;
    } catch (_) {
      return fallback;
    }
  }

  void dispose() {
    _client.close();
  }
}
```

## File: lib/services/ws_service.dart
```dart
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:web_socket_channel/web_socket_channel.dart';
import '../constants/api_config.dart';
import '../utils/app_logger.dart';

class WsService {
  static const String _tag = 'WsService';
  static const Duration _reconnectDelay = Duration(seconds: 3);
  static const Duration _maxReconnectDelay = Duration(minutes: 1);

  final String? Function()? _tokenProvider;
  final String? _serviceId;
  final bool _dispatchChannel;
  WebSocketChannel? _channel;
  final StreamController<Map<String, dynamic>> _eventController =
      StreamController.broadcast();
  StreamSubscription? _subscription;
  Timer? _reconnectTimer;
  Timer? _stableTimer;
  Timer? _heartbeatTimer;
  bool _connected = false;
  bool _connecting = false;
  bool _disposed = false;
  int _reconnectAttempts = 0;

  WsService({
    this._tokenProvider,
    this._serviceId,
    this._dispatchChannel = false,
  });

  bool get connected => _connected;
  Stream<Map<String, dynamic>> get events => _eventController.stream;

  void connect() async {
    if (_disposed) {
      AppLogger.warn(_tag, 'connect() chamado após dispose - ignorando');
      return;
    }
    if (_connected || _connecting) return;

    final token = _tokenProvider?.call();
    if (token == null || token.isEmpty) {
      AppLogger.warn(_tag, 'Sem token disponível - não é possível conectar');
      return;
    }

    _connecting = true;
    try {
      final baseUri = Uri.parse(ApiConfig.wsUrl);
      final basePath = baseUri.path.replaceFirst(RegExp(r'/+$'), '');
      final uri = baseUri.replace(
        path: _dispatchChannel ? '$basePath/dispatch' : baseUri.path,
        queryParameters: {
          'token': token,
          if (_serviceId != null) 'serviceId': _serviceId,
          if (_dispatchChannel) 'channel': 'dispatch',
        },
      );
      final channel = WebSocketChannel.connect(uri);
      _channel = channel;
      _subscription = channel.stream.listen(
        (raw) {
          if (_disposed) return;
          try {
            final event = jsonDecode(raw as String);
            if (event is Map<String, dynamic>) _eventController.add(event);
          } catch (_) {
            AppLogger.warn(_tag, 'Evento inválido recebido');
          }
        },
        onError: (_) => _connectionClosed(channel),
        onDone: () => _connectionClosed(channel),
      );
      await channel.ready;
      if (_disposed || _channel != channel || !_connecting) return;
      _connected = true;
      _connecting = false;
      AppLogger.info(_tag, 'Canal de corridas conectado');
      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        send('ping', {'timestamp': DateTime.now().millisecondsSinceEpoch});
      });
      _stableTimer?.cancel();
      _stableTimer = Timer(const Duration(seconds: 10), resetReconnectAttempts);
    } catch (e, stack) {
      _connected = false;
      _connecting = false;
      AppLogger.error(_tag, 'Falha na conexão WS', error: e, stack: stack);
      _scheduleReconnect();
    }
  }

  void _connectionClosed(WebSocketChannel channel) {
    if (_disposed || _channel != channel) return;
    _channel = null;
    _connected = false;
    _connecting = false;
    _heartbeatTimer?.cancel();
    if (channel.closeCode == 1008) {
      _eventController.add({
        'event': 'session:invalid',
        'data': <String, dynamic>{},
      });
      return;
    }
    _scheduleReconnect();
  }

  /// Reconexão automática com backoff exponencial limitado, sem desistência permanente.
  void _scheduleReconnect() {
    _stableTimer?.cancel();
    if (_disposed || (_reconnectTimer?.isActive ?? false)) return;
    _reconnectAttempts++;
    final backoffSeconds = math.min(
      _reconnectDelay.inSeconds * (1 << math.min(_reconnectAttempts - 1, 5)),
      _maxReconnectDelay.inSeconds,
    );
    final delay = Duration(seconds: backoffSeconds);
    AppLogger.info(
      _tag,
      'Reconectando em ${delay.inSeconds}s (tentativa $_reconnectAttempts)',
    );
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, connect);
  }

  /// Reseta o contador de tentativas (chamar após conexão bem-sucedida
  /// confirmada, ex: ao receber o primeiro evento).
  void resetReconnectAttempts() => _reconnectAttempts = 0;

  void dispose() {
    AppLogger.info(_tag, 'Dispose do WsService');
    _disposed = true;
    _reconnectTimer?.cancel();
    _stableTimer?.cancel();
    _heartbeatTimer?.cancel();
    _subscription?.cancel();
    _channel?.sink.close();
    _eventController.close();
  }

  void send(String type, Map<String, dynamic> data) {
    if (_connected && !_disposed) {
      _channel?.sink.add(jsonEncode({'event': type, 'data': data}));
    }
  }

  void listen(String event, void Function(Map<String, dynamic> data) handler) {
    AppLogger.debug(_tag, 'Registrando listener para evento: $event');
    _eventController.stream.listen((data) {
      final eventType = data['type'] ?? data['event'];
      if (eventType == event) {
        AppLogger.debug(_tag, '→ Disparando handler para "$event"');
        handler(data['payload'] ?? data['data'] ?? data);
      }
    });
  }
}
```
