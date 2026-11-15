import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/widgets/place_group_config.dart';
import 'package:flowai/screens/shared/public_home_screen.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('presents the platform and routes visitors to registration', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const PublicHomeScreen(),
        ),
        GoRoute(
          path: '/register',
          builder: (context, state) =>
              const Scaffold(body: Text('registration destination')),
        ),
        GoRoute(
          path: '/login',
          builder: (context, state) =>
              const Scaffold(body: Text('login destination')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('Sua cidade em movimento.'), findsOneWidget);
    expect(find.text('Para passageiros'), findsOneWidget);
    expect(find.text('Para motoristas'), findsOneWidget);
    expect(find.text('carrobomebarato@gmail.com'), findsOneWidget);
    expect(find.text('+55 (99) 99645-3068'), findsOneWidget);

    final createAccountButton = find.widgetWithText(
      FilledButton,
      'Criar conta',
    );
    await tester.ensureVisible(createAccountButton);
    await tester.tap(createAccountButton);
    await tester.pumpAndSettle();
    expect(find.text('registration destination'), findsOneWidget);

    router.go('/');
    await tester.pumpAndSettle();
    final loginButton = find.widgetWithText(TextButton, 'Entrar');
    await tester.ensureVisible(loginButton);
    await tester.tap(loginButton);
    await tester.pumpAndSettle();
    expect(find.text('login destination'), findsOneWidget);
  });

  testWidgets('opens the saved visitor cart store when app launches', (
    tester,
  ) async {
    final savedCart = StoreCart();
    await savedCart.synchronizeSession(null);
    savedCart.addProduct(
      storeKey: 'store-1',
      storeSlug: 'smille-foods',
      storeName: 'Smille Foods',
      storePhone: null,
      product: const PlaceCatalogItem(
        name: 'Pastel de frango',
        description: '',
        image: '',
        price: 'R\$ 12,50',
        priceCents: 1250,
        category: 'Salgados',
      ),
      selectedOptions: const [],
      quantity: 1,
      note: '',
    );
    await savedCart.flushPendingChanges();
    savedCart.dispose();

    final cart = StoreCart();
    await cart.synchronizeSession(null);
    addTearDown(cart.dispose);
    expect(cart.itemCount, 1);

    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(path: '/', builder: (_, _) => const PublicHomeScreen()),
        GoRoute(
          path: '/:slug',
          builder: (_, state) =>
              Scaffold(body: Text('Catalog ${state.pathParameters['slug']}')),
        ),
        GoRoute(
          path: '/client/home',
          builder: (_, state) => const Scaffold(body: Text('Client Home')),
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

    expect(find.text('Catalog smille-foods'), findsOneWidget);
    expect(router.state.uri.queryParameters['cartFocus'], '1');
  });
}
