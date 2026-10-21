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
import 'providers/auth_provider.dart';
import 'providers/service_provider.dart';
import 'services/push_service.dart';
import 'services/route_recovery.dart';
import 'services/store_cart.dart';
import 'services/maps_service.dart';
import 'constants/api_config.dart';
import 'screens/shared/login_screen.dart';
import 'screens/shared/register_screen.dart';
import 'screens/shared/public_home_screen.dart';
import 'screens/client/client_home.dart';
import 'screens/client/client_profile.dart';
import 'screens/client/ride_status.dart';
import 'screens/client/ride_rating.dart';
import 'screens/client/mercado_pago_card_screens.dart';
import 'screens/client/notifications_screen.dart';
import 'screens/provider/provider_home.dart';
import 'screens/provider/provider_profile.dart';
import 'screens/provider/provider_point_charge.dart';
import 'screens/client/food_screen.dart';
import 'screens/client/pharmacy_screen.dart';
import 'screens/verification/client_verification_screen.dart';
import 'screens/verification/provider_verification_screen.dart';
import 'utils/app_logger.dart';
import 'utils/auth_route_policy.dart';
import 'theme/brand_theme.dart';
import 'widgets/app_splash_screen.dart';
import 'widgets/public_place_route.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) usePathUrlStrategy();

  // Mostra a marca (mesma do splash nativo) já no primeiro frame e só depois
  // roda a inicialização pesada (dotenv/Firebase/auth) — o runApp do app real
  // acontece no fim de `_bootstrap`.
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.white,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  runApp(SplashGate(bootstrap: _bootstrap, app: const _AppRoot()));
}

