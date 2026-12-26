import 'dart:async';
import 'dart:ui';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'firebase_options.dart';
import 'models/store.dart';
import 'models/service_model.dart';
import 'models/user_model.dart';
import 'providers/auth_provider.dart';
import 'providers/location_provider.dart';
import 'providers/service_provider.dart';
import 'services/push_service.dart';
import 'services/gps_tracking_service.dart';
import 'services/route_recovery.dart';
import 'services/last_visited_route_service.dart';
import 'services/store_cart.dart';
import 'services/store_service.dart';
import 'services/maps_service.dart';
import 'constants/api_config.dart';
import 'screens/shared/login_screen.dart';
import 'screens/shared/register_screen.dart';
import 'screens/shared/public_home_screen.dart';
import 'screens/shared/public_ride_tracking_screen.dart';
import 'screens/shared/ride_chat_push_screen.dart';
import 'screens/client/client_home.dart';
import 'screens/client/client_explore_screen.dart';
import 'screens/client/client_favorites_screen.dart';
import 'screens/client/client_favorite_driver_screen.dart';
import 'screens/client/client_profile.dart';
import 'screens/client/client_ride_destination_confirmation.dart';
import 'screens/client/client_dining_qr_scanner_screen.dart';
import 'screens/client/client_store_staff_access_screen.dart';
import 'screens/client/client_waiter_tables_screen.dart';
import 'screens/client/trusted_contacts_screen.dart';
import 'screens/client/ride_status.dart';
import 'screens/client/ride_radar_screen.dart';
import 'screens/client/ride_rating.dart';
import 'screens/client/mercado_pago_card_screens.dart';
import 'screens/client/notifications_screen.dart';
import 'screens/client/store_orders_screen.dart';
import 'screens/provider/provider_home.dart';
import 'screens/provider/provider_profile.dart';
import 'screens/provider/provider_point_charge.dart';
import 'screens/provider/provider_store_dashboard_screen.dart';
import 'screens/provider/provider_store_dining_screen.dart';
import 'screens/provider/driver_social_chat_sheet.dart';
import 'screens/provider/driver_social_screen.dart';
import 'screens/provider/driver_social_network_screen.dart';
import 'screens/delivery_driver/delivery_driver_home_screen.dart';
import 'screens/delivery_driver/delivery_driver_profile_screen.dart';
import 'screens/client/client_food_ordering_screen.dart';
import 'screens/client/pharmacy_screen.dart';
import 'screens/client/kutuku_home_page.dart';
import 'screens/verification/client_verification_screen.dart';
import 'screens/verification/provider_verification_screen.dart';
import 'theme/app_appearance.dart';
import 'services/app_appearance_service.dart';
import 'utils/app_logger.dart';
import 'utils/auth_route_policy.dart';
import 'utils/client_startup_flow.dart';
import 'utils/service_status.dart';
import 'widgets/app_splash_screen.dart';
import 'widgets/public_place_route.dart';
import 'widgets/storefront_pages.dart';
import 'widgets/store_order_chat_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) usePathUrlStrategy();

  // Mostra a marca (mesma do splash nativo) já no primeiro frame e só depois
  // roda a inicialização pesada (dotenv/Firebase/auth) — o runApp do app real
  // acontece no fim de `_bootstrap`.
  if (!kIsWeb) {
    SystemChrome.setSystemUIOverlayStyle(AppAppearance.systemUiOverlayStyle);
  }

  runApp(SplashGate(bootstrap: _bootstrap, app: const _AppRoot()));
}

