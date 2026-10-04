import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/providers/service_provider.dart';
import 'package:flowai/screens/client/card_registration_screen.dart';

void main() {
  testWidgets('back button returns card registration to the wallet route', (
    tester,
  ) async {
    final cardClient = MockClient(
      (_) async => http.Response('{"error":"unavailable"}', 503),
    );
    final layoutClient = MockClient(
      (_) async => http.Response('{"error":"unavailable"}', 503),
    );
    final services = ServiceProvider(() => 'token', client: cardClient);
    final auth = AuthProvider();
    final router = GoRouter(
      initialLocation: '/client/wallet',
      routes: [
        GoRoute(
          path: '/client/wallet',
          builder: (context, state) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => context.push('/client/card-registration'),
                child: const Text('Abrir cadastro'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/client/card-registration',
          builder: (context, state) => CardRegistrationScreen(
            layoutClient: layoutClient,
            operationTimeout: const Duration(minutes: 1),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(services.dispose);
    addTearDown(cardClient.close);
    addTearDown(layoutClient.close);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServiceProvider>.value(value: services),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.tap(find.text('Abrir cadastro'));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, '/client/card-registration');
    await tester.tap(find.byTooltip('Voltar à carteira'));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, '/client/wallet');
  });

  testWidgets('loads saved-card checkout configuration on native platforms', (
    tester,
  ) async {
    final requestPaths = <String>[];
    final cardClient = MockClient((request) async {
      requestPaths.add(request.url.path);
      if (request.url.path.endsWith('/payments/public-config')) {
        return http.Response('{"publicKey":"test-public-key"}', 200);
      }
      if (request.url.path.endsWith('/payments/checkout/ride-1/config')) {
        return http.Response(
          '{"amount":8.4,"cards":[{"id":"card-1","brand":"Mastercard","last4":"3180","paymentMethodId":"master","paymentMethodType":"credit_card","securityCodeLength":3}]}',
          200,
        );
      }
      return http.Response('{"error":"Unexpected request"}', 500);
    });
    final services = ServiceProvider(() => 'token', client: cardClient);
    final auth = AuthProvider();
    addTearDown(services.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServiceProvider>.value(value: services),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: const MaterialApp(
          home: CardRegistrationScreen(
            serviceId: 'ride-1',
            operationTimeout: Duration(minutes: 1),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(requestPaths, contains('/api/v1/payments/checkout/ride-1/config'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('loads the saved card before ride preauthorization', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requestPaths = <String>[];
    final cardClient = MockClient((request) async {
      requestPaths.add(request.url.path);
      if (request.url.path.endsWith('/payments/public-config')) {
        return http.Response('{"publicKey":"test-public-key"}', 200);
      }
      if (request.url.path.endsWith('/payments/cards')) {
        return http.Response(
          '{"cards":[{"id":"card-1","brand":"Visa","last4":"4242","paymentMethodId":"visa","paymentMethodType":"credit_card","securityCodeLength":3}]}',
          200,
        );
      }
      return http.Response('{"error":"Unexpected request"}', 500);
    });
    final services = ServiceProvider(() => 'token', client: cardClient);
    final auth = AuthProvider();
    addTearDown(services.dispose);
    addTearDown(cardClient.close);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServiceProvider>.value(value: services),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: const MaterialApp(
          home: CardRegistrationScreen(
            forRidePreauthorization: true,
            operationTimeout: Duration(minutes: 1),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(requestPaths, contains('/api/v1/payments/cards'));
    expect(find.textContaining('Não há cartão de crédito salvo'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('offers the wallet when preauthorization has no saved card', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final cardClient = MockClient((request) async {
      if (request.url.path.endsWith('/payments/public-config')) {
        return http.Response('{"publicKey":"test-public-key"}', 200);
      }
      if (request.url.path.endsWith('/payments/cards')) {
        return http.Response('{"cards":[]}', 200);
      }
      return http.Response('{"error":"Unexpected request"}', 500);
    });
    final services = ServiceProvider(() => 'token', client: cardClient);
    final auth = AuthProvider();
    addTearDown(services.dispose);
    addTearDown(cardClient.close);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServiceProvider>.value(value: services),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: const MaterialApp(
          home: CardRegistrationScreen(
            forRidePreauthorization: true,
            operationTimeout: Duration(minutes: 1),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(
      find.textContaining('Não há cartão de crédito salvo na carteira'),
      findsOneWidget,
    );
    expect(find.text('Abrir carteira'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('does not restart secure card setup when app resumes', (
    tester,
  ) async {
    var publicConfigRequests = 0;
    final responseCompleter = Completer<http.Response>();
    final cardClient = MockClient((request) {
      if (request.url.path.endsWith('/payments/public-config')) {
        publicConfigRequests++;
      }
      return responseCompleter.future;
    });
    final services = ServiceProvider(() => 'token', client: cardClient);
    final auth = AuthProvider();
    addTearDown(services.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServiceProvider>.value(value: services),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: const MaterialApp(
          home: CardRegistrationScreen(operationTimeout: Duration(minutes: 1)),
        ),
      ),
    );
    await tester.pump();
    expect(publicConfigRequests, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(publicConfigRequests, 1);
    responseCompleter.complete(http.Response('{"error":"test"}', 503));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shows retry when secure card configuration exceeds timeout', (
    tester,
  ) async {
    final cardClient = MockClient((_) => Completer<http.Response>().future);
    final layoutClient = MockClient(
      (_) async => http.Response('unavailable', 503),
    );
    final services = ServiceProvider(() => 'token', client: cardClient);
    final auth = AuthProvider();
    addTearDown(services.dispose);
    addTearDown(layoutClient.close);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServiceProvider>.value(value: services),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: MaterialApp(
          home: CardRegistrationScreen(
            layoutClient: layoutClient,
            operationTimeout: const Duration(seconds: 1),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(
      find.text(
        'O carregamento dos campos seguros demorou demais. Tente novamente.',
      ),
      findsOneWidget,
    );
    expect(find.text('Tentar novamente'), findsOneWidget);
  });
}
