import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/constants/api_config.dart';
import 'package:flowai/models/home_layout.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/widgets/screen_layout_body.dart';
import 'package:flowai/widgets/screen_layout_route_shell.dart';
import 'package:flowai/widgets/skeleton.dart';
import 'package:flowai/utils/contact_input_formatters.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'uses the native screen without fetching a layout when SDUI is disabled',
    (tester) async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return http.Response('unexpected request', 500);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScreenLayoutBody(
              screenKey: 'client_profile',
              tokenProvider: () => 'test-token',
              client: client,
              child: const Text('Native Flutter screen'),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Native Flutter screen'), findsOneWidget);
      expect(requests, 0);
      expect(tester.takeException(), isNull);
    },
    skip: ApiConfig.serverDrivenLayoutsEnabled,
  );

  testWidgets('applies input formatters to configured form fields', (
    tester,
  ) async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'key': 'register',
          'title': 'Cadastro',
          'version': 1,
          'source': 'db',
          'blocks': [
            {
              'id': 'phone',
              'type': 'field',
              'order': 10,
              'title': 'Telefone',
              'props': {'name': 'phone', 'label': 'Telefone'},
              'visibleWhen': {},
            },
            {
              'id': 'email',
              'type': 'field',
              'order': 20,
              'title': 'E-mail',
              'props': {'name': 'email', 'label': 'E-mail'},
              'visibleWhen': {},
            },
          ],
        }),
        200,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScreenLayoutBody(
            screenKey: 'register',
            tokenProvider: () => null,
            client: client,
            inputFormatters: const {
              'phone': [BrazilianPhoneInputFormatter()],
              'email': [EmailAddressInputFormatter()],
            },
            child: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '11987654321000');
    await tester.enterText(fields.at(1), ' Alice @Example.COM ');

    expect(
      tester.widget<TextFormField>(fields.at(0)).controller!.text,
      '(11) 98765-4321',
    );
    expect(
      tester.widget<TextFormField>(fields.at(1)).controller!.text,
      'Alice@Example.COM',
    );
  });

  testWidgets('shows the provided skeleton while the screen layout loads', (
    tester,
  ) async {
    final response = Completer<http.Response>();
    final client = MockClient((_) => response.future);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScreenLayoutBody(
            screenKey: 'client_home',
            tokenProvider: () => 'test-token',
            client: client,
            loadingWidget: const ClientScreenSkeleton(itemCount: 1),
            useChildWhenUnconfigured: true,
            child: const Text('Loaded content'),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(ClientScreenSkeleton), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    response.complete(
      http.Response(
        jsonEncode({
          'key': 'client_home',
          'title': 'Início',
          'version': 1,
          'source': 'none',
          'blocks': [],
        }),
        200,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Loaded content'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows the native route while its server layout loads', (
    tester,
  ) async {
    final response = Completer<http.Response>();
    final client = MockClient((_) => response.future);
    final auth = AuthProvider();
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: auth,
        child: MaterialApp(
          home: ScreenLayoutRouteShell(
            path: '/client/explore',
            client: client,
            child: const Scaffold(body: Text('Native route content')),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Native route content'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    response.complete(
      http.Response(
        jsonEncode({
          'key': 'client_explore',
          'title': 'Explorar',
          'version': 1,
          'source': 'none',
          'blocks': [],
        }),
        200,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Native route content'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'renders configured fields and passes values to the allowed action',
    (tester) async {
      Map<String, dynamic>? submitted;
      final client = MockClient((request) async {
        expect(request.url.queryParameters['key'], 'client_profile');
        return http.Response(
          jsonEncode({
            'key': 'client_profile',
            'title': 'Perfil',
            'version': 1,
            'source': 'db',
            'blocks': [
              {
                'id': 'phone',
                'type': 'field',
                'order': 10,
                'title': 'Telefone',
                'props': {
                  'name': 'phone',
                  'label': 'Telefone',
                  'required': true,
                },
                'visibleWhen': {},
              },
              {
                'id': 'save',
                'type': 'action_button',
                'order': 20,
                'title': null,
                'props': {
                  'actionId': 'client.profile.update',
                  'label': 'Salvar',
                },
                'visibleWhen': {},
              },
            ],
          }),
          200,
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScreenLayoutBody(
              screenKey: 'client_profile',
              tokenProvider: () => 'test-token',
              client: client,
              actions: {
                'client.profile.update': (values) async {
                  submitted = values;
                },
              },
              child: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '5551234567');
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();

      expect(submitted?['phone'], '5551234567');
    },
  );

  testWidgets('renders screen-specific native slots using server visibility', (
    tester,
  ) async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'key': 'client_ride_status',
          'title': 'Acompanhar corrida',
          'version': 3,
          'source': 'db',
          'blocks': [],
          'document': {
            'type': 'stack',
            'props': {'fit': 'expand'},
            'children': [
              {
                'type': 'positioned',
                'props': {'fill': true},
                'visibleWhen': {'trackingChatOpen': false},
                'children': [
                  {
                    'type': 'column',
                    'children': [
                      {
                        'type': 'expanded',
                        'props': {'flex': 3},
                        'children': [
                          {
                            'type': 'native_slot',
                            'props': {'name': 'ride_map'},
                          },
                        ],
                      },
                      {
                        'type': 'expanded',
                        'props': {'flex': 7},
                        'children': [
                          {
                            'type': 'scroll_view',
                            'children': [
                              {
                                'type': 'column',
                                'children': [
                                  {
                                    'type': 'native_slot',
                                    'props': {'name': 'ride_pickup_photo'},
                                    'visibleWhen': {'pickupPhotoVisible': true},
                                  },
                                  {
                                    'type': 'native_slot',
                                    'props': {'name': 'ride_status_panel'},
                                  },
                                ],
                              },
                            ],
                          },
                        ],
                      },
                    ],
                  },
                ],
              },
              {
                'type': 'positioned',
                'props': {'fill': true},
                'visibleWhen': {'trackingChatOpen': true},
                'children': [
                  {
                    'type': 'native_slot',
                    'props': {'name': 'ride_chat'},
                  },
                ],
              },
            ],
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScreenLayoutBody(
            screenKey: 'client_ride_status',
            tokenProvider: () => 'test-token',
            client: client,
            states: const {'trackingChatOpen': true},
            nativeSlots: {
              'ride_map': (_, _) => const Text('Mapa da corrida'),
              'ride_status_panel': (_, _) => const Text('Painel da corrida'),
              'ride_pickup_photo': (_, _) => const Text('Foto do embarque'),
              'ride_chat': (_, _) => const Text('Chat da corrida'),
            },
            child: const Text('Fallback de corrida'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chat da corrida'), findsOneWidget);
    expect(find.text('Mapa da corrida'), findsNothing);
    expect(find.text('Painel da corrida'), findsNothing);
    expect(find.text('Fallback de corrida'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScreenLayoutBody(
            screenKey: 'client_ride_status',
            tokenProvider: () => 'test-token',
            client: client,
            states: const {
              'trackingChatOpen': false,
              'pickupPhotoVisible': true,
            },
            nativeSlots: {
              'ride_map': (_, _) => const Text('Mapa da corrida'),
              'ride_status_panel': (_, _) => const Text('Painel da corrida'),
              'ride_pickup_photo': (_, _) => const Text('Foto do embarque'),
              'ride_chat': (_, _) => const Text('Chat da corrida'),
            },
            child: const Text('Fallback de corrida'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mapa da corrida'), findsOneWidget);
    expect(find.text('Foto do embarque'), findsOneWidget);
    expect(find.text('Painel da corrida'), findsOneWidget);
    expect(find.text('Chat da corrida'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('resolves registered app data bindings in remote blocks', (
    tester,
  ) async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'key': 'client_history',
          'title': 'Histórico',
          'version': 2,
          'schemaVersion': 2,
          'source': 'db',
          'blocks': [
            {
              'id': 'count',
              'type': 'key_value',
              'order': 10,
              'title': 'Viagens',
              'props': {'value': '—', 'binding': 'history.count'},
              'visibleWhen': {},
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScreenLayoutBody(
            screenKey: 'client_history',
            tokenProvider: () => null,
            client: client,
            bindings: const {
              'history': {'count': 7},
            },
            child: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('7'), findsOneWidget);
    expect(find.text('—'), findsNothing);
  });

  testWidgets('hides configured fields omitted by the native screen', (
    tester,
  ) async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'key': 'register',
          'title': 'Cadastro',
          'version': 1,
          'source': 'db',
          'blocks': [
            {
              'id': 'role',
              'type': 'select',
              'order': 10,
              'title': 'Papel',
              'props': {
                'name': 'role',
                'label': 'Quero usar como',
                'required': true,
                'options': [
                  {'key': 'CLIENT', 'label': 'Cliente'},
                  {'key': 'PROVIDER', 'label': 'Motorista'},
                ],
              },
              'visibleWhen': {},
            },
            {
              'id': 'email',
              'type': 'field',
              'order': 20,
              'title': 'E-mail',
              'props': {'name': 'email', 'label': 'E-mail'},
              'visibleWhen': {},
            },
          ],
        }),
        200,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScreenLayoutBody(
            screenKey: 'register',
            tokenProvider: () => null,
            client: client,
            hiddenFields: const {'role'},
            child: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Quero usar como'), findsNothing);
    expect(find.text('E-mail'), findsOneWidget);
  });

  testWidgets('does not enable an action absent from the screen allowlist', (
    tester,
  ) async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'key': 'client_profile',
          'title': 'Perfil',
          'version': 1,
          'source': 'db',
          'blocks': [
            {
              'id': 'forbidden',
              'type': 'action_button',
              'order': 10,
              'title': null,
              'props': {
                'actionId': 'https://example.invalid',
                'label': 'Executar',
              },
              'visibleWhen': {},
            },
          ],
        }),
        200,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScreenLayoutBody(
            screenKey: 'client_profile',
            tokenProvider: () => null,
            client: client,
            child: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Executar'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets(
    'uses native content when an unconfigured screen allows fallback',
    (tester) async {
      HomeLayout? loadedLayout;
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'key': 'provider_profile',
            'title': 'Perfil',
            'version': 0,
            'source': 'none',
            'blocks': [],
          }),
          200,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScreenLayoutBody(
              screenKey: 'provider_profile',
              tokenProvider: () => 'test-token',
              client: client,
              requireDatabaseLayout: false,
              useChildWhenUnconfigured: true,
              onLayoutLoaded: (layout) => loadedLayout = layout,
              child: const Text('Native profile'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Native profile'), findsOneWidget);
      expect(loadedLayout?.source, 'none');
    },
  );

  testWidgets(
    'keeps the ride tracking panel available before it is configured',
    (tester) async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'key': 'client_ride_status',
            'title': 'Acompanhar viagem',
            'version': 0,
            'source': 'none',
            'blocks': [],
          }),
          200,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScreenLayoutBody(
              screenKey: 'client_ride_status',
              tokenProvider: () => 'test-token',
              client: client,
              requireDatabaseLayout: false,
              useChildWhenUnconfigured: true,
              child: const Text('Ride tracking panel'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ride tracking panel'), findsOneWidget);
      expect(
        find.text('Esta tela não está configurada para a versão atual.'),
        findsNothing,
      );
    },
  );

  testWidgets('renders native tracking content inside a scroll view', (
    tester,
  ) async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'key': 'client_ride_status',
          'title': 'Acompanhar corrida',
          'version': 1,
          'source': 'db',
          'blocks': [
            {
              'id': 'title',
              'type': 'screen_title',
              'order': 10,
              'title': 'Acompanhar corrida',
              'props': {},
              'visibleWhen': {},
            },
            {
              'id': 'content',
              'type': 'native_content',
              'order': 20,
              'title': null,
              'props': {},
              'visibleWhen': {},
            },
          ],
        }),
        200,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ScreenLayoutBody(
              screenKey: 'client_ride_status',
              tokenProvider: () => 'test-token',
              client: client,
              renderScreenTitle: false,
              expandNativeContent: false,
              child: const Text('Native ride panel'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Acompanhar corrida'), findsNothing);
    expect(find.text('Native ride panel'), findsOneWidget);
  });

  testWidgets('renders and can override a D1 screen document', (tester) async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'key': 'client_profile',
          'title': 'Perfil',
          'version': 2,
          'schemaVersion': 2,
          'source': 'db',
          'blocks': [],
          'document': {
            'type': 'column',
            'props': {'spacing': 12},
            'children': [
              {
                'type': 'text',
                'props': {'text': 'Perfil configurado no D1'},
              },
              {
                'type': 'native_slot',
                'props': {'name': 'native_content'},
              },
            ],
          },
        }),
        200,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScreenLayoutBody(
            screenKey: 'client_profile',
            tokenProvider: () => 'test-token',
            client: client,
            requireDatabaseLayout: true,
            child: const Text('Conteúdo nativo'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Perfil configurado no D1'), findsOneWidget);
    expect(find.text('Conteúdo nativo'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScreenLayoutBody(
            screenKey: 'client_profile',
            tokenProvider: () => 'test-token',
            client: client,
            requireDatabaseLayout: true,
            useChildForConfiguredLayout: true,
            child: const Text('Layout dinâmico'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Layout dinâmico'), findsOneWidget);
    expect(find.text('Perfil configurado no D1'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders the passenger ride chat layout from D1 native slots', (
    tester,
  ) async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'key': 'client_ride_chat',
          'title': 'Chat da corrida',
          'version': 1,
          'schemaVersion': 2,
          'source': 'db',
          'blocks': [],
          'document': {
            'type': 'column',
            'children': [
              {
                'type': 'native_slot',
                'props': {'name': 'ride_chat_header'},
              },
              {
                'type': 'expanded',
                'children': [
                  {
                    'type': 'native_slot',
                    'props': {'name': 'ride_chat_messages'},
                  },
                ],
              },
              {
                'type': 'native_slot',
                'props': {'name': 'ride_chat_composer'},
              },
            ],
          },
        }),
        200,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScreenLayoutBody(
            screenKey: 'client_ride_chat',
            tokenProvider: () => 'test-token',
            client: client,
            requireDatabaseLayout: true,
            nativeSlots: {
              'ride_chat_header': (_, _) => const Text('Cabeçalho do chat'),
              'ride_chat_messages': (_, _) => const Text('Mensagens do chat'),
              'ride_chat_composer': (_, _) => const Text('Compositor do chat'),
            },
            child: const Text('Fallback de chat'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cabeçalho do chat'), findsOneWidget);
    expect(find.text('Mensagens do chat'), findsOneWidget);
    expect(find.text('Compositor do chat'), findsOneWidget);
    expect(find.text('Fallback de chat'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'strict mode blocks a server default instead of rendering fallback content',
    (tester) async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'key': 'client_wallet',
            'title': 'Carteira',
            'version': 0,
            'source': 'default',
            'blocks': [
              {
                'id': 'title',
                'type': 'screen_title',
                'order': 10,
                'title': 'Carteira',
                'props': {},
                'visibleWhen': {},
              },
              {
                'id': 'content',
                'type': 'native_content',
                'order': 20,
                'title': null,
                'props': {},
                'visibleWhen': {},
              },
            ],
          }),
          200,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScreenLayoutBody(
              screenKey: 'client_wallet',
              tokenProvider: () => 'test-token',
              client: client,
              requireDatabaseLayout: true,
              useChildWhenUnconfigured: true,
              child: const Text('Fallback content must stay hidden'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Esta tela não está configurada para a versão atual.'),
        findsOneWidget,
      );
      expect(find.text('Fallback content must stay hidden'), findsNothing);
    },
  );

  testWidgets('can place a configured screen title in the app bar only', (
    tester,
  ) async {
    HomeLayout? loadedLayout;
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'key': 'client_wallet',
          'title': 'Carteira customizada',
          'version': 1,
          'source': 'db',
          'blocks': [
            {
              'id': 'title',
              'type': 'screen_title',
              'order': 10,
              'title': 'Carteira customizada',
              'props': {},
              'visibleWhen': {},
            },
            {
              'id': 'content',
              'type': 'native_content',
              'order': 20,
              'title': null,
              'props': {},
              'visibleWhen': {},
            },
          ],
        }),
        200,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScreenLayoutBody(
            screenKey: 'client_wallet',
            tokenProvider: () => 'test-token',
            client: client,
            renderScreenTitle: false,
            onLayoutLoaded: (layout) => loadedLayout = layout,
            child: const Text('Wallet content'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(loadedLayout?.title, 'Carteira customizada');
    expect(find.text('Carteira customizada'), findsNothing);
    expect(find.text('Wallet content'), findsOneWidget);
  });

  testWidgets('renders a native Scaffold inside a configured screen document', (
    tester,
  ) async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'key': 'client_favorites',
          'title': 'Favoritos',
          'version': 1,
          'source': 'db',
          'blocks': [],
          'document': {
            'type': 'column',
            'children': [
              {
                'type': 'native_slot',
                'props': {'name': 'native_content'},
              },
            ],
          },
        }),
        200,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ScreenLayoutBody(
          screenKey: 'client_favorites',
          tokenProvider: () => 'test-token',
          client: client,
          expandNativeContent: true,
          useChildWhenUnconfigured: true,
          child: Scaffold(
            appBar: AppBar(title: const Text('Favoritos')),
            body: const Center(child: Text('Conteúdo nativo')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Favoritos'), findsOneWidget);
    expect(find.text('Conteúdo nativo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