/// Inicialização do app. Roda DEPOIS do primeiro frame (dentro do SplashGate),
/// então tudo aqui acontece sobre o splash já visível.
Future<void> _bootstrap() async {
  debugPrint('WEB_TRACE main entered');
  _pendingActiveClientFlowRoute = null;
  _startupActiveRideRequest = null;

  if (!_dotenvLoaded) {
    await dotenv.load(fileName: '.env');
    _dotenvLoaded = true;
    debugPrint('WEB_TRACE dotenv loaded');
  }

  // ── Firebase (FCM para notificações de despacho/status do backend) ──
  // google-services.json e firebase_options.dart já estão configurados.
  // iOS: falta GoogleService-Info.plist + capability Push Notifications +
  // APNs key no Firebase Console — sem isso, push no iPhone NAO chega
  // (Android funciona). Ver docs/PUSH_SETUP.md.
  // Em plataformas sem config (ex.: web sem projeto Firebase), falha suave.
  _firebaseOk = false;
  if (!kIsWeb) {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      _firebaseOk = true;
      AppLogger.info('Main', 'Firebase inicializado');
    } catch (e) {
      AppLogger.warn(
        'Main',
        'Firebase não inicializado (plataforma sem config?): $e',
      );
    }
  }

  // ── Captura global de erros do framework Flutter (build/layout/paint) ──
  FlutterError.onError = (details) {
    final exceptionText = details.exceptionAsString();
    // Flutter 3.44 can report this first-frame timing assertion when the
    // debug engine is restarted or detached; it is not an app exception.
    if (exceptionText.contains('debugFrameWasSentToEngine') ||
        exceptionText.contains("semantics.parentDataDirty")) {
      return;
    }
    AppLogger.error(
      'FlutterError',
      'Exceção no framework: $exceptionText',
      error: details.exception,
      stack: details.stack,
    );
    // Mantém o comportamento padrão (dumpar no console do devtools).
    FlutterError.presentError(details);
  };

  // ── Captura global de erros assíncronos não tratados ──
  PlatformDispatcher.instance.onError = (e, stack) {
    AppLogger.error(
      'AsyncError',
      'Exceção assíncrona não tratada',
      error: e,
      stack: stack,
    );
    return true; // marca como tratada para não crashar o app
  };

  // ── Inicializa autenticação (restaura sessão do SharedPreferences) ──
  if (!_globalAuthProviderCreated) {
    globalAuthProvider = AuthProvider();
    _globalAuthProviderCreated = true;
  }
  if (!_globalAuthProviderInitialized) {
    debugPrint('WEB_TRACE auth init started');
    await globalAuthProvider.init();
    _globalAuthProviderInitialized = true;
    debugPrint('WEB_TRACE auth init finished');
  }

  final user = globalAuthProvider.user;
  if (user == null || user.role == 'CLIENT') {
    await globalStoreCart.synchronizeSession(user?.id, canSync: false);
  }
  if (user != null) {
    final activeClientFlowRoute = user.role == 'CLIENT'
        ? await _resolveActiveClientFlowRoute(user.id)
        : null;
    if (activeClientFlowRoute != null) {
      _pendingActiveClientFlowRoute = activeClientFlowRoute;
      await RouteRecoveryStorage.clear();
      _initialRoute = activeClientFlowRoute;
      AppLogger.info('Main', 'Retomando fluxo ativo: $activeClientFlowRoute');
    } else {
      await _loadInitialRoute(user);
    }
  } else if (!kIsWeb) {
    final savedRoute = await LastVisitedRouteService.instance
        .restoreGuestRouteAtRoot();
    _initialRoute =
        globalStoreCart.activeRoute ??
        (_isClientStorefrontRoute(savedRoute)
            ? '/client/home'
            : savedRoute ?? '/client/home');
  }

  AppLogger.info('Main', 'Killpy iniciando | baseUrl: ${ApiConfig.baseUrl}');

  debugPrint('WEB_TRACE bootstrap finished');
}

Future<void> _loadInitialRoute(User user) async {
  final defaultRoute = switch (user.role) {
    'CLIENT' => '/client/home',
    'PROVIDER' => '/provider/home',
    'DELIVERY_DRIVER' => '/delivery-driver/home',
    'STORE_OWNER' => '/store-owner/home',
    _ => '/client/home',
  };
  final savedRoute = await LastVisitedRouteService.instance.readInitialRoute(
    userId: user.id,
    role: user.role,
  );
  _initialRoute = user.role == 'CLIENT'
      ? globalStoreCart.activeRoute ??
            (_isClientStorefrontRoute(savedRoute)
                ? defaultRoute
                : savedRoute ?? defaultRoute)
      : savedRoute ?? defaultRoute;
}

Future<String?> _resolveActiveClientFlowRoute(String userId) async {
  return resolveClientStartupFlow(
    hasActiveStoreOrder: () async {
      final storeService = StoreService(
        tokenProvider: () => globalAuthProvider.token,
      );
      try {
        final orders = await storeService.getCustomerStoreOrders();
        return orders.any((order) => order.isActive);
      } finally {
        storeService.dispose();
      }
    },
    activeRideId: () async {
      final serviceProvider = ServiceProvider(
        () => globalAuthProvider.token,
        userIdProvider: () => userId,
      );
      try {
        var activeRide = await serviceProvider.restoreActiveService();
        if (activeRide == null) {
          await serviceProvider.loadServices().timeout(
            serviceProvider.requestTimeout,
          );
          for (final request in serviceProvider.requests) {
            if (isActiveServiceStatus(request.status)) {
              activeRide = request;
              break;
            }
          }
        }
        _startupActiveRideRequest = activeRide;
        return activeRide?.id;
      } finally {
        serviceProvider.dispose();
      }
    },
    onError: (error, stack) => AppLogger.warn(
      'Main',
      'Falha ao recuperar um fluxo ativo do cliente; continuando com a navegação normal.',
      error: error,
      stack: stack,
    ),
  );
}

/// Se o Firebase subiu (para o push ser inicializado depois do 1º frame).
bool _firebaseOk = false;
bool _dotenvLoaded = false;
bool _globalAuthProviderCreated = false;
bool _globalAuthProviderInitialized = false;

/// Provider de autenticação global, inicializado no main antes do runApp
/// (compartilhado entre o MultiProvider e o refreshListenable do GoRouter).
late final AuthProvider globalAuthProvider;
final StoreCart globalStoreCart = StoreCart(
  tokenProvider: () => globalAuthProvider.token,
);
String _initialRoute = '/client/home';
String? _pendingActiveClientFlowRoute;
ServiceRequest? _startupActiveRideRequest;

bool _isClientStorefrontRoute(String? route) {
  if (route == null) return false;
  final uri = Uri.tryParse(route);
  if (uri == null) return false;
  final segments = uri.pathSegments;
  if (segments.length == 2 && segments.first == 'loja') return true;
  return segments.length == 1 &&
      segments.single.isNotEmpty &&
      !const {
        'login',
        'register',
        'client',
        'provider',
        'delivery-driver',
        'store-owner',
        'cart',
      }.contains(segments.single);
}

