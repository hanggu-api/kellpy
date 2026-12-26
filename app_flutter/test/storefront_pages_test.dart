import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/providers/location_provider.dart';
import 'package:flowai/models/store.dart';
import 'package:flowai/services/dish_illustration_service.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/utils/store_order_availability.dart';
import 'package:flowai/widgets/fresh_buyer_storefront_widgets.dart';
import 'package:flowai/widgets/remote_asset_image.dart';
import 'package:flowai/widgets/place_group_config.dart';
import 'package:flowai/widgets/storefront_pages.dart';

String? _networkImageUrl(ImageProvider<Object> provider) {
  if (provider is CachedNetworkImageProvider) return provider.url;
  if (provider is NetworkImage) return provider.url;
  if (provider is ResizeImage) return _networkImageUrl(provider.imageProvider);
  return null;
}

String? _assetName(ImageProvider<Object> provider) {
  if (provider is AssetImage) return provider.assetName;
  if (provider is ResizeImage) return _assetName(provider.imageProvider);
  return null;
}

StoreCart _cart({
  String? phone = '9999999999',
  String productId = '0:0',
  String? storeSlug,
}) {
  final cart = StoreCart();
  cart.addProduct(
    storeKey: 'store-1',
    storeSlug: storeSlug,
    storeName: 'Smille Foods',
    storePhone: phone,
    product: PlaceCatalogItem(
      productKey: productId,
      name: 'Combo pastel',
      description: '',
      image: '',
      price: 'R\$ 26,90',
      priceCents: 2690,
      category: 'Destaques',
    ),
    selectedOptions: const [],
    quantity: 1,
    note: '',
  );
  return cart;
}

Map<String, dynamic> _storeJson({
  String slug = 'smille-foods',
  bool? openNow = true,
  List<String> openingHours = const ['Mo-Su 09:00-18:00'],
  bool deliveryEnabled = false,
  bool pickupEnabled = true,
}) => {
  'id': 'store-1',
  'placeId': 'place-1',
  'slug': slug,
  'name': 'Smille Foods',
  'type': 'food',
  'status': 'active',
  'openNow': openNow,
  'openingHours': openingHours,
  'deliveryEnabled': deliveryEnabled,
  'pickupEnabled': pickupEnabled,
  'location': {
    'address': 'Centro',
    'city': 'Imperatriz',
    'state': 'MA',
    'whatsapp': '9999999999',
  },
};

