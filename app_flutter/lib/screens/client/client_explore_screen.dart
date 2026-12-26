import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/rendering.dart' show RenderBox, ScrollCacheExtent;
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../../constants/api_config.dart';
import '../../blocs/client_store_discovery/client_store_discovery_bloc.dart';
import '../../blocs/client_store_discovery/client_store_discovery_event.dart';
import '../../blocs/client_store_discovery/client_store_discovery_state.dart';
import '../../blocs/food_discovery/food_discovery_bloc.dart';
import '../../blocs/food_discovery/food_discovery_event.dart';
import '../../blocs/food_discovery/food_discovery_state.dart';
import '../../models/store.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/store_cart.dart';
import '../../services/store_service.dart';
import '../../utils/app_logger.dart';
import '../../utils/perf_monitor.dart';
import '../../utils/food_store_policy.dart';
import '../../utils/infinite_pagination.dart';
import '../../utils/place_category_translation.dart';
import '../../utils/store_navigation.dart';
import '../../utils/store_category_images.dart';
import '../../utils/store_image_helpers.dart';
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/backend_storefront_page.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/progressive_network_image.dart';
import '../../widgets/remote_asset_image.dart';
import '../../widgets/store_directory_card.dart';
import '../../widgets/store_category_photo.dart';
import '../../widgets/store_product_search_card.dart';
import '../../widgets/place_group_config.dart';
import '../../widgets/hours_section.dart';

import 'package:flowai/widgets/skeleton.dart';

import 'client_food_social_feed_screen.dart';
import 'client_service_professionals_screen.dart';

class ClientUniversalSearchField extends StatelessWidget {
  const ClientUniversalSearchField({
    super.key,
    this.controller,
    this.autofocus = false,
    this.readOnly = false,
    this.onTap,
    this.onChanged,
    this.onSubmitted,
    this.onClose,
    this.hintText = 'Lojas, serviços, produtos ou endereços',
  });

  final TextEditingController? controller;
  final bool autofocus;
  final bool readOnly;
  final VoidCallback? onTap;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClose;
  final String hintText;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    readOnly: readOnly,
    showCursor: !readOnly,
    enableInteractiveSelection: !readOnly,
    textInputAction: TextInputAction.search,
    onTap: onTap,
    onChanged: onChanged,
    onSubmitted: onSubmitted,
    decoration: InputDecoration(
      isDense: true,
      hintText: hintText,
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: onClose == null
          ? null
          : IconButton(
              key: const ValueKey('client-explore-close-search'),
              onPressed: onClose,
              tooltip: 'Fechar busca',
              icon: const Icon(Icons.close_rounded),
            ),
      filled: true,
      fillColor: AppAppearance.surface,
      contentPadding: const EdgeInsets.symmetric(
        vertical: AppAppearance.spacing10,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
        borderSide: const BorderSide(color: _DiscoveryColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
        borderSide: const BorderSide(color: _DiscoveryColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
        borderSide: const BorderSide(color: _DiscoveryColors.primary),
      ),
    ),
  );
}

class ClientExploreScreen extends StatefulWidget {
  const ClientExploreScreen({super.key, this.storeService, this.onlyStoreType});

  final StoreService? storeService;
  final String? onlyStoreType;

  @override
  State<ClientExploreScreen> createState() => _ClientExploreScreenState();
}

class _ClientExploreScreenState extends State<ClientExploreScreen> {
  late final LocationProvider _location;
  bool _locationLoading = true;
  String? _locationFailureMessage;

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

    String? failureMessage;
    try {
      await PerfMonitor.measure(
        'location_start_monitoring',
        () => _location.startMonitoring(),
        category: PerfCategory.location,
      );
    } catch (error, stack) {
      AppLogger.warn(
        'ClientExploreScreen',
        'Não foi possível obter a localização para centralizar o mapa e cotar corridas.',
        error: error,
        stack: stack,
      );
      failureMessage = widget.onlyStoreType == 'food'
          ? 'Ative a localização para encontrar restaurantes próximos.'
          : 'Ative a localização para centralizar o mapa e carregar os preços das corridas.';
    }
    if (!mounted) return;
    setState(() {
      _locationLoading = false;
      _locationFailureMessage = failureMessage;
    });
  }

