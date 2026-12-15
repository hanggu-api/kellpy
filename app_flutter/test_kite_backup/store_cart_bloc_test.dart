import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flowai/blocs/store_cart/store_cart_bloc.dart';
import 'package:flowai/blocs/store_cart/store_cart_event.dart';
import 'package:flowai/blocs/store_cart/store_cart_state.dart';
import 'package:flowai/services/store_cart.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('starts synchronized with an empty cart', () async {
    SharedPreferences.setMockInitialValues({});
    final cart = StoreCart();
    final bloc = StoreCartBloc(cart: cart);
    addTearDown(() async {
      await bloc.close();
      cart.dispose();
    });

    expect(bloc.state, isA<StoreCartState>());
    expect(bloc.state.isEmpty, isTrue);
    expect(bloc.state.itemCount, 0);
  });

  test('clear event keeps the BLoC synchronized with the cart', () async {
    SharedPreferences.setMockInitialValues({});
    final cart = StoreCart();
    final bloc = StoreCartBloc(cart: cart);
    addTearDown(() async {
      await bloc.close();
      cart.dispose();
    });

    bloc.add(const ClearStoreCart());
    await bloc.stream.first;

    expect(bloc.state.isEmpty, isTrue);
    expect(cart.isEmpty, isTrue);
  });
}
