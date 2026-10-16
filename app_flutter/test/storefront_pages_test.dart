import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/widgets/place_group_config.dart';
import 'package:flowai/widgets/storefront_pages.dart';

StoreCart _cart({String? phone = '9999999999'}) {
  final cart = StoreCart();
  cart.addProduct(
    storeKey: 'store-1',
    storeName: 'Smille Foods',
    storePhone: phone,
    product: const PlaceCatalogItem(
      productKey: '0:0',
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

void main() {
  testWidgets('sends the complete order to the store WhatsApp', (tester) async {
    final cart = _cart();
    Uri? openedUri;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: StoreCartPage(
            launchWhatsApp: (uri) async {
              openedUri = uri;
              return true;
            },
          ),
        ),
      ),
    );

    expect(find.text('Enviar pedido pelo WhatsApp'), findsOneWidget);
    expect(find.text('Pagamento e taxa confirmados com a loja.'), findsNothing);
    expect(find.text('PIX'), findsNothing);
    expect(find.text('Cartão'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'Rua das Flores, 15');
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Nenhum pagamento é feito pelo aplicativo.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Enviar pedido pelo WhatsApp'));
    await tester.pumpAndSettle();

    expect(openedUri?.host, 'wa.me');
    expect(openedUri?.path, '/559999999999');
    expect(openedUri?.queryParameters['text'], contains('Combo pastel'));
    expect(openedUri?.queryParameters['text'], contains('Rua das Flores, 15'));
    expect(openedUri?.queryParameters['text'], contains('R\$ 26,90'));
    expect(cart.isEmpty, isFalse);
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

    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guaraná 350ml'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNotNull,
    );
  });
}
