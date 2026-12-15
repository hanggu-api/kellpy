import '../../services/store_cart.dart';

class StoreCartState {
  const StoreCartState({
    this.lines = const [],
    this.itemCount = 0,
    this.subtotalCents,
    this.isSyncing = false,
    this.syncError,
    this.syncNotice,
    this.hasSyncConflict = false,
  });

  final List<StoreCartLine> lines;
  final int itemCount;
  final int? subtotalCents;
  final bool isSyncing;
  final String? syncError;
  final String? syncNotice;
  final bool hasSyncConflict;

  bool get isEmpty => itemCount == 0;

  factory StoreCartState.fromCart(StoreCart cart) => StoreCartState(
    lines: cart.lines,
    itemCount: cart.itemCount,
    subtotalCents: cart.subtotalCents,
    isSyncing: cart.isSyncing,
    syncError: cart.syncError,
    syncNotice: cart.syncNotice,
    hasSyncConflict: cart.hasSyncConflict,
  );
}
