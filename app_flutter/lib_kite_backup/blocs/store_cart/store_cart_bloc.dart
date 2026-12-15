import 'package:flutter_bloc/flutter_bloc.dart';

import '../../services/store_cart.dart';
import 'store_cart_event.dart';
import 'store_cart_state.dart';

class StoreCartBloc extends Bloc<StoreCartEvent, StoreCartState> {
  StoreCartBloc({required this.cart}) : super(StoreCartState.fromCart(cart)) {
    on<SyncStoreCartState>((event, emit) {
      emit(StoreCartState.fromCart(cart));
    });
    on<ChangeStoreCartQuantity>((event, emit) {
      cart.updateQuantity(event.index, event.quantity);
      emit(StoreCartState.fromCart(cart));
    });
    on<ClearStoreCart>((event, emit) {
      cart.clear();
      emit(StoreCartState.fromCart(cart));
    });
    on<RetryStoreCartSync>(_retrySync);
    on<UseServerStoreCart>(_useServerCart);
    on<ReplaceServerStoreCart>(_replaceServerCart);
    cart.addListener(_onCartChanged);
  }

  final StoreCart cart;

  Future<void> _retrySync(
    RetryStoreCartSync event,
    Emitter<StoreCartState> emit,
  ) async {
    await cart.retrySync();
    emit(StoreCartState.fromCart(cart));
  }

  Future<void> _useServerCart(
    UseServerStoreCart event,
    Emitter<StoreCartState> emit,
  ) async {
    await cart.useServerCart();
    emit(StoreCartState.fromCart(cart));
  }

  Future<void> _replaceServerCart(
    ReplaceServerStoreCart event,
    Emitter<StoreCartState> emit,
  ) async {
    await cart.replaceServerCartWithDeviceCart();
    emit(StoreCartState.fromCart(cart));
  }

  void _onCartChanged() {
    if (!isClosed) add(const SyncStoreCartState());
  }

  @override
  Future<void> close() {
    cart.removeListener(_onCartChanged);
    return super.close();
  }
}
