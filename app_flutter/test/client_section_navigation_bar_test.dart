import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flowai/services/store_cart.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/place_group_config.dart';
import 'package:flowai/widgets/client_section_navigation_bar.dart';
import 'package:flowai/widgets/remote_asset_image.dart';

void main() {
  testWidgets('uses the GPS illustration for the car request destination', (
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

    expect(
      find.image(const AssetImage('assets/icon/gps_14397514.png')),
      findsOneWidget,
    );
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
    expect(find.text('Pedir remédio'), findsOneWidget);
    expect(find.text('Sacola'), findsNothing);
    expect(find.text('Comida'), findsOneWidget);
    expect(find.text('Pedidos'), findsNothing);
    expect(find.text('Remédio'), findsNothing);
    expect(find.text('Favoritos'), findsNothing);
    expect(find.text('Conta'), findsNothing);
    expect(
      find.image(const AssetImage('assets/icon/gps_14397514.png')),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is RemoteAssetImage &&
            widget.assetPath == 'assets/icon/comida-rapida.png',
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is RemoteAssetImage &&
            widget.assetPath == 'assets/icon/sacolas-de-compras.webp',
      ),
      findsNothing,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/icon/remedio.webp',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Explorar'));
    await tester.pumpAndSettle();
    expect(find.text('Explorar do cliente'), findsOneWidget);

    await tester.tap(find.text('Pedir remédio'));
    await tester.pumpAndSettle();
    expect(find.text('Busca de medicamentos'), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      3,
    );

    await tester.tap(find.text('Comida'));
    await tester.pumpAndSettle();
    expect(find.text('Comida do cliente'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('client-overflow-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Conta'), findsOneWidget);
    await tester.tap(find.text('Conta'));
    await tester.pumpAndSettle();
    expect(find.text('Perfil do cliente'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('client-overflow-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pedir remédio').last);
    await tester.pumpAndSettle();
    expect(find.text('Busca de medicamentos'), findsOneWidget);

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
      expect(find.text('Pedir remédio'), findsOneWidget);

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
      expect(find.text('Pedir remédio'), findsNothing);

      await tester.tap(find.text('Sacola'));
      await tester.pumpAndSettle();
      expect(find.text('Sacola do cliente'), findsOneWidget);

      cart.clear();
      await cart.flushPendingChanges();
      await tester.pumpAndSettle();
      expect(find.text('Pedir remédio'), findsOneWidget);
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
            widget.assetPath == 'assets/icon/sacolas-de-compras.webp',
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
}
