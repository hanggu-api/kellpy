import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/screens/client/client_profile.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('opens trip history from passenger profile', (tester) async {
    final router = GoRouter(
      initialLocation: '/client/profile',
      routes: [
        GoRoute(
          path: '/client/profile',
          builder: (context, state) => ClientProfileScreen(
            layoutClient: MockClient((_) async => http.Response('', 503)),
          ),
        ),
        GoRoute(
          path: '/client/history',
          builder: (context, state) =>
              const Scaffold(body: Text('Histórico de viagens')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView).first, const Offset(0, -250));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Histórico de viagens'));
    await tester.tap(find.text('Histórico de viagens'));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, '/client/history');
    expect(find.text('Histórico de viagens'), findsOneWidget);
  });

  testWidgets('does not expose favorite drivers from passenger profile', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/client/profile',
      routes: [
        GoRoute(
          path: '/client/profile',
          builder: (context, state) => ClientProfileScreen(
            layoutClient: MockClient((_) async => http.Response('', 503)),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -250));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, '/client/profile');
    expect(find.byTooltip('Motorista favorito'), findsNothing);
    expect(find.text('Motorista favorito'), findsNothing);
  });

  testWidgets('offers camera and gallery actions for the passenger avatar', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/client/profile',
      routes: [
        GoRoute(
          path: '/client/profile',
          builder: (context, state) => ClientProfileScreen(
            layoutClient: MockClient((_) async => http.Response('', 503)),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Alterar foto do perfil'));
    await tester.pumpAndSettle();

    expect(find.text('Foto do perfil'), findsOneWidget);
    expect(find.text('Tirar foto'), findsOneWidget);
    expect(find.text('Escolher da galeria'), findsOneWidget);
  });

  testWidgets('asks for confirmation before leaving the passenger profile', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/client/profile',
      routes: [
        GoRoute(
          path: '/client/profile',
          builder: (context, state) => ClientProfileScreen(
            layoutClient: MockClient((_) async => http.Response('', 503)),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Sair'));
    await tester.tap(find.text('Sair'));
    await tester.pumpAndSettle();

    expect(find.text('Deseja sair da sua conta?'), findsOneWidget);
    await tester.tap(find.text('Continuar na conta'));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, '/client/profile');
    expect(find.text('Deseja sair da sua conta?'), findsNothing);
  });
}
