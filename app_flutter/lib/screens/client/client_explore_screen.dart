import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../../constants/api_config.dart';
import '../../models/store.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/store_service.dart';
import '../../utils/app_logger.dart';
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/remote_asset_image.dart';
import '../../widgets/store_listing_card.dart';

class ClientExploreScreen extends StatefulWidget {
  const ClientExploreScreen({super.key, this.storeService});

  final StoreService? storeService;

  @override
  State<ClientExploreScreen> createState() => _ClientExploreScreenState();
}

class _ClientExploreScreenState extends State<ClientExploreScreen> {
  late final LocationProvider _location;

  @override
  void initState() {
    super.initState();
    _location = context.read<LocationProvider>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_ensureCurrentLocation());
    });
  }

  Future<void> _ensureCurrentLocation() async {
    if (!mounted) return;

    try {
      await _location.startMonitoring();
      if (mounted && !kIsWeb && !_location.backgroundMonitoringEnabled) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Permita localização "Sempre" nas configurações para manter '
              'as atualizações em segundo plano.',
            ),
            action: SnackBarAction(
              label: 'Configurar',
              onPressed: () =>
                  unawaited(Geolocator.openAppSettings().then((_) {})),
            ),
          ),
        );
      }
    } catch (error, stack) {
      AppLogger.warn(
        'ClientExploreScreen',
        'Não foi possível obter a localização para ordenar as lojas próximas.',
        error: error,
        stack: stack,
      );
    }
  }

  @override
  void dispose() {
    unawaited(_location.stopMonitoring());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final position = context.watch<LocationProvider>().position;
    final currentLocation = GoRouter.of(
      context,
    ).routerDelegate.currentConfiguration.uri.path;

    return Scaffold(
      backgroundColor: _DiscoveryColors.canvas,

      body: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppAppearance.spacing16,
          AppAppearance.spacing8,
          AppAppearance.spacing16,
          AppAppearance.spacing16,
        ),
        child: ClientStoreDiscoverySection(
          lat: position?.latitude,
          lng: position?.longitude,
          expanded: true,
          includeAllPlaces: true,
          storeService: widget.storeService,
          onRequestRide: _requestRideToStore,
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: ClientSectionNavigationBar(currentLocation: currentLocation),
      ),
    );
  }

  void _requestRideToStore(StoreData store) {
    final lat = store.location.lat;
    final lng = store.location.lng;
    if (lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Este estabelecimento não tem endereço para a rota.'),
        ),
      );
      return;
    }

    final address =
        [
              store.name,
              store.location.address,
              store.location.neighborhood,
              store.location.city,
              store.location.state,
            ]
            .whereType<String>()
            .map((part) => part.trim())
            .where((part) => part.isNotEmpty)
            .toSet()
            .join(', ');

    context.go(
      Uri(
        path: '/client/home',
        queryParameters: {
          'rideRequest': 'carro',
          'rideLat': '$lat',
          'rideLng': '$lng',
          'rideAddress': address.isEmpty ? store.name : address,
        },
      ).toString(),
    );
  }
}

class ClientStoreDiscoverySection extends StatefulWidget {
  const ClientStoreDiscoverySection({
    super.key,
    this.lat,
    this.lng,
    this.expanded = false,
    this.includeAllPlaces = false,
    this.storeService,
    this.onRequestRide,
  });

  final double? lat;
  final double? lng;
  final bool expanded;
  final bool includeAllPlaces;
  final StoreService? storeService;
  final ValueChanged<StoreData>? onRequestRide;

  @override
  State<ClientStoreDiscoverySection> createState() =>
      _ClientStoreDiscoveryState();
}

class _ClientStoreDiscoveryState extends State<ClientStoreDiscoverySection> {
  static const _locationRefreshThresholdMeters = 500.0;

