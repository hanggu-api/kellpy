class FoodDiscoveryEvent {
  const FoodDiscoveryEvent._();
}

class SearchFoodDiscovery extends FoodDiscoveryEvent {
  const SearchFoodDiscovery({
    required this.query,
    required this.latitude,
    required this.longitude,
    this.type = 'food',
  }) : super._();

  final String query;
  final double latitude;
  final double longitude;
  final String? type;
}

class LoadMoreFoodProducts extends FoodDiscoveryEvent {
  const LoadMoreFoodProducts() : super._();
}
