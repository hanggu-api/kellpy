import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:flowai/widgets/client_section_navigation_bar.dart';
import 'package:flowai/widgets/remote_asset_image.dart';

void main() {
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
    expect(find.text('Comida rápida'), findsOneWidget);
    expect(find.text('Pedidos'), findsNothing);
    expect(find.text('Favoritos'), findsNothing);
    expect(find.text('Conta'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is RemoteAssetImage &&
            widget.assetPath == 'assets/icon/image_9965be09.jpg',
      ),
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

    await tester.tap(find.text('Explorar'));
    await tester.pumpAndSettle();
    expect(find.text('Explorar do cliente'), findsOneWidget);

    await tester.tap(find.text('Pedir remédio'));
    await tester.pumpAndSettle();
    expect(find.text('Busca de medicamentos'), findsOneWidget);

    await tester.tap(find.text('Comida rápida'));
    await tester.pumpAndSettle();
    expect(find.text('Comida do cliente'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('client-overflow-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Conta'), findsOneWidget);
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

  testWidgets('shows the Orders tab only while a store order is active', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/client/home',
      routes: [
        for (final section in [
          ('/client/home', 'Home do cliente'),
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
              ),
            ),
          ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('Pedidos'), findsOneWidget);
    expect(find.text('Pedir remédio'), findsNothing);

    await tester.tap(find.text('Pedidos'));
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