  static const _categories = [
    _StoreCategory(label: 'Todos', icon: Icons.grid_view_rounded),
    _StoreCategory(
      label: 'Farmácias',
      type: 'pharmacy',
      icon: Icons.local_pharmacy_outlined,
    ),
    _StoreCategory(
      label: 'Mercados',
      type: 'market',
      icon: Icons.local_grocery_store_outlined,
    ),
    _StoreCategory(
      label: 'Restaurantes',
      type: 'food',
      icon: Icons.restaurant_outlined,
    ),
    _StoreCategory(label: 'Pet Shops', type: 'pet', icon: Icons.pets_outlined),
    _StoreCategory(
      label: 'Saúde',
      type: 'health',
      icon: Icons.health_and_safety_outlined,
    ),
    _StoreCategory(
      label: 'Comércios',
      type: 'retail',
      icon: Icons.storefront_outlined,
    ),
    _StoreCategory(
      label: 'Postos',
      type: 'fuel',
      icon: Icons.local_gas_station_outlined,
    ),
  ];

  late final StoreService _storeService;
  late final bool _ownsStoreService;
  List<StoreData> _stores = const [];
  String? _selectedType;
  String? _error;
  bool _loading = true;
  bool _isStale = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _nextOffset = 0;
  int _storeRequestGeneration = 0;
  ({double latitude, double longitude})? _lastSearchCenter;
  final ScrollController _scrollController = ScrollController();
  final MapController _mapController = MapController();

  @override
  void initState() {
    super.initState();
    _ownsStoreService = widget.storeService == null;
    _storeService =
        widget.storeService ??
        StoreService(tokenProvider: () => context.read<AuthProvider>().token);
    _scrollController.addListener(_loadMoreWhenNearEnd);
    unawaited(_loadStores());
  }

  @override
  void didUpdateWidget(covariant ClientStoreDiscoverySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lat == widget.lat && oldWidget.lng == widget.lng) return;
    final currentCenter = _currentSearchCenter;
    if (currentCenter == null) return;
    final previousCenter = _lastSearchCenter;
    if (previousCenter != null &&
        Geolocator.distanceBetween(
              previousCenter.latitude,
              previousCenter.longitude,
              currentCenter.latitude,
              currentCenter.longitude,
            ) <
            _locationRefreshThresholdMeters) {
      return;
    }

