import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';

import '../utils/app_logger.dart';
import 'auth_token_store.dart';
import 'driver_offer_notification.dart';
import 'permission_request_coordinator.dart';
import 'push_notification_route.dart';
import 'store_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  AppLogger.info(
    'PushService',
    'Push em background: ${message.notification?.title} tipo=${message.data['type']}',
  );
  if (!kIsWeb &&
      (message.data['type'] == 'DISPATCH' ||
          message.data['type'] == 'STORE_DELIVERY_OFFER')) {
    await PushService.initializeBackgroundLocalNotifications();
    if (message.data['type'] == 'DISPATCH') {
      await PushService.showDispatchNotification(message.data);
    } else {
      await PushService.showStoreDeliveryOfferNotification(
        message.data,
        title: message.notification?.title ?? message.data['title'],
        body: message.notification?.body ?? message.data['body'],
      );
    }
  }
}

@pragma('vm:entry-point')
void driverOfferNotificationActionBackground(NotificationResponse response) {
  WidgetsFlutterBinding.ensureInitialized();
  ui.DartPluginRegistrant.ensureInitialized();
  unawaited(PushService.handleNotificationAction(response));
}

class PushService {
  static final StreamController<Map<String, dynamic>>
  _storeDeliveryOfferController =
      StreamController<Map<String, dynamic>>.broadcast();
  static Stream<Map<String, dynamic>> get storeDeliveryOfferEvents =>
      _storeDeliveryOfferController.stream;