  Future<void> _retryCurrentLocation() async {
    if (!mounted) return;
    setState(() {
      _locationLoading = true;
      _locationFailureMessage = null;
    });

    try {
      final permission = await _location.gpsService.checkPermission();
      if (permission == LocationPermission.deniedForever) {
        if (!await Geolocator.openAppSettings()) {
          throw StateError('Não foi possível abrir as configurações do app.');
        }
        return;
      }
      if (!await _location.gpsService.isLocationServiceEnabled()) {
        if (!await Geolocator.openLocationSettings()) {
          throw StateError(
            'Não foi possível abrir as configurações de localização.',
          );
        }
        return;
      }
      await _ensureCurrentLocation();
    } catch (error, stack) {
      AppLogger.warn(
        'ClientExploreScreen',
        'Não foi possível reativar a localização.',
        error: error,
        stack: stack,
      );
      if (!mounted) return;
      setState(() {
        _locationLoading = false;
        _locationFailureMessage =
            'Não foi possível acessar a localização. Tente novamente.';
      });
    } finally {
      if (mounted && _locationLoading) {
        setState(() => _locationLoading = false);
      }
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
        padding: EdgeInsets.fromLTRB(
          AppAppearance.pageGutter(context),
          AppAppearance.spacing8,
          AppAppearance.pageGutter(context),
          AppAppearance.spacing16,
        ),
        child: Column(
          children: [
            if (position == null) ...[
              _locationPrompt(),
              const SizedBox(height: AppAppearance.spacing8),
            ],
            Expanded(
              child: ClientStoreDiscoverySection(
                lat: position?.latitude,
                lng: position?.longitude,
                expanded: true,
                includeAllPlaces: true,
                onlyStoreType: widget.onlyStoreType,
                storeService: widget.storeService,
                onRequestRide: _requestRideToStore,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        key: const ValueKey('client-explore-bottom-nav-visible'),
        top: false,
        child: ClientSectionNavigationBar(currentLocation: currentLocation),
      ),
    );
  }

  void _requestRideToStore(StoreData store) {
    navigateToStoreDestination(context, store, rideCategory: 'carro');
  }

  Widget _locationPrompt() => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppAppearance.spacing12,
      vertical: AppAppearance.spacing8,
    ),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Row(
      children: [
        Icon(
          _locationLoading
              ? Icons.location_searching_rounded
              : Icons.location_off_outlined,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(width: AppAppearance.spacing8),
        Expanded(
          child: Text(
            _locationLoading
                ? widget.onlyStoreType == 'food'
                      ? 'Buscando restaurantes perto de você...'
                      : 'Buscando sua localização para atualizar o mapa e os preços...'
                : _locationFailureMessage ??
                      (widget.onlyStoreType == 'food'
                          ? 'Ative a localização para mostrar restaurantes próximos.'
                          : 'Ative a localização para mostrar o mapa e os preços corretos.'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        TextButton(
          onPressed: _locationLoading ? null : _retryCurrentLocation,
          child: Text(_locationLoading ? 'Buscando...' : 'Tentar'),
        ),
      ],
    ),
  );
}

class ClientStoreDiscoverySection extends StatefulWidget {
  const ClientStoreDiscoverySection({
    super.key,
    this.lat,
    this.lng,
    this.expanded = false,
    this.includeAllPlaces = false,
    this.onlyStoreType,
    this.storeService,
    this.onRequestRide,
    this.afterCategoryCards,
    this.homeScrollController,
    this.homeMapHeader,
    this.showExploreFiltersInHome = false,
    this.searchOnly = false,
    this.onSearchClosed,
    this.onUniversalSearchRequested,
    this.onHomeScrollActivityChanged,
  }) : assert(homeMapHeader == null || homeScrollController != null);

  final double? lat;
  final double? lng;
  final bool expanded;
  final bool includeAllPlaces;
  final String? onlyStoreType;
  final StoreService? storeService;
  final ValueChanged<StoreData>? onRequestRide;
  final Widget? afterCategoryCards;
  final ScrollController? homeScrollController;
  final Widget? homeMapHeader;
  final bool showExploreFiltersInHome;
  final bool searchOnly;
  final VoidCallback? onSearchClosed;
  final VoidCallback? onUniversalSearchRequested;
  final ValueChanged<bool>? onHomeScrollActivityChanged;

  @override
  State<ClientStoreDiscoverySection> createState() =>
      _ClientStoreDiscoveryState();
}

class _ClientStoreDiscoveryState extends State<ClientStoreDiscoverySection> {
  static const _locationRefreshThresholdMeters = 500.0;
  static const _exploreStorePageSize = 12;
  static const _homeStorePageSize = 50;
  static const _homeAutoLoadAdditionalLimit = 290;
  static const _homeScrollIdleDelay = Duration(seconds: 2);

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
    _StoreCategory(
      label: 'Beleza e estética',
      type: 'beauty',
      icon: Icons.content_cut_outlined,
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
  late final ClientStoreDiscoveryBloc _discoveryBloc;
  late final FoodDiscoveryBloc _foodDiscoveryBloc;
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  Timer? _homeScrollIdleTimer;
  List<StoreData> _stores = const [];
  List<Map<String, dynamic>> _professionals = const [];
  List<StoreProductSearchResult> _foodProductResults = const [];
  List<StoreProductSearchResult> _pharmacyProductResults = const [];
  String? _selectedType;
  String? _searchQuery;
  String? _suggestedSearchQuery;
  String? _error;
  String? _foodProductSearchError;
  bool _loading = true;
  bool _isStale = false;
  bool _isSearchOpen = false;
  bool _loadingMore = false;
  bool _loadingMoreFoodProducts = false;
  bool _foodProductSearchNeedsLocation = false;
  bool _isExpandedListScrolled = false;
  bool _isHomeCategoryMenuPinned = false;
  bool _isHomeScrollActive = false;
  bool _homeCategoryMenuUpdateQueued = false;
  double? _homeCategoryMenuPinOffset;
  double? _homeCategorySectionEndOffset;
  bool _hasMore = false;
  bool _hasMoreFoodProducts = false;
  int _nextOffset = 0;
  int _nextFoodProductOffset = 0;
  int _storeRequestGeneration = 0;
  int _homeAutoLoadGeneration = 0;
  int _homeScrollGeneration = 0;
  int? _homeAutoLoadTarget;
  Completer<void>? _loadMoreCompletion;
  bool _homeAutoLoadPending = false;
  bool _homeAutoLoadRunning = false;
  String? _addingProductId;
  bool _hasCenteredOnCurrentLocation = false;
  final Map<String, GlobalKey> _storeCardKeys = {};
  ({String id, double top})? _pendingStoreAnchor;
  ({double latitude, double longitude})? _lastSearchCenter;
  final ScrollController _scrollController = ScrollController();
  late final InfiniteListWindow _storeWindow;
  final MapController _mapController = MapController();
  final OverlayPortalController _homeCategoryPortalController =
      OverlayPortalController();
  final GlobalKey _homeCategoryMenuKey = GlobalKey();
  final GlobalKey _homeSectionKey = GlobalKey();

  bool get _supportsFoodProductSearch =>
      widget.expanded && _selectedType == 'food';

  int get _storePageSize => widget.homeScrollController == null
      ? _exploreStorePageSize
      : _homeStorePageSize;
  int get _initialHomeDiscoveryPageSize => _storePageSize;
  int get _homeAutoLoadPageSize => _storePageSize;

  bool get _isFoodProductSearch =>
      _supportsFoodProductSearch && (_searchQuery?.runes.length ?? 0) >= 2;

  @override
  void initState() {
    super.initState();
    _selectedType = widget.onlyStoreType;
    _hasCenteredOnCurrentLocation = _currentSearchCenter != null;
    _ownsStoreService = widget.storeService == null;
    _storeService =
        widget.storeService ??
        StoreService(tokenProvider: () => context.read<AuthProvider>().token);
    _storeWindow = InfiniteListWindow(
      initialCount: _storePageSize,
      pageSize: _storePageSize,
    );
    _discoveryBloc = ClientStoreDiscoveryBloc(
      storeService: _storeService,
      pageSize: _storePageSize,
    );
    _foodDiscoveryBloc = FoodDiscoveryBloc(storeService: _storeService);
    _scrollController.addListener(_loadMoreWhenNearEnd);
    widget.homeScrollController?.addListener(_onHomeScroll);
    if (widget.searchOnly) {
      _isSearchOpen = true;
      _loading = false;
    } else {
      unawaited(_loadStores());
    }
    _scheduleHomeCategoryMenuUpdate();
  }

  @override
  void didUpdateWidget(covariant ClientStoreDiscoverySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final homeScrollControllerChanged =
        oldWidget.homeScrollController != widget.homeScrollController;
    if (homeScrollControllerChanged) {
      oldWidget.homeScrollController?.removeListener(_onHomeScroll);
      widget.homeScrollController?.addListener(_onHomeScroll);
    }
    if (homeScrollControllerChanged ||
        oldWidget.homeMapHeader != widget.homeMapHeader ||
        oldWidget.afterCategoryCards != widget.afterCategoryCards ||
        oldWidget.showExploreFiltersInHome != widget.showExploreFiltersInHome) {
      _scheduleHomeCategoryMenuUpdate();
    }
    if (widget.expanded || widget.homeScrollController == null) {
      _setHomeCategoryMenuPinned(false);
    }
    final currentCenter = _currentSearchCenter;
    if (widget.expanded &&
        !_hasCenteredOnCurrentLocation &&
        currentCenter != null) {
      _hasCenteredOnCurrentLocation = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _mapController.move(
          LatLng(currentCenter.latitude, currentCenter.longitude),
          homeMapZoom,
        );
      });
    }
    if (oldWidget.lat == widget.lat && oldWidget.lng == widget.lng) return;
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
    _searchDebounce?.cancel();
    _searchDebounce = null;
    unawaited(_loadStores(quiet: _stores.isNotEmpty));
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _homeScrollIdleTimer?.cancel();
    if (_isHomeScrollActive) {
      widget.onHomeScrollActivityChanged?.call(false);
    }
    _scrollController
      ..removeListener(_loadMoreWhenNearEnd)
      ..dispose();
    _searchController.dispose();
    widget.homeScrollController?.removeListener(_onHomeScroll);
    _mapController.dispose();
    _discoveryBloc.close();
    _foodDiscoveryBloc.close();
    if (_ownsStoreService) _storeService.dispose();
    super.dispose();
  }

  void _loadMoreWhenNearEnd() {
    final localScrollAtEnd = _scrollController.positions.any(
      (position) => position.extentAfter <= position.viewportDimension * 0.75,
    );
    final homeScrollAtEnd =
        !widget.expanded &&
        (widget.homeScrollController?.positions.any(
              (position) =>
                  position.extentAfter <= position.viewportDimension * 0.75,
            ) ??
            false);
    if (!localScrollAtEnd && !homeScrollAtEnd) return;
    if (_isFoodProductSearch && _hasMoreFoodProducts) {
      unawaited(_loadMoreFoodProducts());
      return;
    }
    final visibleStores = _stores;
    if (_hasMore &&
        _storeWindow.countFor(visibleStores.length) >= visibleStores.length) {
      _loadNextPage();
    } else if (_storeWindow.revealNext(visibleStores.length)) {
      setState(() {});
    }
  }

  void _onHomeScroll() {
    _homeScrollGeneration++;
    _loadMoreWhenNearEnd();
    _updateHomeCategoryMenuPinned();
  }

  bool _handleHomeScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification) {
      _homeScrollIdleTimer?.cancel();
      _homeScrollIdleTimer = null;
      _setHomeScrollActive(true);
    } else if (notification is ScrollEndNotification && _isHomeScrollActive) {
      _homeScrollIdleTimer?.cancel();
      _homeScrollIdleTimer = Timer(_homeScrollIdleDelay, () {
        _homeScrollIdleTimer = null;
        _setHomeScrollActive(false);
      });
    }
    return false;
  }

  void _setHomeScrollActive(bool active) {
    if (_isHomeScrollActive == active) return;
    _isHomeScrollActive = active;
    widget.onHomeScrollActivityChanged?.call(active);
    if (active) return;
    _homeAutoLoadPending = true;
    unawaited(_loadHomeStoresUntilLimit());
  }

  Future<void> _loadHomeStoresUntilLimit() async {
    if (!mounted ||
        widget.expanded ||
        widget.homeScrollController == null ||
        !widget.includeAllPlaces ||
        (_searchQuery?.trim().isNotEmpty ?? false)) {
      _homeAutoLoadPending = false;
      return;
    }
    _homeAutoLoadPending = true;
    if (_homeAutoLoadRunning || _loading) return;

    _homeAutoLoadPending = false;
    _homeAutoLoadRunning = true;
    final generation = _homeAutoLoadGeneration;
    final scrollGeneration = _homeScrollGeneration;
    final target = _homeAutoLoadTarget ??=
        _stores.length + _homeAutoLoadAdditionalLimit;
    try {
      while (mounted &&
          generation == _homeAutoLoadGeneration &&
          scrollGeneration == _homeScrollGeneration &&
          _hasMore &&
          _stores.length < target) {
        final previousCount = _stores.length;
        final previousOffset = _nextOffset;
        final remaining = target - previousCount;
        await _loadStores(
          loadMore: true,
          loadLimit: remaining.clamp(1, _homeAutoLoadPageSize).toInt(),
        );
        if (!mounted ||
            generation != _homeAutoLoadGeneration ||
            scrollGeneration != _homeScrollGeneration ||
            _error != null ||
            (_stores.length <= previousCount &&
                _nextOffset == previousOffset) ||
            _loading) {
          break;
        }
      }
    } finally {
      _homeAutoLoadRunning = false;
      if (generation == _homeAutoLoadGeneration) {
        _homeAutoLoadPending = false;
      }
    }
  }

  void _resetHomeAutoLoad() {
    _homeAutoLoadGeneration++;
    _homeAutoLoadTarget = null;
    _homeAutoLoadPending = false;
  }

  void _resumePendingHomeAutoLoad() {
    if (!_homeAutoLoadPending || !mounted) return;
    scheduleMicrotask(() {
      if (mounted && _homeAutoLoadPending) {
        unawaited(_loadHomeStoresUntilLimit());
      }
    });
  }

  void _updateHomeCategoryMenuPinned() {
    final scrollController = widget.homeScrollController;
    final pinOffset = _homeCategoryMenuPinOffset;
    if (widget.expanded || scrollController == null || pinOffset == null) {
      return;
    }
    final sectionEndOffset = _homeCategorySectionEndOffset;
    final shouldPin = scrollController.positions.any((position) {
      return position.pixels > 8 &&
          position.pixels >= pinOffset &&
          (sectionEndOffset == null || position.pixels < sectionEndOffset);
    });
    _setHomeCategoryMenuPinned(shouldPin);
  }

  void _scheduleHomeCategoryMenuUpdate() {
    if (widget.expanded ||
        widget.homeScrollController == null ||
        _homeCategoryMenuUpdateQueued) {
      return;
    }
    final scrollController = widget.homeScrollController!;
    _homeCategoryMenuUpdateQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _homeCategoryMenuUpdateQueued = false;
      if (!mounted || !scrollController.hasClients) return;
      final menuObject = _homeCategoryMenuKey.currentContext
          ?.findRenderObject();
      final sectionObject = _homeSectionKey.currentContext?.findRenderObject();
      if (menuObject is! RenderBox ||
          sectionObject is! RenderBox ||
          !menuObject.hasSize ||
          !sectionObject.hasSize) {
        return;
      }
      final positions = scrollController.positions.toList(growable: false);
      if (positions.isEmpty) return;
      final menuTop = menuObject.localToGlobal(Offset.zero).dy;
      final sectionBottom = sectionObject
          .localToGlobal(Offset(0, sectionObject.size.height))
          .dy;
      final stickyTop = MediaQuery.paddingOf(context).top;
      final currentOffset = positions.first.pixels;
      _homeCategoryMenuPinOffset = currentOffset + menuTop - stickyTop;
      _homeCategorySectionEndOffset = widget.homeMapHeader == null
          ? currentOffset + sectionBottom - stickyTop
          : null;
      _updateHomeCategoryMenuPinned();
    });
  }

  void _setHomeCategoryMenuPinned(bool pinned) {
    if (_isHomeCategoryMenuPinned == pinned) return;
    setState(() => _isHomeCategoryMenuPinned = pinned);
    if (pinned) {
      _homeCategoryPortalController.show();
    } else {
      _homeCategoryPortalController.hide();
    }
  }

  void _updateExpandedListScrolled(bool isScrolled) {
    if (_isExpandedListScrolled == isScrolled) return;
    setState(() => _isExpandedListScrolled = isScrolled);
  }

  void _loadNextPage() {
    if (!_hasMore || _loading || _loadingMore) return;
    unawaited(_loadStores(loadMore: true));
  }

