import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/screens/client/store_orders_screen.dart';
import 'package:flowai/services/layout_service.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/client_section_navigation_bar.dart';
import 'package:flowai/widgets/osm_map.dart';
import 'package:flowai/widgets/payment_method_info.dart';
import 'package:flowai/widgets/ride_radar_find_button.dart';
import 'package:flowai/widgets/store_order_progress_timeline.dart';

void main() {
  testWidgets('cancels an order and returns to its store after five seconds', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(405, 868);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = AuthProvider();
    addTearDown(auth.dispose);
    final requestPaths = <String>[];
    var currentStatus = 'PENDING';
    final service = StoreService(
      client: MockClient((request) async {
        requestPaths.add(request.url.path);
        if (request.url.path.endsWith('/client/store-orders/order-1/cancel')) {
          currentStatus = 'CANCELLED';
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
                'status': currentStatus,
                'storeName': 'Smille Foods',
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
              'status': currentStatus,
              'deliveryMethod': 'DELIVERY',
              'deliveryAddress': 'Av. Pedro Neiva de Santana, 14',
              'totalCents': 3500,
              'deliveryFeeCents': 600,
              'paymentMethod': 'CARD_ON_DELIVERY',
              'paymentStatus': 'UNPAID',
              'createdAt': '2026-11-16T12:00:00.000Z',
              'canCancel': true,
              'store': {
                'name': 'Smille Foods',
                'slug': 'smille-foods',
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
    final layoutRequests = <http.Request>[];
    final layoutService = LayoutService(
      MockClient((request) async {
        layoutRequests.add(request);
        return http.Response(
          jsonEncode({
            'key': 'client_store_orders',
            'title': 'Pedidos',
            'version': 2,
            'schemaVersion': 2,
            'source': 'db',
            'blocks': [],
            'document': {
              'type': 'column',
              'props': {'crossAxisAlignment': 'stretch'},
              'children': [
                for (final slot in [
                  'store_order_status',
                  'store_order_summary',
                  'store_profile',
                  'store_order_conversations',
                  'store_order_details',
                ])
                  {
                    'type': 'native_slot',
                    'props': {'name': slot},
                  },
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
      tokenProvider: () => 'client-token',
    );
    addTearDown(layoutService.dispose);
    final router = GoRouter(
      initialLocation: '/client/store-orders',
      routes: [
        ShellRoute(
          builder: (context, state, child) => child,
          routes: [
            GoRoute(
              path: '/client/home',
              builder: (context, state) => Scaffold(
                body: const Text('Início do cliente'),
                bottomNavigationBar: ClientSectionNavigationBar(
                  currentLocation: state.uri.toString(),
                  hasActiveStoreOrder: true,
                  activeStoreOrderStatus: 'PENDING',
                ),
              ),
            ),
            GoRoute(
              path: '/client/store-orders',
              builder: (context, state) => StoreOrdersScreen(
                storeService: service,
                layoutService: layoutService,
              ),
            ),
            GoRoute(
              path: '/loja/:slug',
              builder: (context, state) =>
                  Text('Loja ${state.pathParameters['slug']}'),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: MaterialApp.router(
          theme: AppAppearance.buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child ?? const SizedBox.shrink(),
          ),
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
    expect(layoutRequests, hasLength(1));
    expect(layoutRequests.single.url.path, endsWith('/layout/screen'));
    expect(
      layoutRequests.single.url.queryParameters['key'],
      'client_store_orders',
    );
    expect(find.byType(StoreOrderProgressTimeline), findsOneWidget);
    expect(find.text('Acompanhamento'), findsNothing);
    expect(find.text('Aguardando resposta da loja'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('store-order-tracking-home')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('store-order-tracking-home')));
    await tester.pumpAndSettle();
    expect(find.text('Início do cliente'), findsOneWidget);
    expect(find.text('Aguardando'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('client-active-order-action')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('client-active-order-action')));
    await tester.pumpAndSettle();
    expect(find.byType(StoreOrderProgressTimeline), findsOneWidget);
    final screenCenterX =
        tester.view.physicalSize.width / tester.view.devicePixelRatio / 2;
    expect(find.text('Aguardando resposta da loja'), findsOneWidget);
    expect(find.text('Pedido recebido'), findsOneWidget);
    final trackingSheet = tester.widget<DraggableScrollableSheet>(
      find.byType(DraggableScrollableSheet),
    );
    expect(trackingSheet.initialChildSize, 0.48);
    expect(trackingSheet.snapSizes, const [0.48, 0.88]);
    expect(
      find.text('Aguardando a localização da loja para exibir o mapa.'),
      findsOneWidget,
    );
    final orderSummaryTop = tester.getTopLeft(find.text('Seu pedido')).dy;
    final totalFinder = find.text('Valor R\$ 35,00');
    final orderTotalTop = tester.getTopLeft(totalFinder).dy;
    final totalWidget = tester.widget<Text>(totalFinder);
    expect(totalWidget.style?.color, AppAppearance.paletteGreen);
    expect(find.text('Maquininha'), findsOneWidget);
    expect(find.byType(PaymentMachineIcon), findsOneWidget);
    expect(tester.getCenter(totalFinder).dx, lessThan(screenCenterX));
    expect(
      tester.getCenter(find.byType(PaymentMachineIcon)).dx,
      greaterThan(screenCenterX),
    );
    final storeTop = tester.getTopLeft(find.text('Smille Foods')).dy;
    final conversationsTop = tester
        .getTopLeft(find.text('Conversar com a loja'))
        .dy;
    expect(orderSummaryTop, lessThan(storeTop));
    expect(storeTop, lessThan(orderTotalTop));
    expect(storeTop, lessThan(conversationsTop));
    expect(orderTotalTop, lessThan(conversationsTop));

    await tester.dragFrom(const Offset(200, 800), const Offset(0, -500));
    await tester.pumpAndSettle();
    final storeChatButton = find.byKey(
      const ValueKey('store-order-chat-store'),
    );
    await tester.ensureVisible(storeChatButton);
    await tester.pumpAndSettle();
    final pendingChatButton = tester.widget<TextButton>(storeChatButton);
    expect(pendingChatButton.onPressed, isNotNull);
    expect(find.text('Disponível após o aceite da loja.'), findsNothing);
    expect(find.textContaining('Não foi possível atualizar'), findsNothing);
    expect(find.text('Itens do pedido'), findsNothing);

    currentStatus = 'ACCEPTED';
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    expect(find.text('Pedido recebido'), findsOneWidget);
    final acceptedChatButton = tester.widget<TextButton>(storeChatButton);
    expect(acceptedChatButton.onPressed, isNotNull);

    currentStatus = 'PENDING';
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(200, 800), const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.ensureVisible(storeChatButton);
    await tester.pumpAndSettle();
    final cancelButton = find.byKey(
      const ValueKey('store-order-cancel-button'),
    );
    expect(cancelButton, findsOneWidget);
    expect(tester.getCenter(storeChatButton).dx, closeTo(screenCenterX, 1));
    expect(tester.getCenter(cancelButton).dx, closeTo(screenCenterX, 1));
    final cancelWidget = tester.widget<TextButton>(cancelButton);
    expect(
      cancelWidget.style?.foregroundColor?.resolve({}),
      AppAppearance.appRed,
    );
    await tester.ensureVisible(cancelButton);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(cancelButton).dy,
      greaterThan(tester.getRect(storeChatButton).bottom),
      reason: 'the cancel button must appear below the store chat action',
    );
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
    expect(find.text('Ver conversa'), findsOneWidget);
    expect(find.text('Voltando para a loja em 5 s'), findsOneWidget);
    expect(find.text('Voltar para loja agora'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(find.text('Loja smille-foods'), findsOneWidget);
  });

  testWidgets('offers the courier radar during an active delivery', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(405, 868);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = AuthProvider();
    addTearDown(auth.dispose);
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/client/store-orders')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'delivery-order',
                'status': 'OUT_FOR_DELIVERY',
                'storeName': 'Smille Foods',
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
          '/client/store-orders/delivery-order/tracking',
        )) {
          return http.Response(
            jsonEncode({
              'id': 'delivery-order',
              'status': 'OUT_FOR_DELIVERY',
              'deliveryMethod': 'DELIVERY',
              'deliveryAddress': 'Av. Pedro Neiva de Santana, 14',
              'totalCents': 3500,
              'deliveryFeeCents': 600,
              'paymentMethod': 'CARD_ON_DELIVERY',
              'paymentStatus': 'UNPAID',
              'createdAt': '2026-11-16T12:00:00.000Z',
              'canCancel': false,
              'store': {'name': 'Smille Foods', 'lat': null, 'lng': null},
              'destination': {'lat': null, 'lng': null},
              'items': [],
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/delivery-order/delivery-pin')) {
          return http.Response(jsonEncode({'deliveryPin': '1234'}), 200);
        }
        throw StateError('Unexpected store request: ${request.url}');
      }),
      tokenProvider: () => 'client-token',
    );
    addTearDown(service.dispose);
    final layoutService = LayoutService(
      MockClient(
        (_) async => http.Response(
          jsonEncode({
            'key': 'client_store_orders',
            'title': 'Pedidos',
            'version': 2,
            'schemaVersion': 2,
            'source': 'db',
            'blocks': [],
            'document': {
              'type': 'column',
              'props': {'crossAxisAlignment': 'stretch'},
              'children': [
                for (final slot in [
                  'store_order_status',
                  'store_order_summary',
                  'store_profile',
                  'store_order_conversations',
                  'store_order_details',
                ])
                  {
                    'type': 'native_slot',
                    'props': {'name': slot},
                  },
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
      tokenProvider: () => 'client-token',
    );
    addTearDown(layoutService.dispose);

    final router = GoRouter(
      initialLocation: '/client/store-orders',
      routes: [
        GoRoute(
          path: '/client/store-orders',
          builder: (context, state) => StoreOrdersScreen(
            initialOrderId: 'delivery-order',
            storeService: service,
            layoutService: layoutService,
          ),
        ),
        GoRoute(
          path: '/client/store-delivery-radar/:id',
          builder: (context, state) => Scaffold(
            body: Text('Radar do pedido ${state.pathParameters['id']}'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: MaterialApp.router(
          theme: AppAppearance.buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child ?? const SizedBox.shrink(),
          ),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Localizar entrega'), findsOneWidget);
    expect(find.byType(RideRadarLocateIcon), findsOneWidget);
    expect(
      find.byKey(const ValueKey('store-order-locate-courier')),
      findsOneWidget,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('store-order-locate-courier')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('store-order-locate-courier')));
    await tester.pumpAndSettle();
    expect(find.text('Radar do pedido delivery-order'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens the requested order after checkout', (tester) async {
    tester.view.physicalSize = const Size(405, 868);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = AuthProvider();
    addTearDown(auth.dispose);
    final requestPaths = <String>[];
    final service = StoreService(
      client: MockClient((request) async {
        requestPaths.add(request.url.path);
        if (request.url.path.endsWith('/client/store-orders')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'older-order',
                'status': 'PENDING',
                'storeName': 'Loja antiga',
                'totalCents': 1500,
                'createdAt': '2026-11-15T12:00:00.000Z',
                'deliveryMethod': 'DELIVERY',
                'deliveryFeeCents': 300,
                'paymentMethod': 'CASH_ON_DELIVERY',
                'paymentStatus': 'UNPAID',
              },
              {
                'id': 'new-order',
                'status': 'PENDING',
                'storeName': 'Farmácia Central',
                'totalCents': 2500,
                'createdAt': '2026-11-16T12:00:00.000Z',
                'deliveryMethod': 'DELIVERY',
                'deliveryFeeCents': 500,
                'paymentMethod': 'CASH_ON_DELIVERY',
                'paymentStatus': 'UNPAID',
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith(
          '/client/store-orders/new-order/tracking',
        )) {
          return http.Response(
            jsonEncode({
              'id': 'new-order',
              'status': 'PENDING',
              'deliveryMethod': 'DELIVERY',
              'deliveryAddress': 'Rua das Flores, 15',
              'totalCents': 2500,
              'deliveryFeeCents': 500,
              'paymentMethod': 'CASH_ON_DELIVERY',
              'paymentStatus': 'UNPAID',
              'createdAt': '2026-11-16T12:00:00.000Z',
              'canCancel': true,
              'store': {
                'name': 'Farmácia Central',
                'slug': 'farmacia-central',
                'lat': -5.5,
                'lng': -47.4,
                'address': 'Centro',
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
    final layoutService = LayoutService(
      MockClient(
        (_) async => http.Response(
          jsonEncode({
            'key': 'client_store_orders',
            'title': 'Pedidos',
            'version': 2,
            'schemaVersion': 2,
            'source': 'db',
            'blocks': [],
            'document': {
              'type': 'column',
              'props': {'crossAxisAlignment': 'stretch'},
              'children': [
                for (final slot in [
                  'store_order_status',
                  'store_order_summary',
                  'store_profile',
                  'store_order_conversations',
                  'store_order_details',
                ])
                  {
                    'type': 'native_slot',
                    'props': {'name': slot},
                  },
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
      tokenProvider: () => 'client-token',
    );
    addTearDown(layoutService.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: MaterialApp(
          theme: AppAppearance.buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child ?? const SizedBox.shrink(),
          ),
          home: StoreOrdersScreen(
            initialOrderId: 'new-order',
            storeService: service,
            layoutService: layoutService,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      requestPaths,
      contains('/api/v1/client/store-orders/new-order/tracking'),
    );
    expect(
      requestPaths.where((path) => path.endsWith('/tracking')),
      hasLength(1),
    );
    expect(find.text('Aguardando resposta da loja'), findsOneWidget);
    final trackingMap = tester.widget<OsmMap>(find.byType(OsmMap));
    expect(trackingMap.fitPoints, isEmpty);
    expect(trackingMap.cameraFollowPosition, const LatLng(-5.5, -47.4));
    expect(trackingMap.cameraFollowZoom, homeMapMaxZoom);
    expect(trackingMap.controller.camera.zoom, closeTo(homeMapMaxZoom, 0.01));
    expect(
      trackingMap.fitPadding.bottom,
      closeTo(tester.view.physicalSize.height * 0.48, 1),
    );
    expect(trackingMap.cameraFollowPadding, trackingMap.fitPadding);
    expect(
      find.byKey(const ValueKey('map-store-identity-card')),
      findsOneWidget,
    );
    expect(find.text('Farmácia Central'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
