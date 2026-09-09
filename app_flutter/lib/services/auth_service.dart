import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_config.dart';
import '../models/user_model.dart';
import '../utils/app_logger.dart';

class AuthService {
  static const String _tag = 'AuthService';
  static const String _tokenKey = 'auth_token';
  static const String _userKey = 'auth_user';

  final http.Client _client;
  final SharedPreferences _prefs;

  AuthService(this._client, this._prefs);

  /// Último token já logado. Evita spam de debug a cada leitura (cada header
  /// HTTP, cada poll de motoristas a cada 5s) — só loga quando o valor muda.
  String? _lastLoggedToken;

  String? get token {
    final t = _prefs.getString(_tokenKey);
    if (t != _lastLoggedToken) {
      _lastLoggedToken = t;
      AppLogger.debug(_tag, 'token ${t != null ? "definido" : "ausente"}');
    }
    return t;
  }

  User? get user {
    final data = _prefs.getString(_userKey);
    if (data == null) return null;
    try {
      return User.fromJson(jsonDecode(data));
    } catch (e, stack) {
      AppLogger.error(
        _tag,
        'Usuário em cache corrompido - limpando',
        error: e,
        stack: stack,
      );
      _prefs.remove(_userKey);
      return null;
    }
  }

  Future<User> register({
    required String name,
    required String phone,
    required String email,
    required String password,
    required String role,
  }) async {
    AppLogger.info(
      _tag,
      'Registrando usuário: name=$name, email=$email, role=$role',
    );

    return AppLogger.timed(_tag, 'POST /auth/register', () async {
      final resp = await _client.post(
        Uri.parse('${ApiConfig.baseUrl}/auth/register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'name': name,
          'phone': phone,
          'email': email,
          'password': password,
          'role': role,
        }),
      );

      if (resp.statusCode != 201) {
        final err = jsonDecode(resp.body)['error'] ?? 'Erro no registro';
        AppLogger.error(_tag, 'Registro FALHOU (${resp.statusCode}): $err');
        throw Exception(err);
      }

      final body = jsonDecode(resp.body);
      await _saveAuth(body['token'], body['user']);
      AppLogger.info(
        _tag,
        '✓ Registro OK - userId=${body['user']['id']}, role=${body['user']['role']}',
      );
      return User.fromJson(body['user']);
    });
  }

  Future<User> login({
    required String identifier,
    required String password,
  }) async {
    AppLogger.info(_tag, 'Login: identifier=$identifier');

    return AppLogger.timed(_tag, 'POST /auth/login', () async {
      final resp = await _client.post(
        Uri.parse('${ApiConfig.baseUrl}/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'identifier': identifier, 'password': password}),
      );

      if (resp.statusCode != 200) {
        final err = jsonDecode(resp.body)['error'] ?? 'Credenciais inválidas';
        AppLogger.error(_tag, 'Login FALHOU (${resp.statusCode}): $err');
        throw Exception(err);
      }

      final body = jsonDecode(resp.body);
      await _saveAuth(body['token'], body['user']);
      AppLogger.info(
        _tag,
        '✓ Login OK - userId=${body['user']['id']}, role=${body['user']['role']}',
      );
      return User.fromJson(body['user']);
    });
  }

  Future<void> becomeProvider() async {
    final currentToken = token;
    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/providers/become'),
      headers: {
        'Content-Type': 'application/json',
        if (currentToken != null) 'Authorization': 'Bearer $currentToken',
      },
      body: jsonEncode({}),
    );
    if (resp.statusCode != 201) {
      final err =
          jsonDecode(resp.body)['error'] ??
          'Nao foi possivel ativar o perfil de motorista';
      throw Exception(err);
    }
  }

  Future<void> logout() async {
    final currentToken = token;
    if (currentToken != null) {
      try {
        await _client.post(
          Uri.parse('${ApiConfig.baseUrl}/auth/logout'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $currentToken',
          },
        );
      } catch (e) {
        // O logout local continua mesmo sem rede; a sessao sera invalidada
        // pelo servidor quando o usuario conseguir sair novamente.
        AppLogger.warn(_tag, 'Logout remoto indisponivel: $e');
      }
    }
    AppLogger.info(_tag, 'Logout - limpando credenciais locais');
    await _prefs.remove(_tokenKey);
    await _prefs.remove(_userKey);
    AppLogger.debug(_tag, '✓ Credenciais removidas');
  }

  Future<void> deleteAccount() async {
    final currentToken = token;
    if (currentToken == null || currentToken.isEmpty) {
      throw Exception('Sessao expirada');
    }
    final resp = await _client.delete(
      Uri.parse('${ApiConfig.baseUrl}/auth/me'),
      headers: {'Authorization': 'Bearer $currentToken'},
    );
    if (resp.statusCode != 204) {
      final body = resp.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(resp.body);
      throw Exception(body['error'] ?? 'Nao foi possivel excluir a conta');
    }
    await _prefs.remove(_tokenKey);
    await _prefs.remove(_userKey);
    _lastLoggedToken = null;
  }

  Future<void> _saveAuth(String token, Map<String, dynamic> userJson) async {
    AppLogger.debug(_tag, 'Persistindo token + user no SharedPreferences');
    await _prefs.setString(_tokenKey, token);
    await _prefs.setString(_userKey, jsonEncode(userJson));
  }
}
