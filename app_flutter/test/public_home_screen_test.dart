import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:flowai/screens/shared/public_home_screen.dart';

void main() {
  testWidgets('presents the platform and routes visitors to registration', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const PublicHomeScreen(),
        ),
        GoRoute(
          path: '/register',
          builder: (context, state) =>
              const Scaffold(body: Text('registration destination')),
        ),
        GoRoute(
          path: '/login',
          builder: (context, state) =>
              const Scaffold(body: Text('login destination')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('Sua cidade em movimento.'), findsOneWidget);
    expect(find.text('Para passageiros'), findsOneWidget);
    expect(find.text('Para motoristas'), findsOneWidget);
    expect(find.text('carrobomebarato@gmail.com'), findsOneWidget);
    expect(find.text('+55 (99) 99645-3068'), findsOneWidget);

    final createAccountButton = find.widgetWithText(
      FilledButton,
      'Criar conta',
    );
    await tester.ensureVisible(createAccountButton);
    await tester.tap(createAccountButton);
    await tester.pumpAndSettle();
    expect(find.text('registration destination'), findsOneWidget);

    router.go('/');
    await tester.pumpAndSettle();
    final loginButton = find.widgetWithText(TextButton, 'Entrar');
    await tester.ensureVisible(loginButton);
    await tester.tap(loginButton);
    await tester.pumpAndSettle();
    expect(find.text('login destination'), findsOneWidget);
  });
}
