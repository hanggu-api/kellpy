sealed class PharmacyEvent {
  const PharmacyEvent();
}

final class SearchPharmacyProducts extends PharmacyEvent {
  const SearchPharmacyProducts({
    required this.query,
    required this.latitude,
    required this.longitude,
    this.offset = 0,
  });

  final String query;
  final double latitude;
  final double longitude;
  final int offset;
}

final class LoadMorePharmacyProducts extends PharmacyEvent {
  const LoadMorePharmacyProducts();
}

final class LoadNearbyPharmacies extends PharmacyEvent {
  const LoadNearbyPharmacies({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}
