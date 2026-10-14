import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/screens/provider/mercado_pago_connect_screen.dart';
import 'package:flowai/services/provider_api.dart';

void main() {
  testWidgets('asks before replacing the connected Mercado Pago account', (
    tester,
  ) async {
    final requests = <String>[];
    final client = MockClient((request) async {
      requests.add('${request.method} ${request.url.path}');
      if (request.url.path.endsWith('/payments/mercadopago/status')) {
        return http.Response(
          jsonEncode({'connected': true, 'terminalConfigured': false}),
          200,
        );
      }
      if (request.url.path.endsWith('/payments/mercadopago/terminals')) {
        return http.Response(jsonEncode({'terminals': []}), 200);
      }
      return http.Response('Not found', 404);
    });
    final api = ProviderApi(token: () => 'test-token', client: client);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(home: MercadoPagoConnectScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Conta Mercado Pago conectada'), findsNWidgets(2));
    await tester.tap(find.text('Trocar conta Mercado Pago'));
    await tester.pumpAndSettle();

    expect(find.text('Trocar conta Mercado Pago?'), findsOneWidget);
    expect(
      find.textContaining('a conta atualmente conectada será substituída'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    expect(
      requests.any(
        (request) => request.endsWith('/payments/mercadopago/oauth/authorize'),
      ),
      isFalse,
    );
    api.dispose();
  });

  testWidgets(
    'shows green checks only after account and Point PDV are verified',
    (tester) async {
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/payments/mercadopago/status')) {
          return http.Response(
            jsonEncode({
              'connected': true,
              'terminalConfigured': true,
              'terminalId': 'terminal-1',
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/payments/mercadopago/terminals')) {
          return http.Response(
            jsonEncode({
              'terminals': [
                {'id': 'terminal-1', 'operatingMode': 'PDV'},
              ],
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });
      final api = ProviderApi(token: () => 'test-token', client: client);

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
          child: MaterialApp(home: MercadoPagoConnectScreen(api: api)),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Cobrança integrada configurada; modo quiosque pendente'),
        findsOneWidget,
      );
      expect(find.text('Point Smart 2 pronta para cobranças'), findsNothing);
      expect(find.byTooltip('Voltar ao perfil'), findsOneWidget);
      expect(find.text('Conta Mercado Pago conectada'), findsNWidgets(2));
      expect(find.text('Point Smart 2 vinculada à conta'), findsOneWidget);
      expect(find.text('Modo integrado (PDV) ativo'), findsOneWidget);
      expect(
        find.text('Modo quiosque: menus bloqueados ao motorista'),
        findsOneWidget,
      );
      expect(
        find.textContaining('O app consegue enviar uma cobrança à maquininha.'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'O pagamento só aparece como aprovado depois da confirmação',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'mas não bloqueia os menus nem o uso manual da Point',
        ),
        findsOneWidget,
      );
      api.dispose();
    },
  );

  testWidgets(
    'does not show the ready state if the saved Point is not in PDV',
    (tester) async {
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/payments/mercadopago/status')) {
          return http.Response(
            jsonEncode({
              'connected': true,
              'terminalConfigured': true,
              'terminalId': 'terminal-1',
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/payments/mercadopago/terminals')) {
          return http.Response(
            jsonEncode({
              'terminals': [
                {'id': 'terminal-1', 'operatingMode': 'UNDEFINED'},
              ],
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });
      final api = ProviderApi(token: () => 'test-token', client: client);

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
          child: MaterialApp(home: MercadoPagoConnectScreen(api: api)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Integração de cobrança pendente'), findsOneWidget);
      expect(
        find.text('Cobrança integrada configurada; modo quiosque pendente'),
        findsNothing,
      );
      api.dispose();
    },
  );

  testWidgets(
    'keeps the Mercado Pago account connected when terminal loading fails',
    (tester) async {
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/payments/mercadopago/status')) {
          return http.Response(
            jsonEncode({'connected': true, 'terminalConfigured': false}),
            200,
          );
        }
        if (request.url.path.endsWith('/payments/mercadopago/terminals')) {
          return http.Response(
            jsonEncode({
              'error':
                  'O Mercado Pago recusou credenciais ou permissão desta operação.',
            }),
            403,
          );
        }
        return http.Response('Not found', 404);
      });
      final api = ProviderApi(token: () => 'test-token', client: client);

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
          child: MaterialApp(home: MercadoPagoConnectScreen(api: api)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Integração de cobrança pendente'), findsOneWidget);
      expect(find.text('Trocar conta Mercado Pago'), findsOneWidget);
      expect(find.text('Conecte sua conta Mercado Pago'), findsNothing);
      expect(
        find.text('Conta conectada; não foi possível carregar a Point.'),
        findsOneWidget,
      );
      expect(find.text('Tentar novamente'), findsOneWidget);
      api.dispose();
    },
  );
}
