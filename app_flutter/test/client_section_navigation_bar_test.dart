import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flowai/models/store.dart';
import 'package:flowai/models/user_model.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/place_group_config.dart';
import 'package:flowai/widgets/client_section_navigation_bar.dart';
import 'package:flowai/widgets/remote_asset_image.dart';

Finder _remoteAssetImage(String assetPath) => find.byWidgetPredicate(
  (widget) => widget is RemoteAssetImage && widget.assetPath == assetPath,
);

void main() {
  testWidgets('resumes without listening to auth from a lifecycle callback', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/client/home',
      routes: [
        GoRoute(
          path: '/client/home',
          builder: (context, state) => Scaffold(
            body: const SizedBox.shrink(),
            bottomNavigationBar: ClientSectionNavigationBar(
              currentLocation: state.uri.toString(),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      Provider<AuthProvider?>.value(
        value: null,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('uses the car illustration for the car request destination', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/client/home?rideRequest=carro',
      routes: [
        GoRoute(
          path: '/client/home',
          builder: (context, state) => Scaffold(
            body: const SizedBox.shrink(),
            bottomNavigationBar: ClientSectionNavigationBar(
              currentLocation: state.uri.toString(),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(_remoteAssetImage('assets/icon/icone2/carro.webp'), findsOneWidget);
  });

  testWidgets('navigates between all client sections', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      initialLocation: '/client/home',
      routes: [
        for (final section in [
          ('/client/home', 'Home do cliente'),
          ('/client/explore', 'Explorar do cliente'),
          ('/client/pharmacies', 'Busca de medicamentos'),
          ('/client/store-orders', 'Pedidos do cliente'),
          ('/client/food', 'Comida do cliente'),
          ('/cart', 'Sacola do cliente'),
          ('/client/profile', 'Perfil do cliente'),
        ])
          GoRoute(
            path: section.$1,
            builder: (context, state) => Scaffold(
              body: Center(child: Text(section.$2)),
              bottomNavigationBar: ClientSectionNavigationBar(
                currentLocation: state.uri.toString(),
              ),
            ),
          ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Home do cliente'), findsOneWidget);
    expect(find.text('Pedir carro'), findsOneWidget);
    expect(find.text('Remédio'), findsOneWidget);
    expect(find.text('Sacola'), findsNothing);
    expect(find.text('Comida'), findsOneWidget);
    expect(find.text('Pedidos'), findsNothing);
    expect(find.text('Favoritos'), findsNothing);
    expect(find.text('Conta'), findsNothing);
    expect(_remoteAssetImage('assets/icon/icone2/carro.webp'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is RemoteAssetImage &&
            widget.assetPath == 'assets/icon/icone2/comida-rapida.webp',
      ),
      findsOneWidget,
    );
    final foodIcon = tester.widget<RemoteAssetImage>(
      _remoteAssetImage('assets/icon/icone2/comida-rapida.webp'),
    );
    expect(foodIcon.fallbackToLocal, isTrue);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is RemoteAssetImage &&
            widget.assetPath == 'assets/icon/icone2/sacolas-de-compras.webp',
      ),
      findsNothing,
    );
    expect(
      _remoteAssetImage('assets/icon/icone2/remedio.webp'),
      findsOneWidget,
    );

    await tester.tap(find.text('Explorar'));
    await tester.pumpAndSettle();
    expect(find.text('Explorar do cliente'), findsOneWidget);

    await tester.tap(find.text('Remédio'));
    await tester.pumpAndSettle();
    expect(find.text('Busca de medicamentos'), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      3,
    );

    tester
        .widget<NavigationBar>(find.byType(NavigationBar))
        .onDestinationSelected!(4);
    await tester.pumpAndSettle();
    expect(find.text('Comida do cliente'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('client-overflow-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Conta'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('client-overflow-item-/client/pharmacies')),
      findsOneWidget,
    );
    expect(find.text('Remédio'), findsNWidgets(2));
    await tester.tap(find.text('Conta'));
    await tester.pumpAndSettle();
    expect(find.text('Perfil do cliente'), findsOneWidget);

    await tester.tap(find.text('Início'));
    await tester.pumpAndSettle();
    expect(find.text('Home do cliente'), findsOneWidget);

    await tester.tap(find.text('Pedir carro'));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/client/home');
    expect(router.state.uri.queryParameters['rideRequest'], 'carro');
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      2,
    );
  });

  testWidgets('shows all client destinations vertically in overflow menu', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/client/home',
      routes: [
        for (final route in [
          '/client/home',
          '/client/explore',
          '/client/pharmacies',
          '/client/food',
          '/client/profile',
        ])
          GoRoute(
            path: route,
            builder: (context, state) => Scaffold(
              body: const SizedBox.shrink(),
              bottomNavigationBar: ClientSectionNavigationBar(
                currentLocation: state.uri.toString(),
              ),
            ),
          ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('client-overflow-menu')));
    await tester.pumpAndSettle();

    final menuItems = [
      ('/client/home', 'Início'),
      ('/client/explore', 'Explorar'),
      ('/client/home?rideRequest=carro', 'Pedir carro'),
      ('/client/pharmacies', 'Remédio'),
      ('/client/food', 'Comida'),
      ('/client/profile', 'Conta'),
    ];
    expect(find.byType(PopupMenuItem<String>), findsNWidgets(menuItems.length));
    for (final (route, label) in menuItems) {
      final item = find.byKey(ValueKey('client-overflow-item-$route'));
      expect(item, findsOneWidget);
      expect(
        find.descendant(of: item, matching: find.text(label)),
        findsOneWidget,
      );
    }

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('client-overflow-item-/client/food')),
        matching: find.text('Comida'),
      ),
    );
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/client/food');
  });

  testWidgets('opens the food section from a restaurant feed', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final cart = StoreCart();
    addTearDown(cart.dispose);
    cart.addProduct(
      storeKey: 'restaurant-1',
      storeName: 'Restaurante',
      storePhone: null,
      product: const PlaceCatalogItem(
        name: 'Prato',
        description: '',
        image: '',
        price: 'R\$ 20,00',
        category: 'food',
      ),
      selectedOptions: const [],
      quantity: 1,
      note: '',
    );
    await cart.flushPendingChanges();
    final router = GoRouter(
      initialLocation: '/client/food-feed/restaurant-1',
      routes: [
        GoRoute(
          path: '/client/food-feed/:placeId',
          builder: (_, _) => Scaffold(
            body: const Text('Feed do restaurante'),
            bottomNavigationBar: const ClientSectionNavigationBar(
              currentLocation: '/client/food',
              hideBagDestination: true,
            ),
          ),
        ),
        GoRoute(
          path: '/client/food',
          builder: (context, state) => Scaffold(
            body: const Text('Lojas de comida'),
            bottomNavigationBar: ClientSectionNavigationBar(
              currentLocation: state.uri.toString(),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sacola'), findsNothing);
    tester
        .widget<NavigationBar>(find.byType(NavigationBar))
        .onDestinationSelected!(3);
    await tester.pumpAndSettle();

    expect(find.text('Lojas de comida'), findsOneWidget);
  });

  testWidgets(
    'switches the empty-cart medicine tab to the bag as items change',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final cart = StoreCart();
      addTearDown(cart.dispose);
      final router = GoRouter(
        initialLocation: '/client/home',
        routes: [
          for (final section in [
            ('/client/home', 'Home do cliente'),
            ('/client/pharmacies', 'Busca de medicamentos'),
            ('/cart', 'Sacola do cliente'),
          ])
            GoRoute(
              path: section.$1,
              builder: (context, state) => Scaffold(
                body: Center(child: Text(section.$2)),
                bottomNavigationBar: ClientSectionNavigationBar(
                  currentLocation: state.uri.toString(),
                ),
              ),
            ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: cart,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Remédio'), findsOneWidget);

      cart.addProduct(
        storeKey: 'pharmacy-1',
        storeName: 'Farmácia',
        storePhone: null,
        product: const PlaceCatalogItem(
          name: 'Medicamento',
          description: '',
          image: '',
          price: 'R\$ 0,00',
          category: 'pharmacy',
        ),
        selectedOptions: const [],
        quantity: 1,
        note: '',
      );
      await cart.flushPendingChanges();
      await tester.pumpAndSettle();

      expect(find.text('Sacola'), findsOneWidget);
      expect(find.text('Remédio'), findsNothing);

      await tester.tap(find.text('Sacola'));
      await tester.pumpAndSettle();
      expect(find.text('Sacola do cliente'), findsOneWidget);

      cart.clear();
      await cart.flushPendingChanges();
      await tester.pumpAndSettle();
      expect(find.text('Remédio'), findsOneWidget);
      expect(find.text('Sacola'), findsNothing);
    },
  );

  testWidgets('replaces navigation tabs with the active order status', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/client/home',
      routes: [
        for (final section in [
          ('/client/home', 'Home do cliente'),
          ('/client/explore', 'Explorar do cliente'),
          ('/client/store-orders', 'Pedidos do cliente'),
          ('/client/pharmacies', 'Busca de medicamentos'),
        ])
          GoRoute(
            path: section.$1,
            builder: (context, state) => Scaffold(
              body: Center(child: Text(section.$2)),
              bottomNavigationBar: ClientSectionNavigationBar(
                currentLocation: state.uri.toString(),
                hasActiveStoreOrder: true,
                activeStoreOrderStatus: 'PREPARING',
              ),
            ),
          ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('Em preparo'), findsOneWidget);
    expect(find.text('Início'), findsOneWidget);
    expect(find.text('Explorar'), findsOneWidget);
    expect(find.text('Pedir carro'), findsNothing);
    expect(find.text('Sacola'), findsNothing);
    expect(find.text('Comida'), findsNothing);
    expect(find.byKey(const ValueKey('client-overflow-menu')), findsNothing);
    final activeOrderButton = tester.widget<FilledButton>(
      find.byKey(const ValueKey('client-active-order-action')),
    );
    expect(
      activeOrderButton.style?.backgroundColor?.resolve({}),
      AppAppearance.origem,
    );
    expect(
      activeOrderButton.style?.foregroundColor?.resolve({}),
      AppAppearance.paletteWhite,
    );
    expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('client-explore-shortcut')));
    await tester.pumpAndSettle();
    expect(find.text('Explorar do cliente'), findsOneWidget);
    expect(find.text('Em preparo'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('client-active-order-action')));
    await tester.pumpAndSettle();
    expect(find.text('Pedidos do cliente'), findsOneWidget);
  });

  testWidgets('active order status replaces a stale cart checkout action', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/client/home',
      routes: [
        for (final section in [
          ('/client/home', 'Home do cliente'),
          ('/client/explore', 'Explorar do cliente'),
          ('/client/store-orders', 'Pedidos do cliente'),
        ])
          GoRoute(
            path: section.$1,
            builder: (context, state) => Scaffold(
              body: Center(child: Text(section.$2)),
              bottomNavigationBar: ClientSectionNavigationBar(
                currentLocation: state.uri.toString(),
                hasActiveStoreOrder: true,
                activeStoreOrderStatus: 'PREPARING',
                checkoutAction: FilledButton(
                  onPressed: () {},
                  child: const Text('Ver sacola · 3 itens'),
                ),
              ),
            ),
          ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('Em preparo'), findsOneWidget);
    expect(find.text('Ver sacola · 3 itens'), findsNothing);
    expect(find.text('Explorar'), findsOneWidget);
    expect(find.text('Pedir carro'), findsNothing);
    expect(find.text('Sacola'), findsNothing);
    expect(find.text('Comida'), findsNothing);
    expect(find.byKey(const ValueKey('client-overflow-menu')), findsNothing);
    final bagIcon = tester.widget<RemoteAssetImage>(
      find.byWidgetPredicate(
        (widget) =>
            widget is RemoteAssetImage &&
            widget.assetPath == 'assets/icon/icone2/sacolas-de-compras.webp',
      ),
    );
    expect(bagIcon.width, lessThan(36));
    expect(bagIcon.height, lessThan(36));

    await tester.tap(find.byKey(const ValueKey('client-active-order-action')));
    await tester.pumpAndSettle();
    expect(find.text('Pedidos do cliente'), findsOneWidget);
  });

  testWidgets('replaces navigation tabs with Home and checkout action', (
    tester,
  ) async {
    var checkoutPressed = false;
    final router = GoRouter(
      initialLocation: '/client/explore',
      routes: [
        GoRoute(
          path: '/client/explore',
          builder: (context, state) => Scaffold(
            body: const Text('Explorar do cliente'),
            bottomNavigationBar: ClientSectionNavigationBar(
              currentLocation: state.uri.toString(),
              checkoutAction: FilledButton(
                onPressed: () => checkoutPressed = true,
                child: const Text('Ver sacola · 1 item'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/client/home',
          builder: (_, _) => const Scaffold(body: Text('Home do cliente')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('Ver sacola · 1 item'), findsOneWidget);
    expect(find.text('Início'), findsOneWidget);
    expect(find.text('Explorar'), findsNothing);
    expect(find.text('Pedir carro'), findsNothing);
    expect(find.text('Pedidos'), findsNothing);
    expect(find.text('Pedir remédio'), findsNothing);
    expect(find.text('Comida rápida'), findsNothing);
    expect(find.text('Conta'), findsNothing);
    expect(find.byKey(const ValueKey('client-overflow-menu')), findsNothing);

    await tester.tap(find.text('Ver sacola · 1 item'));
    await tester.pump();
    expect(checkoutPressed, isTrue);

    await tester.tap(find.byKey(const ValueKey('client-home-shortcut')));
    await tester.pumpAndSettle();
    expect(find.text('Home do cliente'), findsOneWidget);
  });

  testWidgets(
    'waits for an active order request before disposing its service',
    (tester) async {
      final service = _PendingOrdersStoreService();
      final auth = _AuthenticatedClientProvider();
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: auth,
          child: MaterialApp(
            home: Scaffold(
              bottomNavigationBar: ClientSectionNavigationBar(
                currentLocation: '/client/home',
                storeServiceFactory: (_) => service,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(service.requests, hasLength(1));

      await tester.pump(const Duration(seconds: 10));
      expect(service.requests, hasLength(1));

      await tester.pumpWidget(const SizedBox.shrink());
      expect(service.disposeCount, 0);

      service.requests.single.complete(const <CustomerStoreOrder>[]);
      await tester.pump();
      await tester.pump();
      expect(service.disposeCount, 1);
    },
  );
}

class _AuthenticatedClientProvider extends AuthProvider {
  @override
  User? get user => User(
    id: 'test-client',
    name: 'Cliente de teste',
    role: 'CLIENT',
    active: true,
    createdAt: DateTime(2026),
  );

  @override
  String? get token => 'test-token';
}

class _PendingOrdersStoreService extends StoreService {
  _PendingOrdersStoreService()
    : super(
        client: MockClient((_) async {
          return http.Response('{}', 200);
        }),
      );

  final List<Completer<List<CustomerStoreOrder>>> requests = [];
  int disposeCount = 0;

  @override
  Future<List<CustomerStoreOrder>> getCustomerStoreOrders() {
    final request = Completer<List<CustomerStoreOrder>>();
    requests.add(request);
    return request.future;
  }

  @override
  void dispose() {
    disposeCount++;
    super.dispose();
  }
}