String? _safeLoginReturnPath(String? value) {
  if (value == null) return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.hasScheme ||
      uri.hasAuthority ||
      !value.startsWith('/')) {
    return null;
  }
  if (uri.path == '/cart' && uri.queryParameters.isEmpty) return '/cart';
  const allowedRideParameters = {
    'rideRequest',
    'rideLat',
    'rideLng',
    'rideAddress',
    'rideName',
  };
  if (uri.path == '/client/home' &&
      uri.queryParameters.keys.every(allowedRideParameters.contains)) {
    return uri.toString();
  }
  return null;
}

final _router = GoRouter(
  initialLocation: kIsWeb ? '/' : _initialRoute,
  refreshListenable: Listenable.merge([globalAuthProvider, globalStoreCart]),
  observers: [_RouteLogger()],
  redirect: (context, state) async {
    final auth = context.read<AuthProvider>();
    final loc = state.uri.path;
    if (loc.startsWith('/ride-share/')) return null;
    final activeFlowRoute = _pendingActiveClientFlowRoute;
    if (activeFlowRoute != null && auth.user?.role == 'CLIENT') {
      if (loc != Uri.parse(activeFlowRoute).path) return activeFlowRoute;
      _pendingActiveClientFlowRoute = null;
      return null;
    }
    final cart = context.read<StoreCart?>();
    if ((auth.user == null || auth.user?.role == 'CLIENT') &&
        cart?.blocksNavigationTo(state.uri) == true) {
      return cart!.activeRoute;
    }
    if (kIsWeb && loc == '/' && state.uri.fragment.startsWith('/')) {
      return state.uri.fragment;
    }
    if (loc == '/' && auth.user == null) {
      final guestRoute = await LastVisitedRouteService.instance
          .restoreGuestRouteAtRoot();
      if (guestRoute != null && guestRoute != '/') {
        return _isClientStorefrontRoute(guestRoute)
            ? '/client/home'
            : guestRoute;
      }
    }
    if (loc == '/' && auth.user != null) {
      return _initialRoute;
    }
    final segments = state.uri.pathSegments;
    final isPublicPlacePath =
        ((segments.length == 1 &&
            segments.single.isNotEmpty &&
            !const {
              'login',
              'register',
              'client',
              'provider',
            }.contains(segments.single)) ||
        (segments.length == 2 && segments.first == 'loja'));
    if (loc == '/' || isPublicPlacePath) return null;
    final isVisitorBrowsingPath = const {
      '/cart',
      '/client/dining-scan',
      '/client/dining-order-confirmation',
      '/client/home',
      '/client/ride-confirm-destination',
      '/client/explore',
      '/client/food',
      '/client/pharmacies',
      '/loja',
    }.contains(loc);
    if (shouldKeepRegistrationOpen(
      location: loc,
      loading: auth.loading,
      hasError: auth.error != null,
    )) {
      return null;
    }
    final loggingIn = loc == '/login' || loc == '/register';
    final currentUri = state.uri;
    final isRideRequestFlow =
        currentUri.path == '/client/home' &&
        (currentUri.queryParameters.containsKey('rideRequest') ||
            currentUri.queryParameters.containsKey('rideLat') ||
            currentUri.queryParameters.containsKey('rideLng') ||
            currentUri.queryParameters.containsKey('rideAddress') ||
            currentUri.queryParameters.containsKey('rideName'));
    if (isRideRequestFlow && auth.user == null) {
      return Uri(
        path: '/login',
        queryParameters: {'returnTo': currentUri.toString()},
      ).toString();
    }
    if (isRideRequestFlow) {
      return null;
    }

    final pendingRoute = await RouteRecoveryStorage.read();
    if (pendingRoute != null &&
        pendingRoute.isNotEmpty &&
        auth.user != null &&
        pendingRoute.startsWith(auth.isProvider ? '/provider' : '/client')) {
      final pendingUri = Uri.tryParse(pendingRoute);
      final sameBaseRoute =
          pendingUri != null && pendingUri.path == currentUri.path;
      final sameClientHome =
          pendingUri != null &&
          pendingUri.path == '/client/home' &&
          currentUri.path == '/client/home';
      if (sameClientHome) {
        return null;
      }
      if (!sameBaseRoute && state.uri.toString() != pendingRoute) {
        return pendingRoute;
      }
    }

    if (auth.user == null) {
      return loggingIn || isVisitorBrowsingPath ? null : '/login';
    }
    if (loggingIn) {
      final returnTo = _safeLoginReturnPath(
        currentUri.queryParameters['returnTo'],
      );
      if (returnTo == '/cart' && auth.user?.role == 'CLIENT') return returnTo;
      if (returnTo?.startsWith('/client/home') == true &&
          auth.user?.role == 'CLIENT') {
        return returnTo;
      }
    }
    if (auth.isStoreOwner) {
      return loc.startsWith('/store-owner') ? null : '/store-owner/home';
    }
    if (auth.isDeliveryDriver) {
      return loc.startsWith('/delivery-driver')
          ? null
          : '/delivery-driver/home';
    }
    if (auth.isProvider) {
      return loc.startsWith('/provider') ? null : '/provider/home';
    }
    return loc.startsWith('/client') ? null : '/client/home';
  },
  routes: [
    GoRoute(path: '/', builder: (context, state) => const PublicHomeScreen()),
    GoRoute(
      path: '/ride-share/:token',
      builder: (context, state) =>
          PublicRideTrackingScreen(token: state.pathParameters['token']!),
    ),
    GoRoute(
      path: '/login',
      builder: (context, state) =>
          LoginScreen(returnTo: state.uri.queryParameters['returnTo']),
    ),
    GoRoute(path: '/cart', builder: (context, state) => const StoreCartPage()),
    GoRoute(
      path: '/register',
      builder: (context, state) =>
          RegisterScreen(referralCode: state.uri.queryParameters['ref']),
    ),
    GoRoute(
      path: '/client/ride-confirm-destination',
      redirect: (context, state) {
        final query = state.uri.queryParameters;
        final latitude = double.tryParse(query['destLat'] ?? '');
        final longitude = double.tryParse(query['destLng'] ?? '');
        if (latitude == null ||
            longitude == null ||
            !latitude.isFinite ||
            !longitude.isFinite ||
            latitude < -90 ||
            latitude > 90 ||
            longitude < -180 ||
            longitude > 180) {
          return '/client/home';
        }
        return null;
      },
      builder: (context, state) {
        final query = state.uri.queryParameters;
        final destination = PlaceLocation(
          lat: double.parse(query['destLat']!),
          lng: double.parse(query['destLng']!),
          formattedAddress: query['destAddress'],
          addressForDisplay:
              query['destDisplayAddress']?.trim().isNotEmpty == true
              ? query['destDisplayAddress']
              : query['destAddress'],
          placeName: query['destPlaceName'],
          businessType: query['destBusinessType'],
          city: query['destCity'],
        );
        final originLatitude = double.tryParse(query['originLat'] ?? '');
        final originLongitude = double.tryParse(query['originLng'] ?? '');
        PlaceLocation? origin;
        if (originLatitude != null &&
            originLongitude != null &&
            originLatitude.isFinite &&
            originLongitude.isFinite &&
            originLatitude >= -90 &&
            originLatitude <= 90 &&
            originLongitude >= -180 &&
            originLongitude <= 180) {
          origin = PlaceLocation(
            lat: originLatitude,
            lng: originLongitude,
            formattedAddress: query['originAddress'],
          );
        }
        return ClientRideDestinationConfirmationScreen(
          origin: origin,
          destination: destination,
          mapsService: MapsService(
            tokenProvider: () => context.read<AuthProvider>().token,
          ),
        );
      },
    ),
    GoRoute(
      path: '/client/home',
      builder: (context, state) {
        final trackingRideId = state.uri.queryParameters['trackingRide'];
        final lat = double.tryParse(state.uri.queryParameters['rideLat'] ?? '');
        final lng = double.tryParse(state.uri.queryParameters['rideLng'] ?? '');
        final rideRequest = state.uri.queryParameters['rideRequest'];
        final rideCategory = rideRequest == 'carro' || rideRequest == 'moto'
            ? rideRequest
            : null;
        final address =
            state.uri.queryParameters['rideAddress'] ??
            state.uri.queryParameters['rideName'];
        return ClientHomeScreen(
          initialTrackingRequest:
              _startupActiveRideRequest?.id == trackingRideId
              ? _startupActiveRideRequest
              : null,
          openTransportRequest: rideCategory != null,
          initialRideCategory: rideCategory,
          initialDestination: lat == null || lng == null
              ? null
              : PlaceLocation(lat: lat, lng: lng, formattedAddress: address),
        );
      },
    ),
    GoRoute(
      path: '/client/profile',
      builder: (context, state) => const ClientProfileScreen(),
    ),
    GoRoute(
      path: '/client/explore',
      builder: (context, state) => const ClientExploreScreen(),
    ),
    GoRoute(
      path: '/client/favorites',
      builder: (context, state) => const ClientFavoritesScreen(),
    ),
    GoRoute(
      path: '/client/favorite-driver',
      builder: (context, state) => const ClientFavoriteDriverScreen(),
    ),
    GoRoute(
      path: '/provider/network',
      builder: (context, state) => const DriverSocialScreen(),
    ),
    GoRoute(
      path: '/provider/network/chat/:id',
      builder: (context, state) {
        final extra = state.extra is Map
            ? Map<String, dynamic>.from(state.extra as Map)
            : const <String, dynamic>{};
        return ProviderTheme(
          child: DriverSocialChatRoutePage(
            conversationId: state.pathParameters['id']!,
            isGroup: false,
            title: extra['title']?.toString(),
            counterpartProviderId: extra['counterpartProviderId']?.toString(),
            counterpartAvatarUrl: extra['counterpartAvatarUrl']?.toString(),
            returnToNetworkOnBack: extra['returnToNetworkOnBack'] != false,
          ),
        );
      },
    ),
    GoRoute(
      path: '/provider/network/group-chat/:id',
      builder: (context, state) {
        final extra = state.extra is Map
            ? Map<String, dynamic>.from(state.extra as Map)
            : const <String, dynamic>{};
        return ProviderTheme(
          child: DriverSocialChatRoutePage(
            conversationId: state.pathParameters['id']!,
            isGroup: true,
            title: extra['title']?.toString(),
            returnToNetworkOnBack: extra['returnToNetworkOnBack'] != false,
          ),
        );
      },
    ),
    GoRoute(
      path: '/provider/network/create-group',
      builder: (context, state) =>
          const ProviderTheme(child: CreateGroupPage()),
    ),
    GoRoute(
      path: '/provider/social',
      builder: (context, state) => const DriverSocialScreen(),
    ),
    GoRoute(
      path: '/client/trusted-contacts',
      builder: (context, state) => const TrustedContactsScreen(),
    ),
    GoRoute(
      path: '/provider/trusted-contacts',
      builder: (context, state) =>
          const ProviderTheme(child: TrustedContactsScreen()),
    ),
    GoRoute(
      path: '/client/history',
      builder: (context, state) => const ClientHistoryScreen(),
    ),
    GoRoute(
      path: '/client/store-orders',
      builder: (context, state) => const StoreOrdersScreen(),
    ),
    GoRoute(
      path: '/client/dining-order-confirmation',
      builder: (context, state) {
        final extra = state.extra is Map
            ? Map<String, dynamic>.from(state.extra as Map)
            : const <String, dynamic>{};
        final receipt = extra['receipt'];
        final guestAccessToken = extra['guestAccessToken'];
        if (receipt is! StoreOrderReceipt ||
            guestAccessToken is! String ||
            guestAccessToken.isEmpty) {
          return const ClientHomeScreen();
        }
        return StoreOrderConfirmationPage(
          storeName: extra['storeName']?.toString() ?? 'Loja',
          receipt: receipt,
          storeSlug: extra['storeSlug']?.toString(),
          guestAccessToken: guestAccessToken,
          tokenProvider: () => context.read<AuthProvider>().token,
        );
      },
    ),
    GoRoute(
      path: '/client/dining-scan',
      builder: (context, state) => const ClientDiningQrScannerScreen(),
    ),
    GoRoute(
      path: '/client/store-staff',
      builder: (context, state) => const ClientStoreStaffAccessScreen(),
    ),
    GoRoute(
      path: '/client/waiter/:storeId',
      builder: (context, state) =>
          ClientWaiterTablesScreen(storeId: state.pathParameters['storeId']!),
    ),
    GoRoute(
      path: '/store-order-chat/:id/:channel',
      builder: (context, state) => StoreOrderChatRoutePage(
        orderId: state.pathParameters['id']!,
        channel: state.pathParameters['channel']!,
      ),
    ),
    GoRoute(
      path: '/client/verification',
      builder: (context, state) => const ClientVerificationScreen(),
    ),
    GoRoute(
      path: '/client/ride/:id',
      // Compatibilidade com links/notificações antigas: o acompanhamento
      // agora acontece dentro da Home do passageiro.
      redirect: (_, _) => '/client/home',
    ),
    GoRoute(
      path: '/client/card-payment/:id',
      builder: (context, state) =>
          MercadoPagoRidePaymentScreen(serviceId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/client/mercadopago-card',
      builder: (context, state) =>
          MercadoPagoCardManagementScreen(returnAfterSave: state.extra == true),
    ),
    GoRoute(
      path: '/client/ride-details/:id',
      builder: (context, state) =>
          RideStatusScreen(serviceId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/client/ride-radar/:id',
      builder: (context, state) =>
          RideRadarScreen(serviceId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/client/store-delivery-radar/:id',
      builder: (context, state) => RideRadarScreen(
        serviceId: state.pathParameters['id']!,
        isStoreDelivery: true,
      ),
    ),
    GoRoute(
      path: '/client/food',
      builder: (context, state) => const ClientFoodOrderingScreen(),
    ),
    GoRoute(
      path: '/client/pharmacies',
      builder: (context, state) => const PharmacyScreen(),
    ),
    GoRoute(path: '/loja', builder: (context, state) => const KutukuHomePage()),
    GoRoute(
      path: '/client/rating/:id',
      builder: (context, state) =>
          RideRatingScreen(serviceId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/client/notifications',
      builder: (context, state) => const NotificationsScreen(),
    ),
    GoRoute(
      path: '/client/ride-chat/:id',
      builder: (context, state) => RideChatPushScreen(
        serviceId: state.pathParameters['id']!,
        isClient: true,
      ),
    ),
    GoRoute(
      path: '/store-owner/home',
      builder: (context, state) => const ProviderStoreDashboardScreen(),
    ),
    GoRoute(
      path: '/store-owner/stores/:storeId/dining',
      builder: (context, state) {
        final store = state.extra is StoreData
            ? state.extra as StoreData
            : null;
        return ProviderTheme(
          child: ProviderStoreDiningScreen(
            storeId: state.pathParameters['storeId']!,
            storeName: store?.name ?? 'Gestão de mesas',
          ),
        );
      },
    ),
    GoRoute(
      path: '/delivery-driver/home',
      builder: (context, state) =>
          const ProviderTheme(child: DeliveryDriverHomeScreen()),
    ),
    GoRoute(
      path: '/delivery-driver/profile',
      builder: (context, state) =>
          const ProviderTheme(child: DeliveryDriverProfileScreen()),
    ),
    GoRoute(
      path: '/provider/home',
      builder: (context, state) {
        final extra = state.extra is Map
            ? Map<String, dynamic>.from(state.extra as Map)
            : null;
        final favoriteInfo = extra?['type'] == 'FAVORITE_RIDE_INFO'
            ? extra
            : null;
        return ProviderTheme(
          child: ProviderHomeScreen(initialFavoriteRideInfo: favoriteInfo),
        );
      },
    ),
    GoRoute(
      path: '/provider/notifications',
      builder: (context, state) =>
          const ProviderTheme(child: NotificationsScreen()),
    ),
    GoRoute(
      path: '/provider/ride-chat/:id',
      builder: (context, state) => ProviderTheme(
        child: RideChatPushScreen(serviceId: state.pathParameters['id']!),
      ),
    ),
    GoRoute(
      path: '/provider/rating/:id',
      builder: (context, state) {
        final passenger = state.extra is Map
            ? Map<String, dynamic>.from(state.extra as Map)
            : const <String, dynamic>{};
        final completedTrips = passenger['completedTrips'];
        final ratingCount = passenger['ratingCount'];
        final ratingAvg = passenger['ratingAvg'];
        return ProviderTheme(
          child: ProviderPassengerRatingScreen(
            serviceId: state.pathParameters['id']!,
            passengerName: passenger['name']?.toString() ?? 'Passageiro',
            passengerAvatarUrl: passenger['avatarUrl'] as String?,
            passengerTrips: completedTrips is num
                ? completedTrips.toInt()
                : int.tryParse('$completedTrips'),
            passengerRating: ratingAvg is num
                ? ratingAvg.toDouble()
                : double.tryParse('$ratingAvg'),
            passengerRatingCount: ratingCount is num
                ? ratingCount.toInt()
                : int.tryParse('$ratingCount'),
          ),
        );
      },
    ),
    GoRoute(
      path: '/provider/wallet',
      builder: (context, state) => const ProviderTheme(
        child: ProviderHomeScreen(key: ValueKey('wallet'), tab: 1),
      ),
    ),
    GoRoute(
      path: '/provider/activity',
      builder: (context, state) => const ProviderTheme(
        child: ProviderHomeScreen(key: ValueKey('activity'), tab: 2),
      ),
    ),
    GoRoute(
      path: '/provider/settings',
      builder: (context, state) => const ProviderTheme(
        child: ProviderHomeScreen(key: ValueKey('settings'), tab: 3),
      ),
    ),
    GoRoute(
      path: '/provider/storefront',
      builder: (context, state) {
        final query = state.uri.queryParameters;
        return ProviderStoreDashboardScreen(
          key: ValueKey(query['oauth_refresh'] ?? 'default'),
          preferredStoreId: query['store_id'],
          skipStartupRouteRestore: query.containsKey('mercadopago_result'),
        );
      },
    ),
    GoRoute(
      path: '/provider/stores/:storeId/dining',
      builder: (context, state) {
        final store = state.extra is StoreData
            ? state.extra as StoreData
            : null;
        return ProviderTheme(
          child: ProviderStoreDiningScreen(
            storeId: state.pathParameters['storeId']!,
            storeName: store?.name ?? 'Gestão de mesas',
          ),
        );
      },
    ),
    GoRoute(
      path: '/provider/verification',
      builder: (context, state) =>
          const ProviderTheme(child: ProviderVerificationScreen()),
    ),
    GoRoute(
      path: '/provider/vehicle-replacement',
      builder: (context, state) => const ProviderTheme(
        child: ProviderProfileScreen(vehicleReplacementOnly: true),
      ),
    ),
    GoRoute(
      path: '/provider/vehicle-replacement/documents',
      builder: (context, state) => const ProviderTheme(
        child: ProviderVerificationScreen(vehicleOnly: true),
      ),
    ),
    GoRoute(
      path: '/provider/connect-onboarding',
      redirect: (context, state) => '/provider/home',
    ),
    GoRoute(
      path: '/provider/profile',
      builder: (context, state) => ProviderTheme(
        child: ProviderProfileScreen(
          vehicleReplacementOnly:
              state.uri.queryParameters['editVehicle'] == 'true',
          openAvatarEditor: state.uri.queryParameters['editAvatar'] == 'true',
        ),
      ),
    ),
    GoRoute(
      path: '/provider/point',
      builder: (context, state) =>
          const ProviderTheme(child: ProviderProfileScreen(pointOnly: true)),
    ),
    GoRoute(
      path: '/provider/point-charge',
      builder: (context, state) => ProviderTheme(
        child: ProviderPointChargeScreen(
          chargeId: state.uri.queryParameters['chargeId'],
        ),
      ),
    ),
    GoRoute(
      path: '/loja/:slug',
      builder: (context, state) {
        final extra = state.extra;
        return PublicPlaceRoute(
          slug: state.pathParameters['slug']!,
          initialStore: extra is StoreData ? extra : null,
          fallbackToClientHome: state.uri.queryParameters['cartFocus'] == '1',
        );
      },
    ),
    GoRoute(
      path: '/:slug',
      builder: (context, state) {
        final extra = state.extra;
        return PublicPlaceRoute(
          slug: state.pathParameters['slug']!,
          initialStore: extra is StoreData ? extra : null,
          fallbackToClientHome: state.uri.queryParameters['cartFocus'] == '1',
        );
      },
    ),
  ],
);

/// Loga toda navegação de rota para facilitar debug de fluxo.
class _RouteLogger extends NavigatorObserver {
  @override
  void didPush(Route route, Route? previousRoute) {
    AppLogger.debug(
      'Router',
      'Navegação: push → ${route.settings.name ?? route.runtimeType}',
    );
  }

  @override
  void didPop(Route route, Route? previousRoute) {
    AppLogger.debug(
      'Router',
      'Navegação: pop ← ${route.settings.name ?? route.runtimeType}',
    );
  }

  @override
  void didReplace({Route? newRoute, Route? oldRoute}) {
    AppLogger.debug(
      'Router',
      'Navegação: replace → ${newRoute?.settings.name}',
    );
  }
}

/// Raiz do app real: providers + [MyApp]. Só entra no lugar do splash quando
/// o bootstrap terminou.
class _AppRoot extends StatelessWidget {
  const _AppRoot();

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: globalAuthProvider),
        Provider<GpsTrackingService>.value(value: GpsTrackingService.shared),
        ChangeNotifierProvider(
          create: (context) {
            final auth = context.read<AuthProvider>();
            return LocationProvider(
              gpsService: context.read<GpsTrackingService>(),
              tokenProvider: () => auth.token,
            );
          },
        ),
        ChangeNotifierProxyProvider<AuthProvider, StoreCart>(
          create: (_) => globalStoreCart,
          update: (context, auth, cart) {
            final current = cart ?? globalStoreCart;
            unawaited(
              current.synchronizeSession(
                auth.user?.id,
                canSync: auth.user?.role == 'CLIENT',
              ),
            );
            return current;
          },
        ),
        ChangeNotifierProxyProvider<AuthProvider, ServiceProvider>(
          create: (context) {
            final auth = context.read<AuthProvider>();
            return ServiceProvider(
              () => auth.token,
              userIdProvider: () => auth.user?.id,
            );
          },
          update: (context, auth, service) {
            final current =
                service ??
                ServiceProvider(
                  () => auth.token,
                  userIdProvider: () => auth.user?.id,
                );
            current.synchronizeSession(auth.user?.id);
            return current;
          },
        ),
      ],
      child: const _PushInitializer(child: MyApp()),
    );
  }
}

