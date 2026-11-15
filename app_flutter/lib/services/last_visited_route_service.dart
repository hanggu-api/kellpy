import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_config.dart';
import '../utils/app_logger.dart';

class LastVisitedRouteService {
  LastVisitedRouteService({http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  static final LastVisitedRouteService instance = LastVisitedRouteService();
  static const _tag = 'LastVisitedRoute';
  static const _endpoint = '/users/me/last-route';

  final http.Client _client;
  final bool _ownsClient;
  String? _sessionKey;
  String? _userId;
  String? _role;
  String? _token;
  String? _pendingRoute;
  String? _resolvedSessionKey;
  Future<void>? _prepareFuture;
  Future<void> _saveQueue = Future<void>.value();
  bool _guestStartupRouteRead = false;

  bool get canRecordRoute =>
      _userId != null && _resolvedSessionKey == _sessionKey;

  static String? safeRouteForRole(String? route, String? role) {
    if (route == null ||
        role == null ||
        route.length < 2 ||
        route.length > 512 ||
        !route.startsWith('/') ||
        route.startsWith('//') ||
        route.contains(RegExp(r'[?#%\\\s]'))) {
      return null;
    }

    final uri = Uri.tryParse(route);
    if (uri == null ||
        uri.hasScheme ||
        uri.hasAuthority ||
        uri.path != route ||
        uri.pathSegments.any((segment) => segment == '.' || segment == '..')) {
      return null;
    }
    final path = uri.path;
    final transient = RegExp(
      r'^/(?:client/(?:card-payment|rating|ride-chat|ride)(?:/|$)|provider/(?:point-charge|rating|ride-chat)(?:/|$))',
    );
    if (transient.hasMatch(path)) return null;

    switch (role) {
      case 'CLIENT':
        const clientPages = {
          '/cart',
          '/client/home',
          '/client/profile',
          '/client/explore',
          '/client/favorites',
          '/client/favorite-driver',
          '/client/trusted-contacts',
          '/client/history',
          '/client/store-orders',
          '/client/verification',
          '/client/mercadopago-card',
          '/client/food',
          '/client/pharmacies',
          '/client/notifications',
          '/loja',
        };
        if (clientPages.contains(path) ||
            RegExp(
              r'^/client/ride-details/[a-z0-9_-]+$',
              caseSensitive: false,
            ).hasMatch(path) ||
            RegExp(
              r'^/loja/[a-z0-9][a-z0-9-]{0,99}$',
              caseSensitive: false,
            ).hasMatch(path)) {
          return path;
        }
        final slug = path.substring(1);
        const reserved = {
          'login',
          'register',
          'client',
          'provider',
          'delivery-driver',
          'store-owner',
          'ride-share',
          'cart',
          'loja',
        };
        if (!slug.contains('/') &&
            RegExp(
              r'^[a-z0-9][a-z0-9-]{0,99}$',
              caseSensitive: false,
            ).hasMatch(slug) &&
            !reserved.contains(slug)) {
          return path;
        }
        return null;
      case 'PROVIDER':
        const providerPages = {
          '/provider/home',
          '/provider/notifications',
          '/provider/network',
          '/provider/profile',
          '/provider/point',
          '/provider/wallet',
          '/provider/activity',
          '/provider/settings',
          '/provider/storefront',
          '/provider/verification',
        };
        return providerPages.contains(path) ? path : null;
      case 'DELIVERY_DRIVER':
        return const {
              '/delivery-driver/home',
              '/delivery-driver/profile',
            }.contains(path)
            ? path
            : null;
      case 'STORE_OWNER':
        return path == '/store-owner/home' ? path : null;
      default:
        return null;
    }
  }

  static String? safeGuestRoute(String? route) {
    final safeRoute = safeRouteForRole(route, 'CLIENT');
    if (safeRoute == null) return null;
    if (const {
      '/cart',
      '/client/home',
      '/client/explore',
      '/client/food',
      '/client/pharmacies',
      '/loja',
    }.contains(safeRoute)) {
      return safeRoute;
    }
    if (RegExp(
      r'^/loja/[a-z0-9][a-z0-9-]{0,99}$',
      caseSensitive: false,
    ).hasMatch(safeRoute)) {
      return safeRoute;
    }
    final slug = safeRoute.substring(1);
    if (!slug.contains('/') &&
        !const {
          'login',
          'register',
          'client',
          'provider',
          'delivery-driver',
          'store-owner',
          'ride-share',
          'cart',
          'loja',
        }.contains(slug)) {
      return safeRoute;
    }
    return null;
  }

  Future<String?> restoreGuestRouteAtRoot() async {
    if (_guestStartupRouteRead) return null;
    _guestStartupRouteRead = true;
    try {
      final preferences = await SharedPreferences.getInstance();
      return safeGuestRoute(
        preferences.getString('last_visited_guest_route_v1'),
      );
    } catch (error, stack) {
      AppLogger.warn(
        _tag,
        'Não foi possível ler a última página de visitante.',
        error: error,
        stack: stack,
      );
      return null;
    }
  }

  Future<String?> readInitialRoute({
    required String userId,
    required String role,
  }) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      return safeRouteForRole(
        preferences.getString(_cacheKey('$userId:$role')),
        role,
      );
    } catch (error, stack) {
      AppLogger.warn(
        _tag,
        'Não foi possível ler a última página para iniciar o app.',
        error: error,
        stack: stack,
      );
      return null;
    }
  }