  Future<void> _loadStores({
    bool quiet = false,
    bool loadMore = false,
    int? loadLimit,
  }) async {
    if (loadMore && !_hasMore) return;
    if (loadMore && _loadingMore) {
      await _loadMoreCompletion?.future;
      return;
    }
    if (!loadMore) _resetHomeAutoLoad();
    final searchQuery = _searchQuery?.trim() ?? '';
    if (widget.includeAllPlaces && searchQuery.isEmpty && !loadMore) {
      _discoveryBloc.add(
        LoadClientStores(
          latitude: widget.lat,
          longitude: widget.lng,
          type: _selectedType,
          refresh: quiet,
        ),
      );
      return;
    }
    final usesFoodProductSearch =
        _supportsFoodProductSearch &&
        searchQuery.runes.length >= 2 &&
        _currentSearchCenter != null;
    if (!loadMore && searchQuery.isNotEmpty && !usesFoodProductSearch) {
      final center = _currentSearchCenter;
      unawaited(_searchStoresAndProfessionals(searchQuery, center));
      return;
    }
    if (!loadMore && usesFoodProductSearch) {
      final center = _currentSearchCenter!;
      _foodDiscoveryBloc.add(
        SearchFoodDiscovery(
          query: searchQuery,
          latitude: center.latitude,
          longitude: center.longitude,
          type: _selectedType,
        ),
      );
      return;
    }
    if (!loadMore) {
      _lastSearchCenter = _currentSearchCenter;
      if (!quiet) _storeWindow.reset();
    }
    final requestGeneration = ++_storeRequestGeneration;
    final loadMoreCompletion = loadMore && mounted ? Completer<void>() : null;
    if (mounted && loadMore) {
      _loadMoreCompletion = loadMoreCompletion;
      setState(() => _loadingMore = true);
    } else if (mounted && !quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      if (searchQuery.isNotEmpty) {
        final searchCenter = _currentSearchCenter;
        if (_supportsFoodProductSearch &&
            searchQuery.runes.length >= 2 &&
            searchCenter != null) {
          late final List<StoreData> stores;
          StoreProductSearchPage? foodProductPage;
          Object? foodProductError;
          await PerfMonitor.measure(
            'search_stores_and_products',
            () => Future.wait<void>([
              _storeService
                  .searchStores(
                    query: searchQuery,
                    lat: widget.lat,
                    lng: widget.lng,
                    type: _selectedType,
                    limit: 50,
                  )
                  .then<void>((result) {
                    stores = result;
                  }),
              _storeService
                  .searchFoodProducts(
                    query: searchQuery,
                    lat: searchCenter.latitude,
                    lng: searchCenter.longitude,
                    limit: InfinitePagination.initialPageSize,
                  )
                  .then<void>((result) {
                    foodProductPage = result;
                  })
                  .catchError((Object error, StackTrace stack) {
                    foodProductError = error;
                    AppLogger.warn(
                      'ClientStoreDiscovery',
                      'Não foi possível buscar pratos e bebidas.',
                      error: error,
                      stack: stack,
                    );
                  }),
            ]),
            category: PerfCategory.api,
          );
          if (!mounted || requestGeneration != _storeRequestGeneration) return;
          final uniqueStores = _uniqueStoresById(stores);
          setState(() {
            _stores = uniqueStores;
            _foodProductResults = foodProductPage?.products ?? const [];
            _suggestedSearchQuery = _searchSuggestionFor(
              searchQuery,
              uniqueStores,
              foodProductPage?.products ?? const [],
              foodProductPage?.suggestedQuery,
            );
            _hasMoreFoodProducts = foodProductPage?.hasMore ?? false;
            _nextFoodProductOffset = foodProductPage?.nextOffset ?? 0;
            _foodProductSearchError = foodProductError == null
                ? null
                : 'Não foi possível buscar pratos e bebidas. Tente novamente.';
            _foodProductSearchNeedsLocation = false;
            _hasMore = false;
            _nextOffset = 0;
            _loading = false;
            _loadingMore = false;
            _loadingMoreFoodProducts = false;
            _isStale = false;
            _error = null;
          });
          _restorePendingStoreAnchor();
          return;
        }

        final stores = await _storeService.searchStores(
          query: searchQuery,
          lat: widget.lat,
          lng: widget.lng,
          type: _selectedType,
          limit: 50,
        );
        if (!mounted || requestGeneration != _storeRequestGeneration) return;
        final uniqueStores = _uniqueStoresById(stores);
        setState(() {
          _stores = uniqueStores;
          _suggestedSearchQuery = _searchSuggestionFor(
            searchQuery,
            uniqueStores,
            const [],
            null,
          );
          _foodProductResults = const [];
          _hasMoreFoodProducts = false;
          _nextFoodProductOffset = 0;
          _loadingMoreFoodProducts = false;
          _foodProductSearchError = null;
          _foodProductSearchNeedsLocation =
              _supportsFoodProductSearch &&
              searchQuery.runes.length >= 2 &&
              searchCenter == null;
          _hasMore = false;
          _nextOffset = 0;
          _loading = false;
          _loadingMore = false;
          _isStale = false;
          _error = null;
        });
        _restorePendingStoreAnchor();
        return;
      }

      if (widget.includeAllPlaces) {
        final page = await PerfMonitor.measure(
          'search_explore_places',
          () => _storeService.searchExplorePlaces(
            lat: widget.lat,
            lng: widget.lng,
            type: _selectedType,
            limit: loadMore
                ? (loadLimit ?? _storePageSize).clamp(1, 50).toInt()
                : _selectedType == null
                ? _initialHomeDiscoveryPageSize
                : _storePageSize,
            offset: loadMore ? _nextOffset : 0,
          ),
          category: PerfCategory.api,
        );
        if (!mounted || requestGeneration != _storeRequestGeneration) return;
        final stores = _uniqueStoresById(
          loadMore ? [..._stores, ...page.stores] : page.stores,
        );
        setState(() {
          _stores = stores;
          if (loadMore || _selectedType == null) {
            if (loadLimit == null) {
              _storeWindow.revealNext(_stores.length);
            } else {
              while (_storeWindow.revealNext(_stores.length)) {}
            }
          }
          _hasMore = page.hasMore;
          _nextOffset = page.nextOffset;
          _loading = false;
          _loadingMore = false;
          _isStale = false;
          _error = null;
        });
        _restorePendingStoreAnchor();
        return;
      }

      final snapshot = await PerfMonitor.measure(
        'search_nearby_stores',
        () => _storeService.searchNearbyStores(
          lat: widget.lat,
          lng: widget.lng,
          type: _selectedType,
          limit: 50,
        ),
        category: PerfCategory.api,
      );
      if (!mounted || requestGeneration != _storeRequestGeneration) return;
      setState(() {
        _stores = _uniqueStoresById(snapshot.stores);
        _isStale = snapshot.isStale;
        _loading = false;
        _loadingMore = false;
        _error = null;
      });
      _restorePendingStoreAnchor();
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
      _pendingStoreAnchor = null;
    } finally {
      if (loadMoreCompletion != null) {
        if (identical(_loadMoreCompletion, loadMoreCompletion)) {
          _loadMoreCompletion = null;
        }
        if (!loadMoreCompletion.isCompleted) {
          loadMoreCompletion.complete();
        }
      }
      _resumePendingHomeAutoLoad();
    }
  }

  Future<void> _searchStoresAndProfessionals(
    String query,
    ({double latitude, double longitude})? center,
  ) async {
    final searchCenter =
        center ??
        (widget.lat != null && widget.lng != null
            ? (latitude: widget.lat!, longitude: widget.lng!)
            : null);
    final generation = ++_storeRequestGeneration;
    try {
      final results = await Future.wait<Object>([
        _storeService.searchStores(
          query: query,
          lat: widget.lat,
          lng: widget.lng,
          type: _selectedType,
          limit: 50,
        ),
        if (searchCenter != null)
          _storeService.discoverNearbyProfessionals(
            latitude: searchCenter.latitude,
            longitude: searchCenter.longitude,
            radiusKm: 50,
          )
        else
          Future.value(const <Map<String, dynamic>>[]),
        if (searchCenter != null)
          _storeService.searchFoodProducts(
            query: query,
            lat: searchCenter.latitude,
            lng: searchCenter.longitude,
            limit: 20,
          )
        else
          Future.value(
            const StoreProductSearchPage(
              products: [],
              hasMore: false,
              nextOffset: 0,
            ),
          ),
        if (searchCenter != null)
          _storeService.searchPharmacyProducts(
            query: query,
            lat: searchCenter.latitude,
            lng: searchCenter.longitude,
            limit: 20,
          )
        else
          Future.value(
            const StoreProductSearchPage(
              products: [],
              hasMore: false,
              nextOffset: 0,
            ),
          ),
      ]);
      if (!mounted || generation != _storeRequestGeneration) return;
      final stores = _uniqueStoresById(results[0] as List<StoreData>);
      setState(() {
        _stores = stores;
        _professionals = (results[1] as List<Map<String, dynamic>>)
            .where((item) => _matchesProfessionalQuery(item, query))
            .toList(growable: false);
        _foodProductResults = (results[2] as StoreProductSearchPage).products;
        _pharmacyProductResults =
            (results[3] as StoreProductSearchPage).products;
        _loading = false;
        _loadingMore = false;
        _error = null;
        _hasMore = false;
      });
    } catch (error, stack) {
      AppLogger.warn(
        'ClientStoreDiscovery',
        'Não foi possível buscar estabelecimentos e profissionais.',
        error: error,
        stack: stack,
      );
      if (!mounted || generation != _storeRequestGeneration) return;
      setState(() {
        _stores = const [];
        _professionals = const [];
        _loading = false;
        _error = 'Não foi possível carregar os resultados.';
      });
    }
  }

  bool _matchesProfessionalQuery(Map<String, dynamic> item, String query) {
    final normalizedQuery = query.toLowerCase().trim();
    final searchable = [
      item['name'],
      item['profession'],
      item['professionTitle'],
      item['serviceName'],
      item['bio'],
    ].whereType<String>().join(' ').toLowerCase();
    return searchable.contains(normalizedQuery) ||
        normalizedQuery.split(RegExp(r'\s+')).every(searchable.contains);
  }

  Future<void> _loadMoreFoodProducts() async {
    if (_isFoodProductSearch) {
      _foodDiscoveryBloc.add(const LoadMoreFoodProducts());
      return;
    }
    final searchQuery = _searchQuery?.trim() ?? '';
    final searchCenter = _currentSearchCenter;
    if (!_isFoodProductSearch ||
        !_hasMoreFoodProducts ||
        _loadingMoreFoodProducts ||
        searchCenter == null) {
      return;
    }

    final requestGeneration = _storeRequestGeneration;
    setState(() => _loadingMoreFoodProducts = true);
    try {
      final page = await _storeService.searchFoodProducts(
        query: searchQuery,
        lat: searchCenter.latitude,
        lng: searchCenter.longitude,
        limit: InfinitePagination.nextPageSize,
        offset: _nextFoodProductOffset,
      );
      if (!mounted || requestGeneration != _storeRequestGeneration) return;
      setState(() {
        _foodProductResults = [..._foodProductResults, ...page.products];
        _hasMoreFoodProducts = page.hasMore;
        _nextFoodProductOffset = page.nextOffset;
        _loadingMoreFoodProducts = false;
        _foodProductSearchError = null;
      });
    } catch (error, stack) {
      AppLogger.warn(
        'ClientStoreDiscovery',
        'Não foi possível carregar mais pratos e bebidas.',
        error: error,
        stack: stack,
      );
      if (!mounted || requestGeneration != _storeRequestGeneration) return;
      setState(() {
        _loadingMoreFoodProducts = false;
        _foodProductSearchError =
            'Não foi possível carregar mais pratos e bebidas. Tente novamente.';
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
    if (widget.onlyStoreType != null) return;
    final selectedType = _selectedType == category.type ? null : category.type;
    if (_selectedType == selectedType) return;
    _pendingStoreAnchor = _captureVisibleStoreAnchor();
    setState(() {
      _selectedType = selectedType;
      _loadingMore = false;
      _hasMore = false;
      _nextOffset = 0;
      _isStale = false;
      _error = null;
    });
    _scheduleHomeCategoryMenuUpdate();
    unawaited(_loadStores(quiet: true));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleHomeCategoryMenuUpdate();
  }

  ({String id, double top})? _captureVisibleStoreAnchor() {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = screenHeight - MediaQuery.paddingOf(context).bottom;
    for (final store in _stores) {
      final storeId = store.id.trim();
      if (storeId.isEmpty) continue;
      final renderObject = _storeCardKeys[storeId]?.currentContext
          ?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) continue;
      final cardTop = renderObject.localToGlobal(Offset.zero).dy;
      final cardBottom = cardTop + renderObject.size.height;
      if (cardBottom > top && cardTop < bottom) {
        return (id: storeId, top: cardTop);
      }
    }
    return null;
  }

  void _restorePendingStoreAnchor() {
    final anchor = _pendingStoreAnchor;
    if (anchor == null) return;
    _pendingStoreAnchor = null;
    final anchorIndex = _stores.indexWhere(
      (store) => store.id.trim() == anchor.id,
    );
    if (anchorIndex < 0) return;

    var windowChanged = false;
    while (_storeWindow.countFor(_stores.length) <= anchorIndex &&
        _storeWindow.revealNext(_stores.length)) {
      windowChanged = true;
    }
    if (windowChanged) setState(() {});

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final anchorContext = _storeCardKeys[anchor.id]?.currentContext;
      if (anchorContext == null) return;
      final renderObject = anchorContext.findRenderObject();
      final controller = widget.homeScrollController;
      final positions = controller?.positions.toList(growable: false) ?? [];
      if (renderObject is RenderBox &&
          renderObject.hasSize &&
          positions.length == 1) {
        final delta = renderObject.localToGlobal(Offset.zero).dy - anchor.top;
        final position = positions.single;
        final target = (position.pixels + delta)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        if ((target - position.pixels).abs() >= 0.5) {
          position.jumpTo(target);
        }
        return;
      }
      unawaited(
        Scrollable.ensureVisible(anchorContext, duration: Duration.zero),
      );
    });
  }

