import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/store.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/store_service.dart';
import '../../theme/app_appearance.dart';
import '../../utils/app_logger.dart';
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/app_ui/app_status_view.dart';
import '../../widgets/store_discovery_list_card.dart';

class BeautyScreen extends StatefulWidget {
  const BeautyScreen({super.key, this.storeService, this.locationProvider});

  final StoreService? storeService;
  final LocationProvider? locationProvider;

  @override
  State<BeautyScreen> createState() => _BeautyScreenState();
}

class _BeautyScreenState extends State<BeautyScreen> {
  static const _defaultLatitude = -5.5266;
  static const _defaultLongitude = -47.4777;
  static const _nearbySearchRadiusKm = 20.0;
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  late final StoreService _storeService;
  late final LocationProvider _locationProvider;

  List<StoreData> _nearbyStores = const [];
  Timer? _searchDebounce;
  String? _nearbyError;
  bool _loadingNearby = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _nearbyRequest = 0;
  double _latitude = _defaultLatitude;
  double _longitude = _defaultLongitude;
  String? _selectedService;

  static const _services = [
    'Cabelo',
    'Unhas',
    'Barba',
    'Massagem',
    'Spa',
    'Depilação',
    'Maquiagem',
    'Sobrancelha',
  ];

  @override
  void initState() {
    super.initState();
    final auth = Provider.of<AuthProvider?>(context, listen: false);
    String? tokenProvider() => auth?.token;
    _storeService =
        widget.storeService ?? StoreService(tokenProvider: tokenProvider);
    _locationProvider =
        widget.locationProvider ?? context.read<LocationProvider>();
    _locationProvider.addListener(_onLocationChanged);
    _scrollController.addListener(_loadMoreWhenNearEnd);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_locate());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    _searchDebounce?.cancel();
    _locationProvider.removeListener(_onLocationChanged);
    super.dispose();
  }

  void _onLocationChanged() {
    if (!mounted) return;
    unawaited(_locate());
  }

  Future<void> _locate() async {
    try {
      final position = (await _locationProvider.getCurrentLocation()).position;
      if (!mounted) return;
      setState(() {
        _latitude = position.latitude;
        _longitude = position.longitude;
      });
    } catch (_) {
      // fallback location already set
    }
    if (!mounted) return;
    await _loadNearby(reset: true);
  }

  Future<void> _loadNearby({bool reset = true}) async {
    if (_loadingNearby && reset) return;
    final request = ++_nearbyRequest;
    if (reset) {
      setState(() {
        _loadingNearby = true;
        _nearbyError = null;
        _nearbyStores = const [];
      });
    }
    try {
      final snapshot = await _storeService.searchNearbyStores(
        lat: _latitude,
        lng: _longitude,
        type: 'beauty',
        limit: 20,
        radiusKm: _nearbySearchRadiusKm,
      );
      if (!mounted || request != _nearbyRequest) return;
      final stores = snapshot.stores;
      setState(() {
        _nearbyStores = stores;
        _hasMore = stores.length >= 20;
        _loadingNearby = false;
      });
    } catch (error) {
      if (!mounted || request != _nearbyRequest) return;
      setState(() {
        _nearbyError = 'Não foi possível carregar salões de beleza próximos.';
        _loadingNearby = false;
      });
      AppLogger.warn(
        'BeautyScreen',
        'Erro ao carregar salões próximos',
        error: error,
      );
    }
  }

  void _loadMoreWhenNearEnd() {
    if (!_scrollController.hasClients ||
        _scrollController.position.extentAfter > 300) {
      return;
    }
    if (_loadingMore || !_hasMore) return;
    _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final snapshot = await _storeService.searchNearbyStores(
        lat: _latitude,
        lng: _longitude,
        type: 'beauty',
        limit: 20,
        radiusKm: _nearbySearchRadiusKm,
      );
      if (!mounted) return;
      setState(() {
        _nearbyStores = [..._nearbyStores, ...snapshot.stores];
        _hasMore = snapshot.stores.length >= 20;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  List<StoreData> get _filteredStores {
    if (_selectedService == null) return _nearbyStores;
    return _nearbyStores
        .where((store) {
          return store.services.any(
                (service) => service.name.toLowerCase().contains(
                  _selectedService!.toLowerCase(),
                ),
              ) ||
              store.categories.any(
                (cat) => cat.name.toLowerCase().contains(
                  _selectedService!.toLowerCase(),
                ),
              );
        })
        .toList(growable: false);
  }

  Widget _buildServiceFilter() {
    return SizedBox(
      height: 44,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: _services.length,
        itemBuilder: (context, index) {
          final service = _services[index];
          final selected = _selectedService == service;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: FilterChip(
              label: Text(service),
              selected: selected,
              onSelected: (picked) {
                setState(() {
                  _selectedService = picked ? service : null;
                });
              },
              backgroundColor: AppAppearance.paletteWhite,
              selectedColor: AppAppearance.primary.withValues(alpha: 0.15),
              checkmarkColor: AppAppearance.primary,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Beleza e estética'), centerTitle: true),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Buscar salão, serviço ou profissional',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _nearbyError = null);
                        },
                      )
                    : null,
                filled: true,
                fillColor: AppAppearance.paletteGrey.shade100,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusMedium,
                  ),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
              onChanged: (_) {
                _searchDebounce?.cancel();
                _searchDebounce = Timer(const Duration(milliseconds: 500), () {
                  if (!mounted) return;
                  setState(() => _nearbyError = null);
                  unawaited(_loadNearby(reset: true));
                });
              },
            ),
          ),
          _buildServiceFilter(),
          if (_loadingNearby && _nearbyStores.isEmpty)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (_nearbyError != null && _nearbyStores.isEmpty)
            Expanded(
              child: AppStatusView(
                icon: Icons.cloud_off_rounded,
                message: _nearbyError!,
                actionLabel: 'Tentar novamente',
                onAction: () => unawaited(_loadNearby(reset: true)),
              ),
            )
          else
            Expanded(
              child: _filteredStores.isEmpty
                  ? const Center(
                      child: Text('Nenhum salão de beleza encontrado.'),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.all(12),
                      itemCount:
                          _filteredStores.length + (_loadingMore ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index >= _filteredStores.length) {
                          return const Center(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: CircularProgressIndicator(),
                            ),
                          );
                        }
                        final store = _filteredStores[index];
                        return StoreDiscoveryListCard.fromStore(
                          key: ValueKey('store-discovery-card-${store.id}'),
                          store: store,
                          onDetails: () {
                            context.push('/client/beauty/${store.slug}');
                          },
                        );
                      },
                    ),
            ),
        ],
      ),
      bottomNavigationBar: ClientSectionNavigationBar(
        currentLocation: '/client/beauty',
      ),
    );
  }
}
