sealed class StoreCartEvent {
  const StoreCartEvent();
}

final class SyncStoreCartState extends StoreCartEvent {
  const SyncStoreCartState();
}

final class ChangeStoreCartQuantity extends StoreCartEvent {
  const ChangeStoreCartQuantity({required this.index, required this.quantity});

  final int index;
  final int quantity;
}

final class ClearStoreCart extends StoreCartEvent {
  const ClearStoreCart();
}

final class RetryStoreCartSync extends StoreCartEvent {
  const RetryStoreCartSync();
}

final class UseServerStoreCart extends StoreCartEvent {
  const UseServerStoreCart();
}

final class ReplaceServerStoreCart extends StoreCartEvent {
  const ReplaceServerStoreCart();
}
