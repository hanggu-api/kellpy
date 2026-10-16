import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/models/home_layout.dart';
import 'package:flowai/widgets/screen_layout_body.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('renders configured fields and passes values to the allowed action', (tester) async {
    Map<String, dynamic>? submitted;
    final client = MockClient((request) async {
      expect(request.url.queryParameters['key'], 'client_profile');
      return http.Response(jsonEncode({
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
            'props': {'name': 'phone', 'label': 'Telefone', 'required': true},
            'visibleWhen': {},
          },
          {
            'id': 'save',
            'type': 'action_button',
            'order': 20,
            'title': null,
            'props': {'actionId': 'client.profile.update', 'label': 'Salvar'},
            'visibleWhen': {},
          },
        ],
      }), 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ScreenLayoutBody(
          screenKey: 'client_profile',
          tokenProvider: () => 'test-token',
          client: client,
          actions: {
            'client.profile.update': (values) async { submitted = values; },
          },
          child: const SizedBox.shrink(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '5551234567');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(submitted?['phone'], '5551234567');
  });

  testWidgets('hides configured fields omitted by the native screen', (tester) async {
    final client = MockClient((_) async => http.Response(jsonEncode({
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
    }), 200));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ScreenLayoutBody(
          screenKey: 'register',
          tokenProvider: () => null,
          client: client,
          hiddenFields: const {'role'},
          child: const SizedBox.shrink(),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Quero usar como'), findsNothing);
    expect(find.text('E-mail'), findsOneWidget);
  });

  testWidgets('does not enable an action absent from the screen allowlist', (tester) async {
    final client = MockClient((_) async => http.Response(jsonEncode({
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
          'props': {'actionId': 'https://example.invalid', 'label': 'Executar'},
          'visibleWhen': {},
        },
      ],
    }), 200));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ScreenLayoutBody(
          screenKey: 'client_profile',
          tokenProvider: () => null,
          client: client,
          child: const SizedBox.shrink(),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Executar'));
    expect(button.onPressed, isNull);
  });

  testWidgets('uses native content when an unconfigured screen allows fallback', (tester) async {
    HomeLayout? loadedLayout;
    final client = MockClient((_) async => http.Response(jsonEncode({
      'key': 'provider_profile',
      'title': 'Perfil',
      'version': 0,
      'source': 'none',
      'blocks': [],
    }), 200));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ScreenLayoutBody(
          screenKey: 'provider_profile',
          tokenProvider: () => 'test-token',
          client: client,
          useChildWhenUnconfigured: true,
          onLayoutLoaded: (layout) => loadedLayout = layout,
          child: const Text('Native profile'),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Native profile'), findsOneWidget);
    expect(loadedLayout?.source, 'none');
  });

  testWidgets('keeps the ride tracking panel available before it is configured', (tester) async {
    final client = MockClient((_) async => http.Response(jsonEncode({
      'key': 'client_ride_status',
      'title': 'Acompanhar viagem',
      'version': 0,
      'source': 'none',
      'blocks': [],
    }), 200));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ScreenLayoutBody(
          screenKey: 'client_ride_status',
          tokenProvider: () => 'test-token',
          client: client,
          useChildWhenUnconfigured: true,
          child: const Text('Ride tracking panel'),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Ride tracking panel'), findsOneWidget);
    expect(find.text('Esta tela não está configurada para a versão atual.'), findsNothing);
  });

  testWidgets('renders native tracking content inside a scroll view', (tester) async {
    final client = MockClient((_) async => http.Response(jsonEncode({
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
    }), 200));

    await tester.pumpWidget(MaterialApp(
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
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Native ride panel'), findsOneWidget);
  });

  testWidgets('strict mode blocks a server default instead of rendering fallback content', (tester) async {
    final client = MockClient((_) async => http.Response(jsonEncode({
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
    }), 200));

    await tester.pumpWidget(MaterialApp(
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
    ));
    await tester.pumpAndSettle();

    expect(find.text('Esta tela não está configurada para a versão atual.'), findsOneWidget);
    expect(find.text('Fallback content must stay hidden'), findsNothing);
  });

  testWidgets('can place a configured screen title in the app bar only', (tester) async {
    HomeLayout? loadedLayout;
    final client = MockClient((_) async => http.Response(jsonEncode({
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
    }), 200));

    await tester.pumpWidget(MaterialApp(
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
    ));
    await tester.pumpAndSettle();

    expect(loadedLayout?.title, 'Carteira customizada');
    expect(find.text('Carteira customizada'), findsNothing);
    expect(find.text('Wallet content'), findsOneWidget);
  });
}
