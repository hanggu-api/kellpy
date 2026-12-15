import '../../models/store.dart';

sealed class ClientStoreDiscoveryState {
  const ClientStoreDiscoveryState({
    this.stores = const [],
    this.hasMore = false,
    this.nextOffset = 0,
    this.message,
  });

  final List<StoreData> stores;
  final bool hasMore;
  final int nextOffset;
  final String? message;
}

final class ClientStoreDiscoveryInitial extends ClientStoreDiscoveryState {
  const ClientStoreDiscoveryInitial();
}

final class ClientStoreDiscoveryLoading extends ClientStoreDiscoveryState {
  const ClientStoreDiscoveryLoading({super.stores});
}

final class ClientStoreDiscoveryLoaded extends ClientStoreDiscoveryState {
  const ClientStoreDiscoveryLoaded({
    required super.stores,
    required super.hasMore,
    required super.nextOffset,
  });
}

final class ClientStoreDiscoveryLoadingMore extends ClientStoreDiscoveryState {
  const ClientStoreDiscoveryLoadingMore({
    required super.stores,
    required super.hasMore,
    required super.nextOffset,
  });
}

final class ClientStoreDiscoveryEmpty extends ClientStoreDiscoveryState {
  const ClientStoreDiscoveryEmpty();
}

final class ClientStoreDiscoveryFailure extends ClientStoreDiscoveryState {
  const ClientStoreDiscoveryFailure({required super.message, super.stores});
}
