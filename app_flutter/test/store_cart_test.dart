import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/widgets/place_group_config.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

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

  test(
    'keeps a single store and calculates configured product totals',
    () async {
      final cart = StoreCart();
      expect(
        cart.addProduct(
          storeKey: 'store-1',
          storeSlug: 'smille-foods',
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
      await cart.flushPendingChanges();
      expect(cart.itemCount, 2);
      expect(cart.subtotalCents, 2900);
      final catalogRoute = Uri.parse(cart.catalogFocusRoute!);
      expect(catalogRoute.path, '/smille-foods');
      expect(catalogRoute.queryParameters['cartFocus'], '1');
      cart.dispose();
    },
  );

  test('persists a table context and prevents mixing active tables', () async {
    final cart = StoreCart();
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
      storePhone: null,
      product: product,
      selectedOptions: const [],
      quantity: 1,
      note: '',
    );
    await cart.flushPendingChanges();

    expect(cart.toJson(), containsPair('orderChannel', 'QR'));
    expect(cart.toJson(), containsPair('tablePublicId', 'public-table-1'));
    expect(
      cart.attachDiningTable(
        storeKey: 'store-1',
        storeSlug: 'smille-foods',
        storeName: 'Smille Foods',
        tablePublicId: 'public-table-2',
        tableLabel: 'Mesa 2',
        orderChannel: 'QR',
      ),
      isFalse,
    );

    cart.clear();
    expect(cart.diningOrderChannel, 'STORE');
    expect(cart.diningTablePublicId, isNull);
    cart.dispose();
  });

  test('keeps the cart store protected but allows main navigation', () async {
    final cart = StoreCart();
    cart.addProduct(
      storeKey: 'store-1',
      storeSlug: 'smille-foods',
      storeName: 'Smille Foods',
      storePhone: null,
      product: product,
      selectedOptions: const [],
      quantity: 1,
      note: '',
    );
    await cart.flushPendingChanges();

    expect(cart.activeRoute, '/smille-foods?cartFocus=1');
    expect(cart.blocksNavigationTo(Uri.parse('/client/home')), isFalse);
    expect(cart.blocksNavigationTo(Uri.parse('/client/explore')), isFalse);
    expect(
      cart.blocksNavigationTo(Uri.parse('/client/service-professionals')),
      isFalse,
    );
    expect(cart.blocksNavigationTo(Uri.parse('/client/food')), isFalse);
    expect(cart.blocksNavigationTo(Uri.parse('/other-store')), isTrue);
    expect(cart.blocksNavigationTo(Uri.parse('/smille-foods')), isFalse);
    expect(cart.blocksNavigationTo(Uri.parse('/loja/smille-foods')), isFalse);
    expect(cart.blocksNavigationTo(Uri.parse('/cart')), isFalse);
    expect(cart.blocksNavigationTo(Uri.parse('/login')), isFalse);
    expect(
      cart.blocksNavigationTo(
        Uri.parse('/client/home?cartCatalogUnavailable=1'),
      ),
      isFalse,
    );

    cart.clear();
    await cart.flushPendingChanges();
    expect(cart.activeRoute, isNull);
    expect(cart.blocksNavigationTo(Uri.parse('/client/home')), isFalse);
    cart.dispose();

    final cartWithoutSlug = StoreCart();
    cartWithoutSlug.addProduct(
      storeKey: 'store-2',
      storeName: 'Outra loja',
      storePhone: null,
      product: product,
      selectedOptions: const [],
      quantity: 1,
      note: '',
    );
    expect(cartWithoutSlug.activeRoute, '/cart');
    expect(
      cartWithoutSlug.blocksNavigationTo(Uri.parse('/other-store')),
      isTrue,
    );
    cartWithoutSlug.dispose();
  });

  test(
    'formats the full WhatsApp order without adding a payment method',
    () async {
      final cart = StoreCart()
        ..addProduct(
          storeKey: 'store-1',
          storeSlug: 'smille-foods',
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

      await cart.flushPendingChanges();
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

      final uri = buildWhatsAppOrderUri(
        phone: cart.storePhone,
        message: message,
      );
      expect(uri?.host, 'wa.me');
      expect(uri?.path, '/559999999999');
      expect(uri?.queryParameters['text'], message);
      cart.dispose();
    },
  );

  test('normalizes only usable WhatsApp numbers', () {
    expect(normalizeWhatsAppNumber('(99) 99999-9999'), '5599999999999');
    expect(normalizeWhatsAppNumber('+1 415 555 2671'), '14155552671');
    expect(normalizeWhatsAppNumber('telefone inválido'), isNull);
  });

  test(
    'restores each signed-in customer cart when switching sessions',
    () async {
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove('client.store-cart.guest.v1');
      final cart = StoreCart();
      await cart.synchronizeSession('user-1', canSync: false);
      cart.addProduct(
        storeKey: 'store-1',
        storeSlug: 'smille-foods',
        storeName: 'Smille Foods',
        storePhone: null,
        product: product,
        selectedOptions: const [],
        quantity: 1,
        note: '',
      );
      await cart.flushPendingChanges();
      expect(
        preferences.getString('client.store-cart.user.v1.user-1'),
        isNotNull,
      );
      expect(preferences.getString('client.store-cart.guest.v1'), isNull);

      await cart.synchronizeSession('user-2', canSync: false);
      expect(cart.isEmpty, isTrue);

      await cart.synchronizeSession('user-1', canSync: false);
      expect(cart.isEmpty, isFalse);
      expect(cart.storeKey, 'store-1');
      expect(cart.lines.single.product.name, 'Pastel de frango');
      expect(cart.catalogFocusRoute, '/smille-foods?cartFocus=1');
      cart.dispose();
    },
  );

  test('syncs a visitor cart to the customer account after login', () async {
    final guest = StoreCart();
    await guest.synchronizeSession(null);
    guest.addProduct(
      storeKey: 'store-1',
      storeSlug: 'smille-foods',
      storeName: 'Smille Foods',
      storePhone: null,
      product: product,
      selectedOptions: const [option],
      quantity: 2,
      note: 'Sem pimenta',
    );
    await guest.flushPendingChanges();

    Map<String, dynamic>? serverCart;
    var serverRevision = 0;
    final client = MockClient((request) async {
      if (request.method == 'GET') {
        return http.Response(
          jsonEncode({'cart': serverCart, 'revision': serverRevision}),
          200,
        );
      }
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      if (payload['revision'] != serverRevision) {
        return http.Response(
          jsonEncode({
            'error': 'A sacola foi atualizada em outro dispositivo.',
            'cart': serverCart,
            'revision': serverRevision,
          }),
          409,
        );
      }
      serverCart = payload['cart'] as Map<String, dynamic>?;
      serverRevision++;
      return http.Response(
        jsonEncode({'cart': serverCart, 'revision': serverRevision}),
        200,
      );
    });
    final service = StoreService(
      client: client,
      tokenProvider: () => 'test-token',
    );
    final account = StoreCart(storeService: service);

    await account.synchronizeSession('client-1');

    expect(account.itemCount, 2);
    expect(account.lines.single.note, 'Sem pimenta');
    expect(serverCart?['storeSlug'], 'smille-foods');
    expect(serverRevision, 1);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('client.store-cart.guest.v1'), isNull);

    serverCart = {...serverCart!, 'storeName': 'Versão de outro aparelho'};
    serverRevision++;
    account.updateQuantity(0, 3);
    await account.flushPendingChanges();
    expect(account.itemCount, 3);
    expect(account.hasSyncConflict, isTrue);
    expect(account.syncError, isNotNull);

    await account.useServerCart();
    expect(account.itemCount, 2);
    expect(account.storeName, 'Versão de outro aparelho');

    await account.flushPendingChanges();
    guest.dispose();
    account.dispose();
    client.close();
  });

  test(
    'preserves a visitor cart when restoring an existing account cart',
    () async {
      final guest = StoreCart();
      await guest.synchronizeSession(null);
      guest.addProduct(
        storeKey: 'guest-store',
        storeSlug: 'guest-store',
        storeName: 'Sacola de visitante',
        storePhone: null,
        product: product,
        selectedOptions: const [],
        quantity: 1,
        note: '',
      );
      await guest.flushPendingChanges();
      final preferences = await SharedPreferences.getInstance();
      final guestCart =
          jsonDecode(preferences.getString('client.store-cart.guest.v1')!)
              as Map<String, dynamic>;
      final serverCart = {
        ...guestCart['cart'] as Map<String, dynamic>,
        'storeKey': 'account-store',
        'storeSlug': 'account-store',
        'storeName': 'Sacola da conta',
      };
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({'cart': serverCart, 'revision': 3}),
          200,
        );
      });
      final service = StoreService(
        client: client,
        tokenProvider: () => 'test-token',
      );
      final account = StoreCart(storeService: service);

      await account.synchronizeSession('client-2');

      expect(account.storeName, 'Sacola da conta');
      expect(account.syncNotice, contains('sacola de visitante'));
      expect(preferences.getString('client.store-cart.guest.v1'), isNotNull);

      await account.flushPendingChanges();
      guest.dispose();
      account.dispose();
      client.close();
    },
  );
}