/// Inicialização do app. Roda DEPOIS do primeiro frame (dentro do SplashGate),
/// então tudo aqui acontece sobre o splash já visível.
Future<void> _bootstrap() async {
  debugPrint('WEB_TRACE main entered');

  await dotenv.load(fileName: '.env');
  debugPrint('WEB_TRACE dotenv loaded');

  // ── Firebase (FCM para notificações de despacho/status do backend) ──
  // google-services.json e firebase_options.dart já estão configurados.
  // iOS: falta GoogleService-Info.plist + capability Push Notifications +
  // APNs key no Firebase Console — sem isso, push no iPhone NAO chega
  // (Android funciona). Ver docs/PUSH_SETUP.md.
  // Em plataformas sem config (ex.: web sem projeto Firebase), falha suave.
  _firebaseOk = false;
  if (!kIsWeb) {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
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
  globalAuthProvider = AuthProvider();
  debugPrint('WEB_TRACE auth init started');
  await globalAuthProvider.init();
  debugPrint('WEB_TRACE auth init finished');

  AppLogger.info(
    'Main',
    'VeloDireto iniciando | baseUrl: ${ApiConfig.baseUrl}',
  );

  debugPrint('WEB_TRACE bootstrap finished');
}

/// Se o Firebase subiu (para o push ser inicializado depois do 1º frame).
bool _firebaseOk = false;

/// Provider de autenticação global, inicializado no main antes do runApp
/// (compartilhado entre o MultiProvider e o refreshListenable do GoRouter).
late final AuthProvider globalAuthProvider;

final _router = GoRouter(
  initialLocation: kIsWeb ? '/' : '/login',
  // Reavalia os redirects sempre que o estado de autenticação mudar.
  refreshListenable: globalAuthProvider,
  observers: [_RouteLogger()],
  redirect: (context, state) async {
    final auth = context.read<AuthProvider>();
    final loc = state.uri.path;
    if (kIsWeb && loc == '/' && state.uri.fragment.startsWith('/')) {
      return state.uri.fragment;
    }
    final segments = state.uri.pathSegments;
    final isPublicPlacePath =
        segments.length == 1 &&
        segments.single.isNotEmpty &&
        !const {
          'login',
          'register',
          'client',
          'provider',
        }.contains(segments.single);
    if (loc == '/' || isPublicPlacePath) return null;
    if (shouldKeepRegistrationOpen(
      location: loc,
      loading: auth.loading,
      hasError: auth.error != null,
    )) {
      return null;
    }
    final loggingIn = loc == '/login' || loc == '/register';

    final pendingRoute = await RouteRecoveryStorage.read();
    if (pendingRoute != null &&
        pendingRoute.isNotEmpty &&
        auth.user != null &&
        pendingRoute.startsWith(auth.isProvider ? '/provider' : '/client')) {
      if (state.uri.toString() != pendingRoute) {
        return pendingRoute;
      }
    }

    if (auth.user == null) return loggingIn ? null : '/login';
    if (auth.isProvider) {
      return loc.startsWith('/provider') ? null : '/provider/home';
    }
    return loc.startsWith('/client') ? null : '/client/home';
  },
  routes: [
    GoRoute(path: '/', builder: (context, state) => const PublicHomeScreen()),
    GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
    GoRoute(
      path: '/register',
      builder: (context, state) => const RegisterScreen(),
    ),
    GoRoute(
      path: '/client/home',
      builder: (context, state) {
        final lat = double.tryParse(state.uri.queryParameters['rideLat'] ?? '');
        final lng = double.tryParse(state.uri.queryParameters['rideLng'] ?? '');
        final address =
            state.uri.queryParameters['rideAddress'] ??
            state.uri.queryParameters['rideName'];
        return ClientHomeScreen(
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
      path: '/client/history',
      builder: (context, state) => const ClientHistoryScreen(),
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
      builder: (context, state) => const MercadoPagoCardManagementScreen(),
    ),
    GoRoute(
      path: '/client/ride-details/:id',
      builder: (context, state) =>
          RideStatusScreen(serviceId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/client/food',
      builder: (context, state) => const FoodScreen(),
    ),
    GoRoute(
      path: '/client/pharmacies',
      builder: (context, state) => const PharmacyScreen(),
    ),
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
      path: '/provider/home',
      builder: (context, state) => const ProviderHomeScreen(),
    ),
    GoRoute(
      path: '/provider/wallet',
      builder: (context, state) =>
          const ProviderHomeScreen(key: ValueKey('wallet'), tab: 1),
    ),
    GoRoute(
      path: '/provider/activity',
      builder: (context, state) =>
          const ProviderHomeScreen(key: ValueKey('activity'), tab: 2),
    ),
    GoRoute(
      path: '/provider/settings',
      builder: (context, state) =>
          const ProviderHomeScreen(key: ValueKey('settings'), tab: 3),
    ),
    GoRoute(
      path: '/provider/verification',
      builder: (context, state) => const ProviderVerificationScreen(),
    ),
    GoRoute(
      path: '/provider/connect-onboarding',
      redirect: (context, state) => '/provider/home',
    ),
    GoRoute(
      path: '/provider/profile',
      builder: (context, state) => const ProviderProfileScreen(),
    ),
    GoRoute(
      path: '/provider/point',
      builder: (context, state) => const ProviderProfileScreen(pointOnly: true),
    ),
    GoRoute(
      path: '/provider/point-charge',
      builder: (context, state) => ProviderPointChargeScreen(
        chargeId: state.uri.queryParameters['chargeId'],
      ),
    ),
    GoRoute(
      path: '/:slug',
      builder: (context, state) =>
          PublicPlaceRoute(slug: state.pathParameters['slug']!),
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
        ChangeNotifierProxyProvider<AuthProvider, StoreCart>(
          create: (_) => StoreCart(),
          update: (_, auth, cart) {
            final current = cart ?? StoreCart();
            current.synchronizeSession(auth.user?.id);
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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_restorePendingRoute());
  }

  Future<void> _restorePendingRoute() async {
    final route = await RouteRecoveryStorage.read();
    if (!mounted || route == null || route.isEmpty) return;

    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated) {
      await RouteRecoveryStorage.clear();
      return;
    }

    if (auth.isProvider && !route.startsWith('/provider')) {
      await RouteRecoveryStorage.clear();
      return;
    }

    if (!auth.isProvider && !route.startsWith('/client')) {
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
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'VeloDireto',
      theme: buildBrandTheme(),
      routerConfig: _router,
    );
  }
}
