import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/widgets/place_group_config.dart';

void main() {
  const product = PlaceCatalogItem(
    productKey: '0:1',
    name: 'Pastel de frango',
    description: 'Feito na hora',
    image: '',
    price: 'R\$ 12,50',
    priceCents: 1250,
    category: 'Salgados',
  );
  const option = PlaceMenuOptionData(
    id: '0:1:0:0',
    name: 'Caldo de cana',
    priceCents: 200,
  );

  test('converts Brazilian prices to integer cents safely', () {
    expect(parseStorePriceCents('R\$ 1.234,56'), 123456);
    expect(parseStorePriceCents('R\$ 12,50'), 1250);
    expect(parseStorePriceCents('Preço sob consulta'), isNull);
    expect(parseStorePriceCents('R\$ 0,00'), isNull);
  });

  test('keeps a single store and calculates configured product totals', () {
    final cart = StoreCart();
    expect(
      cart.addProduct(
        storeKey: 'store-1',
        storeName: 'Smille Foods',
        storePhone: '(99) 99999-9999',
        product: product,
        selectedOptions: const [option],
        quantity: 2,
        note: 'Sem pimenta',
      ),
      isTrue,
    );
    expect(
      cart.addProduct(
        storeKey: 'store-2',
        storeName: 'Outra loja',
        storePhone: null,
        product: product,
        selectedOptions: const [],
        quantity: 1,
        note: '',
      ),
      isFalse,
    );
    expect(cart.itemCount, 2);
    expect(cart.subtotalCents, 2900);
  });

  test('formats the full WhatsApp order without adding a payment method', () {
    final cart = StoreCart()
      ..addProduct(
        storeKey: 'store-1',
        storeName: 'Smille Foods',
        storePhone: '9999999999',
        product: product,
        selectedOptions: const [option],
        quantity: 2,
        note: 'Sem pimenta',
      );

    final message = buildStoreOrderMessage(
      cart: cart,
      delivery: true,
      address: 'Rua das Flores, 15, Centro',
      note: 'Interfone 2',
    );

    expect(message, contains('Smille Foods'));
    expect(message, contains('Entrega'));
    expect(message, contains('Rua das Flores, 15, Centro'));
    expect(message, contains('2x Pastel de frango'));
    expect(message, contains('Caldo de cana (+R\$ 2,00)'));
    expect(message, contains('Observação: Sem pimenta'));
    expect(message, contains('Subtotal dos itens:* R\$ 29,00'));
    expect(message, contains('Taxa de entrega:* a confirmar com a loja'));
    expect(message, contains('Observação do pedido:* Interfone 2'));
    expect(message, isNot(contains('PIX')));
    expect(message, isNot(contains('cartão')));

    final uri = buildWhatsAppOrderUri(phone: cart.storePhone, message: message);
    expect(uri?.host, 'wa.me');
    expect(uri?.path, '/559999999999');
    expect(uri?.queryParameters['text'], message);
  });

  test('normalizes only usable WhatsApp numbers', () {
    expect(normalizeWhatsAppNumber('(99) 99999-9999'), '5599999999999');
    expect(normalizeWhatsAppNumber('+1 415 555 2671'), '14155552671');
    expect(normalizeWhatsAppNumber('telefone inválido'), isNull);
  });

  test('clears cart when the authenticated user changes', () {
    final cart = StoreCart()..synchronizeSession('user-1');
    cart.addProduct(
      storeKey: 'store-1',
      storeName: 'Smille Foods',
      storePhone: null,
      product: product,
      selectedOptions: const [],
      quantity: 1,
      note: '',
    );

    cart.synchronizeSession('user-2');

    expect(cart.isEmpty, isTrue);
    expect(cart.storeKey, isNull);
  });
}
