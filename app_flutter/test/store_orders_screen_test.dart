import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/screens/client/store_orders_screen.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/theme/app_appearance.dart';

void main() {
  testWidgets('cancels an order and returns to its store after five seconds', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(405, 868);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = AuthProvider();
    addTearDown(auth.dispose);
    final requestPaths = <String>[];
    var cancelled = false;
    final service = StoreService(
      client: MockClient((request) async {
        requestPaths.add(request.url.path);
        if (request.url.path.endsWith('/client/store-orders/order-1/cancel')) {
          cancelled = true;
          return http.Response(
            jsonEncode({'status': 'CANCELLED', 'paymentStatus': 'UNPAID'}),
            200,
          );
        }
        if (request.url.path.endsWith('/client/store-orders')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'order-1',
                'status': cancelled ? 'CANCELLED' : 'PENDING',
                'storeName': 'VITTA FARMA POPULAR',
                'totalCents': 3500,
                'createdAt': '2026-11-16T12:00:00.000Z',
                'deliveryMethod': 'DELIVERY',
                'deliveryFeeCents': 600,
                'paymentMethod': 'CARD_ON_DELIVERY',
                'paymentStatus': 'UNPAID',
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith(
          '/client/store-orders/order-1/tracking',
        )) {
          return http.Response(
            jsonEncode({
              'id': 'order-1',
              'status': cancelled ? 'CANCELLED' : 'PENDING',
              'deliveryMethod': 'DELIVERY',
              'deliveryAddress': 'Av. Pedro Neiva de Santana, 14',
              'totalCents': 3500,
              'deliveryFeeCents': 600,
              'paymentMethod': 'CARD_ON_DELIVERY',
              'paymentStatus': 'UNPAID',
              'createdAt': '2026-11-16T12:00:00.000Z',
              'canCancel': false,
              'store': {
                'name': 'VITTA FARMA POPULAR - FARMÁCIA 24HS',
                'slug': 'vitta-farma-popular',
                'lat': null,
                'lng': null,
                'address': 'Av. Pedro Neiva de Santana, 14',
                'imageUrl': null,
              },
              'destination': {'lat': null, 'lng': null},
              'items': [],
            }),
            200,
          );
        }
        throw StateError('Unexpected store request: ${request.url}');
      }),
      tokenProvider: () => 'client-token',
    );
    addTearDown(service.dispose);
    final router = GoRouter(
      initialLocation: '/client/store-orders',
      routes: [
        GoRoute(
          path: '/client/store-orders',
          builder: (context, state) => StoreOrdersScreen(storeService: service),
        ),
        GoRoute(
          path: '/loja/:slug',
          builder: (context, state) =>
              Text('Loja ${state.pathParameters['slug']}'),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: MaterialApp.router(
          theme: AppAppearance.buildTheme(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      requestPaths,
      containsAll([
        '/api/v1/client/store-orders',
        '/api/v1/client/store-orders/order-1/tracking',
      ]),
    );
    expect(find.text('Aguardando a loja'), findsOneWidget);
    expect(find.textContaining('Não foi possível atualizar'), findsNothing);
    expect(find.text('Itens do pedido'), findsNothing);
    final cancelButton = find.widgetWithText(TextButton, 'Cancelar pedido');
    expect(cancelButton, findsOneWidget);
    expect(
      tester.getRect(cancelButton).bottom,
      lessThan(tester.view.physicalSize.height - 80),
    );

    await tester.tap(cancelButton);
    await tester.pumpAndSettle();

    expect(find.text('Cancelar pedido?'), findsOneWidget);
    expect(
      tester.getCenter(find.byKey(const ValueKey('app-dialog-content'))).dy,
      closeTo(tester.view.physicalSize.height / 2, 1),
    );

    await tester.tap(find.text('Cancelar pedido').last);
    await tester.pumpAndSettle();

    expect(find.text('CANCELADO'), findsOneWidget);
    expect(find.text('Este pedido foi cancelado.'), findsOneWidget);
    expect(find.text('Voltando para a loja em 5 s'), findsOneWidget);
    expect(find.text('Voltar para loja agora'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(find.text('Loja vitta-farma-popular'), findsOneWidget);
  });
}