List<String> _opensTomorrowLate() {
  const weekdays = ['', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
  final tomorrow = DateTime.now().add(const Duration(days: 1));
  return ['${weekdays[tomorrow.weekday]} 23:59-24:00'];
}

class _FakeLocationProvider extends LocationProvider {
  _FakeLocationProvider(this.position);

  @override
  final Position? position;

  @override
  Future<Position> getCurrentPosition({
    void Function(Position position)? onRecentCachedPosition,
    bool allowRecentCachedFix = false,
  }) async {
    final currentPosition = position;
    if (currentPosition == null) {
      throw Exception('Não foi possível acessar a localização neste teste.');
    }
    if (allowRecentCachedFix) {
      onRecentCachedPosition?.call(currentPosition);
    }
    return currentPosition;
  }
}

void main() {
  test(
    'uses opening hours when open status is missing and fails closed if unknown',
    () {
      final scheduledClosed = StoreOrderAvailability.resolve(
        openNow: null,
        openingHours: const ['Sa 23:59-24:00'],
        now: DateTime(2026, 12, 5, 10),
      );
      final unknown = StoreOrderAvailability.resolve(
        openNow: null,
        openingHours: const [],
        now: DateTime(2026, 12, 5, 10),
      );

      expect(scheduledClosed.canOrder, isFalse);
      expect(scheduledClosed.message, contains('abre em'));
      expect(unknown.canOrder, isFalse);
      expect(unknown.message, contains('Horário não confirmado'));
    },
  );

  testWidgets('styles offer cards with a soft warm-to-lavender gradient', (
    tester,
  ) async {
    final client = MockClient((_) async => http.Response('{"images":[]}', 200));
    final illustrationService = DishIllustrationService(client: client);
    addTearDown(client.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FreshBuyerOfferCarousel(
            products: const [
              PlaceCatalogItem(
                name: 'Combo Especial',
                description: '',
                image: 'https://images.example.com/combo.jpg',
                price: r'R$ 57,12',
                priceOriginal: r'R$ 64,90',
                category: 'Combos',
              ),
            ],
            onProductTap: (_) {},
            illustrationService: illustrationService,
          ),
        ),
      ),
    );
    await tester.pump();

    final background = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('offer-card-background')),
    );
    final decoration = background.decoration as BoxDecoration;
    expect(decoration.gradient, isA<LinearGradient>());
    expect(find.text('Combo Especial'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'uses category-matched photos when images are absent or invalid',
    (tester) async {
      const categories = [
        FreshBuyerCategoryOption(
          label: 'Batata Frita',
          value: 'batata',
          imageUrl: 'file:///missing-fries.jpg',
        ),
        FreshBuyerCategoryOption(label: 'Bebidas', value: 'bebidas'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FreshBuyerCategoryCarousel(
              categories: categories,
              selected: null,
              onSelected: (_) {},
              useCircularImages: true,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey('category-fallback-fries')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('category-fallback-drink')),
        findsOneWidget,
      );
      expect(find.byType(Image), findsNothing);
      expect(find.byType(RemoteSvgImage), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('loads the matching fallback illustration for each category', (
    tester,
  ) async {
    const categoryFallbacks = {
      'Batata': 'fries',
      'Hambúrgueres': 'burger',
      'Pizza': 'pizza',
      'Bebidas': 'drink',
      'Massas': 'pasta',
      'Sobremesas': 'dessert',
      'Combos': 'combo',
      'Medicamentos': 'pharmacy',
      'Outros produtos': 'generic',
    };

    for (final entry in categoryFallbacks.entries) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FreshBuyerCategoryCarousel(
              categories: [
                FreshBuyerCategoryOption(
                  label: entry.key,
                  value: entry.key,
                  imageUrl: 'file:///invalid-category-image.jpg',
                ),
              ],
              selected: null,
              onSelected: (_) {},
              useCircularImages: true,
            ),
          ),
        ),
      );
      await tester.pump();

      final category = find.byKey(ValueKey('store-category-${entry.key}'));
      expect(
        find.descendant(
          of: category,
          matching: find.byKey(ValueKey('category-fallback-${entry.value}')),
        ),
        findsOneWidget,
        reason: entry.key,
      );
      expect(tester.takeException(), isNull, reason: entry.key);
    }
  });

  testWidgets('tries category photos in order before using its fallback', (
    tester,
  ) async {
    const categories = [
      FreshBuyerCategoryOption(
        label: 'Bebidas',
        value: 'bebidas',
        imageUrls: [
          'https://images.example.com/broken-drink.jpg',
          'https://images.example.com/valid-drink.jpg',
        ],
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FreshBuyerCategoryCarousel(
            categories: categories,
            selected: null,
            onSelected: (_) {},
            useCircularImages: true,
          ),
        ),
      ),
    );

    final category = find.byKey(const ValueKey('store-category-bebidas'));
    var image = tester.widget<Image>(
      find.descendant(of: category, matching: find.byType(Image)),
    );
    image.errorBuilder!(
      tester.element(
        find.descendant(of: category, matching: find.byType(Image)),
      ),
      Exception('first image unavailable'),
      StackTrace.current,
    );
    await tester.pump();
    await tester.pump();

    image = tester.widget<Image>(
      find.descendant(of: category, matching: find.byType(Image)),
    );
    expect(
      _networkImageUrl(image.image),
      'https://images.example.com/valid-drink.jpg',
    );

    final fallback = image.errorBuilder!(
      tester.element(
        find.descendant(of: category, matching: find.byType(Image)),
      ),
      Exception('second image unavailable'),
      StackTrace.current,
    );
    expect(fallback.key, const ValueKey('category-fallback-drink'));
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows real product photos in circular menu categories', (
    tester,
  ) async {
    const categories = [
      FreshBuyerCategoryOption(
        label: 'Bebidas',
        value: 'bebidas',
        imageUrl: 'https://images.example.com/drink.jpg',
      ),
      FreshBuyerCategoryOption(
        label: 'Nossos Hambúrgueres',
        value: 'nossos-hamburgueres',
        imageUrl: 'https://images.example.com/burger.jpg',
      ),
      FreshBuyerCategoryOption(
        label: 'Combos',
        value: 'combos',
        imageUrl: 'https://images.example.com/combo.jpg',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FreshBuyerCategoryCarousel(
            categories: categories,
            selected: null,
            onSelected: (_) {},
            useCircularImages: true,
          ),
        ),
      ),
    );

    final expectedImages = {
      'bebidas': 'https://images.example.com/drink.jpg',
      'nossos-hamburgueres': 'https://images.example.com/burger.jpg',
      'combos': 'https://images.example.com/combo.jpg',
    };
    for (final entry in expectedImages.entries) {
      final category = find.byKey(ValueKey('store-category-${entry.key}'));
      final image = tester.widget<Image>(
        find.descendant(of: category, matching: find.byType(Image)),
      );
      expect(_networkImageUrl(image.image), entry.value, reason: entry.key);
      expect(
        find.descendant(of: category, matching: find.byType(Icon)),
        findsNothing,
      );
    }

    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a text-only floating cart shortcut when it has items', (
    tester,
  ) async {
    final emptyCart = StoreCart();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: emptyCart,
        child: MaterialApp(
          home: Scaffold(body: StoreCartFloatingShortcut(cart: emptyCart)),
        ),
      ),
    );
    expect(find.byType(StoreCartFloatingShortcut), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.text('0 itens'), findsNothing);

    final cart = _cart(storeSlug: 'smille-foods');
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: Scaffold(body: StoreCartFloatingShortcut(cart: cart)),
        ),
      ),
    );

    expect(find.byType(Image), findsNothing);
    expect(find.text('1 item'), findsOneWidget);
    expect(find.text('R\$ 26,90'), findsOneWidget);
    await tester.tap(find.byType(StoreCartFloatingShortcut));
    await tester.pumpAndSettle();
    expect(find.text('Sua sacola'), findsOneWidget);
    expect(find.text('Indisponível'), findsOneWidget);
  });

  testWidgets('uses the immersive food product detail layout', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const MaterialApp(
        home: StoreProductPage(
          product: PlaceCatalogItem(
            productKey: 'product-1',
            name: 'Cachorro Quente Completo',
            description: 'Um lanche completo.',
            image: '',
            price: r'R$ 13,90',
            priceCents: 1390,
            featured: true,
            category: 'Lanches',
          ),
          storeKey: 'store-1',
          storeName: 'Restaurante Smille Foods',
          storePhone: null,
          storeType: 'food',
          storeOpenNow: true,
        ),
      ),
    );

    expect(find.text('Detalhes do prato'), findsNothing);
    expect(find.byTooltip('Voltar'), findsOneWidget);
    expect(find.byTooltip('Favoritar produto'), findsOneWidget);
    expect(find.byTooltip('Compartilhar prato'), findsOneWidget);
    expect(find.byKey(const ValueKey('food-quantity-control')), findsOneWidget);
    final bagIcon = find.byKey(const ValueKey('food-add-to-cart-bag-icon'));
    expect(bagIcon, findsOneWidget);
    expect(
      find.ancestor(of: bagIcon, matching: find.byType(ClipOval)),
      findsOneWidget,
    );
    expect(tester.widget<Container>(bagIcon).color, AppAppearance.paletteWhite);
    final bagImage = tester.widget<Image>(
      find.descendant(of: bagIcon, matching: find.byType(Image)),
    );
    expect(bagImage.image, isA<ResizeImage>());
    expect(
      _assetName(bagImage.image),
      'assets/icon/icone2/sacolas-de-compras.webp',
    );

    final price = find.text(r'R$ 13,90');
    await tester.ensureVisible(price);
    await tester.pumpAndSettle();
    final priceRow = find.byKey(const ValueKey('food-product-price-row'));

    expect(
      tester.getRect(price).right,
      closeTo(tester.getRect(priceRow).right, 1),
    );
    expect(find.text('Destaque da loja'), findsOneWidget);
  });

  testWidgets('uses pharmacy styling for medicine product details', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: StoreProductPage(
          product: PlaceCatalogItem(
            productKey: 'pharmacy-product',
            name: 'Medicamento de teste',
            description: 'Descrição do medicamento.',
            image: '',
            price: r'R$ 12,00',
            priceCents: 1200,
            category: 'Medicamentos',
          ),
          storeKey: 'pharmacy-store',
          storeName: 'Farmácia Central',
          storePhone: null,
          storeType: 'pharmacy',
          storeBrandColor: '#4B67CA',
        ),
      ),
    );

    expect(find.text('Detalhes do medicamento'), findsOneWidget);
    expect(find.text('Farmácia: Farmácia Central'), findsOneWidget);
    final addButton = tester.widget<ElevatedButton>(
      find.byKey(const ValueKey('add-to-cart-button')),
    );
    expect(
      addButton.style?.backgroundColor?.resolve({}),
      AppAppearance.freshBuyerPharmacyAction,
    );
    expect(
      addButton.style?.foregroundColor?.resolve({}),
      AppAppearance.paletteWhite,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('uses the accessible pharmacy color for checkout', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final cart = _cart(
      productId: 'pharmacy-checkout-product',
      storeSlug: 'pharmacy-store',
    );
    addTearDown(cart.dispose);
    final service = StoreService(
      client: MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.endsWith('/stores/pharmacy-store')) {
          return http.Response(
            jsonEncode(
              _storeJson(
                slug: 'pharmacy-store',
                deliveryEnabled: false,
                pickupEnabled: true,
              ),
            ),
            200,
          );
        }
        if (request.url.path.endsWith('/payment-options')) {
          return http.Response(jsonEncode({'pixAvailable': true}), 200);
        }
        return http.Response('{}', 200);
      }),
      tokenProvider: () => 'current-token',
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: StoreCartPage(
            storeSlug: 'pharmacy-store',
            deliveryEnabled: false,
            pickupEnabled: true,
            storeType: 'pharmacy',
            storeBrandColor: '#4B67CA',
            storeService: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final confirmButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Confirmar pedido'),
    );
    expect(
      confirmButton.style!.backgroundColor!.resolve({}),
      AppAppearance.freshBuyerPharmacyAction,
    );
  });

  testWidgets('keeps a closed restaurant menu visible but disables ordering', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StoreProductPage(
          product: const PlaceCatalogItem(
            productKey: 'closed-store-product',
            name: 'Cachorro-quente',
            description: 'Pão, salsicha e molho.',
            image: '',
            price: r'R$ 13,90',
            priceCents: 1390,
            category: 'Lanches',
          ),
          storeKey: 'store-1',
          storeName: 'Smille Foods',
          storePhone: null,
          storeType: 'food',
          storeOpenNow: false,
          storeOpeningHours: _opensTomorrowLate(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cachorro-quente'), findsWidgets);
    expect(find.textContaining('Fechado · abre em'), findsOneWidget);
    expect(
      tester
          .widget<ElevatedButton>(
            find.byKey(const ValueKey('add-to-cart-button')),
          )
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('toggles the food product favorite from the hero actions', (
    tester,
  ) async {
    var requestedFavorite = false;
    await tester.pumpWidget(
      MaterialApp(
        home: StoreProductPage(
          product: const PlaceCatalogItem(
            productKey: 'favorite-food-product',
            name: 'Cachorro-quente',
            description: '',
            image: '',
            price: r'R$ 13,90',
            priceCents: 1390,
            category: 'Lanches',
          ),
          storeKey: 'store-1',
          storeName: 'Restaurante Smille Foods',
          storePhone: null,
          storeType: 'food',
          storeOpenNow: true,
          onFavoriteChanged: (productId, favorite) async {
            expect(productId, 'favorite-food-product');
            requestedFavorite = favorite;
            return true;
          },
        ),
      ),
    );
    await tester.tap(find.byTooltip('Favoritar produto'));
    await tester.pumpAndSettle();

    expect(requestedFavorite, isTrue);
    expect(find.byTooltip('Remover dos favoritos'), findsOneWidget);
  });

  testWidgets('returns to its store when the last cart item is cleared', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final cart = _cart(storeSlug: 'smille-foods');
    await cart.flushPendingChanges();
    addTearDown(cart.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  const Text('Home Smille Foods'),
                  ElevatedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const StoreCartPage(
                          storeSlug: 'smille-foods',
                          deliveryEnabled: false,
                          pickupEnabled: true,
                          returnToStoreWhenEmpty: true,
                        ),
                      ),
                    ),
                    child: const Text('Abrir sacola'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir sacola'));
    await tester.pumpAndSettle();
    expect(find.text('Indisponível'), findsOneWidget);

    cart.clear();
    await cart.flushPendingChanges();
    await tester.pumpAndSettle();

    expect(find.text('Home Smille Foods'), findsOneWidget);
    expect(find.text('Sua sacola está vazia.'), findsNothing);
  });

  testWidgets(
    'shows the medicine icon for an empty cart and a safe back button',
    (tester) async {
      final cart = StoreCart();
      addTearDown(cart.dispose);
      final router = GoRouter(
        initialLocation: '/client/home',
        routes: [
          GoRoute(
            path: '/client/home',
            builder: (context, state) => Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => context.push('/cart'),
                  child: const Text('Abrir sacola'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/cart',
            builder: (context, state) => const StoreCartPage(),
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
      await tester.tap(find.text('Abrir sacola'));
      await tester.pumpAndSettle();

      expect(find.text('Sua sacola está vazia.'), findsOneWidget);
      expect(find.text('Confirmar pedido'), findsNothing);
      expect(find.byTooltip('Voltar'), findsOneWidget);
      final cartIcon = tester.widget<RemoteAssetImage>(
        find.byKey(const Key('store-cart-header-icon')),
      );
      expect(cartIcon.assetPath, 'assets/icon/icone2/remedio.webp');

      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();
      expect(find.text('Abrir sacola'), findsOneWidget);

      router.go('/cart');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();
      expect(find.text('Abrir sacola'), findsOneWidget);
    },
  );

  testWidgets(
    'aligns product details without overflowing compact product cards',
    (tester) async {
      const product = PlaceCatalogItem(
        productKey: 'product-1',
        name: 'Combo: Pastel + Coca-Cola 350ml',
        description: '',
        image: '',
        price: 'R\$ 26,90',
        priceCents: 2690,
        priceOriginal: 'R\$ 59,90',
        category: 'Qualidade, Óleo de Algodão',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.15)),
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 183.4,
                  height: 336,
                  child: FreshBuyerProductCard(product: product, onTap: () {}),
                ),
              ),
            ),
          ),
        ),
      );

      final card = tester.getRect(find.byType(FreshBuyerProductCard));
      final category = tester.getRect(find.text('Qualidade, Óleo de Algodão'));
      final name = tester.getRect(find.text(product.name));
      final price = tester.getRect(find.text('R\$ 26,90'));
      final originalPrice = tester.getRect(find.text('R\$ 59,90'));
      final detailsButton = find.byTooltip('Ver detalhes de ${product.name}');
      final bagIcon = find.byWidgetPredicate(
        (widget) =>
            widget is RemoteAssetImage &&
            widget.assetPath == 'assets/icon/icone2/sacola-de-compras.webp',
      );
      expect(category.left, closeTo(card.left + 10, 1));
      expect(name.left, closeTo(card.left + 10, 1));
      expect(price.left, closeTo(card.left + 10, 1));
      expect(price.left, greaterThanOrEqualTo(card.left));
      expect(price.right, lessThanOrEqualTo(card.right));
      expect(originalPrice.left, closeTo(card.left + 10, 1));
      expect(originalPrice.left, greaterThanOrEqualTo(card.left));
      expect(originalPrice.right, lessThanOrEqualTo(card.right));
      expect(tester.getSize(detailsButton), const Size(64, 64));
      final bagImage = tester.widget<RemoteAssetImage>(bagIcon);
      expect(bagImage.width, 56);
      expect(bagImage.height, 56);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('applies Fresh Buyer styling only within storefront screens', (
    tester,
  ) async {
    final appTheme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4B67CA)),
    );
    const product = PlaceCatalogItem(
      productKey: 'product-1',
      name: 'Produto',
      description: '',
      image: '',
      price: 'R\$ 12,00',
      priceCents: 1200,
      category: 'Destaques',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: const StoreProductPage(
          product: product,
          storeKey: 'store-1',
          storeName: 'Loja',
          storePhone: null,
        ),
      ),
    );

    final storefrontTheme = tester
        .widgetList<Theme>(
          find.descendant(
            of: find.byType(StoreProductPage),
            matching: find.byType(Theme),
          ),
        )
        .last
        .data;
    expect(
      storefrontTheme.scaffoldBackgroundColor,
      FreshBuyerStorefrontTheme.surface,
    );
    expect(storefrontTheme.cardTheme.color, FreshBuyerStorefrontTheme.card);
    expect(storefrontTheme.cardTheme.elevation, 0);
    expect(storefrontTheme.cardTheme.shadowColor, Colors.transparent);
    expect(
      (storefrontTheme.cardTheme.shape! as RoundedRectangleBorder).side.color,
      FreshBuyerStorefrontTheme.border,
    );
    expect(
      storefrontTheme.elevatedButtonTheme.style?.backgroundColor?.resolve({}),
      FreshBuyerStorefrontTheme.brand,
    );
    final addToCartButton = tester.widget<ElevatedButton>(
      find.byKey(const ValueKey('add-to-cart-button')),
    );
    expect(
      addToCartButton.style?.backgroundColor?.resolve({}),
      FreshBuyerStorefrontTheme.storeTypeColor('retail'),
    );
    expect(addToCartButton.style?.foregroundColor?.resolve({}), Colors.white);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('add-to-cart-action')),
        matching: find.text('Adicionar à sacola • R\$ 12,00'),
      ),
      findsOneWidget,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('add-to-cart-action'))).width,
      closeTo((tester.getSize(find.byType(Scaffold).first).width - 40) / 2, 1),
    );
    expect(
      tester.getSize(find.byTooltip('Aumentar quantidade')).height,
      greaterThanOrEqualTo(48),
    );
    expect(appTheme.colorScheme.primary, isNot(FreshBuyerStorefrontTheme.ink));
  });

  testWidgets('lets customers swipe through a product media carousel', (
    tester,
  ) async {
    const product = PlaceCatalogItem(
      productKey: 'product-media',
      name: 'Produto com fotos',
      description: '',
      image: '',
      price: 'R\$ 12,00',
      priceCents: 1200,
      category: 'Destaques',
      media: [
        StoreProductMedia(
          id: 'media-1',
          mediaType: 'IMAGE',
          url: 'https://store.example.test/media-1',
          position: 0,
        ),
        StoreProductMedia(
          id: 'media-2',
          mediaType: 'IMAGE',
          url: 'https://store.example.test/media-2',
          position: 1,
        ),
      ],
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: StoreProductPage(
          product: product,
          storeKey: 'store-1',
          storeName: 'Loja',
          storePhone: null,
        ),
      ),
    );

    expect(find.text('1 / 2'), findsOneWidget);
    await tester.drag(find.byType(PageView).first, const Offset(-700, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('uses app red for food and category colors for other stores', (
    tester,
  ) async {
    const product = PlaceCatalogItem(
      productKey: 'product-1',
      name: 'Produto',
      description: '',
      image: '',
      price: 'R\$ 12,00',
      priceCents: 1200,
      category: 'Destaques',
    );
    const categoryColors = {
      'market': Color(0xFF2563EB),
      'food': AppAppearance.appRed,
      'pet': AppAppearance.freshBuyerPet,
      'pharmacy': AppAppearance.freshBuyerPharmacyAction,
      'retail': Color(0xFF059669),
    };

    for (final entry in categoryColors.entries) {
      await tester.pumpWidget(
        MaterialApp(
          home: StoreProductPage(
            product: product,
            storeKey: 'store-1',
            storeName: 'Loja',
            storePhone: null,
            storeType: entry.key,
          ),
        ),
      );

      final button = tester.widget<ElevatedButton>(
        find.byKey(const ValueKey('add-to-cart-button')),
      );
      expect(
        button.style?.backgroundColor?.resolve({}),
        entry.value,
        reason: entry.key,
      );
    }
  });

  testWidgets('keeps pickup-only mode when adding a store product', (
    tester,
  ) async {
    final cart = StoreCart();
    final service = StoreService(
      client: MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.endsWith('/stores/test-store')) {
          return http.Response(
            jsonEncode(
              _storeJson(
                slug: 'test-store',
                deliveryEnabled: false,
                pickupEnabled: true,
              ),
            ),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );
    addTearDown(service.dispose);
    const product = PlaceCatalogItem(
      productKey: 'test-product-1',
      name: 'Produto de teste',
      description: '',
      image: '',
      price: 'R\$ 12,00',
      priceCents: 1200,
      category: 'Cardápio',
    );

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: StoreProductPage(
            product: product,
            storeKey: 'test-store',
            storeSlug: 'test-store',
            storeName: 'TESTE - Restaurante',
            storePhone: null,
            storeType: 'restaurant',
            storeOpenNow: true,
            deliveryEnabled: false,
            pickupEnabled: true,
            storeService: service,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('add-to-cart-button')));
    await tester.pumpAndSettle();

    expect(find.byType(StoreCartPage), findsOneWidget);
    expect(
      find.byKey(const ValueKey('delivery-method-pickup')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('delivery-method-delivery')),
      findsNothing,
    );
    expect(find.text('Pague ao retirar na loja'), findsOneWidget);
  });

  testWidgets('shows all menu drinks and sides in horizontal scroll lists', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final cart = StoreCart();
    addTearDown(cart.dispose);
    http.Request? catalogRequest;
    final client = MockClient((request) async {
      catalogRequest = request;
      if (request.url.path.endsWith('/stores/smille-foods/catalog')) {
        return http.Response(
          jsonEncode({
            'storeId': 'food-store',
            'slug': 'smille-foods',
            'name': 'Lanchonete',
            'categories': [
              {
                'id': 'soda',
                'name': 'Refrigerantes/Água',
                'slug': 'refrigerantes-agua',
              },
              {'id': 'juice', 'name': 'Sucos', 'slug': 'sucos'},
              {'id': 'beer', 'name': 'Cervejas', 'slug': 'cervejas'},
              {
                'id': 'sides',
                'name': 'Fritas e Entradas',
                'slug': 'fritas-e-entradas',
              },
              {'id': 'burgers', 'name': 'Burgers', 'slug': 'burgers'},
            ],
            'products': [
              {
                'id': 'beer-bud',
                'name': 'Budweiser',
                'description': 'Long neck',
                'priceCents': 1200,
                'categoryId': 'beer',
                'category': 'Cervejas',
              },
              {
                'id': 'water',
                'name': 'Água mineral',
                'description': 'Sem gás',
                'priceCents': 300,
                'categoryId': 'soda',
                'category': 'Refrigerantes/Água',
              },
              {
                'id': 'fries',
                'name': 'Batata frita',
                'description': 'Porção individual',
                'priceCents': 800,
                'categoryId': 'sides',
                'category': 'Fritas e Entradas',
              },
              {
                'id': 'main-burger',
                'name': 'Cheeseburguer',
                'priceCents': 2500,
                'categoryId': 'burgers',
                'category': 'Burgers',
              },
              {
                'id': 'drink-cola',
                'name': 'Coca Cola',
                'description': 'Lata 350 ml',
                'priceCents': 500,
                'categoryId': 'soda',
                'category': 'Refrigerantes/Água',
              },
              {
                'id': 'juice-orange',
                'name': 'Suco de laranja',
                'description': 'Natural',
                'priceCents': 700,
                'categoryId': 'juice',
                'category': 'Sucos',
              },
              {
                'id': 'water-coconut',
                'name': 'Água de coco',
                'description': 'Natural',
                'priceCents': 400,
                'categoryId': 'soda',
                'category': 'Refrigerantes/Água',
              },
              {
                'id': 'side-onion',
                'name': 'Onion Pop',
                'description': 'Porção individual',
                'priceCents': 600,
                'categoryId': 'sides',
                'category': 'Fritas e Entradas',
              },
              {
                'id': 'dish-burger',
                'name': 'Hambúrguer artesanal',
                'priceCents': 2000,
                'categoryId': 'burgers',
                'category': 'Burgers',
              },
            ],
            'services': [],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    addTearDown(client.close);
    final storeService = StoreService(client: client);
    addTearDown(storeService.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: StoreProductPage(
            product: const PlaceCatalogItem(
              productKey: 'dish-burger',
              name: 'Hambúrguer artesanal',
              description: 'Pão, carne e queijo',
              image: '',
              price: 'R\$ 20,00',
              priceCents: 2000,
              category: 'Hambúrgueres',
            ),
            storeKey: 'food-store',
            storeSlug: 'smille-foods',
            storeName: 'Lanchonete',
            storePhone: null,
            storeType: 'food',
            storeOpenNow: true,
            pickupEnabled: true,
            storeService: storeService,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('food-menu-beverage-drink-cola')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(catalogRequest?.url.path, endsWith('/stores/smille-foods/catalog'));
    expect(
      find.byKey(const ValueKey('food-recommendations-banner')),
      findsNothing,
    );
    expect(find.text('Complete seu pedido'), findsNothing);
    expect(
      find.byKey(const ValueKey('food-menu-beverages-scroll')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('food-menu-accompaniments-scroll')),
      findsOneWidget,
    );
    final beverageList = find.byKey(
      const ValueKey('food-menu-beverages-scroll'),
    );
    final accompanimentList = find.byKey(
      const ValueKey('food-menu-accompaniments-scroll'),
    );
    final beverageCards = find.descendant(
      of: beverageList,
      matching: find.byType(InkWell),
    );
    final beverageViewport = tester.getRect(beverageList);
    final fullyVisibleBeverageCards = beverageCards.evaluate().where((element) {
      final card = tester.getRect(find.byWidget(element.widget));
      return card.left >= beverageViewport.left &&
          card.right <= beverageViewport.right;
    }).length;
    expect(fullyVisibleBeverageCards, 4);
    expect(
      find.descendant(of: accompanimentList, matching: find.byType(InkWell)),
      findsNWidgets(2),
    );
    final sodaX = tester
        .getTopLeft(find.byKey(const ValueKey('food-menu-beverage-drink-cola')))
        .dx;
    final waterX = tester
        .getTopLeft(find.byKey(const ValueKey('food-menu-beverage-water')))
        .dx;
    final juiceX = tester
        .getTopLeft(
          find.byKey(const ValueKey('food-menu-beverage-juice-orange')),
        )
        .dx;
    final waterCoconutX = tester
        .getTopLeft(
          find.byKey(const ValueKey('food-menu-beverage-water-coconut')),
        )
        .dx;
    expect(sodaX, lessThan(waterX));
    expect(waterX, lessThan(juiceX));
    expect(juiceX, lessThan(waterCoconutX));
    expect(
      tester
          .getSize(find.byKey(const ValueKey('food-menu-beverage-drink-cola')))
          .width,
      closeTo(393 * 0.2, 0.1),
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('food-menu-beverage-beer-bud')),
      100,
      scrollable: find.descendant(
        of: beverageList,
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    final waterCoconutAfterScrollX = tester
        .getTopLeft(
          find.byKey(const ValueKey('food-menu-beverage-water-coconut')),
        )
        .dx;
    final beerX = tester
        .getTopLeft(find.byKey(const ValueKey('food-menu-beverage-beer-bud')))
        .dx;
    expect(waterCoconutAfterScrollX, lessThan(beerX));
    await tester.drag(beverageList, const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('add-to-cart-action')),
        matching: find.text('Adicionar à sacola • R\$ 20,00'),
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('food-menu-beverage-drink-cola')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('food-menu-accompaniment-fries')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Aumentar quantidade'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('add-to-cart-action')),
        matching: find.text('Adicionar à sacola • R\$ 66,00'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('add-to-cart-button')));
    await tester.pumpAndSettle();

    expect(cart.lines.map((line) => line.product.productKey), [
      'dish-burger',
      'drink-cola',
      'fries',
    ]);
    expect(cart.lines.map((line) => line.quantity), [2, 2, 2]);
    expect(cart.subtotalCents, 6600);
  });

  testWidgets('hides menu add-ons when the catalog has no drinks or sides', (
    tester,
  ) async {
    final cart = StoreCart();
    addTearDown(cart.dispose);
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'storeId': 'food-store',
          'slug': 'smille-foods',
          'name': 'Restaurante Smille Foods',
          'categories': [],
          'products': [],
          'services': [],
        }),
        200,
      ),
    );
    addTearDown(client.close);
    final storeService = StoreService(client: client);
    addTearDown(storeService.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: StoreProductPage(
            product: const PlaceCatalogItem(
              productKey: 'hot-dog',
              name: 'Cachorro Quente Completo',
              description: 'Pão, salsicha e molho.',
              image: '',
              price: r'R\$ 13,90',
              priceCents: 1390,
              category: 'Lanches',
            ),
            storeKey: 'food-store',
            storeSlug: 'smille-foods',
            storeName: 'Restaurante Smille Foods',
            storePhone: null,
            storeType: 'food',
            storeOpenNow: true,
            storeService: storeService,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('food-recommendations-banner')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('food-menu-beverages-scroll')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('food-menu-accompaniments-scroll')),
      findsNothing,
    );
    expect(find.text('Complete seu pedido'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('food product supports multiple ingredient removals at no cost', (
    tester,
  ) async {
    final cart = StoreCart();
    const product = PlaceCatalogItem(
      productKey: 'food-1',
      name: 'X-salada',
      description: 'Pão, carne, queijo, cebola e tomate.',
      image: '',
      price: 'R\$ 17,90',
      priceCents: 1790,
      category: 'Lanches',
      optionGroups: [
        PlaceMenuOptionGroupData(
          id: 'ingredients',
          name: 'Ingredientes',
          required: true,
          maxSelections: 1,
          options: [
            PlaceMenuOptionData(id: 'onion', name: 'Cebola', priceCents: 0),
            PlaceMenuOptionData(id: 'tomato', name: 'Tomate', priceCents: 0),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: const MaterialApp(
          home: StoreProductPage(
            product: product,
            storeKey: 'food-store',
            storeName: 'Lanchonete',
            storePhone: null,
            storeType: 'food',
            storeOpenNow: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Complementos e ingredientes'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Complementos e ingredientes'), findsOneWidget);
    expect(find.text('Ingredientes para retirar'), findsOneWidget);
    expect(
      find.textContaining('selecione os ingredientes que deseja retirar'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<ElevatedButton>(
            find.byKey(const ValueKey('add-to-cart-button')),
          )
          .onPressed,
      isNotNull,
    );

    final onionOption = find.widgetWithText(CheckboxListTile, 'Cebola');
    final tomatoOption = find.widgetWithText(CheckboxListTile, 'Tomate');
    await tester.ensureVisible(onionOption);
    await tester.tap(onionOption);
    await tester.pumpAndSettle();
    await tester.ensureVisible(tomatoOption);
    await tester.tap(tomatoOption);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('add-to-cart-action')),
        matching: find.text('Adicionar à sacola • R\$ 17,90'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('add-to-cart-button')));
    await tester.pumpAndSettle();

    expect(find.text('Sem Cebola, Sem Tomate'), findsOneWidget);
    expect(cart.lines.single.selectedOptions.map((option) => option.name), [
      'Sem Cebola',
      'Sem Tomate',
    ]);
    expect(
      cart.lines.single.selectedOptions.every(
        (option) => option.priceCents == 0,
      ),
      isTrue,
    );
    expect(cart.subtotalCents, 1790);
    cart.dispose();
  });

  testWidgets('registers backend-store orders in Cloudflare D1', (
    tester,
  ) async {
    final cart = _cart(productId: 'product-1');
    addTearDown(cart.dispose);
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET' &&
            request.url.path.endsWith('/stores/smille-foods')) {
          return http.Response(
            jsonEncode(_storeJson(deliveryEnabled: false, pickupEnabled: true)),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.path.endsWith('/payment-options')) {
          return http.Response(jsonEncode({'pixAvailable': true}), 200);
        }
        if (request.url.path.endsWith('/payments/pix')) {
          return http.Response(
            jsonEncode({
              'id': 'order-1',
              'status': 'PENDING',
              'totalCents': 2690,
              'deliveryMethod': 'PICKUP',
              'paymentMethod': 'PIX',
              'paymentStatus': 'PENDING',
              'pix': {'qrCode': 'pix-code', 'qrCodeBase64': 'cGl4'},
            }),
            201,
          );
        }
        return http.Response(
          jsonEncode({
            'id': 'order-1',
            'status': 'PENDING',
            'totalCents': 2690,
            'deliveryMethod': 'PICKUP',
            'paymentMethod': 'PIX',
            'paymentStatus': 'UNPAID',
            'createdAt': '2026-11-07T12:00:00.000Z',
          }),
          201,
        );
      }),
      tokenProvider: () => 'current-token',
    );
    addTearDown(service.dispose);
    final router = GoRouter(
      initialLocation: '/cart',
      routes: [
        GoRoute(
          path: '/cart',
          builder: (context, state) => StoreCartPage(
            storeSlug: 'smille-foods',
            deliveryEnabled: false,
            pickupEnabled: true,
            storeService: service,
          ),
        ),
        GoRoute(
          path: '/client/store-orders',
          builder: (context, state) =>
              Scaffold(body: Text('Acompanhamento do pedido: ${state.extra}')),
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
    expect(tester.takeException(), isNull);
    expect(find.text('Confirmar pedido'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('delivery-method-pickup')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delivery-method-summary')), findsOneWidget);
    await tester.tap(find.byKey(const Key('delivery-method-summary-edit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delivery-method-summary')), findsNothing);
    final itemCard = tester.widget<Card>(find.byType(Card).first);
    final itemCardShape = itemCard.shape! as RoundedRectangleBorder;
    expect(
      itemCardShape.borderRadius,
      BorderRadius.circular(AppAppearance.radiusMedium),
    );
    expect(
      find.byKey(const ValueKey('store-order-payment-selector')),
      findsOneWidget,
    );
    final confirmButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Confirmar pedido'),
    );
    expect(
      confirmButton.style!.backgroundColor!.resolve({}),
      FreshBuyerStorefrontTheme.profileTabSelected,
    );
    expect(
      confirmButton.style!.backgroundColor!.resolve({WidgetState.disabled}),
      AppAppearance.neutralGray,
    );
    await tester.tap(find.text('Alterar'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('payment-method-PIX')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('payment-method-CASH_AT_PICKUP')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('payment-method-CARD_AT_PICKUP')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('payment-method-CASH_ON_DELIVERY')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('payment-method-PIX')));
    await tester.pumpAndSettle();
    expect(find.text('Pix pelo Mercado Pago'), findsOneWidget);
    await tester.tap(find.text('Confirmar pedido'));
    await tester.pumpAndSettle();

    final orderRequest = requests.singleWhere(
      (request) => request.url.path.endsWith('/orders'),
    );
    expect(orderRequest.method, 'POST');
    expect(orderRequest.url.path, '/api/v1/stores/smille-foods/orders');
    expect(orderRequest.headers['idempotency-key'], isNotEmpty);
    expect(jsonDecode(orderRequest.body), {
      'items': [
        {'productId': 'product-1', 'quantity': 1},
      ],
      'deliveryMethod': 'PICKUP',
      'paymentMethod': 'PIX',
    });

    expect(
      requests.any(
        (request) => request.url.path.endsWith('/orders/order-1/payments/pix'),
      ),
      isTrue,
    );
    expect(find.text('Acompanhamento do pedido: order-1'), findsOneWidget);
    expect(cart.isEmpty, isTrue);
  });

  testWidgets('starts guest QR Pix payment and opens protected confirmation', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final cart = StoreCart();
    addTearDown(cart.dispose);
    expect(
      cart.attachDiningTable(
        storeKey: 'store-1',
        storeSlug: 'smille-foods',
        storeName: 'Smille Foods',
        tablePublicId: 'public-table-1',
        tableLabel: 'Mesa 1',
        orderChannel: 'QR',
      ),
      isTrue,
    );
    cart.addProduct(
      storeKey: 'store-1',
      storeSlug: 'smille-foods',
      storeName: 'Smille Foods',
      storePhone: '9999999999',
      product: PlaceCatalogItem(
        productKey: 'product-1',
        name: 'Combo pastel',
        description: '',
        image: '',
        price: 'R\$ 26,90',
        priceCents: 2690,
        category: 'Destaques',
      ),
      selectedOptions: const [],
      quantity: 1,
      note: '',
    );
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET' &&
            request.url.path.endsWith('/stores/smille-foods')) {
          return http.Response(
            jsonEncode(_storeJson(deliveryEnabled: false, pickupEnabled: true)),
            200,
          );
        }
        if (request.url.path.endsWith('/payment-options')) {
          return http.Response(jsonEncode({'pixAvailable': true}), 200);
        }
        if (request.method == 'POST' &&
            request.url.path.endsWith('/payments/pix')) {
          return http.Response(
            jsonEncode({
              'id': 'guest-order-1',
              'status': 'PENDING',
              'totalCents': 2690,
              'deliveryMethod': 'PICKUP',
              'paymentMethod': 'PIX',
              'paymentStatus': 'PENDING',
              'pix': {'qrCode': 'pix-code', 'qrCodeBase64': 'cGl4'},
            }),
            200,
          );
        }
        if (request.method == 'POST' && request.url.path.endsWith('/orders')) {
          return http.Response(
            jsonEncode({
              'id': 'guest-order-1',
              'status': 'PENDING',
              'totalCents': 2690,
              'deliveryMethod': 'PICKUP',
              'paymentMethod': 'PIX',
              'guestAccessToken': 'signed-guest-token',
            }),
            201,
          );
        }
        return http.Response('{}', 200);
      }),
      tokenProvider: () => null,
    );
    addTearDown(service.dispose);
    final router = GoRouter(
      initialLocation: '/cart',
      routes: [
        GoRoute(
          path: '/cart',
          builder: (context, state) => StoreCartPage(
            storeSlug: 'smille-foods',
            deliveryEnabled: false,
            pickupEnabled: true,
            storeService: service,
          ),
        ),
        GoRoute(
          path: '/client/dining-order-confirmation',
          builder: (context, state) {
            final extra = state.extra! as Map<String, dynamic>;
            return Scaffold(body: Text('Token: ${extra['guestAccessToken']}'));
          },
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

    expect(find.text('Confirmar pedido'), findsOneWidget);
    await tester.tap(find.text('Alterar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('payment-method-PIX')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('guest-dining-pix-email')),
      'visitante@example.test',
    );
    await tester.tap(find.text('Confirmar pedido'));
    await tester.pumpAndSettle();

    final orderRequest = requests.singleWhere(
      (request) =>
          request.method == 'POST' && request.url.path.endsWith('/orders'),
    );
    expect(jsonDecode(orderRequest.body), {
      'items': [
        {'productId': 'product-1', 'quantity': 1},
      ],
      'deliveryMethod': 'PICKUP',
      'orderChannel': 'QR',
      'tablePublicId': 'public-table-1',
      'paymentMethod': 'PIX',
    });
    expect(orderRequest.headers.containsKey('Authorization'), isFalse);
    final pixRequest = requests.singleWhere(
      (request) => request.url.path.endsWith('/payments/pix'),
    );
    expect(pixRequest.headers['X-Dining-Guest-Token'], 'signed-guest-token');
    expect(jsonDecode(pixRequest.body), {'email': 'visitante@example.test'});
    expect(find.text('Token: signed-guest-token'), findsOneWidget);
  });

  testWidgets('hides pickup choice when a store has disabled it', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final cart = _cart(storeSlug: 'smille-foods');
    addTearDown(cart.dispose);
    final service = StoreService(
      client: MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.endsWith('/stores/smille-foods')) {
          return http.Response(
            jsonEncode(_storeJson(deliveryEnabled: true, pickupEnabled: false)),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: StoreCartPage(
            storeSlug: 'smille-foods',
            deliveryEnabled: true,
            pickupEnabled: false,
            storeService: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('delivery-method-delivery')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('delivery-method-pickup')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a closed-store notice and blocks cart checkout', (
    tester,
  ) async {
    final cart = _cart(storeSlug: 'smille-foods');
    addTearDown(cart.dispose);
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET' &&
            request.url.path.endsWith('/stores/smille-foods')) {
          return http.Response(
            jsonEncode(
              _storeJson(
                openNow: false,
                openingHours: _opensTomorrowLate(),
                deliveryEnabled: false,
              ),
            ),
            200,
          );
        }
        if (request.url.path.endsWith('/payment-options')) {
          return http.Response(jsonEncode({'pixAvailable': false}), 200);
        }
        return http.Response('{}', 200);
      }),
      tokenProvider: () => 'current-token',
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: StoreCartPage(
            storeSlug: 'smille-foods',
            deliveryEnabled: false,
            pickupEnabled: true,
            storeService: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Fechado · abre em'), findsOneWidget);
    final checkoutButton = find.widgetWithText(ElevatedButton, 'Indisponível');
    expect(checkoutButton, findsOneWidget);
    expect(tester.widget<ElevatedButton>(checkoutButton).onPressed, isNull);
    expect(
      requests.any(
        (request) =>
            request.method == 'POST' && request.url.path.endsWith('/orders'),
      ),
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('includes building complement in Cloudflare order notes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 745);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final cart = _cart(productId: 'product-1');
    final requests = <http.Request>[];
    final mapsService = MapsService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/geo/reverse')) {
          return http.Response(
            jsonEncode({'address': 'Rua Atual, 10, Imperatriz'}),
            200,
          );
        }
        if (request.url.path.endsWith('/geo/places/autocomplete')) {
          return http.Response(
            jsonEncode({
              'provider': 'osm',
              'predictions': [
                {
                  'place_id': 'osm:street-2',
                  'description': 'Rua das Flores, 15, Imperatriz',
                  'structured_formatting': {
                    'main_text': 'Rua das Flores, 15',
                    'secondary_text': 'Imperatriz, MA',
                  },
                  'types': ['address'],
                  'meta': {'kind': 'address', 'lat': -5.54, 'lng': -47.46},
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
      tokenProvider: () => 'current-token',
    );
    final locationProvider = _FakeLocationProvider(
      Position(
        longitude: -47.4777,
        latitude: -5.5266,
        timestamp: DateTime.now(),
        accuracy: 1,
        altitude: 0,
        altitudeAccuracy: 1,
        heading: 0,
        headingAccuracy: 1,
        speed: 0,
        speedAccuracy: 0,
      ),
    );
    addTearDown(mapsService.dispose);
    addTearDown(locationProvider.dispose);
    final quotedAddresses = <String>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET' &&
            request.url.path.endsWith('/stores/smille-foods')) {
          return http.Response(
            jsonEncode(_storeJson(deliveryEnabled: true, pickupEnabled: true)),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.path.endsWith('/payment-options')) {
          return http.Response(jsonEncode({'pixAvailable': false}), 200);
        }
        if (request.method == 'GET' &&
            request.url.path.endsWith('/client/store-delivery-address')) {
          return http.Response(jsonEncode({'address': null}), 200);
        }
        if (request.method == 'PUT' &&
            request.url.path.endsWith('/client/store-delivery-address')) {
          return http.Response(request.body, 200);
        }
        if (request.url.path.endsWith('/delivery-quotes')) {
          final address =
              (jsonDecode(request.body)
                      as Map<String, dynamic>)['deliveryAddress']
                  as String;
          quotedAddresses.add(address);
          return http.Response(
            jsonEncode({
              'id': 'quote-${quotedAddresses.length}',
              'deliveryFeeCents': quotedAddresses.length == 1 ? 500 : 700,
              'deliveryAddress': address,
            }),
            201,
          );
        }
        return http.Response(
          jsonEncode({
            'id': 'order-1',
            'status': 'PENDING',
            'totalCents': 3390,
            'deliveryMethod': 'DELIVERY',
            'paymentMethod': 'CASH_ON_DELIVERY',
            'paymentStatus': 'UNPAID',
            'createdAt': '2026-11-07T12:00:00.000Z',
          }),
          201,
        );
      }),
      tokenProvider: () => 'current-token',
    );
    final router = GoRouter(
      initialLocation: '/cart',
      routes: [
        GoRoute(
          path: '/cart',
          builder: (_, _) => StoreCartPage(
            storeSlug: 'smille-foods',
            deliveryEnabled: true,
            pickupEnabled: true,
            mapsService: mapsService,
            locationProvider: locationProvider,
            storeService: service,
          ),
        ),
        GoRoute(
          path: '/client/store-orders',
          builder: (_, state) =>
              Scaffold(body: Text('Pedido registrado: ${state.extra}')),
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

    expect(quotedAddresses, ['Rua Atual, 10, Imperatriz']);
    expect(find.byKey(const Key('delivery-address-summary')), findsOneWidget);
    await tester.tap(find.byKey(const Key('delivery-address-summary-edit')));
    await tester.pumpAndSettle();
    final addressField = find.byKey(const Key('delivery-address-field'));
    await tester.scrollUntilVisible(
      addressField,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(addressField, 'Rua das Flores, 15, Imperatriz');
    await tester.pumpAndSettle();
    final addressSuggestion = find.byKey(
      const Key('delivery-address-suggestion-0'),
    );
    expect(addressSuggestion, findsOneWidget);
    await tester.tap(addressSuggestion);
    await tester.pumpAndSettle();
    expect(quotedAddresses, [
      'Rua Atual, 10, Imperatriz',
      'Rua das Flores, 15, Imperatriz',
    ]);
    expect(find.byKey(const Key('delivery-address-summary')), findsOneWidget);
    expect(addressField, findsNothing);
    await tester.tap(find.byKey(const Key('delivery-address-summary-edit')));
    await tester.pumpAndSettle();
    expect(addressField, findsOneWidget);
    expect(
      tester.widget<TextField>(addressField).controller!.text,
      'Rua das Flores, 15, Imperatriz',
    );
    await tester.ensureVisible(find.text('Confirmar pedido'));
    final disabledConfirmButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Confirmar pedido'),
    );
    expect(disabledConfirmButton.onPressed, isNull);
    expect(
      disabledConfirmButton.style!.backgroundColor!.resolve({
        WidgetState.disabled,
      }),
      AppAppearance.neutralGray,
    );

    final initialApartment = find.byKey(
      const ValueKey('delivery-residence-apartment'),
    );
    await tester.ensureVisible(initialApartment);
    await tester.tap(initialApartment);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('delivery-complement-field')),
      'Bloco B, apartamento 12',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delivery-building-summary')), findsOneWidget);
    expect(find.byKey(const Key('delivery-building-choice')), findsNothing);
    await tester.tap(find.byKey(const Key('delivery-building-summary-edit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delivery-building-choice')), findsOneWidget);
    final apartment = find.byKey(
      const ValueKey('delivery-residence-apartment'),
    );
    await tester.ensureVisible(apartment);
    await tester.tap(apartment);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('R\$ 7,00'));
    expect(find.text('R\$ 7,00'), findsOneWidget);
    expect(find.byKey(const Key('delivery-building-summary')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('delivery-complement-field')))
          .controller!
          .text,
      'Bloco B, apartamento 12',
    );
    await tester.ensureVisible(find.text('Confirmar pedido'));
    expect(
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Confirmar pedido'),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Confirmar pedido'),
          )
          .style!
          .backgroundColor!
          .resolve({}),
      FreshBuyerStorefrontTheme.profileTabSelected,
    );
    await tester.tap(find.text('Confirmar pedido'));
    await tester.pumpAndSettle();

    final orderRequest = requests.singleWhere(
      (request) => request.url.path.endsWith('/orders'),
    );
    final orderBody = jsonDecode(orderRequest.body) as Map<String, dynamic>;
    expect(orderBody['deliveryAddress'], 'Rua das Flores, 15, Imperatriz');
    expect(orderBody['deliveryQuoteId'], 'quote-2');
    expect(
      orderBody['notes'],
      'Tipo de residência: Apartamento\n'
      'Complemento da entrega: Bloco B, apartamento 12',
    );
    expect(find.text('Pedido registrado: order-1'), findsOneWidget);
    expect(router.state.uri.path, '/client/store-orders');
    expect(router.state.extra, 'order-1');
    service.dispose();
  });

  testWidgets('sends the complete order to the store WhatsApp', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cart = _cart();
    Uri? openedUri;
    final service = StoreService(
      client: MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.endsWith('/client/store-delivery-address')) {
          return http.Response(jsonEncode({'address': null}), 200);
        }
        if (request.method == 'PUT' &&
            request.url.path.endsWith('/client/store-delivery-address')) {
          return http.Response(request.body, 200);
        }
        return http.Response('{}', 200);
      }),
      tokenProvider: () => 'current-token',
    );
    final mapsService = MapsService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/geo/places/autocomplete')) {
          return http.Response(
            jsonEncode({
              'provider': 'osm',
              'predictions': [
                {
                  'place_id': 'osm:street-1',
                  'description': 'Rua das Flores, 15, Imperatriz',
                  'structured_formatting': {
                    'main_text': 'Rua das Flores, 15',
                    'secondary_text': 'Imperatriz, MA',
                  },
                  'types': ['address'],
                  'meta': {'kind': 'address', 'lat': -5.54, 'lng': -47.46},
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
      tokenProvider: () => 'current-token',
    );
    addTearDown(service.dispose);
    addTearDown(mapsService.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: StoreCartPage(
            launchWhatsApp: (uri) async {
              openedUri = uri;
              return true;
            },
            storeService: service,
            mapsService: mapsService,
          ),
        ),
      ),
    );

    expect(find.text('Enviar pedido pelo WhatsApp'), findsOneWidget);
    expect(find.byTooltip('Usar minha localização'), findsOneWidget);
    expect(find.text('Usar minha localização'), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const Key('delivery-address-field')),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(
      find.byKey(const Key('delivery-address-field')),
      'Rua das Flores, 15',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final addressSuggestion = find.byKey(
      const Key('delivery-address-suggestion-0'),
    );
    expect(addressSuggestion, findsOneWidget);
    await tester.tap(addressSuggestion);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delivery-address-summary')), findsOneWidget);
    final residenceQuestion = find.text('Qual é o tipo do endereço?');
    await tester.ensureVisible(residenceQuestion);
    expect(residenceQuestion, findsOneWidget);
    expect(find.text('Pagamento e taxa confirmados com a loja.'), findsNothing);
    expect(find.text('PIX'), findsNothing);
    expect(find.text('Cartão'), findsNothing);

    final apartment = find.byKey(
      const ValueKey('delivery-residence-apartment'),
    );
    await tester.ensureVisible(apartment);
    expect(find.text('Casa'), findsOneWidget);
    expect(find.text('Apartamento'), findsOneWidget);
    await tester.tap(apartment);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delivery-complement-field')), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNull,
    );
    await tester.enterText(
      find.byKey(const Key('delivery-complement-field')),
      'Bloco B, apartamento 12',
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNotNull,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final sendButton = find.widgetWithText(
      ElevatedButton,
      'Enviar pedido pelo WhatsApp',
    );
    await tester.ensureVisible(sendButton);
    await tester.tap(sendButton);
    await tester.pumpAndSettle();

    expect(openedUri?.host, 'wa.me');
    expect(openedUri?.path, '/559999999999');
    expect(openedUri?.queryParameters['text'], contains('Combo pastel'));
    expect(openedUri?.queryParameters['text'], contains('Rua das Flores, 15'));
    expect(
      openedUri?.queryParameters['text'],
      contains('*Complemento:* Bloco B, apartamento 12'),
    );
    expect(
      openedUri?.queryParameters['text'],
      contains('*Tipo de endereço:* Apartamento'),
    );
    expect(openedUri?.queryParameters['text'], contains('R\$ 26,90'));
    expect(cart.isEmpty, isFalse);
  });

  testWidgets('selects delivery or pickup using accessible option cards', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final cart = _cart();
    addTearDown(cart.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: const MaterialApp(home: StoreCartPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final deliveryOption = find.byKey(
      const ValueKey('delivery-method-delivery'),
    );
    final pickupOption = find.byKey(const ValueKey('delivery-method-pickup'));
    expect(deliveryOption, findsOneWidget);
    expect(pickupOption, findsOneWidget);
    final deliveryImage = tester.widget<RemoteAssetImage>(
      find.descendant(
        of: deliveryOption,
        matching: find.byType(RemoteAssetImage),
      ),
    );
    expect(
      deliveryImage.assetPath,
      'assets/icon/icone2/entrega-de-alimentos.webp',
    );
    expect(deliveryImage.fallbackToLocal, isFalse);
    expect(
      find.descendant(of: deliveryOption, matching: find.byType(Icon)),
      findsNothing,
    );
    final pickupImage = tester.widget<RemoteAssetImage>(
      find.descendant(
        of: pickupOption,
        matching: find.byType(RemoteAssetImage),
      ),
    );
    expect(pickupImage.assetPath, 'assets/icon/icone2/caixa-de-entrega.webp');
    expect(pickupImage.fallbackToLocal, isFalse);
    expect(
      find.descendant(of: pickupOption, matching: find.byType(Icon)),
      findsNothing,
    );
    expect(tester.getSize(deliveryOption).height, greaterThanOrEqualTo(92));
    expect(tester.getSize(pickupOption).height, greaterThanOrEqualTo(92));
    expect(
      tester.widget<Semantics>(deliveryOption).properties.selected,
      isTrue,
    );
    expect(tester.widget<Semantics>(pickupOption).properties.selected, isFalse);

    await tester.ensureVisible(pickupOption);
    await tester.tap(pickupOption);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('delivery-method-summary')), findsOneWidget);
    expect(find.byKey(const Key('delivery-address-field')), findsNothing);
    await tester.tap(find.byKey(const Key('delivery-method-summary-edit')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Semantics>(deliveryOption).properties.selected,
      isFalse,
    );
    expect(tester.widget<Semantics>(pickupOption).properties.selected, isTrue);
    expect(find.byKey(const Key('delivery-address-field')), findsNothing);
    expect(find.text('Você mora em condomínio ou prédio?'), findsNothing);

    await tester.ensureVisible(deliveryOption);
    await tester.tap(deliveryOption);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('delivery-method-summary')), findsOneWidget);
    expect(find.byKey(const Key('delivery-address-field')), findsOneWidget);
  });

  testWidgets('places cart quantity controls beside the product details', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final cart = _cart(productId: 'cart-product');
    addTearDown(cart.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: const MaterialApp(home: StoreCartPage()),
      ),
    );
    await tester.pumpAndSettle();

    final quantity = find.byKey(
      const ValueKey('cart-line-quantity-cart-product'),
    );
    final productImage = find.byType(StorefrontProductImage).first;
    final linePrice = find.text('R\$ 26,90').first;

    expect(
      tester.getRect(quantity).left,
      greaterThan(tester.getRect(productImage).right),
    );
    expect(
      tester.getRect(quantity).top,
      lessThan(tester.getRect(linePrice).top),
    );
    expect(tester.getSize(quantity).height, greaterThanOrEqualTo(48));

    await tester.tap(find.byTooltip('Aumentar quantidade'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: quantity, matching: find.text('2')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Diminuir quantidade'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: quantity, matching: find.text('1')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens the delivery map picker from the cart', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 745);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final cart = _cart();
    addTearDown(cart.dispose);
    var reverseGeocodeCount = 0;
    final mapService = MapsService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/geo/reverse')) {
          reverseGeocodeCount++;
          return http.Response(
            jsonEncode({
              'address': 'Endereço selecionado $reverseGeocodeCount',
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
      tokenProvider: () => 'current-token',
    );
    final locationProvider = _FakeLocationProvider(null);
    final storeService = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/client/store-delivery-address')) {
          return http.Response(jsonEncode({'address': null}), 200);
        }
        return http.Response('{}', 200);
      }),
      tokenProvider: () => 'current-token',
    );
    addTearDown(storeService.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: StoreCartPage(
            tokenProvider: () => 'current-token',
            showMapTiles: false,
            storeService: storeService,
            mapsService: mapService,
            locationProvider: locationProvider,
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);

    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Selecionar no mapa'));
    await tester.pumpAndSettle();

    expect(find.text('Local de entrega'), findsOneWidget);
    expect(
      find.text('Mova o mapa para escolher o local de entrega.'),
      findsOneWidget,
    );
    expect(find.text('Endereço selecionado 1'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('delivery-map-fixed-marker')),
      findsOneWidget,
    );
    await tester.drag(
      find.byKey(const ValueKey('delivery-location-picker-map')),
      const Offset(-80, 20),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(reverseGeocodeCount, greaterThan(1));
    expect(
      find.text('Endereço selecionado $reverseGeocodeCount'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('delivery-map-fixed-marker')),
      findsOneWidget,
    );
    final useDeliveryLocation = find.widgetWithText(
      FilledButton,
      'Usar este local',
    );
    await tester.scrollUntilVisible(
      useDeliveryLocation,
      120,
      scrollable: find
          .descendant(
            of: find.byType(Dialog),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(
      tester.widget<FilledButton>(useDeliveryLocation).onPressed,
      isNotNull,
    );
    await tester.tap(useDeliveryLocation);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('delivery-location-picker-map')),
      findsNothing,
    );
    expect(find.text('Sua sacola'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, 600));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delivery-address-summary-edit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delivery-address-field')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('delivery-address-field')))
          .controller!
          .text,
      'Endereço selecionado $reverseGeocodeCount',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    mapService.dispose();
    locationProvider.dispose();
  });

  testWidgets('loads current address and offers address autocomplete', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 745);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final cart = _cart();
    final requests = <http.Request>[];
    final mapsService = MapsService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/geo/reverse')) {
          return http.Response(
            jsonEncode({'address': 'Rua Atual, 10, Imperatriz'}),
            200,
          );
        }
        if (request.url.path.endsWith('/geo/places/autocomplete')) {
          return http.Response(
            jsonEncode({
              'provider': 'osm',
              'predictions': [
                {
                  'place_id': 'osm:street-1',
                  'description': 'Rua das Flores, 15, Imperatriz',
                  'structured_formatting': {
                    'main_text': 'Rua das Flores, 15',
                    'secondary_text': 'Imperatriz, MA',
                  },
                  'types': ['address'],
                  'meta': {'kind': 'address', 'lat': -5.53, 'lng': -47.47},
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
      tokenProvider: () => 'current-token',
    );
    final locationProvider = _FakeLocationProvider(
      Position(
        longitude: -47.4777,
        latitude: -5.5266,
        timestamp: DateTime.now(),
        accuracy: 1,
        altitude: 0,
        altitudeAccuracy: 1,
        heading: 0,
        headingAccuracy: 1,
        speed: 0,
        speedAccuracy: 1,
      ),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: StoreCartPage(
            tokenProvider: () => 'current-token',
            mapsService: mapsService,
            locationProvider: locationProvider,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('delivery-address-summary-edit')));
    await tester.pumpAndSettle();
    final addressField = find.byKey(const Key('delivery-address-field'));
    await tester.scrollUntilVisible(
      addressField,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester.widget<TextField>(addressField).controller!.text,
      'Rua Atual, 10, Imperatriz',
    );
    await tester.ensureVisible(find.text('Escolher outro endereço'));
    await tester.tap(find.text('Escolher outro endereço'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(addressField).controller!.text, isEmpty);
    expect(tester.widget<TextField>(addressField).focusNode!.hasFocus, isTrue);

    await tester.enterText(addressField, 'Rua das Flores');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Rua das Flores, 15'), findsOneWidget);
    await tester.tap(find.text('Rua das Flores, 15'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delivery-address-summary')), findsOneWidget);
    await tester.tap(find.byKey(const Key('delivery-address-summary-edit')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(addressField).controller!.text,
      'Rua das Flores, 15, Imperatriz',
    );
    expect(
      requests.any(
        (request) => request.url.path.endsWith('/geo/places/autocomplete'),
      ),
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    mapsService.dispose();
    locationProvider.dispose();
  });

  testWidgets('blocks order sending when the store has no WhatsApp', (
    tester,
  ) async {
    final cart = _cart(phone: 'inválido');
    var launched = false;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: StoreCartPage(
            launchWhatsApp: (_) async {
              launched = true;
              return true;
            },
          ),
        ),
      ),
    );

    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Esta loja ainda não tem um número de WhatsApp válido cadastrado.',
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNull,
    );
    expect(launched, isFalse);
  });

  testWidgets('requires choices marked mandatory before adding a product', (
    tester,
  ) async {
    final cart = StoreCart();
    const product = PlaceCatalogItem(
      productKey: '0:0',
      name: 'Combo pastel',
      description: '',
      image: '',
      price: 'R\$ 26,90',
      priceCents: 2690,
      category: 'Destaques',
      optionGroups: [
        PlaceMenuOptionGroupData(
          id: 'drink',
          name: 'Escolha a bebida',
          required: true,
          maxSelections: 1,
          options: [
            PlaceMenuOptionData(
              id: 'soda',
              name: 'Guaraná 350ml',
              priceCents: 200,
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: const MaterialApp(
          home: StoreProductPage(
            product: product,
            storeKey: 'store-1',
            storeName: 'Smille Foods',
            storePhone: '9999999999',
          ),
        ),
      ),
    );

    final addButton = tester.widget<ElevatedButton>(
      find.byType(ElevatedButton),
    );
    expect(addButton.onPressed, isNull);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guaraná 350ml'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNotNull,
    );
  });
}
