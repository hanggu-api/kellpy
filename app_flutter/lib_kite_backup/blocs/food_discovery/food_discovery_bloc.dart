import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../models/store.dart';
import '../../services/store_service.dart';
import 'food_discovery_event.dart';
import 'food_discovery_state.dart';

class FoodDiscoveryBloc extends Bloc<FoodDiscoveryEvent, FoodDiscoveryState> {
  FoodDiscoveryBloc({required this.storeService})
    : super(const FoodDiscoveryInitial()) {
    on<SearchFoodDiscovery>(_search);
    on<LoadMoreFoodProducts>(_loadMoreProducts);
  }

  static const _productPageSize = 12;
  final StoreService storeService;
  String _query = '';
  double? _latitude;
  double? _longitude;
  int _requestGeneration = 0;

  Future<void> _search(
    SearchFoodDiscovery event,
    Emitter<FoodDiscoveryState> emit,
  ) async {
    final generation = ++_requestGeneration;
    _query = event.query.trim();
    _latitude = event.latitude;
    _longitude = event.longitude;
    emit(const FoodDiscoveryLoading());
    try {
      final results = await Future.wait([
        storeService.searchStores(
          query: _query,
          lat: event.latitude,
          lng: event.longitude,
          type: event.type,
          limit: 50,
        ),
        storeService.searchFoodProducts(
          query: _query,
          lat: event.latitude,
          lng: event.longitude,
          limit: _productPageSize,
        ),
      ]);
      final stores = results[0] as List<StoreData>;
      final products = results[1] as StoreProductSearchPage;
      if (generation != _requestGeneration) return;
      emit(
        FoodDiscoveryLoaded(
          stores: stores,
          products: products.products,
          hasMoreProducts: products.hasMore,
          nextProductOffset: products.nextOffset,
          suggestedQuery: products.suggestedQuery,
        ),
      );
    } catch (_) {
      if (generation != _requestGeneration) return;
      emit(
        const FoodDiscoveryFailure(
          error: 'Não foi possível buscar pratos e bebidas. Tente novamente.',
        ),
      );
    }
  }

  Future<void> _loadMoreProducts(
    LoadMoreFoodProducts event,
    Emitter<FoodDiscoveryState> emit,
  ) async {
    if (!state.hasMoreProducts || _latitude == null || _longitude == null) {
      return;
    }
    emit(
      FoodDiscoveryLoadingMore(
        stores: state.stores,
        products: state.products,
        hasMoreProducts: state.hasMoreProducts,
        nextProductOffset: state.nextProductOffset,
        suggestedQuery: state.suggestedQuery,
      ),
    );
    final generation = _requestGeneration;
    try {
      final page = await storeService.searchFoodProducts(
        query: _query,
        lat: _latitude!,
        lng: _longitude!,
        limit: _productPageSize,
        offset: state.nextProductOffset,
      );
      if (generation != _requestGeneration) return;
      emit(
        FoodDiscoveryLoaded(
          stores: state.stores,
          products: [...state.products, ...page.products],
          hasMoreProducts: page.hasMore,
          nextProductOffset: page.nextOffset,
          suggestedQuery: state.suggestedQuery,
        ),
      );
    } catch (_) {
      if (generation != _requestGeneration) return;
      emit(
        FoodDiscoveryLoaded(
          stores: state.stores,
          products: state.products,
          hasMoreProducts: state.hasMoreProducts,
          nextProductOffset: state.nextProductOffset,
          suggestedQuery: state.suggestedQuery,
          error: 'Não foi possível carregar mais pratos e bebidas.',
        ),
      );
    }
  }
}
