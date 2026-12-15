import '../../models/store.dart';
import '../../services/store_service.dart';

sealed class FoodDiscoveryState {
  const FoodDiscoveryState({
    this.stores = const [],
    this.products = const [],
    this.hasMoreProducts = false,
    this.nextProductOffset = 0,
    this.suggestedQuery,
    this.error,
  });

  final List<StoreData> stores;
  final List<StoreProductSearchResult> products;
  final bool hasMoreProducts;
  final int nextProductOffset;
  final String? suggestedQuery;
  final String? error;
}

final class FoodDiscoveryInitial extends FoodDiscoveryState {
  const FoodDiscoveryInitial();
}

final class FoodDiscoveryLoading extends FoodDiscoveryState {
  const FoodDiscoveryLoading();
}

final class FoodDiscoveryLoaded extends FoodDiscoveryState {
  const FoodDiscoveryLoaded({
    required super.stores,
    required super.products,
    required super.hasMoreProducts,
    required super.nextProductOffset,
    super.suggestedQuery,
    super.error,
  });
}

final class FoodDiscoveryLoadingMore extends FoodDiscoveryState {
  const FoodDiscoveryLoadingMore({
    required super.stores,
    required super.products,
    required super.hasMoreProducts,
    required super.nextProductOffset,
    super.suggestedQuery,
  });
}

final class FoodDiscoveryFailure extends FoodDiscoveryState {
  const FoodDiscoveryFailure({required super.error});
}