    _lastSearchCenter = currentCenter;
    unawaited(_loadStores(quiet: _stores.isNotEmpty));
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_loadMoreWhenNearEnd)
      ..dispose();
    _mapController.dispose();
    if (_ownsStoreService) _storeService.dispose();
    super.dispose();
  }

  void _loadMoreWhenNearEnd() {
    if (!_scrollController.hasClients ||
        _scrollController.position.extentAfter > 500 ||
        !_hasMore ||
        _loading ||
        _loadingMore) {
      return;
    }
    unawaited(_loadStores(loadMore: true));
  }

  Future<void> _loadStores({bool quiet = false, bool loadMore = false}) async {
    if (loadMore && (!_hasMore || _loadingMore)) return;
    if (!loadMore) _lastSearchCenter = _currentSearchCenter;
    final requestGeneration = ++_storeRequestGeneration;
    if (mounted && loadMore) {
      setState(() => _loadingMore = true);
    } else if (mounted && !quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      if (widget.includeAllPlaces) {
        final page = await _storeService.searchExplorePlaces(
          lat: widget.lat,
          lng: widget.lng,
          type: _selectedType,
          offset: loadMore ? _nextOffset : 0,
        );
        if (!mounted || requestGeneration != _storeRequestGeneration) return;
        setState(() {
          _stores = loadMore ? [..._stores, ...page.stores] : page.stores;
          _hasMore = page.hasMore;
          _nextOffset = page.nextOffset;
          _loading = false;
          _loadingMore = false;
          _isStale = false;
          _error = null;
        });
        return;
      }

      final snapshot = await _storeService.searchNearbyStores(
        lat: widget.lat,
        lng: widget.lng,
        type: _selectedType,
        limit: 50,
      );
      if (!mounted || requestGeneration != _storeRequestGeneration) return;
      setState(() {
        _stores = snapshot.stores;
        _isStale = snapshot.isStale;
        _loading = false;
        _loadingMore = false;
        _error = null;
      });
    } catch (error, stack) {
      AppLogger.warn(
        'ClientStoreDiscovery',
        'Não foi possível carregar os estabelecimentos.',
        error: error,
        stack: stack,
      );
      if (!mounted || requestGeneration != _storeRequestGeneration) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = 'Não foi possível carregar os estabelecimentos.';
      });
    }
  }

  ({double latitude, double longitude})? get _currentSearchCenter {
    final latitude = widget.lat;
    final longitude = widget.lng;
    if (latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      return null;
    }
    return (latitude: latitude, longitude: longitude);
  }

  void _selectCategory(_StoreCategory category) {
    if (_selectedType == category.type) return;
    setState(() {
      _selectedType = category.type;
      _loading = true;
      _loadingMore = false;
      _stores = const [];
      _hasMore = false;
      _nextOffset = 0;
      _isStale = false;
      _error = null;
    });
    unawaited(_loadStores());
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: widget.expanded ? MainAxisSize.max : MainAxisSize.min,
    children: [
      if (widget.expanded) ...[
        _sectionHeading(context),
        const SizedBox(height: AppAppearance.layoutSize12),
        SizedBox(
          height: AppAppearance.layoutSize48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _categories.length,
            separatorBuilder: (_, _) =>
                const SizedBox(width: AppAppearance.layoutSize6),
            itemBuilder: (context, index) {
              final category = _categories[index];
              final selected = _selectedType == category.type;
              return ChoiceChip(
                avatar: Icon(
                  category.icon,
                  size: AppAppearance.layoutSize18,
                  color: selected
                      ? AppAppearance.paletteWhite
                      : _DiscoveryColors.ink,
                ),
                label: Text(category.label),
                selected: selected,
                showCheckmark: false,
                onSelected: (_) => _selectCategory(category),
                selectedColor: _DiscoveryColors.primary,
                backgroundColor: AppAppearance.paletteWhite,
                side: BorderSide(
                  color: selected
                      ? _DiscoveryColors.primary
                      : _DiscoveryColors.border,
                ),
                labelStyle: TextStyle(
                  color: selected
                      ? AppAppearance.paletteWhite
                      : _DiscoveryColors.ink,
                  fontWeight: AppAppearance.fontWeightSemiBold,
                ),
              );
            },
          ),
        ),
      ] else ...[
        _homeCategoriesHeading(context),
        const SizedBox(height: AppAppearance.layoutSize10),
        _homeCategoryCards(),
        const SizedBox(height: AppAppearance.layoutSize18),
        _homeDiscoveryHeading(context),
      ],
      if (_isStale) ...[
        const SizedBox(height: AppAppearance.layoutSize10),
        const _OfflineStoresNotice(),
      ],
      if (widget.expanded) ...[
        const SizedBox(height: AppAppearance.layoutSize12),
        Expanded(child: _expandedResults()),
      ] else ...[
        const SizedBox(height: AppAppearance.layoutSize10),
        _compactResults(),
      ],
    ],
  );

  Widget _homeCategoriesHeading(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          'Explore por categorias',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: _DiscoveryColors.ink,
            fontWeight: AppAppearance.fontWeightExtraBold,
          ),
        ),
      ),
      TextButton(
        onPressed: () => context.push('/client/explore'),
        style: AppAppearance.textButtonStyle(
          foregroundColor: _DiscoveryColors.primary,
          minimumSize: const Size(
            AppAppearance.layoutSize48,
            AppAppearance.layoutSize44,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppAppearance.spacing6,
          ),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Ver todas'),
            SizedBox(width: AppAppearance.layoutSize2),
            Icon(Icons.chevron_right_rounded, size: AppAppearance.layoutSize18),
          ],
        ),
      ),
    ],
  );

  Widget _homeCategoryCards() {
    final categories = _categories
        .where((category) => category.type != null && category.type != 'fuel')
        .toList(growable: false);
    return SizedBox(
      height: AppAppearance.layoutSize82,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: categories.length,
        separatorBuilder: (_, _) =>
            const SizedBox(width: AppAppearance.layoutSize6),
        itemBuilder: (context, index) {
          final category = categories[index];
          final selected = _selectedType == category.type;
          final color = category.color;
          return SizedBox(
            width: AppAppearance.layoutSize88,
            child: InkWell(
              borderRadius: BorderRadius.circular(
                AppAppearance.radiusCardSmall,
              ),
              onTap: () => _selectCategory(category),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppAppearance.spacing4,
                  vertical: AppAppearance.spacing7,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? AppAppearance.colorFFE9E8E9
                      : AppAppearance.paletteWhite,
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusCardSmall,
                  ),
                  border: Border.all(
                    color: selected
                        ? AppAppearance.paletteWhite
                        : AppAppearance.colorFFF0EDF4,
                    width: selected ? 2 : 1,
                  ),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: .04),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      category.icon,
                      size: AppAppearance.layoutSize23,
                      color: color,
                    ),
                    const SizedBox(height: AppAppearance.layoutSize4),
                    Text(
                      category.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _DiscoveryColors.ink,
                        fontSize: AppAppearance.fontSizeCaptionSmall,
                        fontWeight: AppAppearance.fontWeightSemiBold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _homeDiscoveryHeading(BuildContext context) => Row(
    children: [
      const Icon(
        Icons.location_on_rounded,
        size: AppAppearance.layoutSize20,
        color: _DiscoveryColors.primary,
      ),
      const SizedBox(width: AppAppearance.layoutSize4),
      Expanded(
        child: Text(
          'Descubra perto de você',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: _DiscoveryColors.ink,
            fontWeight: AppAppearance.fontWeightExtraBold,
          ),
        ),
      ),
      TextButton(
        onPressed: () => context.push('/client/explore'),
        style: AppAppearance.textButtonStyle(
          foregroundColor: _DiscoveryColors.primary,
          minimumSize: const Size(
            AppAppearance.layoutSize48,
            AppAppearance.layoutSize44,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppAppearance.spacing4,
          ),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Ver mais'),
            SizedBox(width: AppAppearance.layoutSize2),
            Icon(Icons.chevron_right_rounded, size: AppAppearance.layoutSize18),
          ],
        ),
      ),
    ],
  );

  Widget _sectionHeading(BuildContext context) => Row(
    children: [
      if (widget.expanded)
        Expanded(child: _placesMap())
      else ...[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Perto de você',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: _DiscoveryColors.ink,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
              ),
              Text(
                'Lojas, serviços e lugares para conhecer',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: _DiscoveryColors.muted),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: () => context.push('/client/explore'),
          style: AppAppearance.textButtonStyle(
            foregroundColor: _DiscoveryColors.primary,
            minimumSize: const Size(
              AppAppearance.layoutSize48,
              AppAppearance.layoutSize48,
            ),
          ),
          child: const Text('Ver todos'),
        ),
      ],
    ],
  );

  Widget _placesMap() {
    final places = _stores
        .where(
          (store) => store.location.lat != null && store.location.lng != null,
        )
        .toList(growable: false);
    final center = widget.lat != null && widget.lng != null
        ? LatLng(widget.lat!, widget.lng!)
        : places.isNotEmpty
        ? LatLng(places.first.location.lat!, places.first.location.lng!)
        : const LatLng(-5.5058, -47.4537);

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
      child: SizedBox(
        height: AppAppearance.layoutSize108,
        child: OsmMap(
          key: ValueKey('explore-map-$_selectedType'),
          controller: _mapController,
          initialCenter: center,
          initialZoom: 12.5,
          markers: [
            for (final store in places)
              Marker(
                point: LatLng(store.location.lat!, store.location.lng!),
                width: AppAppearance.layoutSize18,
                height: AppAppearance.layoutSize18,
                child: Container(
                  decoration: BoxDecoration(
                    color: _DiscoveryColors.primary,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppAppearance.paletteWhite,
                      width: AppAppearance.layoutSize2,
                    ),
                  ),
                ),
              ),
            if (widget.lat != null && widget.lng != null)
              Marker(
                point: LatLng(widget.lat!, widget.lng!),
                width: AppAppearance.layoutSize24,
                height: AppAppearance.layoutSize24,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppAppearance.colorFF2585F5,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppAppearance.paletteWhite,
                      width: AppAppearance.layoutSize3,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _compactResults() {
    if (_loading && _stores.isEmpty) {
      return const SizedBox(
        height: AppAppearance.layoutSize170,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null && _stores.isEmpty) return _emptyState(isError: true);
    if (_stores.isEmpty) return _emptyState(isError: false);
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = ((constraints.maxWidth - 10) / 2)
            .clamp(150.0, 220.0)
            .toDouble();
        return SizedBox(
          height: AppAppearance.layoutSize210,
          child: ListView.separated(
            controller: widget.includeAllPlaces ? _scrollController : null,
            scrollDirection: Axis.horizontal,
            itemCount: _stores.length,
            separatorBuilder: (_, _) =>
                const SizedBox(width: AppAppearance.layoutSize10),
            itemBuilder: (context, index) => SizedBox(
              height: AppAppearance.layoutSize210,
              child: _StoreDiscoveryCard(
                store: _stores[index],
                width: cardWidth,
                onRequestRide: widget.onRequestRide,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _expandedResults() {
    if (_loading && _stores.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _stores.isEmpty) return _emptyState(isError: true);
    if (_stores.isEmpty) return _emptyState(isError: false);
    return RefreshIndicator(
      onRefresh: _loadStores,
      child: ListView.separated(
        controller: widget.includeAllPlaces ? _scrollController : null,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: AppAppearance.spacing12),
        itemCount:
            _stores.length +
            (widget.includeAllPlaces && (_hasMore || _error != null) ? 1 : 0),
        separatorBuilder: (_, _) =>
            const SizedBox(height: AppAppearance.layoutSize10),
        itemBuilder: (context, index) {
          if (index >= _stores.length) {
            if (_loadingMore) {
              return const Padding(
                padding: EdgeInsets.all(AppAppearance.spacing16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return Center(
              child: TextButton.icon(
                onPressed: () => unawaited(_loadStores(loadMore: true)),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Carregar mais locais'),
              ),
            );
          }
          return _StoreDiscoveryCard(
            store: _stores[index],
            vertical: true,
            onRequestRide: widget.onRequestRide,
          );
        },
      ),
    );
  }

  Widget _emptyState({required bool isError}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppAppearance.spacing24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isError ? Icons.cloud_off_rounded : Icons.storefront_outlined,
            size: AppAppearance.layoutSize36,
            color: _DiscoveryColors.muted,
          ),
          const SizedBox(height: AppAppearance.layoutSize8),
          Text(
            isError
                ? _error!
                : 'Nenhum estabelecimento encontrado nesta categoria.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: _DiscoveryColors.muted),
          ),
          if (isError) ...[
            const SizedBox(height: AppAppearance.layoutSize8),
            TextButton.icon(
              onPressed: () => unawaited(_loadStores()),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Tentar novamente'),
            ),
          ],
        ],
      ),
    ),
  );
}

class _StoreDiscoveryCard extends StatelessWidget {
  const _StoreDiscoveryCard({
    required this.store,
    this.vertical = false,
    this.width,
    this.onRequestRide,
  });

  final StoreData store;
  final bool vertical;
  final double? width;
  final ValueChanged<StoreData>? onRequestRide;

  @override
  Widget build(BuildContext context) {
    final image = store.heroImage ?? store.coverImage;
    final imageAsset = _localStoreImageAsset(store);
    if (!vertical) return _homeCard(context, image, imageAsset);

    final address = [store.location.address, store.location.neighborhood]
        .whereType<String>()
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet()
        .join(' • ');
    final category = store.categories.isNotEmpty
        ? store.categories.first.name
        : store.type;
    final distanceLabel = store.distanceKm == null
        ? ''
        : '${store.distanceKm!.toStringAsFixed(1).replaceAll('.', ',')} km';
    return StoreListingCard(
      name: store.name,
      category: category,
      address: address,
      imageUrl: image,
      imageAsset: imageAsset,
      distanceLabel: distanceLabel,
      statusLabel: store.status.toLowerCase() == 'active'
          ? null
          : 'Sem loja ativa no app',
      imageFallback: const Icon(
        Icons.storefront_rounded,
        size: AppAppearance.layoutSize28,
        color: _DiscoveryColors.primary,
      ),
      goThereKey: ValueKey('request-ride-${store.id}'),
      onDetails: store.slug.isEmpty
          ? null
          : () => context.push(
              '/loja/${Uri.encodeComponent(store.slug)}',
              extra: store,
            ),
      onGoThere: () {
        if (onRequestRide != null) {
          onRequestRide!(store);
          return;
        }
        _openStoreDirections(context, store);
      },
    );
  }

  Widget _homeCard(BuildContext context, String? image, String? imageAsset) {
    final address =
        [
              store.location.address,
              store.location.neighborhood,
              store.location.city,
            ]
            .whereType<String>()
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .toSet()
            .join(' • ');
    final distance = store.distanceKm == null
        ? null
        : '${store.distanceKm!.toStringAsFixed(1).replaceAll('.', ',')} km';
    final rating = store.ratingAvg;
    final reviews = store.ratingCount;
    final isActive = store.status.toLowerCase() == 'active';
    final profileRoute = '/loja/${Uri.encodeComponent(store.slug)}';

    return Semantics(
      button: store.slug.isNotEmpty,
      enabled: store.slug.isNotEmpty,
      label: 'Abrir ${store.name}',
      child: Material(
        color: AppAppearance.paletteWhite,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLargeSmall),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppAppearance.radiusLargeSmall),
          onTap: store.slug.isEmpty
              ? null
              : () => context.push(profileRoute, extra: store),
          child: Container(
            key: ValueKey('store-discovery-card-${store.id}'),
            width: width,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(
                AppAppearance.radiusLargeSmall,
              ),
              border: Border.all(color: AppAppearance.colorFFEAE6EF),
              boxShadow: const [AppAppearance.componentShadow01],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: AppAppearance.layoutSize82,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _StoreImage(
                        url: image,
                        asset: imageAsset,
                        width: width ?? double.infinity,
                        height: AppAppearance.layoutSize82,
                      ),
                      if (isActive)
                        Positioned(
                          top: 7,
                          left: 7,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppAppearance.spacing7,
                              vertical: AppAppearance.spacing4,
                            ),
                            decoration: BoxDecoration(
                              color: AppAppearance.colorFFE4F8E9,
                              borderRadius: BorderRadius.circular(
                                AppAppearance.radiusXLarge,
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: AppAppearance.layoutSize7,
                                  color: AppAppearance.colorFF1DB56A,
                                ),
                                SizedBox(width: AppAppearance.layoutSize4),
                                Text(
                                  'Ativo',
                                  style: TextStyle(
                                    color: AppAppearance.colorFF11663B,
                                    fontSize: AppAppearance.fontSizeMicro,
                                    fontWeight: AppAppearance.fontWeightBold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Positioned(
                        top: 0,
                        right: 0,
                        child: IconButton(
                          tooltip: 'Favoritos indisponíveis',
                          onPressed: () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Favoritos de estabelecimentos ainda não estão disponíveis.',
                                ),
                              ),
                            );
                          },
                          icon: const Icon(
                            Icons.favorite_border_rounded,
                            size: AppAppearance.layoutSize19,
                          ),
                          style: AppAppearance.iconButtonStyle(
                            foregroundColor: AppAppearance.colorFF3B3442,
                            backgroundColor: AppAppearance.colorDFFFFFFF,
                            fixedSize: const Size(
                              AppAppearance.layoutSize44,
                              AppAppearance.layoutSize44,
                            ),
                            minimumSize: const Size(
                              AppAppearance.layoutSize44,
                              AppAppearance.layoutSize44,
                            ),
                            padding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppAppearance.spacing8,
                      AppAppearance.spacing7,
                      AppAppearance.spacing8,
                      AppAppearance.spacing8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          store.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _DiscoveryColors.ink,
                            fontSize: AppAppearance.fontSizeSmall,
                            fontWeight: AppAppearance.fontWeightExtraBold,
                          ),
                        ),
                        const SizedBox(height: AppAppearance.layoutSize3),
                        Row(
                          children: [
                            if (rating != null && reviews > 0) ...[
                              const Icon(
                                Icons.star_rounded,
                                size: AppAppearance.layoutSize14,
                                color: AppAppearance.rideRatingStar,
                              ),
                              const SizedBox(width: AppAppearance.layoutSize2),
                              Flexible(
                                child: Text(
                                  '${rating.toStringAsFixed(1).replaceAll('.', ',')} '
                                  '(${_reviewCountLabel(reviews)})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: _DiscoveryColors.ink,
                                    fontSize:
                                        AppAppearance.fontSizeCaptionSmall,
                                    fontWeight:
                                        AppAppearance.fontWeightSemiBold,
                                  ),
                                ),
                              ),
                            ] else if (distance == null && address.isNotEmpty)
                              Expanded(
                                child: Text(
                                  address,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: _DiscoveryColors.muted,
                                    fontSize:
                                        AppAppearance.fontSizeCaptionSmall,
                                  ),
                                ),
                              ),
                            if (distance != null) ...[
                              if (rating != null && reviews > 0)
                                const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: AppAppearance.spacing3,
                                  ),
                                  child: Text(
                                    '•',
                                    style: TextStyle(
                                      color: _DiscoveryColors.muted,
                                      fontSize:
                                          AppAppearance.fontSizeCaptionSmall,
                                    ),
                                  ),
                                ),
                              Flexible(
                                child: Text(
                                  distance,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: _DiscoveryColors.muted,
                                    fontSize:
                                        AppAppearance.fontSizeCaptionSmall,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const Spacer(),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: store.slug.isEmpty
                                    ? null
                                    : () => context.push(
                                        profileRoute,
                                        extra: store,
                                      ),
                                style: AppAppearance.outlinedButtonStyle(
                                  minimumSize: const Size(0, 38),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppAppearance.spacing4,
                                  ),
                                  foregroundColor: _DiscoveryColors.primary,
                                  side: const BorderSide(
                                    color: _DiscoveryColors.primary,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppAppearance.radiusMedium,
                                    ),
                                  ),
                                ),
                                child: const FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    'Ver detalhes',
                                    style: TextStyle(
                                      fontSize: AppAppearance.fontSizeMicro,
                                      fontWeight: AppAppearance.fontWeightBold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: AppAppearance.layoutSize5),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: onRequestRide == null
                                    ? null
                                    : () => onRequestRide!(store),
                                icon: const Icon(
                                  Icons.directions_car_filled_rounded,
                                  size: AppAppearance.layoutSize13,
                                ),
                                label: const FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text('Ir até lá'),
                                ),
                                style: AppAppearance.filledButtonStyle(
                                  minimumSize: const Size(0, 38),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppAppearance.spacing4,
                                  ),
                                  backgroundColor: _DiscoveryColors.rideButton,
                                  foregroundColor: AppAppearance.paletteBlack,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppAppearance.radiusMedium,
                                    ),
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: AppAppearance.fontSizeMicro,
                                    fontWeight: AppAppearance.fontWeightBold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _reviewCountLabel(int count) {
    if (count < 1000) return '$count avaliações';
    final thousands = count / 1000;
    final formatted = thousands == thousands.roundToDouble()
        ? thousands.toStringAsFixed(0)
        : thousands.toStringAsFixed(1).replaceAll('.', ',');
    return '$formatted mil avaliações';
  }
}

String? _localStoreImageAsset(StoreData store) {
  final identity = '${store.slug} ${store.name}'.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]+'),
    ' ',
  );
  if (identity.contains('smille')) return 'assets/icon/smille';
  if (identity.contains('vitta farma')) return 'assets/icon/vittafarma';
  return null;
}

void _openStoreDirections(BuildContext context, StoreData store) {
  final lat = store.location.lat;
  final lng = store.location.lng;
  if (lat == null ||
      lng == null ||
      !lat.isFinite ||
      !lng.isFinite ||
      lat.abs() > 90 ||
      lng.abs() > 180) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Este local não tem coordenadas para traçar a rota.'),
      ),
    );
    return;
  }
  final address = [
    store.location.address,
    store.location.neighborhood,
    store.location.city,
    store.location.state,
  ].whereType<String>().where((part) => part.trim().isNotEmpty).join(', ');
  final uri = Uri(
    path: '/client/home',
    queryParameters: {
      'rideLat': '$lat',
      'rideLng': '$lng',
      'rideAddress': address.isEmpty ? store.name : address,
    },
  );
  context.go(uri.toString());
}

class _StoreImage extends StatelessWidget {
  const _StoreImage({
    required this.url,
    this.asset,
    required this.width,
    required this.height,
  });

  final String? url;
  final String? asset;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (asset case final asset?) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
        child: ColoredBox(
          color: AppAppearance.colorFFEE3038,
          child: RemoteAssetImage(
            assetPath: asset,
            key: ValueKey(asset),
            width: width,
            height: height,
            fit: asset == 'assets/icon/smille' ? BoxFit.contain : BoxFit.cover,
            errorBuilder: (_, _, _) => _placeholder(),
          ),
        ),
      );
    }
    final value = url?.trim();
    if (value == null || value.isEmpty) return _placeholder();
    final parsed = Uri.tryParse(value);
    final imageUrl = parsed?.hasScheme == true
        ? value
        : Uri.parse(ApiConfig.baseUrl).resolve(value).toString();
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
      child: Image.network(
        imageUrl,
        width: width,
        height: height,
        fit: BoxFit.cover,
        cacheWidth: 520,
        errorBuilder: (_, _, _) => _placeholder(),
      ),
    );
  }

  Widget _placeholder() => Container(
    width: width,
    height: height,
    color: _DiscoveryColors.soft,
    alignment: Alignment.center,
    child: const Icon(
      Icons.storefront_rounded,
      size: AppAppearance.layoutSize34,
      color: _DiscoveryColors.primary,
    ),
  );
}

