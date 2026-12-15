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
  testWidgets('vehicle replacement starts with all vehicle fields blank', (
    tester,
  ) async {
    final apiClient = MockClient((request) async {
      if (request.url.path.endsWith('/providers/me')) {
        return http.Response(
          jsonEncode({
            'vehicleType': 'carro',
            'vehicleBrand': 'Toyota',
            'vehicleModel': 'Corolla',
            'vehicleColor': 'Preto',
            'vehicleYear': '2024',
            'vehiclePlate': 'ABC1234',
          }),
          200,
        );
      }
      return http.Response(jsonEncode({}), 200);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ProviderProfileScreen(
            vehicleReplacementOnly: true,
            api: ProviderApi(token: () => null, client: apiClient),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final vehicleDropdowns = tester
        .widgetList<DropdownButtonFormField<String>>(
          find.byType(DropdownButtonFormField<String>),
        )
        .toList();
    expect(vehicleDropdowns, hasLength(5));
    expect(
      vehicleDropdowns.every((field) => field.initialValue == null),
      isTrue,
    );
    final plateField = tester.widget<TextFormField>(find.byType(TextFormField));
    expect(plateField.controller?.text, isEmpty);
    expect(find.text('Adicionar veículo'), findsOneWidget);
    expect(find.text('Trocar veículo'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('driver photo choices open in a compact bottom sheet', (
    tester,
  ) async {
    final apiClient = MockClient((request) async {
      if (request.url.path.endsWith('/providers/me')) {
        return http.Response(jsonEncode({}), 200);
      }
      if (request.url.path.endsWith('/provider/status')) {
        return http.Response(
          jsonEncode({
            'configured': false,
            'connected': false,
            'pointReady': false,
            'pointDeviceId': null,
          }),
          200,
        );
      }
      return http.Response(jsonEncode({}), 200);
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

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ProviderProfileScreen(
            openAvatarEditor: true,
            api: ProviderApi(token: () => null, client: apiClient),
            layoutClient: layoutClient,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Foto do perfil'), findsOneWidget);
    expect(find.text('Tirar foto'), findsOneWidget);
    expect(find.text('Escolher da galeria'), findsOneWidget);
    expect(tester.getSize(find.byType(BottomSheet).last).height, lessThan(350));
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the profile screen focused on profile editing', (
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

    expect(find.text('1. Integrar conta'), findsNothing);
    expect(find.text('2. Selecionar maquininha'), findsNothing);
    expect(find.text('3. Habilitar modo PDV'), findsNothing);
    expect(find.text('Integrar conta Mercado Pago'), findsNothing);
    expect(find.text('Configurar recebimentos Stripe'), findsNothing);
    expect(find.text('Raio de atendimento (km)'), findsNothing);
    expect(find.text('Início'), findsOneWidget);
    expect(find.text('Rede'), findsOneWidget);
    expect(find.text('Cobrar'), findsOneWidget);
    expect(find.text('Perfil'), findsOneWidget);
  });

  testWidgets('Point page shows only the Point setup menu', (tester) async {
    final apiClient = MockClient((request) async {
      if (request.url.path.endsWith('/provider/status')) {
        return http.Response(
          jsonEncode({
            'configured': true,
            'connected': false,
            'pointReady': false,
            'pointDeviceId': null,
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/providers/readiness')) {
        return http.Response(jsonEncode({'ready': false, 'checks': []}), 200);
      }
      return http.Response('Not found', 404);
    });
    final router = GoRouter(
      initialLocation: '/provider/point',
      routes: [
        GoRoute(
          path: '/provider/point',
          builder: (_, _) => ProviderProfileScreen(
            pointOnly: true,
            api: ProviderApi(token: () => null, client: apiClient),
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

    expect(find.text('Maquininha Point'), findsOneWidget);
    expect(find.text('1. Integrar conta'), findsOneWidget);
    expect(find.text('2. Selecionar maquininha'), findsOneWidget);
    expect(find.text('3. Habilitar modo PDV'), findsOneWidget);
    expect(find.text('Perfil e veículo'), findsNothing);
    expect(find.text('Raio de atendimento (km)'), findsNothing);
    expect(find.text('Salvar perfil e veículo'), findsNothing);
    expect(find.text('Início'), findsOneWidget);
    expect(find.text('Rede'), findsOneWidget);
    expect(find.text('Cobrar'), findsOneWidget);
    expect(find.text('Perfil'), findsOneWidget);
  });

  testWidgets('shows readiness checks and highlights pending requirements', (
    tester,
  ) async {
    final apiClient = MockClient((request) async {
      if (request.url.path.endsWith('/providers/me') ||
          request.url.path.endsWith('/providers/earnings')) {
        return http.Response(jsonEncode({}), 200);
      }
      if (request.url.path.endsWith('/provider/status')) {
        return http.Response(
          jsonEncode({
            'configured': true,
            'connected': false,
            'pointReady': false,
            'pointDeviceId': null,
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/providers/readiness')) {
        return http.Response(
          jsonEncode({
            'ready': false,
            'checks': [
              {
                'key': 'identity',
                'label': 'Verificação de identidade',
                'ready': true,
                'required': true,
                'message': 'Conclua a verificação de identidade.',
              },
              {
                'key': 'vehicle',
                'label': 'Veículo cadastrado',
                'ready': true,
                'required': true,
                'message': 'Cadastre seu veículo em Ajustes.',
              },
              {
                'key': 'location',
                'label': 'GPS atualizado',
                'ready': false,
                'required': true,
                'message': 'Ative o GPS e atualize sua localização.',
              },
              {
                'key': 'point_pdv',
                'label': 'Terminal em modo PDV',
                'ready': false,
                'required': true,
                'message': 'Ative o terminal em modo PDV no perfil.',
              },
            ],
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });
    final layoutClient = MockClient((_) async {
      return http.Response(
        jsonEncode({
          'key': 'provider_point',
          'title': 'Perfil do motorista',
          'version': 0,
          'source': 'none',
          'blocks': [],
        }),
        200,
      );
    });
    final router = GoRouter(
      initialLocation: '/provider/point',
      routes: [
        GoRoute(
          path: '/provider/point',
          builder: (_, _) => ProviderProfileScreen(
            pointOnly: true,
            api: ProviderApi(token: () => null, client: apiClient),
            layoutClient: layoutClient,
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
    await tester.tap(find.text('Ver checklist para receber chamadas'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Checklist para receber chamadas'), findsOneWidget);
    expect(
      find.text('Conclua os itens obrigatórios para ficar disponível.'),
      findsOneWidget,
    );
    expect(find.text('Verificação de identidade'), findsOneWidget);
    expect(find.text('Veículo cadastrado'), findsOneWidget);
    expect(find.text('GPS atualizado'), findsOneWidget);
    expect(
      find.text('Ative o GPS e atualize sua localização.'),
      findsOneWidget,
    );
    expect(find.text('Terminal em modo PDV'), findsOneWidget);
    expect(
      find.text('Ative o terminal em modo PDV no perfil.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('provider-readiness-back')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byKey(const ValueKey('provider-readiness-back')), findsNothing);
    expect(find.text('Ver checklist para receber chamadas'), findsOneWidget);
  });

  testWidgets('does not mark a terminal ready unless its live mode is PDV', (
    tester,
  ) async {
    var operatingMode = 'NORMAL';
    final apiClient = MockClient((request) async {
      if (request.url.path.endsWith('/providers/me') ||
          request.url.path.endsWith('/providers/earnings')) {
        return http.Response(jsonEncode({}), 200);
      }
      if (request.url.path.endsWith('/provider/status')) {
        return http.Response(
          jsonEncode({
            'configured': true,
            'connected': true,
            'pointReady': true,
            'pointDeviceId': 'point-1',
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/payment-accounts/me/terminals')) {
        return http.Response(
          jsonEncode({
            'devices': [
              {'id': 'point-1', 'operatingMode': operatingMode},
            ],
            'selectedDeviceId': 'point-1',
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });
    final layoutClient = MockClient((_) async {
      return http.Response(
        jsonEncode({
          'key': 'provider_point',
          'title': 'Perfil do motorista',
          'version': 0,
          'source': 'none',
          'blocks': [],
        }),
        200,
      );
    });
    final router = GoRouter(
      initialLocation: '/provider/point',
      routes: [
        GoRoute(
          path: '/provider/point',
          builder: (_, _) => ProviderProfileScreen(
            pointOnly: true,
            api: ProviderApi(token: () => null, client: apiClient),
            layoutClient: layoutClient,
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
      find.text('PDV desativado. Ative para receber chamadas Point.'),
      findsOneWidget,
    );
    expect(find.text('Habilitar PDV'), findsOneWidget);

    operatingMode = 'PDV';
    await tester.tap(find.text('Atualizar lista'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(
      find.text('PDV ativo. Você pode receber cobranças Point.'),
      findsOneWidget,
    );
    expect(find.text('Habilitar PDV'), findsNothing);
    expect(find.text('Desativar PDV'), findsOneWidget);
  });

  testWidgets(
    'automatically selects a sole Point terminal without enabling PDV',
    (tester) async {
      var selectionRequests = 0;
      var activationRequests = 0;
      final apiClient = MockClient((request) async {
        if (request.url.path.endsWith('/providers/me') ||
            request.url.path.endsWith('/providers/earnings')) {
          return http.Response(jsonEncode({}), 200);
        }
        if (request.url.path.endsWith('/provider/status')) {
          return http.Response(
            jsonEncode({
              'configured': true,
              'connected': true,
              'pointReady': false,
              'pointDeviceId': null,
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/payment-accounts/me/terminals')) {
          return http.Response(
            jsonEncode({
              'devices': [
                {'id': 'point-only', 'operatingMode': 'NORMAL'},
              ],
              'selectedDeviceId': null,
            }),
            200,
          );
        }
        if (request.url.path.endsWith(
          '/payment-accounts/me/terminals/select',
        )) {
          selectionRequests++;
          expect(jsonDecode(request.body), {'deviceId': 'point-only'});
          return http.Response(jsonEncode({'deviceId': 'point-only'}), 200);
        }
        if (request.url.path.endsWith(
          '/payment-accounts/me/terminals/activate',
        )) {
          activationRequests++;
        }
        return http.Response('Not found', 404);
      });
      final layoutClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'key': 'provider_point',
            'title': 'Perfil do motorista',
            'version': 0,
            'source': 'none',
            'blocks': [],
          }),
          200,
        );
      });
      final router = GoRouter(
        initialLocation: '/provider/point',
        routes: [
          GoRoute(
            path: '/provider/point',
            builder: (_, _) => ProviderProfileScreen(
              pointOnly: true,
              api: ProviderApi(token: () => null, client: apiClient),
              layoutClient: layoutClient,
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

      expect(find.text('1. Integrar conta'), findsOneWidget);
      expect(find.text('2. Selecionar maquininha'), findsOneWidget);
      expect(find.text('3. Habilitar modo PDV'), findsOneWidget);
      expect(find.text('Maquininha point-only'), findsOneWidget);
      expect(find.text('Selecionada automaticamente'), findsOneWidget);
      expect(find.text('Habilitar PDV'), findsOneWidget);
      expect(selectionRequests, 1);
      expect(activationRequests, 0);
    },
  );

  testWidgets('deactivating PDV confirms and updates the terminal state', (
    tester,
  ) async {
    var operatingMode = 'PDV';
    var deactivationRequests = 0;
    final apiClient = MockClient((request) async {
      if (request.url.path.endsWith('/providers/me') ||
          request.url.path.endsWith('/providers/earnings')) {
        return http.Response(jsonEncode({}), 200);
      }
      if (request.url.path.endsWith('/provider/status')) {
        return http.Response(
          jsonEncode({
            'configured': true,
            'connected': true,
            'pointReady': true,
            'pointDeviceId': 'point-1',
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/payment-accounts/me/terminals')) {
        return http.Response(
          jsonEncode({
            'devices': [
              {'id': 'point-1', 'operatingMode': operatingMode},
            ],
            'selectedDeviceId': 'point-1',
          }),
          200,
        );
      }
      if (request.url.path.endsWith(
        '/payment-accounts/me/terminals/deactivate',
      )) {
        deactivationRequests++;
        operatingMode = 'STANDALONE';
        return http.Response(
          jsonEncode({
            'deviceId': 'point-1',
            'operatingMode': 'STANDALONE',
            'available': false,
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });
    final layoutClient = MockClient((_) async {
      return http.Response(
        jsonEncode({
          'key': 'provider_point',
          'title': 'Perfil do motorista',
          'version': 0,
          'source': 'none',
          'blocks': [],
        }),
        200,
      );
    });
    final router = GoRouter(
      initialLocation: '/provider/point',
      routes: [
        GoRoute(
          path: '/provider/point',
          builder: (_, _) => ProviderProfileScreen(
            pointOnly: true,
            api: ProviderApi(token: () => null, client: apiClient),
            layoutClient: layoutClient,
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
    await tester.ensureVisible(find.text('Desativar PDV'));
    await tester.tap(find.text('Desativar PDV'));
    await tester.pump();

    expect(
      find.textContaining('Você ficará offline para novas chamadas.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Ficar offline e desativar'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(deactivationRequests, 1);
    expect(find.text('Reinicie a maquininha'), findsOneWidget);
    expect(
      find.textContaining(
        'Até reiniciar, ela pode continuar exibindo a tela do PDV.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Entendi'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(
      find.text('PDV desativado. Ative para receber chamadas Point.'),
      findsOneWidget,
    );
    expect(find.text('Habilitar PDV'), findsOneWidget);
  });

  testWidgets('keeps Mercado Pago configured when terminal listing fails', (
    tester,
  ) async {
    final apiClient = MockClient((request) async {
      if (request.url.path.endsWith('/providers/me') ||
          request.url.path.endsWith('/providers/earnings')) {
        return http.Response(jsonEncode({}), 200);
      }
      if (request.url.path.endsWith('/provider/status')) {
        return http.Response(
          jsonEncode({
            'configured': true,
            'connected': true,
            'pointReady': false,
            'pointDeviceId': null,
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/payment-accounts/me/terminals')) {
        return http.Response(
          jsonEncode({
            'error':
                'Não foi possível listar os terminais Point (HTTP 403). '
                'Resposta Mercado Pago: {"error":"unauthorized",'
                '"message":"Point permission missing"}',
          }),
          502,
        );
      }
      return http.Response('Not found', 404);
    });
    final layoutClient = MockClient((_) async {
      return http.Response(
        jsonEncode({
          'key': 'provider_point',
          'title': 'Perfil do motorista',
          'version': 0,
          'source': 'none',
          'blocks': [],
        }),
        200,
      );
    });
    final router = GoRouter(
      initialLocation: '/provider/point',
      routes: [
        GoRoute(
          path: '/provider/point',
          builder: (_, _) => ProviderProfileScreen(
            pointOnly: true,
            api: ProviderApi(token: () => null, client: apiClient),
            layoutClient: layoutClient,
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

    expect(find.text('Trocar conta'), findsOneWidget);
    expect(
      find.text(
        'A integração Mercado Pago ainda não foi configurada pelo suporte.',
      ),
      findsNothing,
    );
    expect(
      find.textContaining(
        'Não foi possível listar os terminais Point (HTTP 403)',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Point permission missing'), findsOneWidget);
    expect(find.text('Atualizar lista'), findsOneWidget);
  });

  testWidgets('disconnects the current Mercado Pago account to allow another', (
    tester,
  ) async {
    var connected = true;
    var disconnectRequests = 0;
    var connectRequests = 0;
    final apiClient = MockClient((request) async {
      if (request.url.path.endsWith('/providers/me') ||
          request.url.path.endsWith('/providers/earnings')) {
        return http.Response(jsonEncode({}), 200);
      }
      if (request.url.path.endsWith('/provider/status')) {
        return http.Response(
          jsonEncode({
            'configured': true,
            'connected': connected,
            'pointReady': false,
            'pointDeviceId': null,
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/payment-accounts/me/terminals')) {
        return http.Response(
          jsonEncode({'devices': [], 'selectedDeviceId': null}),
          200,
        );
      }
      if (request.url.path.endsWith('/payment-accounts/me/disconnect')) {
        disconnectRequests++;
        connected = false;
        return http.Response(
          jsonEncode({'disconnected': true, 'authorizationRevoked': false}),
          200,
        );
      }
      if (request.url.path.endsWith('/payment-accounts/me/connect')) {
        connectRequests++;
        return http.Response(
          jsonEncode({'authorizationUrl': 'https://mercadopago.test/oauth'}),
          200,
        );
      }
      return http.Response('Not found', 404);
    });
    final layoutClient = MockClient((_) async {
      return http.Response(
        jsonEncode({
          'key': 'provider_point',
          'title': 'Perfil do motorista',
          'version': 0,
          'source': 'none',
          'blocks': [],
        }),
        200,
      );
    });
    final router = GoRouter(
      initialLocation: '/provider/point',
      routes: [
        GoRoute(
          path: '/provider/point',
          builder: (_, _) => ProviderProfileScreen(
            pointOnly: true,
            api: ProviderApi(token: () => null, client: apiClient),
            layoutClient: layoutClient,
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

    expect(find.text('Trocar conta'), findsOneWidget);
    await tester.tap(find.text('Trocar conta'));
    await tester.pump();

    expect(
      find.textContaining('A autorização e o histórico continuam'),
      findsOneWidget,
    );
    await tester.tap(find.text('Continuar para trocar'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(disconnectRequests, 1);
    expect(connectRequests, 1);
    expect(find.text('Trocar conta'), findsNothing);
    expect(find.text('Integrar conta Mercado Pago'), findsOneWidget);
  });
}