  Future<void> saveGuestRoute(String route) async {
    final safeRoute = safeGuestRoute(route);
    if (safeRoute == null) return;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString('last_visited_guest_route_v1', safeRoute);
    } catch (error, stack) {
      AppLogger.warn(
        _tag,
        'Não foi possível salvar a última página de visitante.',
        error: error,
        stack: stack,
      );
    }
  }

  Future<void> prepareForUser({
    required String userId,
    required String role,
    required String? token,
  }) async {
    final sessionKey = '$userId:$role';
    if (_sessionKey == sessionKey && _prepareFuture != null) {
      await _prepareFuture;
      return;
    }

    _sessionKey = sessionKey;
    _userId = userId;
    _role = role;
    _token = token;
    _resolvedSessionKey = null;
    _pendingRoute = null;
    final future = _loadSavedRoute(sessionKey, role, token);
    _prepareFuture = future;
    await future;
  }

  Future<void> _loadSavedRoute(
    String sessionKey,
    String role,
    String? token,
  ) async {
    String? localRoute;
    SharedPreferences? preferences;
    try {
      preferences = await SharedPreferences.getInstance();
      localRoute = safeRouteForRole(
        preferences.getString(_cacheKey(sessionKey)),
        role,
      );
    } catch (error, stack) {
      AppLogger.warn(
        _tag,
        'Não foi possível ler a cópia local da última página.',
        error: error,
        stack: stack,
      );
    }

    if (token != null && token.isNotEmpty) {
      try {
        final response = await _client
            .get(
              Uri.parse('${ApiConfig.baseUrl}$_endpoint'),
              headers: {
                'Accept': 'application/json',
                'Authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 8));
        if (response.statusCode != 200) {
          throw HttpException(
            'Não foi possível carregar a última página (${response.statusCode}).',
          );
        }
        final payload = jsonDecode(response.body);
        final remoteRoute = payload is Map<String, dynamic>
            ? safeRouteForRole(payload['route'] as String?, role)
            : null;
        if (remoteRoute != null) {
          localRoute = remoteRoute;
          await preferences?.setString(_cacheKey(sessionKey), remoteRoute);
        }
      } catch (error, stack) {
        AppLogger.warn(
          _tag,
          'Falha ao sincronizar a última página; será usada a cópia local.',
          error: error,
          stack: stack,
        );
      }
    }

    if (_sessionKey == sessionKey) _pendingRoute = localRoute;
  }

  Future<bool> restoreAtHome(
    BuildContext context, {
    required bool hasActiveOperation,
  }) async {
    final sessionKey = _sessionKey;
    final role = _role;
    final userId = _userId;
    if (sessionKey == null || role == null || userId == null) return false;
    final router = GoRouter.maybeOf(context);
    if (router == null) return false;

    await _prepareFuture;
    if (!context.mounted ||
        _sessionKey != sessionKey ||
        _resolvedSessionKey == sessionKey) {
      return false;
    }
    _resolvedSessionKey = sessionKey;

    final currentPath = router.routerDelegate.currentConfiguration.uri.path;
    final savedRoute = safeRouteForRole(_pendingRoute, role);
    if (!hasActiveOperation &&
        savedRoute != null &&
        savedRoute != currentPath) {
      router.go(savedRoute);
      return true;
    }

    await saveRoute(currentPath, userId: userId, role: role, token: _token);
    return false;
  }

  Future<void> preserveStartupRoute(String route) async {
    final sessionKey = _sessionKey;
    final userId = _userId;
    final role = _role;
    if (sessionKey == null || userId == null || role == null) return;

    await _prepareFuture;
    if (_sessionKey != sessionKey) return;
    _resolvedSessionKey = sessionKey;
    await saveRoute(route, userId: userId, role: role, token: _token);
  }

  Future<void> saveRoute(
    String route, {
    required String userId,
    required String role,
    required String? token,
  }) async {
    final safeRoute = safeRouteForRole(route, role);
    if (safeRoute == null) return;

    final sessionKey = '$userId:$role';
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_cacheKey(sessionKey), safeRoute);
    } catch (error, stack) {
      AppLogger.warn(
        _tag,
        'Não foi possível atualizar a cópia local da última página.',
        error: error,
        stack: stack,
      );
    }

    if (token == null || token.isEmpty) return;
    final operation = _saveQueue.then((_) async {
      final response = await _client
          .put(
            Uri.parse('${ApiConfig.baseUrl}$_endpoint'),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'route': safeRoute}),
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        throw HttpException(
          'Não foi possível salvar a última página (${response.statusCode}).',
        );
      }
    });
    _saveQueue = operation.catchError((Object error, StackTrace stack) {
      AppLogger.warn(
        _tag,
        'Falha ao sincronizar a última página com a conta.',
        error: error,
        stack: stack,
      );
    });
    await _saveQueue;
  }

  static String _cacheKey(String sessionKey) =>
      'last_visited_route_v1_$sessionKey';

  void close() {
    if (_ownsClient) _client.close();
  }
}

class HttpException implements Exception {
  const HttpException(this.message);

  final String message;

  @override
  String toString() => message;
}
