import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_messaging/firebase_messaging.dart';
import '../services/auth_service.dart';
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

  Future<void> syncFcmToken() async {
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission();
      final token = await messaging.getToken();
      if (token != null) {
        await _authService?.updateFcmToken(token);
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
