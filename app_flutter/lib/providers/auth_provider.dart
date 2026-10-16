import 'package:flutter/material.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../services/auth_service.dart';
import '../services/push_service.dart';
import '../services/active_service_storage.dart';
import '../services/ride_location_sync.dart';
import '../models/user_model.dart';
import '../utils/app_logger.dart';

class AuthProvider with ChangeNotifier {
  AuthProvider({this.client});

  final http.Client? client;
  AuthService? _authService;
  User? _user;
  bool _loading = false;
  String? _error;

  /// Token FCM recebido antes de existir sessão; reenviado no próximo login.
  String? _pendingFcmToken;

  User? get user => _user;
  bool get loading => _loading;
  String? get error => _error;
  bool get isAuthenticated => _user != null;
  bool get isProvider => _user?.role == 'PROVIDER';
  bool get isAdmin => _user?.role == 'ADMIN';

  @override
  void dispose() {
    _authService?.dispose();
    client?.close();
    super.dispose();
  }

  /// `throw Exception('x')` vira "Exception: x" no `toString()`. A tela mostra
  /// `error` direto, entao removemos o prefixo para o usuario ver so a causa.
  static String _message(Object error) =>
      error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _authService = AuthService(prefs, client: client);
    _user = await _authService!.loadCurrentUser() ?? _authService!.user;
    if (_user != null) {
      syncFcmToken();
    }
    notifyListeners();
  }

  /// Envia um token FCM já obtido ao backend. Usado pelo PushService.init
  /// (callback) — evita o AuthProvider precisar importar firebase_messaging.
  /// Sem sessão ativa o envio é ignorado (a API exige autenticação) e o token
  /// fica guardado para ser reenviado no próximo login.
  Future<void> syncTokenToBackend(String fcmToken) async {
    if (_authService?.token == null) {
      _pendingFcmToken = fcmToken;
      AppLogger.info(
        'AuthProvider',
        'Token FCM guardado: sem sessão, reenviar após o login',
      );
      return;
    }
    try {
      await _authService?.updateFcmToken(fcmToken);
      _pendingFcmToken = null;
    } catch (e) {
      AppLogger.warn('AuthProvider', 'Erro ao enviar FCM token: $e');
    }
  }

  /// Envia o token FCM atual ao backend. Agora delega a obtencao do token
  /// ao PushService (que trata permissao, refresh e iOS/APNs). Mantido o
  /// nome para nao quebrar chamadas existentes.
  Future<void> syncFcmToken() async {
    if (_authService?.token == null || _authService?.token!.isEmpty == true) {
      return; // sem sessão: nada a associar (o token segue como pendente)
    }
    try {
      // Se o PushService ja foi inicializado no main, o token inicial ja foi
      // sincronizado pelo callback. Este caminho cobre login/registro feitos
      // DEPOIS do init (token pode ter mudado ou ainda nao ter sido enviado).
      final pending = _pendingFcmToken;
      final messagingToken = pending ?? await PushService.getTokenForSync();
      if (messagingToken != null && messagingToken.isNotEmpty) {
        await _authService?.updateFcmToken(messagingToken);
        _pendingFcmToken = null;
      }
    } catch (e) {
      AppLogger.warn('AuthProvider', 'Erro ao sincronizar FCM token: $e');
    }
  }

  Future<void> register({
    required String name,
    required String phone,
    required String email,
    required String password,
    required String role,
    Map<String, dynamic>? connectProfile,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _user ??= await _authService!.register(
        name: name,
        phone: phone,
        email: email,
        password: password,
      );
      if (role == 'PROVIDER' && _user?.role != 'PROVIDER') {
        final profile = connectProfile;
        if (profile == null) {
          throw StateError('Os dados Connect do motorista são obrigatórios.');
        }
        await _authService!.becomeProvider(connectProfile: profile);
        final current = _user!;
        _user = User(
          id: current.id,
          name: current.name,
          email: current.email,
          phone: current.phone,
          avatarUrl: current.avatarUrl,
          role: 'PROVIDER',
          active: current.active,
          createdAt: current.createdAt,
        );
      }
      syncFcmToken();
      notifyListeners();
    } catch (e) {
      if (_user == null) await _authService?.logout();
      _error = _message(e);
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> login({
    required String identifier,
    required String password,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _authService!.login(
        identifier: identifier,
        password: password,
      );
      syncFcmToken();
      notifyListeners();
    } catch (e) {
      _error = _message(e);
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> loginWithGoogle({
    required String googleId,
    required String email,
    required String name,
    String? avatarUrl,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _authService!.loginWithGoogle(
        googleId: googleId,
        email: email,
        name: name,
        avatarUrl: avatarUrl,
      );
      syncFcmToken();
      notifyListeners();
    } catch (e) {
      _error = _message(e);
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> loginWithApple({
    required String appleId,
    required String email,
    required String name,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _authService!.loginWithApple(
        appleId: appleId,
        email: email,
        name: name,
      );
      syncFcmToken();
      notifyListeners();
    } catch (e) {
      _error = _message(e);
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    final userId = _user?.id;
    try {
      // Remove o vínculo do aparelho antes de invalidar a sessão local.
      await _authService?.clearFcmToken();
    } catch (_) {}
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('Erro ao remover token FCM no logout: $e');
    }
    try {
      await _authService?.logout();
    } catch (e) {
      // A sessão local deve ser encerrada mesmo sem conexão com o backend.
      debugPrint('Erro no logout remoto: $e');
    } finally {
      if (userId != null) {
        await ActiveServiceStorage.clear(userId);
        await RideLocationSync.clearForUser(userId);
      }
      _user = null;
      _error = null;
      notifyListeners();
    }
  }

  Future<void> updateProfile({
    required String name,
    String? phone,
    String? email,
  }) async {
    _user = await _authService!.updateProfile(
      name: name,
      phone: phone,
      email: email,
    );
    notifyListeners();
  }

  /// Atualiza a foto do usuário em memória após upload no perfil
  /// (PUT /providers/me/avatar). Evita recarregar a sessão inteira.
  void updateUserAvatar(String? avatarUrl) {
    final current = _user;
    if (current == null) return;
    _user = User(
      id: current.id,
      name: current.name,
      email: current.email,
      phone: current.phone,
      avatarUrl: avatarUrl,
      role: current.role,
      active: current.active,
      createdAt: current.createdAt,
    );
    notifyListeners();
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _authService!.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    await logout();
  }

  Future<void> deleteAccount(String password) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      await _authService!.deleteAccount(password);
      await logout();
    } catch (e) {
      _error = _message(e);
      rethrow;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  String? get token => _authService?.token;
}
