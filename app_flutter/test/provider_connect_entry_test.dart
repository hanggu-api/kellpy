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
  for (final gateway in ['PAGBANK', 'MERCADOPAGO']) {
    final providerName = gateway == 'PAGBANK' ? 'PagBank' : 'Mercado Pago';
    final route = gateway == 'PAGBANK'
        ? '/provider/pagbank-connect'
        : '/provider/connect-onboarding';
    final destination = gateway == 'PAGBANK'
        ? 'Tela de recebimentos PagBank'
        : 'Tela de recebimentos Mercado Pago';

    testWidgets('opens $providerName receiving setup from the profile', (
      tester,
    ) async {
      final apiClient = MockClient((request) async {
        if (request.url.path.endsWith('/providers/me')) {
          return http.Response(jsonEncode({}), 200);
        }
        if (request.url.path.endsWith('/providers/earnings')) {
          return http.Response(jsonEncode({}), 200);
        }
        if (request.url.path.endsWith('/payments/pagbank/checkout-config')) {
          return http.Response(jsonEncode({'gateway': gateway}), 200);
        }
        return http.Response('Not found', 404);
      });
      final layoutClient = MockClient((request) async {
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
              body: Center(child: Text('Tela de recebimentos Mercado Pago')),
            ),
          ),
          GoRoute(
            path: '/provider/pagbank-connect',
            builder: (_, _) => const Scaffold(
              body: Center(child: Text('Tela de recebimentos PagBank')),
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

      expect(
        find.text('Configurar recebimentos $providerName'),
        findsOneWidget,
      );
      await tester.tap(find.text('Configurar recebimentos $providerName'));
      await tester.pumpAndSettle();

      expect(find.text(destination), findsOneWidget);
    });
  }
}