class _OfflineStoresNotice extends StatelessWidget {
  const _OfflineStoresNotice();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppAppearance.spacing12,
      vertical: AppAppearance.spacing10,
    ),
    decoration: BoxDecoration(
      color: _DiscoveryColors.soft,
      borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
    ),
    child: const Row(
      children: [
        Icon(
          Icons.cloud_off_rounded,
          size: AppAppearance.layoutSize18,
          color: _DiscoveryColors.primary,
        ),
        SizedBox(width: AppAppearance.layoutSize8),
        Expanded(
          child: Text(
            'Sem conexão. Exibindo a última lista salva.',
            style: TextStyle(
              color: _DiscoveryColors.ink,
              fontSize: AppAppearance.fontSizeSmall,
            ),
          ),
        ),
      ],
    ),
  );
}

class _StoreCategory {
  const _StoreCategory({required this.label, required this.icon, this.type});

  final String label;
  final String? type;
  final IconData icon;

  Color get color => switch (type) {
    'pharmacy' => AppAppearance.freshBuyerPharmacy,
    'market' => AppAppearance.freshBuyerMarket,
    'food' => AppAppearance.freshBuyerFood,
    'health' => AppAppearance.freshBuyerPharmacy,
    'pet' => AppAppearance.freshBuyerPet,
    'retail' => AppAppearance.freshBuyerDefaultStore,
    'fuel' => AppAppearance.freshBuyerMarket,
    _ => _DiscoveryColors.primary,
  };
}

class _DiscoveryColors {
  static const primary = AppAppearance.colorFF5B21B6;
  static const rideButton = AppAppearance.colorFFEDE4FF;
  static const soft = AppAppearance.colorFFF2EAF8;
  static const canvas = AppAppearance.colorFFFAF8FC;
  static const ink = AppAppearance.colorFF201A25;
  static const muted = AppAppearance.colorFF6D6574;
  static const border = AppAppearance.colorFFE8E1ED;
}