  static const String _tag = 'PushService';
  static const String _notificationIcon = 'ic_stat_notification';
  static const String _channelId = 'ride_alerts_v4';
  static const String _channelName = 'Corridas';
  static const String _dispatchChannelId = 'ride_dispatch_v1';
  static const String _dispatchChannelName = 'Ofertas de corrida';
  static const List<AndroidNotificationAction> _dispatchActions = [
    AndroidNotificationAction(
      'accept',
      'Aceitar',
      showsUserInterface: false,
      cancelNotification: true,
    ),
    AndroidNotificationAction(
      'decline',
      'Recusar',
      showsUserInterface: false,
      cancelNotification: true,
    ),
  ];
  static final List<DarwinNotificationAction> _darwinDispatchActions = [
    DarwinNotificationAction.plain(
      'accept',
      'Aceitar',
      options: {DarwinNotificationActionOption.authenticationRequired},
    ),
    DarwinNotificationAction.plain(
      'decline',
      'Recusar',
      options: {DarwinNotificationActionOption.authenticationRequired},
    ),
  ];
  static final List<DarwinNotificationCategory> _notificationCategories = [
    DarwinNotificationCategory(
      'RIDE_DISPATCH',
      actions: _darwinDispatchActions,
    ),
  ];
  static final InitializationSettings _notificationSettings =
      InitializationSettings(
        android: const AndroidInitializationSettings(_notificationIcon),
        iOS: DarwinInitializationSettings(
          notificationCategories: _notificationCategories,
        ),
      );
  static bool _initialized = false;
  static bool _localNotificationsInitialized = false;
  static GoRouter? _router;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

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
      settings = await PermissionRequestCoordinator.run(
        () =>
            messaging.requestPermission(alert: true, badge: true, sound: true),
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
      _emitStoreDeliveryOffer(message.data);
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
    await _initializeLocalNotifications();
    final launchDetails = await _localNotifications
        .getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp ?? false) {
      _handleNotificationPayload(launchDetails?.notificationResponse?.payload);
    }
    await _createAndroidChannels();
    final androidPlugin = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.requestNotificationsPermission();
  }

  static Future<void> initializeBackgroundLocalNotifications() async {
    WidgetsFlutterBinding.ensureInitialized();
    ui.DartPluginRegistrant.ensureInitialized();
    await _initializeLocalNotifications();
    await _createAndroidChannels();
  }

  static Future<void> _initializeLocalNotifications() async {
    if (_localNotificationsInitialized) return;
    await _localNotifications.initialize(
      _notificationSettings,
      onDidReceiveNotificationResponse: (response) {
        if ((response.actionId ?? '').isNotEmpty) {
          unawaited(handleNotificationAction(response));
        } else {
          _handleNotificationPayload(response.payload);
        }
      },
      onDidReceiveBackgroundNotificationResponse:
          driverOfferNotificationActionBackground,
    );
    _localNotificationsInitialized = true;
  }

  static Future<void> _createAndroidChannels() async {
    final androidPlugin = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: 'Atualizações e notificações do serviço',
        importance: Importance.max,
      ),
    );
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _dispatchChannelId,
        _dispatchChannelName,
        description: 'Ofertas de corrida com ações rápidas',
        importance: Importance.max,
        playSound: true,
        sound: RawResourceAndroidNotificationSound('notificacao'),
      ),
    );
  }

  static Future<void> _showSystemNotification(RemoteMessage message) async {
    if (message.data['type'] == 'DISPATCH') {
      if (defaultTargetPlatform == TargetPlatform.iOS) return;
      await showDispatchNotification(message.data);
      return;
    }
    if (message.data['type'] == 'STORE_DELIVERY_OFFER') {
      if (defaultTargetPlatform == TargetPlatform.iOS) return;
      await showStoreDeliveryOfferNotification(
        message.data,
        title: message.notification?.title ?? message.data['title'],
        body: message.notification?.body ?? message.data['body'],
      );
      return;
    }
    final title = message.notification?.title ?? 'Nova atualização';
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
            channelDescription: 'Atualizações e notificações do serviço',
            importance: Importance.max,
            priority: Priority.high,
            icon: _notificationIcon,
          ),
        ),
        payload: jsonEncode(message.data),
      );
    } catch (e) {
      AppLogger.warn(_tag, 'Falha ao mostrar notificacao do sistema: $e');
    }
  }

  static Future<void> showDispatchNotification(
    Map<String, dynamic> data,
  ) async {
    final offer = DriverOfferNotificationData.tryParse(data);
    if (offer == null) {
      AppLogger.warn(_tag, 'Oferta recebida com dados incompletos');
      return;
    }
    final expiry = DateTime.tryParse(data['expiresAt']?.toString() ?? '');
    final timeoutAfter = expiry == null
        ? 45 * 1000
        : expiry.difference(DateTime.now()).inMilliseconds;
    if (timeoutAfter <= 0) {
      AppLogger.info(_tag, 'Oferta expirada antes de exibir a notificacao');
      return;
    }
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _dispatchChannelId,
        _dispatchChannelName,
        channelDescription: 'Ofertas de corrida com ações rápidas',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.call,
        visibility: NotificationVisibility.public,
        ongoing: true,
        autoCancel: false,
        timeoutAfter: timeoutAfter,
        playSound: true,
        icon: _notificationIcon,
        styleInformation: BigTextStyleInformation(
          offer.body,
          contentTitle: offer.notificationTitle,
          summaryText: 'Toque para ver a oferta no app',
        ),
        actions: _dispatchActions,
      ),
      iOS: const DarwinNotificationDetails(
        categoryIdentifier: 'RIDE_DISPATCH',
        presentAlert: true,
        presentSound: true,
      ),
    );
    try {
      await _localNotifications.show(
        offer.offerId.hashCode,
        offer.notificationTitle,
        offer.body,
        details,
        payload: offer.payload,
      );
    } catch (e) {
      AppLogger.warn(_tag, 'Falha ao exibir oferta de corrida: $e');
    }
  }

  static Future<void> showStoreDeliveryOfferNotification(
    Map<String, dynamic> data, {
    String? title,
    String? body,
  }) async {
    final orderId = data['orderId']?.toString().trim() ?? '';
    if (data['type'] != 'STORE_DELIVERY_OFFER' || orderId.isEmpty) {
      AppLogger.warn(_tag, 'Oferta de entrega recebida com dados incompletos');
      return;
    }
    final payload = jsonEncode({
      'type': 'STORE_DELIVERY_OFFER',
      'orderId': orderId,
    });
    final notificationTitle = title?.trim().isNotEmpty == true
        ? title!.trim()
        : 'Nova entrega disponível';
    final notificationBody = body?.trim().isNotEmpty == true
        ? body!.trim()
        : 'Uma entrega de loja está aguardando sua resposta.';
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _dispatchChannelId,
        _dispatchChannelName,
        channelDescription: 'Ofertas de corrida e entrega com ações rápidas',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.call,
        visibility: NotificationVisibility.public,
        ongoing: true,
        autoCancel: false,
        timeoutAfter: 10 * 60 * 1000,
        playSound: true,
        icon: _notificationIcon,
        styleInformation: BigTextStyleInformation(
          notificationBody,
          contentTitle: notificationTitle,
          summaryText: 'Toque para ver a oferta no app',
        ),
        actions: _dispatchActions,
      ),
      iOS: const DarwinNotificationDetails(
        categoryIdentifier: 'RIDE_DISPATCH',
        presentAlert: true,
        presentSound: true,
      ),
    );
    try {
      await _localNotifications.show(
        orderId.hashCode,
        notificationTitle,
        notificationBody,
        details,
        payload: payload,
      );
    } catch (error) {
      AppLogger.warn(_tag, 'Falha ao exibir oferta de entrega: $error');
    }
  }

  static Future<void> showRideOfferAlert({
    required Map<String, dynamic> data,
  }) async {
    if (kIsWeb || defaultTargetPlatform == TargetPlatform.iOS) return;
    await showDispatchNotification({...data, 'type': 'DISPATCH'});
  }

  static Future<void> handleNotificationAction(
    NotificationResponse response,
  ) async {
    await initializeBackgroundLocalNotifications();
    final action = switch (response.actionId ?? '') {
      'accept' => DriverOfferAction.accept,
      'decline' => DriverOfferAction.decline,
      _ => null,
    };
    if (action == null) {
      _handleNotificationPayload(response.payload);
      return;
    }

    try {
      final decoded = jsonDecode(response.payload ?? '');
      if (decoded is! Map) {
        throw const FormatException('Dados da oferta inválidos');
      }
      if (decoded['type'] == 'STORE_DELIVERY_OFFER') {
        await _handleStoreDeliveryOfferAction(
          decoded,
          action,
          response.payload,
        );
        return;
      }
      final offerId = decoded['offerId']?.toString() ?? '';
      if (offerId.isEmpty) {
        throw const FormatException('Identificador da oferta ausente');
      }
      final token = await SecureAuthTokenStore().read() ?? '';
      await respondToDriverOffer(
        offerId: offerId,
        actionId: action,
        token: token,
      );
      await _localNotifications.cancel(offerId.hashCode);
      await _showActionFeedback(
        offerId.hashCode,
        action == DriverOfferAction.accept
            ? 'Corrida aceita'
            : 'Oferta recusada',
        action == DriverOfferAction.accept
            ? 'A corrida foi aceita com sucesso.'
            : 'Você recusou esta oferta.',
        response.payload,
      );
    } catch (e) {
      AppLogger.warn(_tag, 'Ação da oferta não concluída: $e');
      await _showActionFeedback(
        response.id ?? DateTime.now().millisecondsSinceEpoch,
        'Não foi possível responder',
        'Abra o app e entre para responder à oferta.',
        response.payload,
      );
    }
  }

  static Future<void> _handleStoreDeliveryOfferAction(
    Map decoded,
    DriverOfferAction action,
    String? payload,
  ) async {
    final orderId = decoded['orderId']?.toString() ?? '';
    if (orderId.isEmpty) {
      throw const FormatException('Identificador do pedido ausente');
    }
    final token = await SecureAuthTokenStore().read() ?? '';
    final service = StoreService(tokenProvider: () => token);
    try {
      final deliveries = await service.getDeliveryDriverDeliveries();
      Map<String, dynamic>? offer;
      for (final delivery in deliveries) {
        if (delivery['orderId']?.toString() == orderId &&
            delivery['status'] == 'OFFERED') {
          offer = delivery;
          break;
        }
      }
      final assignmentId = offer?['assignmentId']?.toString();
      if (assignmentId == null || assignmentId.isEmpty) {
        throw const StoreApiException(
          'Esta oferta já expirou ou foi respondida.',
        );
      }
      await service.updateDeliveryAssignment(
        assignmentId,
        action == DriverOfferAction.accept ? 'accept' : 'decline',
      );
      await _localNotifications.cancel(orderId.hashCode);
      await _showActionFeedback(
        orderId.hashCode,
        action == DriverOfferAction.accept
            ? 'Entrega aceita'
            : 'Oferta recusada',
        action == DriverOfferAction.accept
            ? 'A entrega foi aceita com sucesso.'
            : 'Você recusou esta oferta.',
        payload,
      );
    } finally {
      service.dispose();
    }
  }

  static Future<void> _showActionFeedback(
    int notificationId,
    String title,
    String body,
    String? payload,
  ) async {
    try {
      await _localNotifications.show(
        notificationId,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: 'Atualizações e notificações do serviço',
            importance: Importance.high,
            priority: Priority.high,
            icon: _notificationIcon,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentSound: false,
          ),
        ),
        payload: payload,
      );
    } catch (e) {
      AppLogger.warn(_tag, 'Falha ao exibir resultado da ação: $e');
    }
  }

  static void _handleNotificationPayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) {
        _handleTapData(decoded);
        return;
      }
    } on FormatException {
      // Older app versions stored only the ride ID in this payload.
    }
    _handleTapData({'serviceId': payload});
  }

  static void _handleTap(RemoteMessage message) {
    _handleTapData(message.data);
  }

  static void _handleTapData(Map<String, dynamic> data) {
    final router = _router;
    final type = data['type']?.toString() ?? '';
    final notificationInboxRoute = messageNotificationInboxRouteFor(data);
    if (notificationInboxRoute != null) {
      if (router == null) {
        AppLogger.warn(_tag, 'Push de mensagem sem roteador disponível');
        return;
      }
      router.go(notificationInboxRoute);
      return;
    }
    final conversationRoute = conversationPushRouteFor(data);
    if (conversationRoute != null) {
      if (router == null) {
        AppLogger.warn(_tag, 'Push de conversa sem roteador disponível');
        return;
      }
      router.go(conversationRoute);
      return;
    }
    if (type == 'DISPATCH') {
      if (router == null) {
        AppLogger.warn(
          _tag,
          'Tap de oferta sem roteador disponível — ignorado',
        );
        return;
      }
      final route = driverOfferPushRouteFor(data);
      if (route == null) {
        AppLogger.warn(
          _tag,
          'Tap de oferta sem dados válidos — ignorado para não abrir outra corrida',
        );
        return;
      }
      router.go(route);
      return;
    }
    if (type == 'STORE_DELIVERY_OFFER') {
      if (router == null) {
        AppLogger.warn(
          _tag,
          'Tap de entrega sem roteador disponível — ignorado',
        );
        return;
      }
      final route = driverOfferPushRouteFor(data);
      if (route == null) {
        AppLogger.warn(
          _tag,
          'Tap de entrega sem orderId válido — ignorado para não abrir outra oferta',
        );
        return;
      }
      router.go(route);
      _emitStoreDeliveryOffer(data);
      return;
    }
    if (router != null && type == 'STORE_DELIVERY_INVITATION') {
      router.go('/delivery-driver/home');
      return;
    }
    if (router != null &&
        (type == 'STORE_ORDER_NEW' ||
            type == 'STORE_DELIVERY_ACCEPTED' ||
            type == 'STORE_DELIVERY_PICKED_UP' ||
            type == 'STORE_DELIVERY_DELIVERED')) {
      router.go('/store-owner/home');
      return;
    }
    if (router != null &&
        (type == 'STORE_ORDER_STATUS' ||
            type == 'STORE_ORDER_PAYMENT' ||
            type == 'STORE_DELIVERY_NEARBY')) {
      router.go('/client/home');
      return;
    }
    if (router != null &&
        (type == 'STORE_APPOINTMENT_REQUEST' ||
            type == 'STORE_APPOINTMENT_STATUS')) {
      final route = storeAppointmentPushRouteFor(data);
      if (route == null) {
        AppLogger.warn(_tag, 'Tap de agendamento sem destino válido — ignorado');
        return;
      }
      router.go(route);
      return;
    }
    if (router != null && type.startsWith('DRIVER_NETWORK_')) {
      router.go('/provider/home');
      return;
    }
    if (router != null &&
        (type == 'SYSTEM_ANNOUNCEMENT' || data['screen'] == 'notifications')) {
      final audience = data['audience']?.toString();
      router.go(
        audience == 'PROVIDER'
            ? '/provider/notifications'
            : '/client/notifications',
      );
      return;
    }
    final isRideChat =
        type == 'RIDE_CHAT_MESSAGE' || data['screen'] == 'ride_chat';
    if (isRideChat) {
      final route = rideChatPushRouteFor(data);
      if (router == null || route == null) {
        AppLogger.warn(_tag, 'Tap push de chat sem destino valido — ignorado');
        return;
      }
      router.go(route);
      return;
    }
    final driverCancellationRoute = driverCancellationPushRouteFor(data);
    if (driverCancellationRoute != null) {
      if (router == null) {
        AppLogger.warn(
          _tag,
          'Tap de cancelamento do motorista sem roteador disponível — ignorado',
        );
        return;
      }
      router.go(driverCancellationRoute);
      return;
    }
    if (type == 'PASSENGER_RIDE_CANCELLED') {
      final route = passengerRideCancellationPushRouteFor(data);
      if (router == null || route == null) {
        AppLogger.warn(
          _tag,
          'Tap de cancelamento sem destino válido — ignorado',
        );
        return;
      }
      router.go(route);
      return;
    }
    final serviceId = data['serviceId']?.toString();
    if (router == null || serviceId == null || serviceId.isEmpty) {
      AppLogger.warn(_tag, 'Tap push sem serviceId — ignorado');
      return;
    }
    AppLogger.info(_tag, 'Tap push vai para corrida $serviceId');
    try {
      final providerNotification =
          type == 'DISPATCH' ||
          type == 'DISPATCH_CANCELLED' ||
          type == 'FAVORITE_RIDE_INFO' ||
          type == 'OFFER_ACCEPTED' ||
          type == 'RIDE_CANCELLED_COMPENSATION';
      if (type == 'FAVORITE_RIDE_INFO') {
        router.go(
          '/provider/home',
          extra: {
            'serviceId': serviceId,
            'type': type,
            'clientName': data['clientName'],
            'originAddress': data['originAddress'],
            'destination': data['destination'],
          },
        );
      } else {
        router.go(
          providerNotification
              ? '/provider/home'
              : '/client/ride-details/${Uri.encodeComponent(serviceId)}',
        );
      }
    } catch (e) {
      AppLogger.warn(_tag, 'Falha navegar tap push: $e');
    }
  }

  static void _emitStoreDeliveryOffer(Map<String, dynamic> data) {
    if (data['type'] == 'STORE_DELIVERY_OFFER') {
      _storeDeliveryOfferController.add(Map<String, dynamic>.from(data));
    }
  }
}