  List<StoreData> _uniqueStoresById(Iterable<StoreData> stores) {
    final seenIds = <String>{};
    return [
      for (final store in stores)
        if (store.id.trim().isEmpty || seenIds.add(store.id.trim())) store,
    ];
  }

  Key _storeCardKey(StoreData store, int index) {
    final storeId = store.id.trim();
    if (storeId.isEmpty) {
      return ValueKey('store-discovery-card-without-id-$index');
    }
    return _storeCardKeys.putIfAbsent(storeId, GlobalKey.new);
  }

  void _openStoreSearch() {
    final onUniversalSearchRequested = widget.onUniversalSearchRequested;
    if (onUniversalSearchRequested != null) {
      onUniversalSearchRequested();
      return;
    }
    setState(() {
      _isSearchOpen = true;
      _searchController.text = _searchQuery ?? '';
      _searchController.selection = TextSelection.collapsed(
        offset: _searchController.text.length,
      );
    });
  }

  void _onStoreSearchChanged(String value) {
    final query = value.trim();
    final currentQuery = _searchQuery?.trim() ?? '';
    if (query == currentQuery && (_searchDebounce?.isActive ?? false)) {
      return;
    }

    _searchDebounce?.cancel();
    _searchDebounce = null;
    if (query == currentQuery) return;

    setState(() {
      _searchQuery = query.isEmpty ? null : query;
      _suggestedSearchQuery = null;
      _storeRequestGeneration++;
      _stores = const [];
      _professionals = const [];
      _pharmacyProductResults = const [];
      _foodProductResults = const [];
      _loading = true;
      _loadingMore = false;
      _loadingMoreFoodProducts = false;
      _hasMoreFoodProducts = false;
      _nextFoodProductOffset = 0;
      _foodProductSearchError = null;
      _foodProductSearchNeedsLocation = false;
      _hasMore = false;
      _nextOffset = 0;
      _isStale = false;
      _error = null;
    });

    if (query.isEmpty) {
      unawaited(_loadStores());
      return;
    }

    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      _searchDebounce = null;
      if (mounted) unawaited(_loadStores());
    });
  }

  Future<void> _submitStoreSearch(String query) async {
    final searchWasDebounced = _searchDebounce?.isActive ?? false;
    _searchDebounce?.cancel();
    _searchDebounce = null;

    final normalizedQuery = query.trim();
    final currentQuery = _searchQuery?.trim() ?? '';
    if (normalizedQuery == currentQuery &&
        _error == null &&
        !searchWasDebounced) {
      return;
    }

    setState(() {
      _searchQuery = normalizedQuery.isEmpty ? null : normalizedQuery;
      _suggestedSearchQuery = null;
      _stores = const [];
      _professionals = const [];
      _pharmacyProductResults = const [];
      _foodProductResults = const [];
      _loading = true;
      _loadingMore = false;
      _loadingMoreFoodProducts = false;
      _hasMoreFoodProducts = false;
      _nextFoodProductOffset = 0;
      _foodProductSearchError = null;
      _foodProductSearchNeedsLocation = false;
      _hasMore = false;
      _nextOffset = 0;
      _error = null;
    });
    await _loadStores();
  }

  void _closeStoreSearch() {
    if (widget.searchOnly) {
      FocusManager.instance.primaryFocus?.unfocus();
      widget.onSearchClosed?.call();
      return;
    }
    _searchDebounce?.cancel();
    _searchDebounce = null;
    final shouldReload = _searchQuery != null;
    setState(() {
      _isSearchOpen = false;
      _searchQuery = null;
      _suggestedSearchQuery = null;
      _searchController.clear();
      if (shouldReload) {
        _stores = const [];
        _professionals = const [];
        _pharmacyProductResults = const [];
        _foodProductResults = const [];
        _loading = true;
        _loadingMore = false;
        _loadingMoreFoodProducts = false;
        _hasMoreFoodProducts = false;
        _nextFoodProductOffset = 0;
        _foodProductSearchError = null;
        _foodProductSearchNeedsLocation = false;
        _hasMore = false;
        _nextOffset = 0;
        _error = null;
      }
    });
    if (shouldReload) unawaited(_loadStores());
  }

  Widget _storeSearchField() => ClientUniversalSearchField(
    key: ValueKey(
      widget.searchOnly
          ? 'client-home-universal-search-field'
          : 'client-explore-search-field',
    ),
    controller: _searchController,
    autofocus: true,
    onChanged: _onStoreSearchChanged,
    onSubmitted: (query) => unawaited(_submitStoreSearch(query)),
    onClose: _closeStoreSearch,
    hintText: widget.onlyStoreType == 'food'
        ? 'Buscar restaurante, prato ou bebida'
        : 'Lojas, serviços, produtos ou endereços',
  );

  @override
  Widget build(BuildContext context) {
    if (widget.searchOnly) {
      return _withDiscoveryProviders(_buildSearchOnlySection());
    }
    final isHomeScrollRoot = widget.homeMapHeader != null;
    final categoryContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: widget.expanded ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (widget.expanded) ...[
          _sectionHeading(context),
          const SizedBox(height: AppAppearance.layoutSize12),
          SizedBox(
            height: AppAppearance.layoutSize48,
            key: const ValueKey('client-explore-category-menu'),
            child: Row(
              children: [
                if (_isSearchOpen)
                  Expanded(child: _storeSearchField())
                else if (widget.onlyStoreType != null)
                  Expanded(
                    child: SizedBox(
                      key: const ValueKey('client-explore-search-button'),
                      height: AppAppearance.layoutSize48,
                      child: OutlinedButton.icon(
                        onPressed: _openStoreSearch,
                        icon: const Icon(
                          Icons.search_rounded,
                          size: AppAppearance.layoutSize18,
                        ),
                        label: Text(
                          widget.onlyStoreType == 'food'
                              ? 'Buscar restaurante, prato ou bebida'
                              : 'Lojas, serviços, produtos ou endereços',
                        ),
                        style: AppAppearance.outlinedButtonStyle(
                          foregroundColor: _DiscoveryColors.ink,
                          backgroundColor: AppAppearance.surface,
                          side: const BorderSide(
                            color: _DiscoveryColors.border,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppAppearance.spacing6,
                          ),
                          shape: const StadiumBorder(),
                          textStyle: const TextStyle(
                            fontWeight: AppAppearance.fontWeightSemiBold,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  Expanded(child: _categoryFilterBar()),
              ],
            ),
          ),
        ] else if (widget.showExploreFiltersInHome) ...[
          Column(
            key: const ValueKey('client-home-category-shortcuts'),
            children: [
              _homeCategoriesHeading(context),
              const SizedBox(height: AppAppearance.layoutSize10),
              _homeCategoryCards(),
            ],
          ),
          if (_selectedType == null && widget.afterCategoryCards != null) ...[
            const SizedBox(height: AppAppearance.layoutSize12),
            widget.afterCategoryCards!,
          ],
          const SizedBox(height: AppAppearance.layoutSize18),
          Visibility(
            visible: !_isHomeCategoryMenuPinned,
            maintainAnimation: true,
            maintainSize: true,
            maintainState: true,
            child: SizedBox(
              key: _homeCategoryMenuKey,
              height: AppAppearance.layoutSize48,
              child: _categoryFilterBar(),
            ),
          ),
        ] else ...[
          Visibility(
            visible: !_isHomeCategoryMenuPinned,
            maintainAnimation: true,
            maintainSize: true,
            maintainState: true,
            child: Column(
              key: _homeCategoryMenuKey,
              children: [
                _homeCategoriesHeading(context),
                const SizedBox(height: AppAppearance.layoutSize10),
                _homeCategoryCards(),
              ],
            ),
          ),
          if (_selectedType == null) ...[
            if (widget.afterCategoryCards != null) ...[
              const SizedBox(height: AppAppearance.layoutSize12),
              widget.afterCategoryCards!,
            ],
            const SizedBox(height: AppAppearance.layoutSize18),
            _homeDiscoveryHeading(context),
          ],
        ],
        if (_isStale) ...[
          const SizedBox(height: AppAppearance.layoutSize10),
          const _OfflineStoresNotice(),
        ],
      ],
    );
    final homeCategoryContent = isHomeScrollRoot
        ? Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              color: AppAppearance.paletteWhite,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(AppAppearance.radiusSheet),
              ),
            ),
            padding: EdgeInsets.fromLTRB(
              AppAppearance.pageGutter(context),
              18,
              AppAppearance.pageGutter(context),
              0,
            ),
            child: categoryContent,
          )
        : categoryContent;
    final slivers = <Widget>[
      if (isHomeScrollRoot) SliverToBoxAdapter(child: widget.homeMapHeader!),
      SliverToBoxAdapter(child: homeCategoryContent),
      if (widget.expanded) ...[
        const SliverToBoxAdapter(
          child: SizedBox(height: AppAppearance.layoutSize12),
        ),
        SliverFillRemaining(child: _expandedResults()),
      ] else ...[
        const SliverToBoxAdapter(
          child: SizedBox(height: AppAppearance.layoutSize10),
        ),
        ..._homeResultsSlivers(),
      ],
    ];

    final scrollView = CustomScrollView(
      key: widget.expanded ? null : _homeSectionKey,
      controller: widget.expanded
          ? _scrollController
          : isHomeScrollRoot
          ? widget.homeScrollController
          : null,
      shrinkWrap: !widget.expanded && !isHomeScrollRoot,
      physics: widget.expanded || isHomeScrollRoot
          ? isHomeScrollRoot
                ? const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  )
                : null
          : const NeverScrollableScrollPhysics(),
      scrollCacheExtent: isHomeScrollRoot
          ? const ScrollCacheExtent.viewport(1)
          : const ScrollCacheExtent.pixels(600),
      slivers: slivers,
    );
    final child = isHomeScrollRoot
        ? NotificationListener<ScrollNotification>(
            onNotification: _handleHomeScrollNotification,
            child: scrollView,
          )
        : scrollView;
    return _withDiscoveryProviders(
      isHomeScrollRoot
          ? ColoredBox(color: AppAppearance.paletteWhite, child: child)
          : child,
    );
  }

  Widget _padHomeResultsSliver(Widget sliver) => widget.homeMapHeader == null
      ? sliver
      : SliverPadding(
          padding: EdgeInsets.symmetric(
            horizontal: AppAppearance.pageGutter(context),
          ),
          sliver: sliver,
        );

  List<Widget> _homeResultsSlivers() {
    final listKey = ValueKey(
      _selectedType == null
          ? 'home-discovery-store-list'
          : 'home-category-store-list',
    );
    if (_loading && _stores.isEmpty) {
      final itemCount = _selectedType == null
          ? _initialHomeDiscoveryPageSize
          : 4;
      return [
        _padHomeResultsSliver(
          SliverList(
            key: listKey,
            delegate: SliverChildBuilderDelegate(
              (_, index) => StoreListingCardSkeleton(
                key: ValueKey(
                  '${_selectedType == null ? 'home-discovery' : 'home-category'}-skeleton-$index',
                ),
              ),
              childCount: itemCount,
            ),
          ),
        ),
      ];
    }
    if (_error != null && _stores.isEmpty) {
      return [
        _padHomeResultsSliver(
          SliverToBoxAdapter(child: _emptyState(isError: true)),
        ),
      ];
    }
    if (_stores.isEmpty) {
      return [
        _padHomeResultsSliver(
          SliverToBoxAdapter(child: _emptyState(isError: false)),
        ),
      ];
    }

    final itemCount = _storeWindow.countFor(_stores.length);
    return [
      _padHomeResultsSliver(
        SliverList(
          key: listKey,
          delegate: SliverChildBuilderDelegate((context, index) {
            if (index.isOdd) {
              return const SizedBox(height: AppAppearance.layoutSize10);
            }
            final storeIndex = index ~/ 2;
            final store = _stores[storeIndex];
            return StoreDiscoveryCard(
              key: _storeCardKey(store, storeIndex),
              store: store,
              homeList: true,
              onRequestRide: widget.onRequestRide,
              storeService: _storeService,
              originLat: widget.lat,
              originLng: widget.lng,
            );
          }, childCount: itemCount * 2 - 1),
        ),
      ),
      if (_error != null)
        _padHomeResultsSliver(
          SliverToBoxAdapter(child: _homeCategoryLoadMoreFooter()),
        ),
      const SliverToBoxAdapter(
        child: SizedBox(height: AppAppearance.layoutSize48 + 20),
      ),
    ];
  }

  Widget _homeCategoryLoadMoreFooter() => Padding(
    padding: const EdgeInsets.all(AppAppearance.spacing8),
    child: Column(
      children: [
        Text(_error!, textAlign: TextAlign.center),
        TextButton.icon(
          onPressed: _loadNextPage,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Tentar novamente'),
        ),
      ],
    ),
  );

  Widget _withDiscoveryProviders(Widget child) => BlocProvider.value(
    value: _discoveryBloc,
    child: BlocProvider.value(
      value: _foodDiscoveryBloc,
      child: BlocListener<FoodDiscoveryBloc, FoodDiscoveryState>(
        listener: _onFoodDiscoveryStateChanged,
        child:
            BlocListener<ClientStoreDiscoveryBloc, ClientStoreDiscoveryState>(
              listener: _onDiscoveryStateChanged,
              child: OverlayPortal(
                controller: _homeCategoryPortalController,
                overlayChildBuilder: _buildPinnedHomeCategoryMenu,
                child: child,
              ),
            ),
      ),
    ),
  );

  Widget _buildSearchOnlySection() => Column(
    key: const ValueKey('client-home-universal-search-panel'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(
          0,
          AppAppearance.spacing12,
          0,
          AppAppearance.spacing8,
        ),
        child: SizedBox(
          height: AppAppearance.layoutSize60,
          child: _storeSearchField(),
        ),
      ),
      Expanded(
        child: ColoredBox(
          color: AppAppearance.surface,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppAppearance.pageGutter(context),
              AppAppearance.spacing8,
              AppAppearance.pageGutter(context),
              AppAppearance.spacing8,
            ),
            child: (_searchQuery?.trim().isEmpty ?? true)
                ? const Center(
                    child: Text(
                      'Busque lojas, serviços, produtos ou endereços.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : _expandedResults(),
          ),
        ),
      ),
    ],
  );

  void _onFoodDiscoveryStateChanged(
    BuildContext context,
    FoodDiscoveryState state,
  ) {
    if (!mounted) return;
    if (state is FoodDiscoveryLoading) {
      setState(() {
        _loading = true;
        _loadingMore = false;
        _error = null;
      });
      return;
    }
    if (state is FoodDiscoveryFailure) {
      setState(() {
        _loading = false;
        _loadingMore = false;
        _foodProductSearchError = state.error;
        _error = null;
      });
      return;
    }
    if (state is FoodDiscoveryLoadingMore) {
      setState(() => _loadingMoreFoodProducts = true);
      return;
    }
    if (state is FoodDiscoveryLoaded) {
      setState(() {
        _stores = _uniqueStoresById(state.stores);
        _foodProductResults = state.products;
        _suggestedSearchQuery = state.suggestedQuery;
        _hasMoreFoodProducts = state.hasMoreProducts;
        _nextFoodProductOffset = state.nextProductOffset;
        _foodProductSearchError = state.error;
        _foodProductSearchNeedsLocation = false;
        _loading = false;
        _loadingMore = false;
        _loadingMoreFoodProducts = false;
        _hasMore = false;
        _nextOffset = 0;
        _error = null;
      });
      _restorePendingStoreAnchor();
    }
  }

  void _onDiscoveryStateChanged(
    BuildContext context,
    ClientStoreDiscoveryState state,
  ) {
    if (!mounted) return;
    if (state is ClientStoreDiscoveryLoading) {
      setState(() {
        _loading = true;
        _loadingMore = false;
        _error = null;
        _stores = state.stores;
      });
      return;
    }
    if (state is ClientStoreDiscoveryLoadingMore) {
      setState(() => _loadingMore = true);
      return;
    }
    if (state is ClientStoreDiscoveryFailure) {
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = state.message;
        _stores = state.stores;
      });
      _homeAutoLoadPending = false;
      return;
    }
    if (state is ClientStoreDiscoveryEmpty) {
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = null;
        _stores = const [];
        _hasMore = false;
        _nextOffset = 0;
      });
      _homeAutoLoadPending = false;
      return;
    }
    if (state is ClientStoreDiscoveryLoaded) {
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = null;
        _stores = _uniqueStoresById(state.stores);
        _suggestedSearchQuery = _searchSuggestionFor(
          _searchQuery?.trim() ?? '',
          _stores,
          const [],
          null,
        );
        _foodProductResults = const [];
        _foodProductSearchError = null;
        _foodProductSearchNeedsLocation = false;
        _hasMoreFoodProducts = false;
        _nextFoodProductOffset = 0;
        _hasMore = state.hasMore;
        _nextOffset = state.nextOffset;
        _isStale = false;
      });
      _restorePendingStoreAnchor();
      _resumePendingHomeAutoLoad();
    }
  }

  Widget _buildPinnedHomeCategoryMenu(BuildContext context) {
    if (!_isHomeCategoryMenuPinned) return const SizedBox.shrink();
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Material(
          color: AppAppearance.surface,
          elevation: AppAppearance.layoutSize2,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppAppearance.pageGutter(context),
            ),
            child: SizedBox(
              key: const ValueKey('client-home-sticky-category-menu'),
              height: AppAppearance.layoutSize48,
              child: _categoryFilterBar(sticky: true),
            ),
          ),
        ),
      ),
    );
  }

  Widget _categoryFilterBar({bool sticky = false}) {
    if (_isSearchOpen) return _storeSearchField();

    return Row(
      children: [
        SizedBox(
          key: ValueKey(
            sticky
                ? 'client-home-sticky-search-button'
                : 'client-explore-search-button',
          ),
          width: 92,
          height: AppAppearance.layoutSize48,
          child: OutlinedButton.icon(
            onPressed: _openStoreSearch,
            icon: const Icon(
              Icons.search_rounded,
              size: AppAppearance.layoutSize18,
            ),
            label: const Text('Buscar'),
            style: AppAppearance.outlinedButtonStyle(
              foregroundColor: _DiscoveryColors.ink,
              backgroundColor: AppAppearance.surface,
              side: const BorderSide(color: _DiscoveryColors.border),
              padding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing6,
              ),
              shape: const StadiumBorder(),
              textStyle: const TextStyle(
                fontWeight: AppAppearance.fontWeightSemiBold,
              ),
            ),
          ),
        ),
        const SizedBox(width: AppAppearance.layoutSize6),
        Expanded(
          child: ListView.separated(
            key: ValueKey(
              sticky
                  ? 'client-home-sticky-category-scroll'
                  : 'client-explore-category-scroll',
            ),
            scrollDirection: Axis.horizontal,
            itemCount: _categories.length,
            separatorBuilder: (_, _) =>
                const SizedBox(width: AppAppearance.layoutSize6),
            itemBuilder: (context, index) {
              final category = _categories[index];
              final categoryKey = category.type ?? 'all';
              return _categoryFilterChip(
                category,
                showIcon: sticky || !_isExpandedListScrolled,
                key: sticky
                    ? ValueKey('client-home-sticky-$categoryKey')
                    : null,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _categoryFilterChip(
    _StoreCategory category, {
    required bool showIcon,
    Key? key,
  }) {
    final selected = _selectedType == category.type;
    return ChoiceChip(
      key: key,
      avatar: showIcon
          ? Icon(
              category.icon,
              size: AppAppearance.layoutSize18,
              color: selected
                  ? AppAppearance.paletteWhite
                  : _DiscoveryColors.ink,
            )
          : null,
      label: Text(category.label),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => _selectCategory(category),
      selectedColor: _DiscoveryColors.primary,
      backgroundColor: AppAppearance.surface,
      side: BorderSide(
        color: selected ? _DiscoveryColors.primary : _DiscoveryColors.border,
      ),
      labelStyle: TextStyle(
        color: selected ? AppAppearance.paletteWhite : _DiscoveryColors.ink,
        fontWeight: AppAppearance.fontWeightSemiBold,
      ),
    );
  }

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
      key: const ValueKey('client-home-category-cards'),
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
                      ? Theme.of(context).colorScheme.primaryContainer
                      : Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusCardSmall,
                  ),
                  border: Border.all(
                    color: selected
                        ? Theme.of(context).colorScheme.surface
                        : Theme.of(context).colorScheme.surface,
                    width: selected ? 2 : 1,
                  ),
                  boxShadow: selected
                      ? [AppAppearance.exploreSelectedCardShadow]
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
        .where((store) {
          final latitude = store.location.lat;
          final longitude = store.location.lng;
          return latitude != null &&
              longitude != null &&
              latitude.isFinite &&
              longitude.isFinite &&
              latitude.abs() <= 90 &&
              longitude.abs() <= 180;
        })
        .toList(growable: false);
    final searchCenter = _currentSearchCenter;
    final currentLocation = searchCenter == null
        ? null
        : LatLng(searchCenter.latitude, searchCenter.longitude);
    final center =
        currentLocation ??
        (places.isNotEmpty
            ? LatLng(places.first.location.lat!, places.first.location.lng!)
            : const LatLng(-5.5058, -47.4537));
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
      child: SizedBox(
        height: AppAppearance.layoutSize108,
        child: OsmMap(
          key: ValueKey('explore-map-$_selectedType'),
          controller: _mapController,
          initialCenter: center,
          initialZoom: homeMapZoom,
          myLocationEnabled: currentLocation != null,
          myLocation: currentLocation,
          markers: [
            for (final store in places)
              _exploreStoreMarker(
                LatLng(store.location.lat!, store.location.lng!),
              ),
          ],
        ),
      ),
    );
  }

  Marker _exploreStoreMarker(LatLng point) => Marker(
    point: point,
    width: AppAppearance.layoutSize16,
    height: AppAppearance.layoutSize16,
    child: Semantics(
      label: 'Estabelecimento',
      child: Container(
        decoration: BoxDecoration(
          color: AppAppearance.mapArrivalGuidanceColor,
          shape: BoxShape.circle,
          border: Border.all(
            color: AppAppearance.paletteWhite,
            width: AppAppearance.layoutSize2,
          ),
        ),
      ),
    ),
  );

  Widget _expandedResults() {
    if (_isFoodProductSearch) return _expandedFoodProductSearchResults();
    if (_loading && _stores.isEmpty) {
      return LayoutBuilder(
        builder: (context, constraints) => StoreListingCardSkeletonList(
          itemCount: 4,
          height: constraints.maxHeight,
        ),
      );
    }
    if (_error != null && _stores.isEmpty) return _emptyState(isError: true);
    if (_professionals.isNotEmpty ||
        _foodProductResults.isNotEmpty ||
        _pharmacyProductResults.isNotEmpty) {
      return _expandedUniversalResults();
    }
    if (_stores.isEmpty) return _emptyState(isError: false);
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth != 0) return false;
        if (notification is ScrollStartNotification ||
            notification is ScrollUpdateNotification) {
          _updateExpandedListScrolled(true);
        } else if (notification is ScrollEndNotification) {
          _updateExpandedListScrolled(notification.metrics.pixels > 8);
        }
        return false;
      },
      child: RefreshIndicator(
        onRefresh: _loadStores,
        child: ListView.separated(
          key: const ValueKey('client-explore-store-results'),
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          scrollCacheExtent: const ScrollCacheExtent.viewport(1),
          padding: const EdgeInsets.only(bottom: AppAppearance.spacing12),
          itemCount:
              _storeWindow.countFor(_stores.length) +
              (widget.includeAllPlaces && _error != null && _hasMore ? 1 : 0),
          separatorBuilder: (_, _) =>
              const SizedBox(height: AppAppearance.layoutSize10),
          itemBuilder: (context, index) {
            if (index >= _storeWindow.countFor(_stores.length)) {
              return Center(
                child: TextButton.icon(
                  onPressed: () => unawaited(_loadStores(loadMore: true)),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Tentar novamente'),
                ),
              );
            }
            final store = _stores[index];
            return StoreDiscoveryCard(
              key: _storeCardKey(store, index),
              store: store,
              homeList: true,
              vertical: true,
              onRequestRide: widget.onRequestRide,
              storeService: _storeService,
              originLat: widget.lat,
              originLng: widget.lng,
            );
          },
        ),
      ),
    );
  }

  Widget _expandedUniversalResults() {
    final entries = <Widget>[];
    void addSection(String title, Iterable<Widget> cards) {
      final values = cards.toList(growable: false);
      if (values.isEmpty) return;
      entries
        ..add(
          Padding(
            padding: const EdgeInsets.only(top: AppAppearance.spacing8),
            child: Text(
              title,
              style: const TextStyle(
                fontWeight: AppAppearance.fontWeightExtraBold,
              ),
            ),
          ),
        )
        ..addAll(values);
    }

    addSection('Profissionais', _professionals.map(_professionalSearchCard));
    addSection(
      'Itens de cardápio',
      _foodProductResults.map(_productSearchCard),
    );
    addSection('Medicamentos', _pharmacyProductResults.map(_productSearchCard));
    addSection(
      'Estabelecimentos',
      _stores.map(
        (store) => StoreDiscoveryCard(
          key: _storeCardKey(store, _stores.indexOf(store)),
          store: store,
          homeList: true,
          vertical: true,
          onRequestRide: widget.onRequestRide,
          storeService: _storeService,
          originLat: widget.lat,
          originLng: widget.lng,
        ),
      ),
    );

    return ListView.separated(
      key: const ValueKey('client-explore-universal-results'),
      controller: _scrollController,
      padding: const EdgeInsets.only(bottom: AppAppearance.spacing12),
      itemCount: entries.length,
      separatorBuilder: (_, index) {
        final areProductResultsAdjacent =
            entries[index] is StoreProductSearchCard &&
            entries[index + 1] is StoreProductSearchCard;
        return areProductResultsAdjacent
            ? const Divider(
                height: AppAppearance.spacing8,
                thickness: AppAppearance.layoutSize1,
              )
            : const SizedBox(height: AppAppearance.spacing8);
      },
      itemBuilder: (_, index) => entries[index],
    );
  }

  Widget _productSearchCard(StoreProductSearchResult result) =>
      StoreProductSearchCard(
        key: ValueKey('universal-product-${result.product.id}'),
        product: result.product,
        store: result.store,
        distanceKm: result.distanceKm,
        actionLabel: 'Adicionar à sacola',
        isLoading: _addingProductId == result.product.id,
        imageCategory: result.store.type == 'pharmacy' ? 'Farmácia' : 'Comida',
        horizontal: true,
        onTap: () => _openSearchProductDetails(result),
        onAction: () => unawaited(_addSearchProductToCart(result)),
      );

  void _openSearchProductDetails(StoreProductSearchResult result) {
    if (result.store.type == 'food' || result.store.hasPreparedFoodMenu) {
      _openFoodProduct(result);
      return;
    }
    if (result.store.slug.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Detalhes do produto indisponíveis.')),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BackendStorefrontPage(
          slug: result.store.slug,
          initialStore: result.store,
          initialProductId: result.product.id,
          tokenProvider: () => context.read<AuthProvider>().token,
        ),
      ),
    );
  }

  Future<void> _addSearchProductToCart(StoreProductSearchResult result) async {
    final cart = context.read<StoreCart?>();
    if (cart == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('A sacola não está disponível.')),
      );
      return;
    }

    final storeKey = result.store.id.trim().isNotEmpty
        ? result.store.id
        : result.store.placeId ?? result.store.slug;
    if (cart.storeKey != null && cart.storeKey != storeKey) {
      final replace = await showAppFullscreenModal<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Trocar de estabelecimento?'),
          content: Text(
            'A sacola contém itens de ${cart.storeName}. '
            'Deseja esvaziá-la e adicionar um item de ${result.store.name}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Manter sacola'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Trocar'),
            ),
          ],
        ),
      );
      if (replace != true || !mounted) return;
      cart.clear();
    }

    setState(() => _addingProductId = result.product.id);
    final product = result.product;
    final added = cart.addProduct(
      storeKey: storeKey,
      storeSlug: result.store.slug,
      storeName: result.store.name,
      storePhone: result.store.location.phone,
      product: PlaceCatalogItem(
        productKey: product.id,
        name: product.name,
        description: product.description,
        image: product.imageUrl ?? '',
        price: formatStorePrice(product.priceCents),
        priceOriginal: product.compareAtPriceCents == null
            ? null
            : formatStorePrice(product.compareAtPriceCents!),
        promotionId: product.promotionId,
        priceCents: product.priceCents,
        ratingAvg: product.ratingAvg,
        ratingCount: product.ratingCount,
        category: product.category ?? 'Produto',
        media: product.media,
      ),
      selectedOptions: const [],
      quantity: 1,
      note: '',
    );
    if (!mounted) return;
    setState(() => _addingProductId = null);
    if (!added) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível adicionar o item à sacola.'),
        ),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${product.name} adicionado à sacola.'),
        action: SnackBarAction(
          label: 'Ver sacola',
          onPressed: () => context.push('/cart'),
        ),
      ),
    );
  }

  Widget _professionalSearchCard(Map<String, dynamic> professional) => Card(
    child: ListTile(
      leading: const Icon(Icons.handyman_outlined),
      title: Text((professional['name'] ?? 'Profissional').toString()),
      subtitle: Text(
        (professional['professionTitle'] ??
                professional['profession'] ??
                'Serviço profissional')
            .toString(),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
    ),
  );

  // Kept as the dedicated professionals view for the future profile flow.
  // ignore: unused_element
  Widget _expandedProfessionalResults() {
    return ListView.separated(
      key: const ValueKey('client-explore-professional-results'),
      padding: const EdgeInsets.only(bottom: AppAppearance.spacing12),
      itemCount: _professionals.length,
      separatorBuilder: (_, _) =>
          const SizedBox(height: AppAppearance.layoutSize10),
      itemBuilder: (context, index) {
        final professional = _professionals[index];
        final name = (professional['name'] ?? 'Profissional').toString();
        final profession =
            (professional['professionTitle'] ??
                    professional['profession'] ??
                    professional['serviceName'] ??
                    'Serviço profissional')
                .toString();
        final distance = professional['distanceKm'];
        final distanceLabel = distance is num
            ? '${distance.toStringAsFixed(1)} km de distância'
            : 'Atende na sua região';
        return Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppAppearance.spacing12,
              vertical: AppAppearance.spacing6,
            ),
            leading: SizedBox(
              width: 40,
              height: 40,
              child: Icon(
                Icons.handyman_outlined,
                color: AppAppearance.primary,
              ),
            ),
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('$profession\n$distanceLabel'),
            isThreeLine: true,
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => ClientServiceProfessionalsScreen(
                  initialProfessionals: [professional],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _expandedFoodProductSearchResults() {
    if (_loading && _stores.isEmpty && _foodProductResults.isEmpty) {
      return LayoutBuilder(
        builder: (context, constraints) => StoreListingCardSkeletonList(
          itemCount: 4,
          height: constraints.maxHeight,
        ),
      );
    }
    if (_error != null && _stores.isEmpty && _foodProductResults.isEmpty) {
      return _emptyState(isError: true);
    }
    if (_stores.isEmpty && _foodProductResults.isEmpty) {
      if (_foodProductSearchNeedsLocation) {
        return _foodProductLocationPrompt();
      }
      if (_foodProductSearchError != null) {
        return _foodProductSearchFailure();
      }
      return _emptyState(isError: false);
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth != 0) return false;
        if (notification is ScrollStartNotification ||
            notification is ScrollUpdateNotification) {
          _updateExpandedListScrolled(true);
        } else if (notification is ScrollEndNotification) {
          _updateExpandedListScrolled(notification.metrics.pixels > 8);
        }
        return false;
      },
      child: RefreshIndicator(
        onRefresh: _loadStores,
        child: CustomScrollView(
          key: const ValueKey('client-explore-food-search-results'),
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (_suggestedSearchQuery != null)
              SliverToBoxAdapter(child: _searchSuggestionPrompt()),
            if (_foodProductResults.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppAppearance.pageGutter(context),
                    AppAppearance.spacing4,
                    AppAppearance.pageGutter(context),
                    AppAppearance.spacing10,
                  ),
                  child: const Text(
                    'Pratos e bebidas',
                    style: TextStyle(
                      color: _DiscoveryColors.ink,
                      fontSize: AppAppearance.fontSizeHeadingSmall,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppAppearance.pageGutter(context),
                ),
                sliver: SliverLayoutBuilder(
                  builder: (context, constraints) {
                    const spacing = AppAppearance.layoutSize10;
                    final cardWidth =
                        (constraints.crossAxisExtent - spacing) / 2;
                    return SliverGrid(
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final result = _foodProductResults[index];
                        return StoreProductSearchCard(
                          key: ValueKey(
                            'explore-food-product-${result.product.id}',
                          ),
                          product: result.product,
                          store: result.store,
                          distanceKm: result.distanceKm,
                          actionLabel: 'Ver produto',
                          imageCategory: 'Comida',
                          onTap: () => _openFoodProduct(result),
                        );
                      }, childCount: _foodProductResults.length),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: spacing,
                        mainAxisSpacing: AppAppearance.layoutSize10,
                        mainAxisExtent: (cardWidth / 1.4 + 210)
                            .clamp(320, 600)
                            .toDouble(),
                      ),
                    );
                  },
                ),
              ),
            ],
            if (_stores.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppAppearance.pageGutter(context),
                    _foodProductResults.isEmpty
                        ? AppAppearance.spacing4
                        : AppAppearance.spacing20,
                    AppAppearance.pageGutter(context),
                    AppAppearance.spacing10,
                  ),
                  child: const Text(
                    'Restaurantes',
                    style: TextStyle(
                      color: _DiscoveryColors.ink,
                      fontSize: AppAppearance.fontSizeHeadingSmall,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing0,
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing12,
                ),
                sliver: SliverList.separated(
                  itemCount: _storeWindow.countFor(_stores.length),
                  itemBuilder: (context, index) {
                    final store = _stores[index];
                    return StoreDiscoveryCard(
                      key: _storeCardKey(store, index),
                      store: store,
                      homeList: true,
                      vertical: true,
                      onRequestRide: widget.onRequestRide,
                      storeService: _storeService,
                      originLat: widget.lat,
                      originLng: widget.lng,
                    );
                  },
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppAppearance.layoutSize10),
                ),
              ),
            ],
            if (_foodProductSearchNeedsLocation)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(AppAppearance.spacing16),
                  child: Text(
                    'Ative a localização para buscar pratos e bebidas próximos.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            if (_loadingMoreFoodProducts)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(AppAppearance.spacing16),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
            if (_foodProductSearchError != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(AppAppearance.spacing12),
                  child: Column(
                    children: [
                      Text(
                        _foodProductSearchError!,
                        textAlign: TextAlign.center,
                      ),
                      TextButton.icon(
                        onPressed: () => _hasMoreFoodProducts
                            ? unawaited(_loadMoreFoodProducts())
                            : unawaited(_loadStores()),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Tentar novamente'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _foodProductLocationPrompt() => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppAppearance.spacing24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.location_on_outlined,
            size: AppAppearance.layoutSize36,
            color: _DiscoveryColors.muted,
          ),
          const SizedBox(height: AppAppearance.layoutSize8),
          const Text(
            'Ative a localização para buscar pratos e bebidas próximos.',
            textAlign: TextAlign.center,
            style: TextStyle(color: _DiscoveryColors.muted),
          ),
        ],
      ),
    ),
  );

  Widget _foodProductSearchFailure() => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppAppearance.spacing24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: AppAppearance.layoutSize36,
            color: _DiscoveryColors.muted,
          ),
          const SizedBox(height: AppAppearance.layoutSize8),
          Text(
            _foodProductSearchError!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _DiscoveryColors.muted),
          ),
          TextButton.icon(
            onPressed: () => unawaited(_loadStores()),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    ),
  );

  void _openFoodProduct(StoreProductSearchResult result) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ClientFoodSocialFeedScreen(
          restaurantPlaceId: result.store.placeId ?? result.store.id,
          restaurantName: result.store.name,
          restaurantStore: result.store,
          initialProductId: result.product.id,
          locationProvider: context.read<LocationProvider>(),
          storeService: _storeService,
        ),
      ),
    );
  }

  String? _searchSuggestionFor(
    String query,
    List<StoreData> stores,
    List<StoreProductSearchResult> products,
    String? serverSuggestion,
  ) {
    final normalizedQuery = _normalizeSuggestionText(query);
    final normalizedServerSuggestion = serverSuggestion == null
        ? ''
        : _normalizeSuggestionText(serverSuggestion);
    if (serverSuggestion != null &&
        normalizedServerSuggestion.isNotEmpty &&
        normalizedServerSuggestion != normalizedQuery) {
      return serverSuggestion.trim();
    }

    final candidates = [
      ...stores.map((store) => store.name),
      ...products.expand((result) => [result.product.name, result.store.name]),
    ];
    final hasDirectMatch = candidates.any(
      (candidate) =>
          _normalizeSuggestionText(candidate).contains(normalizedQuery),
    );
    if (normalizedQuery.isEmpty || hasDirectMatch) return null;

    String? bestCandidate;
    var bestScore = 0.72;
    for (final candidate in candidates.toSet()) {
      final normalizedCandidate = _normalizeSuggestionText(candidate);
      if (normalizedCandidate.isEmpty ||
          normalizedCandidate == normalizedQuery) {
        continue;
      }
      final score = _suggestionMatchScore(normalizedQuery, normalizedCandidate);
      if (score > bestScore) {
        bestCandidate = candidate;
        bestScore = score;
      }
    }
    return bestCandidate;
  }

  String _normalizeSuggestionText(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[áàâãä]'), 'a')
      .replaceAll(RegExp(r'[éèêë]'), 'e')
      .replaceAll(RegExp(r'[íìîï]'), 'i')
      .replaceAll(RegExp(r'[óòôõö]'), 'o')
      .replaceAll(RegExp(r'[úùûü]'), 'u')
      .replaceAll('ç', 'c')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();

  double _suggestionMatchScore(String query, String candidate) {
    final queryTokens = query.split(' ').where((token) => token.isNotEmpty);
    final candidateTokens = candidate
        .split(' ')
        .where((token) => token.isNotEmpty)
        .toList(growable: false);
    var totalScore = 0.0;
    var tokenCount = 0;
    for (final token in queryTokens) {
      var tokenScore = 0.0;
      for (final candidateToken in candidateTokens) {
        if (token == candidateToken) {
          tokenScore = 1;
          break;
        }
        if (token.length < 4) continue;
        if (candidateToken.startsWith(token)) {
          tokenScore = 0.9;
          continue;
        }
        final distance = _suggestionEditDistance(token, candidateToken);
        final maxDistance = token.length >= 7 ? 2 : 1;
        if (distance <= maxDistance) {
          final score =
              1 -
              distance /
                  (token.length > candidateToken.length
                      ? token.length
                      : candidateToken.length);
          if (score > tokenScore) tokenScore = score;
        }
      }
      if (tokenScore < 0.72) return 0;
      totalScore += tokenScore;
      tokenCount++;
    }
    return tokenCount == 0 ? 0 : totalScore / tokenCount;
  }

  int _suggestionEditDistance(String left, String right) {
    var previous = List<int>.generate(right.length + 1, (index) => index);
    for (var leftIndex = 1; leftIndex <= left.length; leftIndex++) {
      final current = List<int>.filled(right.length + 1, 0)..[0] = leftIndex;
      for (var rightIndex = 1; rightIndex <= right.length; rightIndex++) {
        final substitutionCost = left[leftIndex - 1] == right[rightIndex - 1]
            ? 0
            : 1;
        current[rightIndex] = [
          current[rightIndex - 1] + 1,
          previous[rightIndex] + 1,
          previous[rightIndex - 1] + substitutionCost,
        ].reduce((left, right) => left < right ? left : right);
      }
      previous = current;
    }
    return previous[right.length];
  }

  Widget _searchSuggestionPrompt() {
    final suggestion = _suggestedSearchQuery;
    if (suggestion == null || suggestion.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppAppearance.pageGutter(context),
        AppAppearance.spacing4,
        AppAppearance.pageGutter(context),
        AppAppearance.spacing8,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () {
            _searchController.value = TextEditingValue(
              text: suggestion,
              selection: TextSelection.collapsed(offset: suggestion.length),
            );
            unawaited(_submitStoreSearch(suggestion));
          },
          icon: const Icon(Icons.auto_awesome_rounded),
          label: Text('Você quis dizer “$suggestion”?'),
        ),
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
                : _isFoodProductSearch
                ? 'Nenhum restaurante, prato ou bebida encontrado.'
                : widget.onlyStoreType == 'food'
                ? 'Nenhum restaurante encontrado por perto.'
                : 'Nenhum estabelecimento encontrado nesta categoria.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: _DiscoveryColors.muted),
          ),
          if (!isError) _searchSuggestionPrompt(),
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

class _DeferredStoreOpenStatus extends StatefulWidget {
  const _DeferredStoreOpenStatus({
    required this.openingHours,
    required this.now,
    required this.enabled,
    required this.builder,
  });

  final List<String> openingHours;
  final DateTime? now;
  final bool enabled;
  final Widget Function(BuildContext context, bool? isOpen) builder;

  @override
  State<_DeferredStoreOpenStatus> createState() =>
      _DeferredStoreOpenStatusState();
}

class _DeferredStoreOpenStatusState extends State<_DeferredStoreOpenStatus> {
  bool? _isOpen;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _scheduleStatusCalculation();
  }

  @override
  void didUpdateWidget(covariant _DeferredStoreOpenStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.openingHours != widget.openingHours ||
        oldWidget.now != widget.now ||
        oldWidget.enabled != widget.enabled) {
      _isOpen = null;
      _scheduleStatusCalculation();
    }
  }

  void _scheduleStatusCalculation() {
    final generation = ++_generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          generation != _generation ||
          !widget.enabled ||
          widget.openingHours.isEmpty) {
        return;
      }
      final schedule = BusinessHoursSchedule.resolve(
        widget.openingHours,
        now: widget.now,
      );
      setState(() => _isOpen = schedule.isOpen);
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _isOpen);
}

