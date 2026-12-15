import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/screens/shared/login_screen.dart';
import 'package:flowai/screens/shared/register_screen.dart';
import 'package:flowai/services/auth_token_store.dart';
import 'package:flowai/widgets/app_splash_screen.dart';

class _MemoryAuthTokenStore implements AuthTokenStore {
  String? _value;

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String token) async {
    _value = token;
  }

  @override
  Future<void> delete() async {
    _value = null;
  }
}

AuthProvider _createAuthProvider({http.Client? client}) =>
    AuthProvider(client: client, tokenStore: _MemoryAuthTokenStore());

void main() {
  testWidgets('SplashGate supplies directionality before bootstrap completes', (
    WidgetTester tester,
  ) async {
    final bootstrap = Completer<void>();
    await tester.pumpWidget(
      SplashGate(
        bootstrap: () => bootstrap.future,
        app: const MaterialApp(home: Text('App pronta')),
      ),
    );

    expect(find.byType(AppSplashScreen), findsOneWidget);
    expect(tester.takeException(), isNull);

    bootstrap.complete();
    await tester.pump();
    expect(find.text('App pronta'), findsOneWidget);
  });

  testWidgets('Splash animates a car and motorcycle along its loading track', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: AppSplashScreen()));

    final car = find.byIcon(Icons.directions_car_filled_rounded);
    final motorcycle = find.byIcon(Icons.two_wheeler_rounded);
    expect(car, findsOneWidget);
    expect(motorcycle, findsOneWidget);
    final carStart = tester.getTopLeft(car).dx;
    final motorcycleStart = tester.getTopLeft(motorcycle).dx;

    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.getTopLeft(car).dx, greaterThan(carStart));
    expect(tester.getTopLeft(motorcycle).dx, greaterThan(motorcycleStart));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Login screen renders', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final auth = _createAuthProvider();
    await auth.init();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: auth,
        child: MaterialApp(
          home: LoginScreen(
            layoutClient: MockClient((_) async => http.Response('', 503)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Entrar'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });

  testWidgets('Registration roles scroll on a short phone screen', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(393, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final auth = _createAuthProvider();
    await auth.init();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: auth,
        child: const MaterialApp(home: RegisterScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Entregador'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Entregador'));
    await tester.pumpAndSettle();
    expect(find.text('Cadastro de entregador'), findsOneWidget);
    expect(tester.takeException(), isNull);
    auth.dispose();
  });

  testWidgets('registration formats phone and email input', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final auth = _createAuthProvider();
    await auth.init();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: auth,
        child: const MaterialApp(home: RegisterScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cliente'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(1), '11987654321000');
    await tester.enterText(fields.at(2), ' Alice @Example.COM ');

    expect(
      tester.widget<TextField>(fields.at(1)).controller!.text,
      '(11) 98765-4321',
    );
    expect(
      tester.widget<TextField>(fields.at(2)).controller!.text,
      'Alice@Example.COM',
    );
    auth.dispose();
  });

  testWidgets('Registration roles scroll on a short phone screen', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(393, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final auth = _createAuthProvider();
    await auth.init();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: auth,
        child: const MaterialApp(home: RegisterScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Entregador'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Entregador'));
    await tester.pumpAndSettle();
    expect(find.text('Cadastro de entregador'), findsOneWidget);
    expect(tester.takeException(), isNull);
    auth.dispose();
  });

  testWidgets('Login screen não usa IntrinsicHeight (layout em 2 passes)', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final auth = _createAuthProvider();
    await auth.init();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: auth,
        child: MaterialApp(
          home: LoginScreen(
            layoutClient: MockClient((_) async => http.Response('', 503)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // IntrinsicHeight force um segundo passe de layout a cada rebuild e a cada
    // ajuste do teclado (viewport flapping). O ConstrainedBox substitui ele.
    expect(find.byType(IntrinsicHeight), findsNothing);
    // A imagem de fundo fica isolada: rebuild dos campos nao repintam tudo.
    expect(find.byType(RepaintBoundary), findsWidgets);
  });

  test('AuthProvider guarda o token FCM quando não há sessão', () async {
    SharedPreferences.setMockInitialValues({});
    final auth = _createAuthProvider();
    await auth.init();

    // Sem token salvo, o envio é ignorado (a API exigiria autenticação) em vez
    // de gerar "Sessao expirada" a cada boot.
    await auth.syncTokenToBackend('fcm-token-de-teste');
    expect(auth.user, isNull);
    expect(auth.error, isNull);
  });

  test('AuthProvider mostra erro de login sem acessar a API real', () async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((request) async {
      expect(request.url.path, '/api/v1/auth/login');
      return http.Response(
        jsonEncode({'error': 'Credenciais invalidas'}),
        401,
        headers: {'content-type': 'application/json'},
      );
    });
    final auth = _createAuthProvider(client: client);
    await auth.init();

    await auth.login(identifier: 'sem-arroba', password: 'x');
    expect(auth.error, 'Credenciais invalidas');
    expect(auth.error, isNot(contains('Exception:')));
    auth.dispose();
  });
}
