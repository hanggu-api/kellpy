import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/place_group_config.dart';
import 'package:flowai/widgets/storefront_pages.dart';

void main() {
  testWidgets('shows restaurant and aggregated rating for food products', (
    tester,
  ) async {
    const productName =
        'Smash artesanal com queijo cheddar, bacon crocante e molho especial';
    const product = PlaceCatalogItem(
      productKey: 'rated-food-test',
      name: productName,
      description: 'Hambúrguer artesanal',
      image: '',
      price: 'R\$ 28,90',
      priceCents: 2890,
      category: 'Hambúrgueres',
      ratingAvg: 4.9,
      ratingCount: 12,
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          width: 320,
          child: StoreProductPage(
            product: product,
            storeKey: 'store-1',
            storeName: 'Smille Foods',
            storePhone: null,
            storeType: 'food',
            storeOpenNow: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Detalhes do prato'), findsNothing);
    expect(find.byTooltip('Voltar'), findsOneWidget);
    expect(find.text('Smille Foods'), findsOneWidget);
    expect(find.text('4,9'), findsOneWidget);
    expect(find.text('(12 avaliações)'), findsOneWidget);
    final title = tester.widget<Text>(find.text(productName));
    expect(title.maxLines, 1);
    expect(
      title.style?.fontSize,
      lessThan(AppAppearance.fontSizeDisplayLargeHeading),
    );
    final price = tester.getRect(find.text('R\$ 28,90'));
    final priceRow = tester.getRect(
      find.byKey(const ValueKey('food-product-price-row')),
    );
    expect(price.right, closeTo(priceRow.right, 0.5));
    expect(find.textContaining('Adicionar à sacola'), findsOneWidget);
    expect(find.text('Ler mais'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('limits food description to 30 words until expanded', (
    tester,
  ) async {
    const description =
        'Uma combinação irresistível para os apaixonados por bacon. '
        'Preparado no pão de hambúrguer com hambúrguer caseiro, bacon '
        'crocante, presunto, mussarela derretida, ovo, cebola, tomate, '
        'alface e o exclusivo molho da casa. Um lanche suculento, completo '
        'e preparado na hora para entregar muito sabor em cada mordida.';
    const product = PlaceCatalogItem(
      productKey: 'long-description-test',
      name: 'X Bacon',
      description: description,
      image: '',
      price: 'R\$ 23,50',
      priceCents: 2350,
      category: 'Outros',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: StoreProductPage(
          product: product,
          storeKey: 'store-1',
          storeName: 'Smille Foods',
          storePhone: null,
          storeType: 'food',
          storeOpenNow: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final visibleDescription = tester.widget<Text>(
      find.byKey(const ValueKey('product-description')),
    );
    final firstThirtyWords = description
        .trim()
        .split(RegExp(r'\s+'))
        .take(30)
        .join(' ');
    expect(visibleDescription.data, '$firstThirtyWords…');
    expect(find.text('Ler mais'), findsOneWidget);

    final descriptionToggle = find.byKey(
      const ValueKey('product-description-toggle'),
    );
    await tester.ensureVisible(descriptionToggle);
    await tester.tap(descriptionToggle);
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('product-description')))
          .data,
      description,
    );
    await tester.scrollUntilVisible(
      find.text('Ler menos'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Ler menos'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selects product quantity before adding it to the cart', (
    tester,
  ) async {
    const product = PlaceCatalogItem(
      productKey: 'quantity-test',
      name: 'Produto',
      description: '',
      image: '',
      price: 'R\$ 12,00',
      priceCents: 1200,
      category: 'Destaques',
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
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Quantidade'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    final incrementButton = find.byTooltip('Aumentar quantidade').first;
    await tester.ensureVisible(incrementButton);
    await tester.tap(incrementButton);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('add-to-cart-button')),
        matching: find.text('Adicionar à sacola • R\$ 24,00'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('updates basket quantity and item total with the stepper', (
    tester,
  ) async {
    final cart = StoreCart();
    addTearDown(cart.dispose);
    cart.addProduct(
      storeKey: 'store-1',
      storeName: 'Loja',
      storePhone: '9999999999',
      product: const PlaceCatalogItem(
        productKey: 'basket-quantity-test',
        name: 'Produto',
        description: '',
        image: '',
        price: 'R\$ 12,00',
        priceCents: 1200,
        category: 'Destaques',
      ),
      selectedOptions: const [],
      quantity: 1,
      note: '',
    );

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: const MaterialApp(home: StoreCartPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Aumentar quantidade'));
    await tester.pumpAndSettle();
    expect(cart.lines.single.quantity, 2);
    expect(cart.subtotalCents, 2400);

    await tester.tap(find.byTooltip('Diminuir quantidade'));
    await tester.pumpAndSettle();
    expect(cart.lines.single.quantity, 1);
    expect(cart.subtotalCents, 1200);
    expect(tester.takeException(), isNull);
  });
}