class StoreDiscoveryCard extends StatelessWidget {
  const StoreDiscoveryCard({
    super.key,
    required this.store,
    this.vertical = false,
    this.homeList = true,
    this.onRequestRide,
    this.onDetails,
    this.showStatus = true,
    this.storeService,
    this.now,
    this.originLat,
    this.originLng,
  });

  final StoreData store;
  final bool vertical;
  final bool homeList;
  final ValueChanged<StoreData>? onRequestRide;
  final VoidCallback? onDetails;
  final bool showStatus;
  final StoreService? storeService;
  final DateTime? now;
  final double? originLat;
  final double? originLng;

  @override
  Widget build(BuildContext context) {
    final image = store.heroImage ?? store.coverImage;
    final imageAsset = storeCardImageAsset(store);
    final rawCategory = store.categoryName?.trim().isNotEmpty == true
        ? store.categoryName!.trim()
        : store.type;
    final translatedCategory = translatePlaceCategory(rawCategory);
    final categoryImage =
        StoreCategoryImages.forCategory(rawCategory) ??
        StoreCategoryImages.forCategory(translatedCategory);
    final profileRoute = _storeDestinationRoute(store);
    if (homeList || !vertical) {
      return _DeferredStoreOpenStatus(
        openingHours: store.openingHours,
        now: now,
        enabled: showStatus,
        builder: (context, isOpen) => homeList
            ? _homeListCard(
                context,
                image,
                imageAsset,
                categoryImage,
                translatedCategory,
                isOpen,
              )
            : _homeCard(context, image, imageAsset, categoryImage, isOpen),
      );
    }

    return StoreDirectoryCard(
      key: ValueKey('store-directory-card-${store.id}'),
      store: store,
      storeService: storeService,
      originLat: originLat,
      originLng: originLng,
      onDetails: profileRoute == null
          ? null
          : () => context.push(profileRoute, extra: store),
      onRequestCar: onRequestRide == null
          ? () => navigateToStoreDestination(
              context,
              store,
              rideCategory: 'carro',
            )
          : () => onRequestRide!(store),
      onRequestMoto: () =>
          navigateToStoreDestination(context, store, rideCategory: 'moto'),
    );
  }

