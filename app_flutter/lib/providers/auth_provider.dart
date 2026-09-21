import 'package:flutter/material.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import '../services/auth_service.dart';
import '../services/push_service.dart';
import '../models/user_model.dart';

class AuthProvider with ChangeNotifier {
  AuthService? _authService;
  User? _user;
  bool _loading = false;
  String? _error;

  User? get user => _user;
  bool get loading => _loading;
  String? get error => _error;
  bool get isAuthenticated => _user != null;
  bool get isProvider => _user?.role == 'PROVIDER';
  bool get isAdmin => _user?.role == 'ADMIN';

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _authService = AuthService(http.Client(), prefs);
    _user = _authService!.user;
    if (_user != null) {
      syncFcmToken();
    }
    notifyListeners();
  }

  /// Envia um token FCM já obtido ao backend. Usado pelo PushService.init
  /// (callback) — evita o AuthProvider precisar importar firebase_messaging.
  Future<void> syncTokenToBackend(String fcmToken) async {
    try {
      await _authService?.updateFcmToken(fcmToken);
    } catch (e) {
      debugPrint('Erro ao enviar FCM token ao backend: $e');
    }
  }

  /// Envia o token FCM atual ao backend. Agora delega a obtencao do token
  /// ao PushService (que trata permissao, refresh e iOS/APNs). Mantido o
  /// nome para nao quebrar chamadas existentes.
  Future<void> syncFcmToken() async {
    try {
      // Se o PushService ja foi inicializado no main, o token inicial ja foi
      // sincronizado pelo callback. Este caminho cobre login/registro feitos
      // DEPOIS do init (token pode ter mudado ou ainda nao ter sido enviado).
      final messagingToken = await PushService.getTokenForSync();
      if (messagingToken != null && messagingToken.isNotEmpty) {
        await _authService?.updateFcmToken(messagingToken);
      }
    } catch (e) {
      debugPrint('Erro ao sincronizar FCM token: $e');
    }
  }

  Future<void> register({
    required String name,
    required String phone,
    required String email,
    required String password,
    required String role,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _authService!.register(
        name: name,
        phone: phone,
        email: email,
        password: password,
        role: 'CLIENT',
      );
      if (role == 'PROVIDER') {
        await _authService!.becomeProvider();
        _user = await _authService!.login(
          identifier: email.isNotEmpty ? email : phone,
          password: password,
        );
      }
      syncFcmToken();
      notifyListeners();
    } catch (e) {
      await _authService?.logout();
      _user = null;
      _error = e.toString();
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
      _error = e.toString();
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
      _error = e.toString();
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
      _error = e.toString();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    // Limpa o fcmToken no servidor ANTES do logout local, para este aparelho
    // parar de receber push da conta antiga (troca de conta no mesmo celular).
    try {
      await _authService?.clearFcmToken();
    } catch (_) {}
    await FirebaseMessaging.instance.deleteToken().catchError((_) => null);
    await _authService?.logout();
    _user = null;
    notifyListeners();
  }

  Future<void> updateProfile({required String name, String? phone, String? email}) async {
    _user = await _authService!.updateProfile(name: name, phone: phone, email: email);
    notifyListeners();
  }

  Future<void> changePassword({required String currentPassword, required String newPassword}) async {
    await _authService!.changePassword(currentPassword: currentPassword, newPassword: newPassword);
    _user = null;
    notifyListeners();
  }

  Future<void> deleteAccount(String password) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      await _authService?.deleteAccount(password);
      _user = null;
    } catch (e) {
      _error = e.toString();
      rethrow;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  String? get token => _authService?.token;
}
