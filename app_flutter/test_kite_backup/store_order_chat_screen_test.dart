import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/store_order_chat_screen.dart';

void main() {
  testWidgets('matches the ride chat typography, colors, and layout', (
    tester,
  ) async {
    final service = StoreService(
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(
          request.url.path,
          endsWith('/store-orders/order-1/chat/store/messages'),
        );
        return http.Response(
          jsonEncode({
            'canSend': true,
            'messages': [
              {
                'id': 'message-1',
                'channel': 'STORE',
                'senderUserId': 'store-1',
                'senderRole': 'STORE',
                'body': 'Seu pedido está em preparo.',
                'createdAt': '2026-11-21T12:00:00.000Z',
                'mine': false,
              },
              {
                'id': 'message-2',
                'channel': 'STORE',
                'senderUserId': 'client-1',
                'senderRole': 'CLIENT',
                'body': 'Obrigado!',
                'createdAt': '2026-11-21T12:01:00.000Z',
                'mine': true,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
      tokenProvider: () => 'client-token',
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppAppearance.buildTheme(),
        home: StoreOrderChatScreen(
          service: service,
          orderId: 'order-1',
          channel: 'store',
          title: 'Restaurante',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('store-order-chat-header')),
      findsOneWidget,
    );
    expect(find.text('Restaurante'), findsOneWidget);
    expect(find.text('Conversa do pedido'), findsOneWidget);
    expect(find.byTooltip('Atualizar conversa'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('store-order-chat-composer')),
      findsOneWidget,
    );

    final bubble = tester.widget<Container>(
      find.byKey(const ValueKey('store-order-chat-message-message-1')),
    );
    final decoration = bubble.decoration! as BoxDecoration;
    expect(decoration.color, AppAppearance.colorFFF0F0F0);
    expect(
      decoration.borderRadius,
      const BorderRadius.only(
        topLeft: Radius.circular(AppAppearance.radiusXLarge),
        topRight: Radius.circular(AppAppearance.radiusXLarge),
        bottomLeft: Radius.circular(AppAppearance.radiusTightest),
        bottomRight: Radius.circular(AppAppearance.radiusXLarge),
      ),
    );

    final message = tester.widget<Text>(
      find.text('Seu pedido está em preparo.'),
    );
    expect(message.style?.color, AppAppearance.colorFF262626);
    expect(message.style?.fontSize, AppAppearance.fontSizeBodyCompact);
    expect(message.style?.height, 1.35);
  });
}
