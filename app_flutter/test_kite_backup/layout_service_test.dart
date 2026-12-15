import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/constants/api_config.dart';
import 'package:flowai/models/home_layout.dart';
import 'package:flowai/services/layout_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Killpy',
      packageName: 'com.flowai.app',
      version: '1.1.0',
      buildNumber: '4',
      buildSignature: '',
    );
  });

  test(
    'encodes screen keys, sends auth and caches successful layouts',
    () async {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'key': 'provider_profile',
            'title': 'Perfil',
            'version': 3,
            'source': 'db',
            'blocks': [],
          }),
          200,
        );
      });
      final service = LayoutService(client, tokenProvider: () => 'token-abc');
      addTearDown(service.dispose);

      await service.loadScreen('provider_profile&audience=PROVIDER');
      await service.loadScreen('provider_profile&audience=PROVIDER');

      expect(requests, hasLength(1));
      expect(requests.single.url.path, endsWith('/layout/screen'));
      expect(requests.single.url.queryParameters, {
        'key': 'provider_profile&audience=PROVIDER',
      });
      expect(requests.single.headers['authorization'], 'Bearer token-abc');
    },
  );

  test(
    'offline screen fallback uses a readable title instead of its key',
    () async {
      final service = LayoutService(
        MockClient((_) async => http.Response('unavailable', 503)),
        requireDatabaseLayouts: false,
      );
      addTearDown(service.dispose);

      final layout = await service.loadScreen('client_wallet');

      expect(layout.source, 'default');
      expect(layout.title, 'Carteira');
      expect(layout.blocks.first.title, 'Carteira');
    },
  );

  test('offline layout loading falls back locally by default', () async {
    final service = LayoutService(
      MockClient((_) async => http.Response('unavailable', 503)),
    );
    addTearDown(service.dispose);

    final layout = await service.loadHome('CLIENT');

    expect(layout.source, 'default');
    expect(layout.blocks, isNotEmpty);
    expect(layout.document, isNull);
  });

  test(
    'loads persisted Home layout before refreshing it from the network',
    () async {
      SharedPreferences.setMockInitialValues({
        'sdui.layout.CLIENT': jsonEncode({
          'key': 'client_home',
          'title': 'Home em cache',
          'version': 4,
          'schemaVersion': HomeLayout.supportedSchemaVersion,
          'minAppVersion': '999.0.0',
          'source': 'db',
          'blocks': [],
        }),
      });
      var requests = 0;
      final service = LayoutService(
        MockClient((_) async {
          requests++;
          return http.Response(
            jsonEncode({
              'key': 'client_home',
              'title': 'Home atualizada',
              'version': 5,
              'schemaVersion': HomeLayout.supportedSchemaVersion,
              'source': 'db',
              'blocks': [],
            }),
            200,
          );
        }),
        requireDatabaseLayouts: false,
      );
      addTearDown(service.dispose);

      final cached = await service.loadCachedHome('CLIENT');

      expect(cached?.version, 4);
      expect(requests, 0);

      final refreshed = await service.refreshHome('CLIENT');

      expect(refreshed.version, 5);
      expect(requests, 1);
    },
  );

  test(
    'strict screen loads reject server defaults that are not database-backed',
    () async {
      final service = LayoutService(
        MockClient(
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
        ),
        requireDatabaseLayouts: true,
      );
      addTearDown(service.dispose);

      final layout = await service.loadScreen('client_wallet');

      expect(layout.source, 'none');
      expect(layout.blocks, isEmpty);
    },
  );

  test('rejects a remote layout that violates its screen manifest', () async {
    final service = LayoutService(
      MockClient(
        (_) async => http.Response(
          jsonEncode({
            'key': 'client_ride_chat',
            'title': 'Chat',
            'version': 1,
            'schemaVersion': 3,
            'source': 'db',
            'blocks': [],
            'document': {
              'type': 'native_slot',
              'props': {'name': 'ride_chat_header'},
            },
            'manifest': {
              'schemaVersion': 3,
              'key': 'client_ride_chat',
              'title': 'Chat da corrida',
              'audience': 'CLIENT',
              'actions': [],
              'bindings': [],
              'nativeSlots': ['ride_chat_header'],
              'requiredNativeSlots': ['ride_chat_header', 'ride_chat_messages'],
              'fallbackPolicy': 'local_safe',
            },
          }),
          200,
        ),
      ),
    );
    addTearDown(service.dispose);

    final layout = await service.loadScreen('client_ride_chat');

    expect(layout.source, 'default');
    expect(layout.manifest, isNull);
  });

  test(
    'offline provider fallback matches server blocks and offer modal defaults',
    () async {
      final service = LayoutService(
        MockClient((_) async => http.Response('unavailable', 503)),
        requireDatabaseLayouts: false,
      );
      addTearDown(service.dispose);

      final layout = await service.loadHome('PROVIDER');
      final modal = layout.blocks.singleWhere(
        (block) => block.type == 'offer_modal',
      );

      expect(layout.source, 'default');
      // Card 60% / mapa 40% no fallback offline.
      expect(modal.props['mapFlex'], 4);
      expect(modal.props['cardFlex'], 6);
    },
  );

  test(
    'disabling SDUI uses native layouts without contacting the server',
    () async {
      var requests = 0;
      final service = LayoutService(
        MockClient((_) async {
          requests++;
          return http.Response('unexpected request', 500);
        }),
        requireDatabaseLayouts: true,
      );
      addTearDown(service.dispose);

      final passengerHome = await service.loadHome('CLIENT');
      final providerHome = await service.loadHome('PROVIDER');
      final profile = await service.loadScreen('client_profile');

      expect(passengerHome.key, 'client_home');
      expect(passengerHome.source, 'none');
      expect(passengerHome.blocks, isEmpty);
      expect(passengerHome.document, isNull);
      expect(providerHome.key, 'provider_home');
      expect(providerHome.source, 'none');
      expect(profile.source, 'none');
      expect(profile.blocks, isEmpty);
      expect(requests, 0);
    },
    skip: ApiConfig.serverDrivenLayoutsEnabled,
  );

  test(
    'uses the last published layout when the app restarts offline',
    () async {
      final online = LayoutService(
        MockClient(
          (_) async => http.Response(
            jsonEncode({
              'key': 'client_profile',
              'title': 'Perfil remoto',
              'version': 4,
              'schemaVersion': 2,
              'source': 'db',
              'blocks': [
                {
                  'id': 'heading',
                  'type': 'text_block',
                  'order': 10,
                  'title': null,
                  'props': {'text': 'Conteúdo salvo'},
                  'visibleWhen': {},
                },
              ],
            }),
            200,
          ),
        ),
      );
      addTearDown(online.dispose);
      await online.loadScreen('client_profile');

      final offline = LayoutService(
        MockClient((_) async => http.Response('offline', 503)),
      );
      addTearDown(offline.dispose);
      final layout = await offline.loadScreen('client_profile');

      expect(layout.source, 'db');
      expect(layout.version, 4);
      expect(layout.blocks.single.props['text'], 'Conteúdo salvo');
    },
  );

  test(
    'keeps a published screen document when D1 returns an unconfigured layout',
    () async {
      final document = {
        'type': 'column',
        'children': [
          {
            'type': 'native_slot',
            'props': {'name': 'native_content'},
          },
        ],
      };
      final published = LayoutService(
        MockClient(
          (_) async => http.Response(
            jsonEncode({
              'key': 'client_profile',
              'title': 'Perfil',
              'version': 6,
              'schemaVersion': HomeLayout.supportedSchemaVersion,
              'source': 'db',
              'blocks': [],
              'document': document,
            }),
            200,
          ),
        ),
      );
      addTearDown(published.dispose);
      await published.loadScreen('client_profile');

      final unavailable = LayoutService(
        MockClient(
          (_) async => http.Response(
            jsonEncode({
              'key': 'client_profile',
              'title': 'Perfil',
              'version': 0,
              'source': 'default',
              'blocks': [
                {
                  'id': 'title',
                  'type': 'screen_title',
                  'order': 10,
                  'title': 'Perfil',
                  'props': {},
                  'visibleWhen': {},
                },
              ],
            }),
            200,
          ),
        ),
      );
      addTearDown(unavailable.dispose);

      final layout = await unavailable.loadScreen('client_profile');

      expect(layout.source, 'db');
      expect(layout.version, 6);
      expect(layout.document?.nativeSlots, {'native_content'});
    },
  );

  test(
    'accepts native content documents for the passenger rating screen',
    () async {
      final service = LayoutService(
        MockClient(
          (_) async => http.Response(
            jsonEncode({
              'key': 'client_rating',
              'title': 'Avaliar viagem',
              'version': 2,
              'schemaVersion': HomeLayout.supportedSchemaVersion,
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
        ),
      );
      addTearDown(service.dispose);

      final layout = await service.loadScreen('client_rating');

      expect(layout.source, 'db');
      expect(layout.document?.nativeSlots, {'native_content'});
    },
  );

  test('loads the D1 layout for passenger ride chat', () async {
    const nativeSlots = {
      'ride_chat_header',
      'ride_chat_messages',
      'ride_chat_composer',
    };
    final service = LayoutService(
      MockClient(
        (_) async => http.Response(
          jsonEncode({
            'key': 'client_ride_chat',
            'title': 'Chat da corrida',
            'version': 1,
            'schemaVersion': HomeLayout.supportedSchemaVersion,
            'source': 'db',
            'blocks': [],
            'document': {
              'type': 'column',
              'children': [
                for (final name in nativeSlots)
                  {
                    'type': 'native_slot',
                    'props': {'name': name},
                  },
              ],
            },
          }),
          200,
        ),
      ),
      requireDatabaseLayouts: false,
    );
    addTearDown(service.dispose);

    final layout = await service.loadScreen('client_ride_chat');

    expect(layout.source, 'db');
    expect(layout.document?.nativeSlots, nativeSlots);
  });

  test('loads the D1 layout for provider ride chat', () async {
    const nativeSlots = {
      'ride_chat_header',
      'ride_chat_messages',
      'ride_chat_composer',
    };
    final service = LayoutService(
      MockClient(
        (_) async => http.Response(
          jsonEncode({
            'key': 'provider_ride_chat',
            'title': 'Chat da corrida',
            'version': 1,
            'schemaVersion': HomeLayout.supportedSchemaVersion,
            'source': 'db',
            'blocks': [],
            'document': {
              'type': 'column',
              'children': [
                for (final name in nativeSlots)
                  {
                    'type': 'native_slot',
                    'props': {'name': name},
                  },
              ],
            },
          }),
          200,
        ),
      ),
      requireDatabaseLayouts: false,
    );
    addTearDown(service.dispose);

    final layout = await service.loadScreen('provider_ride_chat');

    expect(layout.source, 'db');
    expect(layout.document?.nativeSlots, nativeSlots);
  });

  test('rejects a layout schema the installed app cannot render', () async {
    final service = LayoutService(
      MockClient(
        (_) async => http.Response(
          jsonEncode({
            'key': 'client_profile',
            'title': 'Perfil',
            'version': 8,
            'schemaVersion': HomeLayout.supportedSchemaVersion + 1,
            'source': 'db',
            'blocks': [],
          }),
          200,
        ),
      ),
      requireDatabaseLayouts: false,
    );
    addTearDown(service.dispose);

    final layout = await service.loadScreen('client_profile');

    expect(layout.source, 'default');
    expect(layout.version, 0);
  });

  test('loads and persists a complete passenger layout document', () async {
    final requiredSlots = LayoutDocumentNode.requiredClientHomeSlots;
    final document = {
      'type': 'column',
      'children': [
        for (final name in requiredSlots)
          {
            'type': 'native_slot',
            'props': {'name': name},
          },
      ],
    };
    final service = LayoutService(
      MockClient(
        (_) async => http.Response(
          jsonEncode({
            'key': 'client_home',
            'title': 'Home do passageiro',
            'version': 3,
            'schemaVersion': HomeLayout.supportedSchemaVersion,
            'source': 'db',
            'blocks': [],
            'document': document,
          }),
          200,
        ),
      ),
      requireDatabaseLayouts: false,
    );
    addTearDown(service.dispose);

    final layout = await service.loadHome('CLIENT');

    expect(layout.fromDatabase, isTrue);
    expect(layout.blocks, isEmpty);
    expect(layout.document?.nativeSlots, requiredSlots);

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('sdui.layout.CLIENT'), contains('"document"'));
  });

  test(
    'keeps the last valid passenger document when the next one is invalid',
    () async {
      final document = {
        'type': 'column',
        'children': [
          for (final name in LayoutDocumentNode.requiredClientHomeSlots)
            {
              'type': 'native_slot',
              'props': {'name': name},
            },
        ],
      };
      final online = LayoutService(
        MockClient(
          (_) async => http.Response(
            jsonEncode({
              'key': 'client_home',
              'title': 'Home',
              'version': 4,
              'source': 'db',
              'blocks': [],
              'document': document,
            }),
            200,
          ),
        ),
      );
      addTearDown(online.dispose);
      await online.loadHome('CLIENT');

      final invalid = LayoutService(
        MockClient(
          (_) async => http.Response(
            jsonEncode({
              'key': 'client_home',
              'title': 'Home',
              'version': 5,
              'source': 'db',
              'blocks': [],
              'document': {'type': 'remote_script'},
            }),
            200,
          ),
        ),
      );
      addTearDown(invalid.dispose);

      final layout = await invalid.loadHome('CLIENT');

      expect(layout.fromDatabase, isTrue);
      expect(layout.version, 4);
      expect(
        layout.document?.nativeSlots,
        LayoutDocumentNode.requiredClientHomeSlots,
      );
    },
  );

  test(
    'rejects an invalid document and uses the safe local Home fallback',
    () async {
      final service = LayoutService(
        MockClient(
          (_) async => http.Response(
            jsonEncode({
              'key': 'client_home',
              'title': 'Home do passageiro',
              'version': 3,
              'source': 'db',
              'blocks': [],
              'document': {'type': 'remote_script'},
            }),
            200,
          ),
        ),
        requireDatabaseLayouts: false,
      );
      addTearDown(service.dispose);

      final layout = await service.loadHome('CLIENT');

      expect(layout.source, 'default');
      expect(layout.document, isNull);
      expect(layout.blocks, isNotEmpty);
    },
  );

  test('rejects layouts requiring a newer app release', () async {
    final service = LayoutService(
      MockClient(
        (_) async => http.Response(
          jsonEncode({
            'key': 'client_profile',
            'title': 'Perfil',
            'version': 9,
            'schemaVersion': HomeLayout.supportedSchemaVersion,
            'minAppVersion': '1.2.0',
            'source': 'db',
            'blocks': [],
          }),
          200,
        ),
      ),
      requireDatabaseLayouts: false,
    );
    addTearDown(service.dispose);

    final layout = await service.loadScreen('client_profile');

    expect(layout.source, 'default');
    expect(layout.version, 0);
  });

  test(
    'offline client fallback exposes the same enabled payment methods as server',
    () async {
      final service = LayoutService(
        MockClient((_) async => http.Response('unavailable', 503)),
        requireDatabaseLayouts: false,
      );
      addTearDown(service.dispose);

      final layout = await service.loadHome('CLIENT');
      final paymentBlock = layout.blocks.singleWhere(
        (block) => block.type == 'payment_selector',
      );
      final rideOptionsBlock = layout.blocks.singleWhere(
        (block) => block.type == 'ride_options',
      );
      final methods = paymentBlock.props['methods'] as List;
      final rideOptions = rideOptionsBlock.props['options'] as List;

      expect(paymentBlock.props['defaultMethod'], 'PIX');
      expect(methods.map((method) => (method as Map)['key']).toList(), [
        'DIRECT',
        'PIX',
        'CARD',
        'CASH',
      ]);
      expect(
        methods.every((method) => (method as Map)['enabled'] == true),
        isTrue,
      );
      expect(rideOptions.map((option) => (option as Map)['color']).toList(), [
        '#111111',
        '#6B6B6B',
      ]);
    },
  );
}
