import '../../models/store.dart';

sealed class ClientStoreDiscoveryEvent {
  const ClientStoreDiscoveryEvent();
}

final class LoadClientStores extends ClientStoreDiscoveryEvent {
  const LoadClientStores({
    required this.latitude,
    required this.longitude,
    this.type,
    this.refresh = false,
  });

  final double? latitude;
  final double? longitude;
  final String? type;
  final bool refresh;
}

final class LoadMoreClientStores extends ClientStoreDiscoveryEvent {
  const LoadMoreClientStores();
}

final class SearchClientStores extends ClientStoreDiscoveryEvent {
  const SearchClientStores({
    required this.query,
    this.latitude,
    this.longitude,
    this.type,
  });

  final String query;
  final double? latitude;
  final double? longitude;
  final String? type;
}

final class RefreshClientStores extends ClientStoreDiscoveryEvent {
  const RefreshClientStores({
    required this.latitude,
    required this.longitude,
    this.type,
  });

  final double? latitude;
  final double? longitude;
  final String? type;
}

final class SetClientStoreDiscoveryData extends ClientStoreDiscoveryEvent {
  const SetClientStoreDiscoveryData(this.stores);

  final List<StoreData> stores;
}