/// Inicializa o push (FCM) depois do primeiro frame do app real: o PushService
/// usa o navigatorKey do router para snackbar/navegação por tap, então precisa
/// do app já montado.
class _PushInitializer extends StatefulWidget {
  const _PushInitializer({required this.child});

  final Widget child;

  @override
  State<_PushInitializer> createState() => _PushInitializerState();
}

class _PushInitializerState extends State<_PushInitializer> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initPush());
  }

  Future<void> _initPush() async {
    if (_firebaseOk && !kIsWeb) {
      try {
        await PushService.init(
          router: _router,
          syncToken: (fcmToken) =>
              globalAuthProvider.syncTokenToBackend(fcmToken),
        );
      } catch (e) {
        AppLogger.warn('Main', 'Push não inicializado: $e');
      }
    } else if (kIsWeb) {
      AppLogger.info('Main', 'Push Web desativado; corridas usam WebSocket');
    } else {
      AppLogger.warn('Main', 'Push desativado (Firebase indisponível)');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  late final AppAppearanceService _appearanceService;
  late final Timer _appearanceRefreshTimer;
  final LastVisitedRouteService _lastVisitedRouteService =
      LastVisitedRouteService.instance;
  AppAppearanceConfig _appearance = AppAppearanceConfig.defaults('CLIENT');
  String? _requestedAppearanceAudience;
  String? _routeSessionKey;
  String? _lastRecordedRoute;
  StoreCart? _observedCart;
  bool? _cartWasOpen;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _router.routerDelegate.addListener(_persistCurrentRoute);
    globalAuthProvider.addListener(_prepareLastVisitedRoute);
    _appearanceService = AppAppearanceService();
    _appearanceRefreshTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) =>
          unawaited(_loadAppearance(_requestedAppearanceAudience ?? 'CLIENT')),
    );
    _prepareLastVisitedRoute();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_preserveDirectStartupRoute());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cart = context.read<StoreCart>();
    if (identical(_observedCart, cart)) return;
    _observedCart?.removeListener(_handleCartChanged);
    _observedCart = cart;
    _cartWasOpen = !cart.isEmpty;
    cart.addListener(_handleCartChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.routerDelegate.removeListener(_persistCurrentRoute);
    globalAuthProvider.removeListener(_prepareLastVisitedRoute);
    _observedCart?.removeListener(_handleCartChanged);
    _appearanceRefreshTimer.cancel();
    _appearanceService.close();
    super.dispose();
  }

  void _handleCartChanged() {
    final cart = _observedCart;
    if (cart == null) return;
    final wasOpen = _cartWasOpen ?? !cart.isEmpty;
    final isOpen = !cart.isEmpty;
    _cartWasOpen = isOpen;
    if (wasOpen && !isOpen) {
      unawaited(_saveClientHomeAfterCartCleared());
    }
  }

  Future<void> _saveClientHomeAfterCartCleared() async {
    final user = globalAuthProvider.user;
    try {
      if (user?.role == 'CLIENT') {
        await _lastVisitedRouteService.saveRoute(
          '/client/home',
          userId: user!.id,
          role: user.role,
          token: globalAuthProvider.token,
        );
      } else if (user == null) {
        await _lastVisitedRouteService.saveGuestRoute('/client/home');
      }
    } catch (error, stack) {
      AppLogger.error(
        'LastVisitedRoute',
        'Não foi possível liberar a Home após esvaziar a sacola.',
        error: error,
        stack: stack,
      );
    }
  }

  void _prepareLastVisitedRoute() {
    final user = globalAuthProvider.user;
    if (user == null) {
      _routeSessionKey = null;
      _lastRecordedRoute = null;
      return;
    }
    final sessionKey = '${user.id}:${user.role}';
    if (_routeSessionKey == sessionKey) return;
    _routeSessionKey = sessionKey;
    _lastRecordedRoute = null;
    unawaited(
      _lastVisitedRouteService
          .prepareForUser(
            userId: user.id,
            role: user.role,
            token: globalAuthProvider.token,
          )
          .catchError((Object error, StackTrace stack) {
            AppLogger.error(
              'LastVisitedRoute',
              'Não foi possível preparar a restauração da navegação.',
              error: error,
              stack: stack,
            );
          }),
    );
  }

  void _persistCurrentRoute() {
    final user = globalAuthProvider.user;
    final route = _router.routerDelegate.currentConfiguration.uri.path;
    if (user == null) {
      unawaited(_lastVisitedRouteService.saveGuestRoute(route));
      return;
    }
    if (!_lastVisitedRouteService.canRecordRoute) return;
    final safeRoute = LastVisitedRouteService.safeRouteForRole(
      route,
      user.role,
    );
    if (safeRoute == null || safeRoute == _lastRecordedRoute) return;
    _lastRecordedRoute = safeRoute;
    unawaited(
      _lastVisitedRouteService
          .saveRoute(
            safeRoute,
            userId: user.id,
            role: user.role,
            token: globalAuthProvider.token,
          )
          .catchError((Object error, StackTrace stack) {
            AppLogger.error(
              'LastVisitedRoute',
              'Não foi possível salvar a página atual.',
              error: error,
              stack: stack,
            );
          }),
    );
  }

  Future<void> _preserveDirectStartupRoute() async {
    final user = globalAuthProvider.user;
    final path = _router.routerDelegate.currentConfiguration.uri.path;
    if (user == null) {
      await _lastVisitedRouteService.saveGuestRoute(path);
      return;
    }
    final roleHome = switch (user.role) {
      'CLIENT' => '/client/home',
      'PROVIDER' => '/provider/home',
      'DELIVERY_DRIVER' => '/delivery-driver/home',
      'STORE_OWNER' => '/store-owner/home',
      _ => null,
    };
    if (path == roleHome) return;
    await _lastVisitedRouteService.preserveStartupRoute(path);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_restorePendingRoute());
    unawaited(_loadAppearance(_requestedAppearanceAudience ?? 'CLIENT'));
  }

  Future<void> _loadAppearance(String audience) async {
    try {
      final appearance = await _appearanceService.load(audience);
      if (!mounted || audience != _requestedAppearanceAudience) return;
      setState(() => _appearance = appearance);
      if (!kIsWeb) {
        SystemChrome.setSystemUIOverlayStyle(
          AppAppearance.systemUiOverlayStyleFor(appearance),
        );
      }
    } catch (error, stack) {
      AppLogger.warn(
        'Appearance',
        'Não foi possível atualizar a aparência publicada: $error',
        error: error,
        stack: stack,
      );
    }
  }

  Future<void> _restorePendingRoute() async {
    final route = await RouteRecoveryStorage.read();
    if (!mounted || route == null || route.isEmpty) return;

    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated) {
      await RouteRecoveryStorage.clear();
      return;
    }

    if (auth.isStoreOwner && !route.startsWith('/store-owner')) {
      await RouteRecoveryStorage.clear();
      return;
    }
    if (auth.isDeliveryDriver && !route.startsWith('/delivery-driver')) {
      await RouteRecoveryStorage.clear();
      return;
    }
    if (auth.isProvider && !route.startsWith('/provider')) {
      await RouteRecoveryStorage.clear();
      return;
    }

    if (!auth.isProvider &&
        !auth.isStoreOwner &&
        !auth.isDeliveryDriver &&
        !route.startsWith('/client')) {
      await RouteRecoveryStorage.clear();
      return;
    }

    final currentLocation = _router.state.uri.toString();
    if (currentLocation == route) {
      await RouteRecoveryStorage.clear();
      return;
    }

    _router.go(route);
    await RouteRecoveryStorage.clear();
  }

  @override
  Widget build(BuildContext context) {
    final audience = context.select<AuthProvider, String>(
      (auth) => auth.isProvider ? 'PROVIDER' : 'CLIENT',
    );
    if (_requestedAppearanceAudience != audience) {
      _requestedAppearanceAudience = audience;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_loadAppearance(audience));
      });
    }
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'Killpy',
      theme: AppAppearance.buildTheme(
        appearance: _appearance.audience == audience
            ? _appearance
            : AppAppearanceConfig.defaults(audience),
      ),
      routerConfig: _router,
    );
  }
}
