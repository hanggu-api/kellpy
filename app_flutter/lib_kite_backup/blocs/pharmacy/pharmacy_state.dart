import '../../services/store_service.dart';
import '../../models/store.dart';

sealed class PharmacyState {
  const PharmacyState({
    this.products = const [],
    this.hasMore = false,
    this.nextOffset = 0,
    this.error,
  });

  final List<PharmacyProductSearchResult> products;
  final bool hasMore;
  final int nextOffset;
  final String? error;
}

final class PharmacyInitial extends PharmacyState {
  const PharmacyInitial();
}

final class PharmacyLoading extends PharmacyState {
  const PharmacyLoading();
}

final class PharmacyLoadingMore extends PharmacyState {
  const PharmacyLoadingMore({
    required super.products,
    required super.hasMore,
    required super.nextOffset,
  });
}

final class PharmacyLoaded extends PharmacyState {
  const PharmacyLoaded({
    required super.products,
    required super.hasMore,
    required super.nextOffset,
    super.error,
  });
}

final class PharmacyEmpty extends PharmacyState {
  const PharmacyEmpty();
}

final class PharmacyFailure extends PharmacyState {
  const PharmacyFailure({required super.error});
}

final class NearbyPharmaciesLoading extends PharmacyState {
  const NearbyPharmaciesLoading();
}

final class NearbyPharmaciesLoaded extends PharmacyState {
  const NearbyPharmaciesLoaded({required this.pharmacies});

  final List<StoreData> pharmacies;
}

final class NearbyPharmaciesFailure extends PharmacyState {
  const NearbyPharmaciesFailure({required super.error});
}
