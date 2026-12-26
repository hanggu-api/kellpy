import 'dart:convert';

import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/constants/api_config.dart';
import 'package:flowai/models/store.dart';
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/backend_storefront_page.dart';
import 'package:flowai/widgets/storefront_pages.dart' show StoreProductPage;
import 'package:flowai/widgets/client_section_navigation_bar.dart';
import 'package:flowai/widgets/fresh_buyer_storefront_widgets.dart';
import 'package:flowai/widgets/place_group_config.dart';
import 'package:flowai/widgets/public_place_route.dart';

String? _assetName(ImageProvider<Object> provider) {
  if (provider is AssetImage) return provider.assetName;
  if (provider is ResizeImage) return _assetName(provider.imageProvider);
  return null;
}

void main() {
  testWidgets('keeps inactive stores viewable without allowing purchases', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/api/v1/stores/closed-store') {
        return http.Response(
          jsonEncode({
            'id': 'store-closed',
            'slug': 'closed-store',
            'name': 'Loja Fechada',
            'type': 'food',
            'status': 'inactive',
            'deliveryEnabled': true,
            'location': {'address': 'Rua das Flores, 10'},
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/catalog')) {
        return http.Response(
          jsonEncode({
            'storeId': 'store-closed',
            'slug': 'closed-store',
            'name': 'Loja Fechada',
            'categories': [],
            'products': [
              {
                'id': 'product-closed',
                'name': 'Produto para consulta',
                'description': 'Detalhes disponíveis',
                'priceCents': 2500,
              },
            ],
            'services': [],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => StoreCart(),
          child: const MaterialApp(
            home: BackendStorefrontPage(
              slug: 'closed-store',
              tokenProvider: _noToken,
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Somente consulta'), findsOneWidget);
      expect(
        find.text(
          'Pedidos e agendamentos indisponíveis enquanto a loja estiver inativa.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('request-ride-action')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('smille-foods-promo-carousel')),
        findsNothing,
      );
      expect(find.text('Mais opções'), findsNothing);
      expect(find.text('Ligar'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('store-actions-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Ligar'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('store-actions-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Ligar'), findsNothing);
      expect(find.byType(ClientSectionNavigationBar), findsOneWidget);
      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/stores/closed-store/catalog',
        ),
        isTrue,
      );

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await tester.pumpAndSettle();
      final product = find.text('Produto para consulta').first;
      await tester.tap(product);
      await tester.pumpAndSettle();

      expect(find.text('Loja inativa · compra indisponível'), findsOneWidget);
      expect(find.text('Adicionar à sacola'), findsNothing);
      expect(tester.takeException(), isNull);
    }, () => client);
    client.close();
  });

  testWidgets('shows an inactive Explore store when its catalog returns 404', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/catalog')) {
        return http.Response('{}', 404);
      }
      return http.Response(jsonEncode({'stores': [], 'products': []}), 200);
    });
    final store = StoreData.fromJson({
      'id': 'place-tropical',
      'slug': 'tropical-gases',
      'name': 'Tropical Gases',
      'type': 'store',
      'status': 'inactive',
      'deliveryEnabled': true,
      'location': {'lat': -5.526, 'lng': -47.478, 'address': 'R. Anajás, 8'},
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => StoreCart(),
          child: MaterialApp(
            home: BackendStorefrontPage(
              slug: store.slug,
              initialStore: store,
              tokenProvider: _noToken,
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Tropical Gases'), findsWidgets);
      expect(find.text('Catálogo ainda não disponível'), findsOneWidget);
      expect(
        find.text(
          'Pedidos e agendamentos indisponíveis enquanto a loja estiver inativa.',
        ),
        findsOneWidget,
      );
      expect(find.text('Pedir carro'), findsWidgets);
      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/stores/tropical-gases/catalog',
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    }, () => client);
    client.close();
  });

  testWidgets('renders pharmacy storefront with shopping-first layout', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final cart = StoreCart();
    addTearDown(cart.dispose);
    final store = StoreData.fromJson({
      'id': 'pharmacy-1',
      'slug': 'farmacia-teste',
      'name': 'Farmácia Central',
      'type': 'pharmacy',
      'status': 'active',
      'openNow': true,
      'deliveryEnabled': true,
      'location': {'address': 'Centro'},
    });
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/catalog')) {
        return http.Response(
          jsonEncode({
            'storeId': 'pharmacy-1',
            'slug': 'farmacia-teste',
            'name': 'Farmácia Central',
            'categories': [
              {
                'id': 'medicine',
                'name': 'Medicamentos',
                'slug': 'medicamentos',
              },
              {
                'id': 'care',
                'name': 'Cuidados com a Pele',
                'slug': 'cuidados-com-a-pele',
              },
            ],
            'products': [
              {
                'id': 'featured-medicine',
                'name': 'Medicamento em destaque',
                'description': 'Produto de teste.',
                'priceCents': 1690,
                'categoryId': 'medicine',
                'category': 'Medicamentos',
                'featured': true,
              },
              {
                'id': 'regular-medicine',
                'name': 'Outro medicamento',
                'description': 'Produto de teste.',
                'priceCents': 1290,
                'categoryId': 'medicine',
                'category': 'Medicamentos',
              },
            ],
            'services': [],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    final service = StoreService(client: client, tokenProvider: _noToken);
    addTearDown(service.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: BackendStorefrontPage(
            slug: store.slug,
            initialStore: store,
            storeService: service,
            tokenProvider: _noToken,
          ),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byKey(const ValueKey('pharmacy-promo-banner')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('pharmacy-category-carousel')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('pharmacy-bottom-navigation')),
      findsOneWidget,
    );
    for (final label in [
      'Início',
      'Categorias',
      'Receita',
      'Cesta',
      'Perfil',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    for (final value in ['all', 'medicamentos', 'cuidados-com-a-pele']) {
      final categoryIcon = find.byKey(
        ValueKey('pharmacy-category-icon-$value'),
      );
      expect(categoryIcon, findsOneWidget);
      expect(tester.widget(categoryIcon), isA<FaIcon>());
      expect(
        find.ancestor(
          of: categoryIcon,
          matching: find.byWidgetPredicate((widget) {
            if (widget is! Container) return false;
            final decoration = widget.decoration;
            return decoration is BoxDecoration &&
                decoration.shape == BoxShape.circle;
          }),
        ),
        findsNothing,
      );
    }
    expect(find.byType(SliverAppBar), findsNothing);
    expect(find.byKey(const ValueKey('store-profile-card')), findsNothing);
    expect(find.text('Farmácia Central'), findsOneWidget);
    expect(find.text('Produtos em destaque'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('pharmacy-navigation-categories')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('pharmacy-navigation-prescription')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Enviar receita'), findsOneWidget);
    expect(
      find.textContaining('A equipe da farmácia fará a análise manual.'),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Medicamento em destaque'), findsOneWidget);
    expect(find.text('Ver produto'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('loads a registered store and filters its Cloudflare catalog', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final cart = StoreCart();
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/availability')) {
        return http.Response(jsonEncode({'slots': []}), 200);
      }
      if (request.url.path == '/api/v1/stores/loja-9d602b42cc2b') {
        return http.Response(
          jsonEncode({
            'id': 'store-1',
            'slug': 'loja-9d602b42cc2b',
            'name': 'Restaurante Smille Foods',
            'type': 'food',
            'heroImage': 'https://images.example.com/smille-foods.jpg',
            'ratingAvg': 4.7,
            'ratingCount': 120,
            'bookingEnabled': true,
            'location': {
              'address': 'Rua das Flores, 10',
              'lat': -19.923,
              'lng': -43.945,
            },
            'categories': [
              {
                'id': 'store-type',
                'name': 'Restaurante',
                'slug': 'restaurante',
              },
              {'id': 'cat-1', 'name': 'Lanches', 'slug': 'lanches'},
              {'id': 'cat-2', 'name': 'Bebidas', 'slug': 'bebidas'},
            ],
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/catalog')) {
        final filtered = request.url.queryParameters['category'] == 'bebidas';
        return http.Response(
          jsonEncode({
            'storeId': 'store-1',
            'slug': 'loja-9d602b42cc2b',
            'name': 'Restaurante Smille Foods',
            'categories': [
              {'id': 'cat-1', 'name': 'Lanches', 'slug': 'lanches'},
              {'id': 'cat-2', 'name': 'Bebidas', 'slug': 'bebidas'},
            ],
            'products': [
              if (!filtered)
                {
                  'id': 'burger-1',
                  'name': 'X-tudo',
                  'description': 'Pão, carne e queijo',
                  'priceCents': 2500,
                  'categoryId': 'cat-1',
                  'category': 'Lanches',
                  'imageUrl': 'https://images.example.com/burger.jpg',
                },
              if (!filtered ||
                  request.url.queryParameters['category'] == 'bebidas')
                {
                  'id': 'juice-1',
                  'name': 'Suco natural',
                  'description': 'Laranja feita na hora',
                  'priceCents': 800,
                  'categoryId': 'cat-2',
                  'category': 'Bebidas',
                  'imageUrl': 'https://images.example.com/juice.jpg',
                },
            ],
            'services': [],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => cart,
          child: const MaterialApp(
            home: BackendStorefrontPage(
              slug: 'loja-9d602b42cc2b',
              tokenProvider: _noToken,
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Restaurante Smille Foods'), findsWidgets);
      expect(find.text('Restaurante'), findsNothing);
      expect(find.byType(SliverAppBar), findsOneWidget);
      final promoCarousel = find.byKey(
        const ValueKey('smille-foods-promo-carousel'),
      );
      expect(promoCarousel, findsOneWidget);
      expect(
        find.byKey(const ValueKey('smille-foods-promo-0')),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.byKey(const ValueKey('smille-foods-promo-1')),
        findsOneWidget,
      );
      for (var index = 2; index <= 3; index++) {
        await tester.drag(promoCarousel, const Offset(-300, 0));
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey('smille-foods-promo-$index')),
          findsOneWidget,
        );
      }
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.byKey(const ValueKey('smille-foods-promo-0')),
        findsOneWidget,
      );
      expect(find.byTooltip('Favoritar loja'), findsOneWidget);
      expect(find.text('Fazer pedido'), findsNothing);
      expect(find.text('Ver produtos'), findsNothing);
      expect(find.text('Agendar horário'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is AnimatedContainer &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color ==
                  FreshBuyerStorefrontTheme.profileTabSelected,
        ),
        findsOneWidget,
      );
      expect(find.text('4.7'), findsOneWidget);
      expect(find.byKey(const ValueKey('request-ride-action')), findsOneWidget);
      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/stores/loja-9d602b42cc2b/catalog',
        ),
        isTrue,
      );
      final burgerCategory = find.byKey(
        const ValueKey('store-category-lanches'),
      );
      final categoryCarousel = tester.widget<FreshBuyerCategoryCarousel>(
        find.byType(FreshBuyerCategoryCarousel),
      );
      final burgerOption = categoryCarousel.categories.singleWhere(
        (category) => category.value == 'lanches',
      );
      expect(burgerOption.imageUrl, 'https://images.example.com/burger.jpg');
      expect(burgerOption.imageUrls, ['https://images.example.com/burger.jpg']);

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Ver sacola · 1 item'), findsNothing);
      cart.addProduct(
        storeKey: 'store-1',
        storeSlug: 'loja-9d602b42cc2b',
        storeName: 'Restaurante Smille Foods',
        storePhone: null,
        product: const PlaceCatalogItem(
          name: 'Suco natural',
          description: '',
          image: '',
          price: 'R\$ 8,00',
          priceCents: 800,
          category: 'Bebidas',
        ),
        selectedOptions: const [],
        quantity: 1,
        note: '',
      );
      await tester.pump();

      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('Início'), findsOneWidget);
      expect(find.text('Ver sacola · 1 item'), findsOneWidget);
      expect(find.text('R\$ 8,00'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              _assetName(widget.image) == 'assets/icon/icone2/018-bolsa.webp',
        ),
        findsNothing,
      );

      cart.clear();
      await tester.pump();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Ver sacola · 1 item'), findsNothing);

      final burgerFallback = find.descendant(
        of: burgerCategory,
        matching: find.byKey(const ValueKey('category-fallback-burger')),
      );
      if (burgerFallback.evaluate().isEmpty) {
        final categoryImage = find.descendant(
          of: burgerCategory,
          matching: find.byType(Image),
        );
        final errorBuilder = tester.widget<Image>(categoryImage).errorBuilder;
        expect(errorBuilder, isNotNull);
        final fallback = errorBuilder!(
          tester.element(categoryImage),
          Exception('category photo unavailable'),
          StackTrace.current,
        );
        expect(fallback.key, const ValueKey('category-fallback-burger'));
      } else {
        expect(burgerFallback, findsOneWidget);
      }
      expect(
        find.descendant(of: burgerCategory, matching: find.byType(Icon)),
        findsNothing,
      );
      expect(find.text('Todos'), findsOneWidget);
      final burgerCategoryLabel = tester.widget<Text>(
        find.descendant(of: burgerCategory, matching: find.text('Lanches')),
      );
      expect(burgerCategoryLabel.style?.color, FreshBuyerStorefrontTheme.ink);
      expect(
        tester
            .widgetList<AnimatedContainer>(
              find.descendant(
                of: burgerCategory,
                matching: find.byType(AnimatedContainer),
              ),
            )
            .any(
              (container) =>
                  container.decoration is BoxDecoration &&
                  (container.decoration! as BoxDecoration).shape ==
                      BoxShape.circle,
            ),
        isTrue,
      );
      final catalogTab = find.text('Cardápio').first;
      expect(find.text('Produtos'), findsNothing);
      await tester.ensureVisible(catalogTab);
      await tester.pumpAndSettle();
      await tester.tap(catalogTab);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byType(TextField).first)
            .decoration!
            .hintText,
        'Buscar no cardápio',
      );
      final searchField = find.byType(TextField).first;
      expect(
        tester.getTopLeft(searchField).dy,
        greaterThan(
          tester
              .getTopLeft(find.byKey(const ValueKey('store-profile-card')))
              .dy,
        ),
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('store-profile-card')),
          matching: find.byType(TextField),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widgetList<Theme>(
              find.descendant(
                of: find.byType(BackendStorefrontPage),
                matching: find.byType(Theme),
              ),
            )
            .first
            .data
            .scaffoldBackgroundColor,
        FreshBuyerStorefrontTheme.surface,
      );
      expect(
        tester
            .widgetList<Theme>(
              find.descendant(
                of: find.byType(BackendStorefrontPage),
                matching: find.byType(Theme),
              ),
            )
            .first
            .data
            .colorScheme
            .primary,
        FreshBuyerStorefrontTheme.brand,
      );

      final search = searchField;
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, 180),
      );
      await tester.pumpAndSettle();
      await tester.tap(search);
      await tester.pumpAndSettle();
      final overlaySearch = find.byType(TextField);
      await tester.enterText(overlaySearch, 'suco');
      await tester.pumpAndSettle();
      expect(find.text('Suco natural'), findsOneWidget);
      expect(find.text('X-tudo'), findsNothing);

      await tester.enterText(overlaySearch, '');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fechar busca'));
      await tester.pumpAndSettle();
      final drinksCategory = find.byKey(
        const ValueKey('store-category-bebidas'),
      );
      await tester.ensureVisible(drinksCategory);
      await tester.drag(
        find.byKey(const ValueKey('fresh-buyer-category-carousel')),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(drinksCategory);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, -500),
      );
      await tester.pump();

      expect(find.text('Suco natural'), findsOneWidget);
      expect(find.text('X-tudo'), findsNothing);
      await tester.ensureVisible(find.text('Suco natural').first);
      await tester.pumpAndSettle();
      expect(find.text('Ver detalhes'), findsNothing);
      await tester.tap(find.text('Suco natural').first);
      await tester.pumpAndSettle();
      expect(find.byType(StoreProductPage), findsOneWidget);
      expect(find.text('Suco natural'), findsWidgets);
      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/stores/loja-9d602b42cc2b/catalog' &&
              request.url.queryParameters['category'] == 'bebidas',
        ),
        isTrue,
      );
      expect(
        requests.every(
          (request) =>
              request.url.host == Uri.parse(ApiConfig.storeApiBaseUrl).host,
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    }, () => client);
    client.close();
  });

  testWidgets('returns to Home when a focused cart store cannot be loaded', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((_) async => http.Response('{}', 404));
    final service = StoreService(client: client);
    final router = GoRouter(
      initialLocation: '/missing-store?cartFocus=1',
      routes: [
        GoRoute(
          path: '/:slug',
          builder: (_, state) => PublicPlaceRoute(
            slug: state.pathParameters['slug']!,
            storeService: service,
            fallbackToClientHome: state.uri.queryParameters['cartFocus'] == '1',
          ),
        ),
        GoRoute(
          path: '/client/home',
          builder: (_, state) => Scaffold(
            body: Text(
              'Client Home ${state.uri.queryParameters['cartCatalogUnavailable']}',
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(service.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('Client Home 1'), findsOneWidget);
    expect(router.state.uri.queryParameters['cartCatalogUnavailable'], '1');
  });

  testWidgets('returns to Home when the focused store catalog fails', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('{}', 503);
    });
    final service = StoreService(client: client);
    final store = StoreData.fromJson({
      'id': 'store-1',
      'slug': 'focused-store',
      'name': 'Loja em foco',
      'type': 'generic',
      'status': 'active',
      'location': {'address': 'Centro'},
    });
    final router = GoRouter(
      initialLocation: '/focused-store?cartFocus=1',
      routes: [
        GoRoute(
          path: '/:slug',
          builder: (_, state) => PublicPlaceRoute(
            slug: state.pathParameters['slug']!,
            initialStore: store,
            storeService: service,
            fallbackToClientHome: state.uri.queryParameters['cartFocus'] == '1',
          ),
        ),
        GoRoute(
          path: '/client/home',
          builder: (_, state) => Scaffold(
            body: Text(
              'Client Home ${state.uri.queryParameters['cartCatalogUnavailable']}',
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(service.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('Client Home 1'), findsOneWidget);
    expect(
      requests.any(
        (request) => request.url.path == '/api/v1/stores/focused-store/catalog',
      ),
      isTrue,
    );
  });
}

String? _noToken() => null;
