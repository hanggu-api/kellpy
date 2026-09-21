import 'dart:ui';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'firebase_options.dart';
import 'providers/auth_provider.dart';
import 'providers/service_provider.dart';
import 'services/push_service.dart';
import 'constants/api_config.dart';
import 'screens/shared/login_screen.dart';
import 'screens/shared/register_screen.dart';
import 'screens/client/client_home.dart';
import 'screens/client/client_profile.dart';
import 'screens/client/ride_status.dart';
import 'screens/client/ride_rating.dart';
import 'screens/provider/provider_home.dart';
import 'screens/provider/provider_profile.dart';
import 'screens/client/food_screen.dart';
import 'screens/client/pharmacy_screen.dart';
import 'screens/verification/client_verification_screen.dart';
import 'screens/verification/provider_verification_screen.dart';
import 'utils/app_logger.dart';
import 'theme/brand_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // ── Firebase (FCM para notificações de despacho/status do backend) ──
  // google-services.json e firebase_options.dart já estão configurados.
  // iOS: falta GoogleService-Info.plist + capability Push Notifications +
  // APNs key no Firebase Console — sem isso, push no iPhone NAO chega
  // (Android funciona). Ver docs/PUSH_SETUP.md.
  // Em plataformas sem config (ex.: web sem projeto Firebase), falha suave.
  bool firebaseOk = false;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    firebaseOk = true;
    AppLogger.info('Main', 'Firebase inicializado');
  } catch (e) {
    AppLogger.warn('Main', 'Firebase não inicializado (plataforma sem config?): $e');
  }

  // ── Captura global de erros do framework Flutter (build/layout/paint) ──
  FlutterError.onError = (details) {
    AppLogger.error(
      'FlutterError',
      'Exceção no framework: ${details.exceptionAsString()}',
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
  await globalAuthProvider.init();

  AppLogger.info(
    'Main',
    'VeloDireto iniciando | baseUrl: ${ApiConfig.baseUrl}',
  );

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: globalAuthProvider),
        ChangeNotifierProvider<ServiceProvider>(
          create: (context) {
            final auth = context.read<AuthProvider>();
            return ServiceProvider(() => auth.token);
          },
        ),
      ],
      child: const MyApp(),
    ),
  );

  // ── Push (FCM): listeners de foreground/background/tap + envio do token.
  // DEPOIS do runApp: o PushService usa o navigatorKey do router para
  // snackbar/navegação por tap — antes do runApp não há contexto montado.
  // Antes: ninguém chamava nada — token era obtido no AuthProvider mas
  // nenhuma mensagem era escutada. PushService.init registra tudo de uma vez.
  // Só inicializa se o Firebase subiu (evita crash no iOS sem plist / web).
  if (firebaseOk) {
    try {
      await PushService.init(
        router: _router,
        syncToken: (fcmToken) => globalAuthProvider.syncTokenToBackend(fcmToken),
      );
    } catch (e) {
      AppLogger.warn('Main', 'Push não inicializado: $e');
    }
  } else {
    AppLogger.warn('Main', 'Push desativado (Firebase indisponível)');
  }
}

/// Provider de autenticação global, inicializado no main antes do runApp
/// (compartilhado entre o MultiProvider e o refreshListenable do GoRouter).
late final AuthProvider globalAuthProvider;

final _router = GoRouter(
  initialLocation: '/login',
  // Reavalia os redirects sempre que o estado de autenticação mudar.
  refreshListenable: globalAuthProvider,
  observers: [_RouteLogger()],
  redirect: (context, state) {
    final auth = context.read<AuthProvider>();
    final loc = state.uri.toString();
    final loggingIn = loc == '/login' || loc == '/register';
    if (auth.user == null) return loggingIn ? null : '/login';
    if (auth.isProvider) {
      return loc.startsWith('/provider') ? null : '/provider/home';
    }
    return loc.startsWith('/client') ? null : '/client/home';
  },
  routes: [
    GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
    GoRoute(
      path: '/register',
      builder: (context, state) => const RegisterScreen(),
    ),
    GoRoute(
      path: '/client/home',
      builder: (context, state) => const ClientHomeScreen(),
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
      path: '/provider/home',
      builder: (context, state) => const ProviderHomeScreen(),
    ),
    GoRoute(path: '/provider/wallet', builder: (context, state) => const ProviderHomeScreen(key: ValueKey('wallet'), tab: 1)),
    GoRoute(path: '/provider/activity', builder: (context, state) => const ProviderHomeScreen(key: ValueKey('activity'), tab: 2)),
    GoRoute(path: '/provider/settings', builder: (context, state) => const ProviderHomeScreen(key: ValueKey('settings'), tab: 3)),
    GoRoute(
      path: '/provider/verification',
      builder: (context, state) => const ProviderVerificationScreen(),
    ),
    GoRoute(
      path: '/provider/profile',
      builder: (context, state) => const ProviderProfileScreen(),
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

class MyApp extends StatelessWidget {
  const MyApp({super.key});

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
