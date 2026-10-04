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
    if (kIsWeb) return null;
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
