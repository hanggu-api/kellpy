import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/models/home_layout.dart';
import 'package:flowai/services/layout_service.dart';

void main() {
  test('keeps enabled Pix visible first when a saved layout omits it', () {
    const methods = [
      RideOption(
        key: 'CARD',
        label: 'Cartão na Point',
        icon: 'credit_card',
        color: Color(0xFF1565C0),
      ),
      RideOption(
        key: 'CASH',
        label: 'Dinheiro',
        icon: 'payments',
        color: Color(0xFF2E7D32),
      ),
      RideOption(
        key: 'MP_CHECKOUT',
        label: 'Cartão online',
        icon: 'credit_card',
        color: Color(0xFF1565C0),
      ),
    ];

    final available = RideOption.prioritizePixPaymentOption(
      methods,
      enabled: true,
    );

    expect(available.map((method) => method.key), [
      'PIX',
      'CARD',
      'CASH',
      'MP_CHECKOUT',
    ]);
    expect(available.first.label, 'Pix');
    expect(available.first.icon, 'pix');
  });

  test('does not expose Pix when the backend has it disabled', () {
    const methods = [
      RideOption(
        key: 'CASH',
        label: 'Dinheiro',
        icon: 'payments',
        color: Color(0xFF2E7D32),
      ),
    ];

    final available = RideOption.prioritizePixPaymentOption(
      methods,
      enabled: false,
    );

    expect(available.map((method) => method.key), ['CASH']);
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
      );
      addTearDown(service.dispose);

      final layout = await service.loadScreen('client_wallet');

      expect(layout.source, 'default');
      expect(layout.title, 'Carteira');
      expect(layout.blocks.first.title, 'Carteira');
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

  test(
    'offline provider fallback matches server blocks and offer modal defaults',
    () async {
      final service = LayoutService(
        MockClient((_) async => http.Response('unavailable', 503)),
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
    'offline client fallback exposes the same enabled payment methods as server',
    () async {
      final service = LayoutService(
        MockClient((_) async => http.Response('unavailable', 503)),
      );
      addTearDown(service.dispose);

      final layout = await service.loadHome('CLIENT');
      final paymentBlock = layout.blocks.singleWhere(
        (block) => block.type == 'payment_selector',
      );
      final methods = paymentBlock.props['methods'] as List;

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
    },
  );
}
