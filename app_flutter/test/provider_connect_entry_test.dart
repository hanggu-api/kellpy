import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/screens/provider/provider_profile.dart';
import 'package:flowai/services/provider_api.dart';

void main() {
  testWidgets('opens Stripe receiving setup from the provider profile', (
    tester,
  ) async {
    final apiClient = MockClient((request) async {
      if (request.url.path.endsWith('/providers/me')) {
        return http.Response(jsonEncode({}), 200);
      }
      if (request.url.path.endsWith('/providers/earnings')) {
        return http.Response(jsonEncode({}), 200);
      }
      return http.Response('Not found', 404);
    });
    final layoutClient = MockClient((_) async {
      return http.Response(
        jsonEncode({
          'key': 'provider_profile',
          'title': 'Perfil do motorista',
          'version': 0,
          'source': 'none',
          'blocks': [],
        }),
        200,
      );
    });
    final router = GoRouter(
      initialLocation: '/provider/settings',
      routes: [
        GoRoute(
          path: '/provider/settings',
          builder: (_, _) => ProviderProfileScreen(
            api: ProviderApi(token: () => null, client: apiClient),
            layoutClient: layoutClient,
          ),
        ),
        GoRoute(
          path: '/provider/connect-onboarding',
          builder: (_, _) => const Scaffold(
            body: Center(child: Text('Stripe receiving setup')),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Configurar recebimentos Stripe'), findsOneWidget);
    await tester.tap(find.text('Configurar recebimentos Stripe'));
    await tester.pumpAndSettle();

    expect(find.text('Stripe receiving setup'), findsOneWidget);
  });
}
