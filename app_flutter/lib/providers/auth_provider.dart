import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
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
    notifyListeners();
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

  Future<void> deleteAccount() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      await _authService?.deleteAccount();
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