  Widget _homeListCard(
    BuildContext context,
    String? image,
    String? imageAsset,
    StoreCategoryImage? categoryImage,
    String translatedCategory,
    bool? isOpen,
  ) {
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
    final isActive = showStatus && store.status.toLowerCase() == 'active';
    final statusLabel = isOpen == true ? 'Aberta' : 'Fechada';
    final profileRoute = _storeDestinationRoute(store);
    final openDetails =
        onDetails ??
        (profileRoute == null
            ? null
            : () => context.push(profileRoute, extra: store));

    return Semantics(
      button: openDetails != null,
      enabled: openDetails != null,
      label: 'Abrir ${store.name}',
      child: Material(
        color: AppAppearance.paletteWhite,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLargeSmall),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppAppearance.radiusLargeSmall),
          onTap: openDetails,
          child: Container(
            key: ValueKey('store-discovery-card-${store.id}'),
            padding: const EdgeInsets.all(AppAppearance.spacing8),
            decoration: BoxDecoration(
              color: AppAppearance.paletteWhite,
              borderRadius: BorderRadius.circular(
                AppAppearance.radiusLargeSmall,
              ),
              border: Border.all(color: AppAppearance.colorFFEAE6EF),
              boxShadow: const [AppAppearance.componentShadow01],
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 96,
                  height: 96,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(
                          AppAppearance.layoutSize48,
                        ),
                        child: _StoreImage(
                          url: image,
                          asset: imageAsset,
                          categoryImage: categoryImage,
                          width: 96,
                          height: 96,
                        ),
                      ),
                      if (showStatus && isOpen != null)
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              color: isOpen == true
                                  ? AppAppearance.colorFF1DB56A
                                  : AppAppearance.storeClosedIndicatorColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppAppearance.paletteWhite,
                                width: AppAppearance.layoutSize2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppAppearance.spacing10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              store.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _DiscoveryColors.ink,
                                fontSize: AppAppearance.fontSizeSmall,
                                fontWeight: AppAppearance.fontWeightExtraBold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (translatedCategory.isNotEmpty) ...[
                        const SizedBox(height: AppAppearance.layoutSize2),
                        Text(
                          translatedCategory,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _DiscoveryColors.muted,
                            fontSize: AppAppearance.fontSizeCaptionSmall,
                          ),
                        ),
                      ],
                      if (rating != null && reviews > 0) ...[
                        const SizedBox(height: AppAppearance.layoutSize3),
                        Row(
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              size: AppAppearance.layoutSize14,
                              color: AppAppearance.rideRatingStar,
                            ),
                            const SizedBox(width: AppAppearance.layoutSize2),
                            Expanded(
                              child: Text(
                                '${rating.toStringAsFixed(1).replaceAll('.', ',')} '
                                '(${_reviewCountLabel(reviews)})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: _DiscoveryColors.ink,
                                  fontSize: AppAppearance.fontSizeCaptionSmall,
                                  fontWeight: AppAppearance.fontWeightSemiBold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (distance != null || address.isNotEmpty) ...[
                        const SizedBox(height: AppAppearance.layoutSize2),
                        Text(
                          [
                            ?distance,
                            if (address.isNotEmpty) address,
                          ].join(' • '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _DiscoveryColors.muted,
                            fontSize: AppAppearance.fontSizeCaptionSmall,
                          ),
                        ),
                      ],
                      if (isActive && store.openingHours.isNotEmpty) ...[
                        const SizedBox(height: AppAppearance.layoutSize2),
                        SizedBox(
                          height: 14,
                          child: isOpen == null
                              ? const SizedBox.shrink()
                              : Text(
                                  statusLabel,
                                  style: TextStyle(
                                    color: isOpen
                                        ? AppAppearance.colorFF11663B
                                        : AppAppearance.colorFFC62828,
                                    fontSize: AppAppearance.fontSizeMicro,
                                    fontWeight: AppAppearance.fontWeightBold,
                                  ),
                                ),
                        ),
                      ],
                      const SizedBox(height: AppAppearance.layoutSize6),
                      Row(
                        children: [
                          Expanded(
                            child: TextButton.icon(
                              onPressed: openDetails,
                              icon: const Icon(
                                Icons.info_outline_rounded,
                                size: AppAppearance.layoutSize22,
                              ),
                              label: const Text(
                                'Ver detalhes',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              style: AppAppearance.textButtonStyle(
                                minimumSize: const Size(
                                  0,
                                  AppAppearance.layoutSize48,
                                ),
                                padding: EdgeInsets.zero,
                                foregroundColor: _DiscoveryColors.primary,
                                textStyle: const TextStyle(
                                  fontSize: AppAppearance.fontSizeBody,
                                  fontWeight: AppAppearance.fontWeightBold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: AppAppearance.layoutSize5),
                          Expanded(
                            child: TextButton.icon(
                              onPressed: onRequestRide == null
                                  ? null
                                  : () => onRequestRide!(store),
                              icon: const Icon(
                                Icons.directions_car_filled_rounded,
                                size: AppAppearance.layoutSize22,
                              ),
                              label: const Text(
                                'Ir até lá',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              style: AppAppearance.textButtonStyle(
                                minimumSize: const Size(
                                  0,
                                  AppAppearance.layoutSize48,
                                ),
                                padding: EdgeInsets.zero,
                                foregroundColor: AppAppearance.paletteBlack,
                                disabledForegroundColor: _DiscoveryColors.muted,
                                textStyle: const TextStyle(
                                  fontSize: AppAppearance.fontSizeBody,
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
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _homeCard(
    BuildContext context,
    String? image,
    String? imageAsset,
    StoreCategoryImage? categoryImage,
    bool? isOpen,
  ) {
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
    final isActive = showStatus && store.status.toLowerCase() == 'active';
    final statusLabel = isOpen == true ? 'Aberta' : 'Fechada';
    final profileRoute = _storeDestinationRoute(store);

    return Semantics(
      button: profileRoute != null,
      enabled: profileRoute != null,
      label: 'Abrir ${store.name}',
      child: Material(
        color: AppAppearance.paletteWhite,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLargeSmall),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppAppearance.radiusLargeSmall),
          onTap: profileRoute == null
              ? null
              : () => context.push(profileRoute, extra: store),
          child: Container(
            key: ValueKey('store-discovery-card-${store.id}'),
            decoration: BoxDecoration(
              color: AppAppearance.paletteWhite,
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
                        categoryImage: categoryImage,
                        width: double.infinity,
                        height: AppAppearance.layoutSize82,
                      ),
                      if (isActive && isOpen != null)
                        Positioned(
                          top: 7,
                          left: 7,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppAppearance.spacing7,
                              vertical: AppAppearance.spacing4,
                            ),
                            decoration: BoxDecoration(
                              color: isOpen == true
                                  ? AppAppearance.colorFFE4F8E9
                                  : AppAppearance.colorFFFFEBEE,
                              borderRadius: BorderRadius.circular(
                                AppAppearance.radiusXLarge,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: AppAppearance.layoutSize7,
                                  color: isOpen == true
                                      ? AppAppearance.colorFF1DB56A
                                      : AppAppearance.colorFFC62828,
                                ),
                                SizedBox(width: AppAppearance.layoutSize4),
                                Text(
                                  statusLabel,
                                  style: TextStyle(
                                    color: isOpen == true
                                        ? AppAppearance.colorFF11663B
                                        : AppAppearance.colorFFC62828,
                                    fontSize: AppAppearance.fontSizeMicro,
                                    fontWeight: AppAppearance.fontWeightBold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (showStatus && isOpen != null)
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              color: isOpen == true
                                  ? AppAppearance.colorFF1DB56A
                                  : AppAppearance.storeClosedIndicatorColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppAppearance.paletteWhite,
                                width: AppAppearance.layoutSize2,
                              ),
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
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                store.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: _DiscoveryColors.ink,
                                  fontSize: AppAppearance.fontSizeSmall,
                                  fontWeight: AppAppearance.fontWeightExtraBold,
                                ),
                              ),
                            ),
                          ],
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
                                onPressed: profileRoute == null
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
                                  disabledForegroundColor:
                                      AppAppearance.paletteBlack,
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

  String? _storeDestinationRoute(StoreData store) {
    if (isFoodMenuStore(store)) {
      return store.id.isEmpty
          ? null
          : '/client/food-feed/${Uri.encodeComponent(store.id)}';
    }
    return store.slug.isEmpty
        ? null
        : '/loja/${Uri.encodeComponent(store.slug)}';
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

class _StoreImage extends StatefulWidget {
  const _StoreImage({
    required this.url,
    this.asset,
    this.categoryImage,
    required this.width,
    required this.height,
  });

  final String? url;
  final String? asset;
  final StoreCategoryImage? categoryImage;
  final double width;
  final double height;

  @override
  State<_StoreImage> createState() => _StoreImageState();
}

class _StoreImageState extends State<_StoreImage> {
  bool _shouldLoadImage = false;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _scheduleImageLoad();
  }

  @override
  void didUpdateWidget(covariant _StoreImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.asset != widget.asset ||
        oldWidget.categoryImage?.assetPath != widget.categoryImage?.assetPath) {
      _shouldLoadImage = false;
      _scheduleImageLoad();
    }
  }

  void _scheduleImageLoad() {
    final generation = ++_loadGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _shouldLoadImage = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_shouldLoadImage) {
      return const ColoredBox(color: AppAppearance.colorFFEDEDED);
    }

    final url = widget.url;
    final width = widget.width;
    final height = widget.height;
    final cacheWidth = width.isFinite
        ? (width * MediaQuery.devicePixelRatioOf(context) * 1.25)
              .ceil()
              .clamp(1, 520)
              .toInt()
        : 520;
    if (widget.asset case final asset?) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
        child: ColoredBox(
          color: AppAppearance.colorFFEDEDED,
          child: RemoteAssetImage(
            assetPath: asset,
            key: ValueKey(asset),
            width: width,
            height: height,
            fit: asset == 'assets/icon/icone2/smille.webp'
                ? BoxFit.contain
                : BoxFit.cover,
            fallbackToLocal: false,
            cacheWidth: cacheWidth,
            errorBuilder: (_, _, _) => _categoryPhotoOrPlaceholder(cacheWidth),
          ),
        ),
      );
    }
    final value = url?.trim();
    if (value == null || value.isEmpty) {
      return _categoryPhotoOrPlaceholder(cacheWidth);
    }
    final parsed = Uri.tryParse(value);
    final imageUrl = parsed?.hasScheme == true
        ? value
        : Uri.parse(ApiConfig.baseUrl).resolve(value).toString();
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
      child: ProgressiveNetworkImage(
        imageUrl: imageUrl,
        placeholder: ColoredBox(color: AppAppearance.colorFFEDEDED),
        errorPlaceholder: _categoryPhotoOrPlaceholder(cacheWidth),
        width: width,
        height: height,
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
      ),
    );
  }

  Widget _categoryPhotoOrPlaceholder(int cacheWidth) {
    final image = widget.categoryImage ?? StoreCategoryImages.defaultStore;
    return StoreCategoryPhoto(
      image: image,
      width: widget.width,
      height: widget.height,
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      errorBuilder: (_, _, _) => _placeholder(),
    );
  }

  Widget _placeholder() => Container(
    width: widget.width,
    height: widget.height,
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
  static const primary = AppAppearance.primary;
  static const rideButton = AppAppearance.neutralSurface;
  static const soft = AppAppearance.neutralSurface;
  static const canvas = AppAppearance.background;
  static const ink = AppAppearance.colorFF201A25;
  static const muted = AppAppearance.colorFF6D6574;
  static const border = AppAppearance.neutralGray;
}
