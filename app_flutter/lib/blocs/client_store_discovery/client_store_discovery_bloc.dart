import 'package:flutter_bloc/flutter_bloc.dart';

import '../../models/store.dart';
import '../../services/store_service.dart';
import 'client_store_discovery_event.dart';
import 'client_store_discovery_state.dart';

class ClientStoreDiscoveryBloc
    extends Bloc<ClientStoreDiscoveryEvent, ClientStoreDiscoveryState> {
  ClientStoreDiscoveryBloc({required this._storeService, this.pageSize = 12})
    : super(const ClientStoreDiscoveryInitial()) {
    on<LoadClientStores>(_load);
    on<LoadMoreClientStores>(_loadMore);
    on<SearchClientStores>(_search);
    on<RefreshClientStores>(_refresh);
    on<SetClientStoreDiscoveryData>(_setData);
  }

  final int pageSize;
  final StoreService _storeService;
  double? _latitude;
  double? _longitude;
  String? _type;
  int _requestGeneration = 0;

  Future<void> _load(
    LoadClientStores event,
    Emitter<ClientStoreDiscoveryState> emit,
  ) async {
    final generation = ++_requestGeneration;
    _latitude = event.latitude;
    _longitude = event.longitude;
    _type = event.type;
    final current = state.stores;
    if (!event.refresh && current.isNotEmpty) return;
    emit(
      ClientStoreDiscoveryLoading(stores: event.refresh ? current : const []),
    );
    try {
      final page = await _storeService.searchExplorePlaces(
        lat: _latitude,
        lng: _longitude,
        type: _type,
        limit: pageSize,
        offset: 0,
      );
      if (generation != _requestGeneration) return;
      _emitPage(page, emit, append: false);
    } catch (error) {
      if (generation != _requestGeneration) return;
      emit(
        ClientStoreDiscoveryFailure(
          message: 'Não foi possível carregar os estabelecimentos.',
          stores: current,
        ),
      );
    }
  }

  Future<void> _refresh(
    RefreshClientStores event,
    Emitter<ClientStoreDiscoveryState> emit,
  ) => _load(
    LoadClientStores(
      latitude: event.latitude,
      longitude: event.longitude,
      type: event.type,
      refresh: true,
    ),
    emit,
  );

  Future<void> _loadMore(
    LoadMoreClientStores event,
    Emitter<ClientStoreDiscoveryState> emit,
  ) async {
    if (!state.hasMore || state is ClientStoreDiscoveryLoadingMore) return;
    emit(
      ClientStoreDiscoveryLoadingMore(
        stores: state.stores,
        hasMore: state.hasMore,
        nextOffset: state.nextOffset,
      ),
    );
    final generation = _requestGeneration;
    try {
      final page = await _storeService.searchExplorePlaces(
        lat: _latitude,
        lng: _longitude,
        type: _type,
        limit: pageSize,
        offset: state.nextOffset,
      );
      if (generation != _requestGeneration) return;
      _emitPage(page, emit, append: true);
    } catch (_) {
      if (generation != _requestGeneration) return;
      emit(
        ClientStoreDiscoveryFailure(
          message: 'Não foi possível carregar mais estabelecimentos.',
          stores: state.stores,
        ),
      );
    }
  }

  Future<void> _search(
    SearchClientStores event,
    Emitter<ClientStoreDiscoveryState> emit,
  ) async {
    final generation = ++_requestGeneration;
    final query = event.query.trim();
    if (query.isEmpty) return;
    _latitude = event.latitude;
    _longitude = event.longitude;
    _type = event.type;
    emit(const ClientStoreDiscoveryLoading());
    try {
      final stores = await _storeService.searchStores(
        query: query,
        lat: _latitude,
        lng: _longitude,
        type: _type,
        limit: 50,
      );
      if (generation != _requestGeneration) return;
      if (stores.isEmpty) {
        emit(const ClientStoreDiscoveryEmpty());
        return;
      }
      emit(
        ClientStoreDiscoveryLoaded(
          stores: List.unmodifiable(stores),
          hasMore: false,
          nextOffset: stores.length,
        ),
      );
    } catch (_) {
      if (generation != _requestGeneration) return;
      emit(
        const ClientStoreDiscoveryFailure(
          message: 'Não foi possível carregar os estabelecimentos.',
        ),
      );
    }
  }

  void _setData(
    SetClientStoreDiscoveryData event,
    Emitter<ClientStoreDiscoveryState> emit,
  ) {
    if (event.stores.isEmpty) {
      emit(const ClientStoreDiscoveryEmpty());
    } else {
      emit(
        ClientStoreDiscoveryLoaded(
          stores: List.unmodifiable(event.stores),
          hasMore: false,
          nextOffset: event.stores.length,
        ),
      );
    }
  }

  void _emitPage(
    StoreDirectoryPage page,
    Emitter<ClientStoreDiscoveryState> emit, {
    required bool append,
  }) {
    final stores = append ? [...state.stores, ...page.stores] : page.stores;
    if (stores.isEmpty) {
      emit(const ClientStoreDiscoveryEmpty());
      return;
    }
    emit(
      ClientStoreDiscoveryLoaded(
        stores: List.unmodifiable(stores),
        hasMore: page.hasMore,
        nextOffset: page.nextOffset,
      ),
    );
  }
}
