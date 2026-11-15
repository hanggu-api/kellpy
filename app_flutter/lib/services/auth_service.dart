import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../constants/api_config.dart';
import '../models/user_model.dart';
import '../utils/app_logger.dart';
import 'auth_token_store.dart';

class _AuthRequestException implements Exception {
  final int statusCode;
  final String message;

  const _AuthRequestException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class AuthService {
  final SharedPreferences _prefs;
  final http.Client _client;
  final bool _ownsClient;
  final AuthTokenStore _tokenStore;
  static const tokenPreferenceKey = SecureAuthTokenStore.key;
  static const _deviceIdKey = 'velodireto_installation_device_id';
  String? _token;
  bool _tokenLoaded = false;

  AuthService(this._prefs, {http.Client? client, AuthTokenStore? tokenStore})
    : _tokenStore = tokenStore ?? SecureAuthTokenStore(),
      _client = client ?? http.Client(),
      _ownsClient = client == null;

  void dispose() {
    if (_ownsClient) _client.close();
  }

  String? get token => _token;

  Future<void> _ensureTokenLoaded() async {
    if (_tokenLoaded) return;

    final secureToken = await _tokenStore.read();
    if (secureToken != null && secureToken.isNotEmpty) {
      _token = secureToken;
      _tokenLoaded = true;
      if (_prefs.containsKey(tokenPreferenceKey)) {
        await _prefs.remove(tokenPreferenceKey);
      }
      return;
    }

    final legacyToken = _prefs.getString(tokenPreferenceKey);
    if (legacyToken != null && legacyToken.isNotEmpty) {
      await _tokenStore.write(legacyToken);
      await _prefs.remove(tokenPreferenceKey);
      _token = legacyToken;
    }
    _tokenLoaded = true;
  }

  Future<void> _saveToken(String token) async {
    await _tokenStore.write(token);
    _token = token;
    _tokenLoaded = true;
    await _prefs.remove(tokenPreferenceKey);
  }

  Future<String> _deviceId() async {
    final existing = _prefs.getString(_deviceIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final created = const Uuid().v4();
    await _prefs.setString(_deviceIdKey, created);
    return created;
  }

  String get _deviceName {
    if (kIsWeb) return 'Navegador web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iPhone ou iPad',
      TargetPlatform.macOS => 'Mac',
      TargetPlatform.windows => 'Windows',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.fuchsia => 'Dispositivo',
    };
  }

  Future<Map<String, String>> _deviceMetadata() async => {
    'deviceId': await _deviceId(),
    'deviceName': _deviceName,
  };

  User? get user {
    final value = _prefs.getString('auth_user');
    if (value == null) return null;
    try {
      return User.fromJson(Map<String, dynamic>.from(jsonDecode(value)));
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (path != '/auth/login' &&
        path != '/auth/register' &&
        path != '/auth/register/provider' &&
        path != '/auth/register/store-owner' &&
        path != '/auth/register/delivery-driver') {
      await _ensureTokenLoaded();
    }
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (token != null) headers['Authorization'] = 'Bearer $token';
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final payload = jsonEncode(body ?? {});
    late final http.Response response;
    try {
      response = switch (method) {
        'GET' => await _client.get(uri, headers: headers),
        'PATCH' => await _client.patch(uri, headers: headers, body: payload),
        'DELETE' => await _client.delete(uri, headers: headers, body: payload),
        _ => await _client.post(uri, headers: headers, body: payload),
      };
    } catch (error, stack) {
      if (path == '/auth/login') {
        AppLogger.error(
          'AuthService',
          'POST ${uri.origin}${uri.path} falhou antes da resposta HTTP',
          error: error,
          stack: stack,
        );
      }
      rethrow;
    }
    Object? decoded = <String, dynamic>{};
    if (response.body.isNotEmpty) {
      try {
        decoded = jsonDecode(response.body);
      } on FormatException {
        decoded = {
          'error': 'Resposta HTTP não JSON (${response.body.length} bytes)',
        };
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (path == '/auth/login') {
        final details = decoded is Map ? decoded : const <String, dynamic>{};
        final code = details['code'] is String
            ? details['code'] as String
            : 'NO_ERROR_CODE';
        final requestId = details['requestId'] is String
            ? details['requestId'] as String
            : 'unavailable';
        final message = details['error'] is String
            ? details['error'] as String
            : 'Resposta sem mensagem de erro';
        final diagnostic =
            'Login falhou | HTTP ${response.statusCode} | código $code | referência $requestId | $message';
        AppLogger.error('AuthService', diagnostic);
        throw _AuthRequestException(response.statusCode, message);
      }
      throw _AuthRequestException(
        response.statusCode,
        _friendlyError(response.statusCode, decoded),
      );
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  /// Converte a resposta de erro em uma mensagem util para o usuario, sem o
  /// prefixo "Exception:" que o `throw Exception(...)` injeta no `toString()`.
  static String _friendlyError(int status, Object? decoded) {
    final backendError = decoded is Map && decoded['error'] is String
        ? (decoded['error'] as String).trim()
        : '';
    if (status == 503 || status == 502 || status == 504) {
      return backendError.isNotEmpty
          ? backendError
          : 'O serviço está temporariamente indisponível. Tente novamente em alguns instantes.';
    }
    if (status == 0 || status == 400 && backendError.isEmpty) {
      return 'Não foi possível falar com o servidor. Verifique sua internet e o endereço da API.';
    }
    return backendError.isNotEmpty
        ? backendError
        : 'Falha de comunicação com o backend';
  }

  Future<User> register({
    required String name,
    required String phone,
    required String email,
    required String password,
    String? referralCode,
  }) async {
    final data = await _request('POST', '/auth/register', {
      'name': name.trim(),
      'phone': phone.trim(),
      'email': email.trim(),
      'password': password,
      if (referralCode != null && referralCode.isNotEmpty)
        'referralCode': referralCode,
      ...await _deviceMetadata(),
    });
    return _save(data);
  }

  Future<User> registerProvider({
    required String name,
    required String phone,
    required String email,
    required String password,
    String? vehicleType,
    String? vehicleBrand,
    String? vehicleModel,
    String? vehicleColor,
    String? vehicleYear,
    String? vehiclePlate,
    String? referralCode,
  }) async {
    final data = await _request('POST', '/auth/register/provider', {
      'name': name.trim(),
      'phone': phone.trim(),
      'email': email.trim(),
      'password': password,
      'vehicleType': ?vehicleType,
      'vehicleBrand': ?vehicleBrand,
      'vehicleModel': ?vehicleModel,
      'vehicleColor': ?vehicleColor,
      'vehicleYear': ?vehicleYear,
      'vehiclePlate': ?vehiclePlate,
      if (referralCode != null && referralCode.isNotEmpty)
        'referralCode': referralCode,
      ...await _deviceMetadata(),
    });
    final rawUser = data['user'];
    if (rawUser is! Map || rawUser['role'] != 'PROVIDER') {
      throw const FormatException(
        'O servidor não confirmou o cadastro como motorista.',
      );
    }

    return _save(data);
  }

  Future<User> registerStoreOwner({
    required String name,
    required String phone,
    required String email,
    required String password,
  }) async {
    final data = await _request('POST', '/auth/register/store-owner', {
      'name': name.trim(),
      'phone': phone.trim(),
      'email': email.trim(),
      'password': password,
      ...await _deviceMetadata(),
    });
    return _save(data);
  }

  Future<User> registerDeliveryDriver({
    required String name,
    required String phone,
    required String email,
    required String password,
  }) async {
    final data = await _request('POST', '/auth/register/delivery-driver', {
      'name': name.trim(),
      'phone': phone.trim(),
      'email': email.trim(),
      'password': password,
      ...await _deviceMetadata(),
    });
    return _save(data);
  }

  Future<void> trackReferralClick(String code) async {
    await _request(
      'POST',
      '/driver-network/referrals/${Uri.encodeComponent(code)}/click',
    );
  }

  Future<User> login({
    required String identifier,
    required String password,
  }) async {
    final data = await _request('POST', '/auth/login', {
      'identifier': identifier.trim(),
      'password': password,
      ...await _deviceMetadata(),
    });
    return _save(data);
  }

  Future<User?> loadCurrentUser() async {
    await _ensureTokenLoaded();
    if (token == null) return null;
    try {
      return _save(
        await _request('GET', '/auth/me').timeout(const Duration(seconds: 5)),
      );
    } on _AuthRequestException catch (error) {
      if (error.statusCode == 401) {
        await logout();
        return null;
      }
      return user;
    } on TimeoutException catch (error) {
      AppLogger.warn(
        'AuthService',
        'Tempo esgotado ao restaurar a sessão; mantendo usuário local.',
        error: error,
      );
      return user;
    } catch (_) {
      return user;
    }
  }

  Future<User> updateProfile({
    required String name,
    String? phone,
    String? email,
    bool? pushNotificationsEnabled,
  }) async {
    final data = await _request('PATCH', '/users/me', {
      'name': name,
      'phone': ?phone,
      'email': ?email,
      'pushNotificationsEnabled': ?pushNotificationsEnabled,
    });
    return _save(data);
  }

  Future<String?> updateAvatar(String? avatarUrl) async {
    final data = await _request('PUT', '/users/me/avatar', {
      'avatarUrl': avatarUrl ?? '',
    });
    final savedAvatarUrl = data['avatarUrl'] as String?;
    final cachedUser = user;
    if (cachedUser != null) {
      await _prefs.setString(
        'auth_user',
        jsonEncode({...cachedUser.toJson(), 'avatarUrl': savedAvatarUrl}),
      );
    }
    return savedAvatarUrl;
  }

  Future<List<Map<String, dynamic>>> getSessions() async {
    final data = await _request('GET', '/auth/sessions');
    final sessions = data['sessions'];
    if (sessions is! List) {
      throw const FormatException('Resposta de sessões inválida.');
    }
    return sessions
        .whereType<Map>()
        .map((session) => Map<String, dynamic>.from(session))
        .toList();
  }

  Future<void> revokeSession(String sessionId) async {
    await _request(
      'DELETE',
      '/auth/sessions/${Uri.encodeComponent(sessionId)}',
    );
  }

  /// Envia o FCM ao backend. Sem sessão ativa não há a quem associar o token:
  /// a API responde 401 e o app logava "Sessao expirada" a cada boot, antes
  /// mesmo de o usuario entrar. Nesse caso o token fica pendente no
  /// AuthProvider e e reenviado logo apos o login.
  Future<void> updateFcmToken(String value) async {
    if (token == null || token!.isEmpty) return;
    await _request('PATCH', '/users/me', {'fcmToken': value});
  }

  Future<void> clearFcmToken() async {
    if (token == null || token!.isEmpty) return;
    await _request('PATCH', '/users/me', {'fcmToken': null});
  }

  Future<void> becomeProvider() async {
    final data = await _request('POST', '/providers/become', {});
    if (data['token'] is String) {
      await _saveToken(data['token'] as String);
    }
    if (data['role'] == 'PROVIDER') {
      final currentUser = user;
      if (currentUser != null) {
        final providerUser = User(
          id: currentUser.id,
          name: currentUser.name,
          email: currentUser.email,
          phone: currentUser.phone,
          avatarUrl: currentUser.avatarUrl,
          role: 'PROVIDER',
          active: currentUser.active,
          createdAt: currentUser.createdAt,
          pushNotificationsEnabled: currentUser.pushNotificationsEnabled,
        );
        await _prefs.setString('auth_user', jsonEncode(providerUser.toJson()));
      }
    }
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _request('POST', '/auth/change-password', {
      'currentPassword': currentPassword,
      'newPassword': newPassword,
    });
  }

  Future<void> deleteAccount(String password) async {
    await _request('DELETE', '/auth/me', {'password': password});
  }

  Future<User> loginWithGoogle({
    required String googleId,
    required String email,
    required String name,
    String? avatarUrl,
  }) => throw UnsupportedError(
    'OAuth Google ainda não está habilitado no Worker',
  );
  Future<User> loginWithApple({
    required String appleId,
    required String email,
    required String name,
  }) =>
      throw UnsupportedError('OAuth Apple ainda não está habilitado no Worker');

  Future<void> logout() async {
    await _tokenStore.delete();
    await _prefs.remove(tokenPreferenceKey);
    await _prefs.remove('auth_user');
    _token = null;
    _tokenLoaded = true;
  }

  Future<User> _save(Map<String, dynamic> data) async {
    final token = data['token'];
    if (token is String && token.isNotEmpty) {
      await _saveToken(token);
    }
    final raw = data['user'] ?? data;
    final user = User.fromJson(Map<String, dynamic>.from(raw as Map));
    await _prefs.setString('auth_user', jsonEncode(user.toJson()));
    return user;
  }
}
