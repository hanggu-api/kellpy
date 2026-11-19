import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/widgets/place_group_config.dart';
import 'package:flowai/widgets/storefront_pages.dart';

void main() {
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
