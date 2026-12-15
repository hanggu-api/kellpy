import 'package:flutter_bloc/flutter_bloc.dart';

import '../../services/store_service.dart';
import 'pharmacy_event.dart';
import 'pharmacy_state.dart';

class PharmacyBloc extends Bloc<PharmacyEvent, PharmacyState> {
  PharmacyBloc({required this.storeService}) : super(const PharmacyInitial()) {
    on<SearchPharmacyProducts>(_search);
    on<LoadMorePharmacyProducts>(_loadMore);
    on<LoadNearbyPharmacies>(_loadNearby);
  }

  final StoreService storeService;
  String _query = '';
  double? _latitude;
  double? _longitude;
  int _searchGeneration = 0;
  int _nearbyGeneration = 0;

  Future<void> _loadNearby(
    LoadNearbyPharmacies event,
    Emitter<PharmacyState> emit,
  ) async {
    final generation = ++_nearbyGeneration;
    emit(const NearbyPharmaciesLoading());
    try {
      final snapshot = await storeService.searchNearbyStores(
        lat: event.latitude,
        lng: event.longitude,
        type: 'pharmacy',
        radiusKm: 20,
        limit: 50,
      );
      final pharmacies = snapshot.stores
          .where((store) => store.type.toLowerCase() == 'pharmacy')
          .toList(growable: false);
      if (generation != _nearbyGeneration) return;
      emit(NearbyPharmaciesLoaded(pharmacies: pharmacies));
    } catch (_) {
      if (generation != _nearbyGeneration) return;
      emit(
        const NearbyPharmaciesFailure(
          error:
              'Não foi possível carregar as farmácias próximas. Verifique a conexão e tente novamente.',
        ),
      );
    }
  }

  Future<void> _search(
    SearchPharmacyProducts event,
    Emitter<PharmacyState> emit,
  ) async {
    final generation = ++_searchGeneration;
    _query = event.query.trim();
    _latitude = event.latitude;
    _longitude = event.longitude;
    emit(const PharmacyLoading());
    try {
      final page = await storeService.searchPharmacyProducts(
        query: _query,
        lat: event.latitude,
        lng: event.longitude,
        limit: 12,
        offset: event.offset,
      );
      if (generation != _searchGeneration) return;
      if (page.products.isEmpty) {
        emit(const PharmacyEmpty());
      } else {
        emit(
          PharmacyLoaded(
            products: page.products,
            hasMore: page.hasMore,
            nextOffset: page.nextOffset,
          ),
        );
      }
    } catch (_) {
      if (generation != _searchGeneration) return;
      emit(
        const PharmacyFailure(
          error:
              'Não foi possível carregar os resultados. Verifique a conexão e tente novamente.',
        ),
      );
    }
  }

  Future<void> _loadMore(
    LoadMorePharmacyProducts event,
    Emitter<PharmacyState> emit,
  ) async {
    if (!state.hasMore || _latitude == null || _longitude == null) return;
    emit(
      PharmacyLoadingMore(
        products: state.products,
        hasMore: state.hasMore,
        nextOffset: state.nextOffset,
      ),
    );
    try {
      final page = await storeService.searchPharmacyProducts(
        query: _query,
        lat: _latitude!,
        lng: _longitude!,
        limit: 12,
        offset: state.nextOffset,
      );
      emit(
        PharmacyLoaded(
          products: [...state.products, ...page.products],
          hasMore: page.hasMore,
          nextOffset: page.nextOffset,
        ),
      );
    } catch (_) {
      emit(
        PharmacyLoaded(
          products: state.products,
          hasMore: state.hasMore,
          nextOffset: state.nextOffset,
          error: 'Não foi possível carregar mais resultados.',
        ),
      );
    }
  }
}
