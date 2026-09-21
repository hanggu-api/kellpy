import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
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
  static bool _initialized = false;
  static GoRouter? _router;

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
      _showForegroundSnack(message);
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

  static void _showForegroundSnack(RemoteMessage message) {
    final ctx = _router?.routerDelegate.navigatorKey.currentContext;
    if (ctx == null) return;
    final title = message.notification?.title ?? 'Nova atualizacao';
    final body = message.notification?.body ?? '';
    try {
      ScaffoldMessenger.of(ctx).showSnackBar(
        SnackBar(
          content: Text('$title${body.isNotEmpty ? "\n$body" : ""}'),
          duration: const Duration(seconds: 5),
          action: message.data['serviceId'] != null
              ? SnackBarAction(label: 'Ver', onPressed: () => _handleTap(message))
              : null,
        ),
      );
    } catch (e) {
      debugPrint('Push foreground (sem scaffold): $title — $e');
    }
  }

  static void _handleTap(RemoteMessage message) {
    final router = _router;
    final serviceId = message.data['serviceId']?.toString();
    if (router == null || serviceId == null || serviceId.isEmpty) {
      AppLogger.warn(_tag, 'Tap push sem serviceId — ignorado');
      return;
    }
    AppLogger.info(_tag, 'Tap push vai para corrida $serviceId');
    try {
        final type = message.data['type']?.toString() ?? '';
        final providerNotification = type == 'DISPATCH' ||
          type == 'OFFER_ACCEPTED' ||
          type == 'RIDE_CANCELLED_COMPENSATION';
        router.go(providerNotification
          ? '/provider/home'
          : '/client/ride/$serviceId');
    } catch (e) {
      AppLogger.warn(_tag, 'Falha navegar tap push: $e');
    }
  }
}

