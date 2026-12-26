import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../../models/store.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/dish_illustration_service.dart';
import '../../services/maps_service.dart' show TokenProvider;
import '../../services/store_cart.dart';
import '../../services/store_service.dart';
import '../../theme/app_appearance.dart';
import '../../utils/app_logger.dart';
import '../../utils/infinite_pagination.dart';
import '../../utils/store_navigation.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/backend_storefront_page.dart';
import '../../widgets/place_group_config.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/app_ui/app_status_view.dart';
import 'client_explore_screen.dart';
import '../../widgets/store_product_search_card.dart';
import '../../blocs/pharmacy/pharmacy_bloc.dart';
import '../../blocs/pharmacy/pharmacy_event.dart';
import '../../blocs/pharmacy/pharmacy_state.dart';
import '../../widgets/storefront_pages.dart' show StoreCartBar, StoreCartPage;

class PharmacyScreen extends StatefulWidget {
  const PharmacyScreen({
    super.key,
    this.storeService,
    this.locationProvider,
    this.illustrationService,
  });

  final StoreService? storeService;
  final LocationProvider? locationProvider;
  final DishIllustrationService? illustrationService;

  @override
  State<PharmacyScreen> createState() => _PharmacyScreenState();
}

class _PharmacyScreenState extends State<PharmacyScreen> {
  static const _defaultLatitude = -5.5266;
  static const _defaultLongitude = -47.4777;
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  final InfiniteListWindow _nearbyPharmacyWindow = InfiniteListWindow();
  late final StoreService _storeService;
  late final LocationProvider _locationProvider;
  late final TokenProvider _tokenProvider;
  late final bool _ownsStoreService;
  late final PharmacyBloc _pharmacyBloc;

  final List<PharmacyProductSearchResult> _products = [];
  List<StoreData> _nearbyPharmacies = const [];
  Timer? _searchDebounce;
  String? _error;
  String? _nearbyError;
  String? _cartStoreError;
  String? _cartStoreSlug;
  String? _cartStoreType;
  String? _cartBrandColor;
  bool? _cartDeliveryEnabled;
  bool? _cartPickupEnabled;
  bool _loading = false;
  bool _loadingNearby = true;
  bool _loadingMore = false;
  String? _addingProductId;
  ({double latitude, double longitude})? _lastSearchCenter;
  ({double latitude, double longitude})? _lastNearbySearchCenter;
  double _latitude = _defaultLatitude;
  double _longitude = _defaultLongitude;

  @override
  void initState() {
    super.initState();
    final auth = Provider.of<AuthProvider?>(context, listen: false);
    _tokenProvider = () => auth?.token;
    _ownsStoreService = widget.storeService == null;
    _storeService =
        widget.storeService ?? StoreService(tokenProvider: _tokenProvider);
    _pharmacyBloc = PharmacyBloc(storeService: _storeService);
    _locationProvider =
        widget.locationProvider ?? context.read<LocationProvider>();
    _locationProvider.addListener(_onLocationChanged);
    _scrollController.addListener(_loadMoreWhenNearEnd);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_locate());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cart = Provider.of<StoreCart?>(context);
    final slug = cart == null || cart.isEmpty ? null : cart.storeSlug;
    if (slug == _cartStoreSlug) return;
    _cartStoreSlug = slug;
    _cartStoreType = null;
    _cartBrandColor = null;
    _cartStoreError = null;
    _cartDeliveryEnabled = slug == null ? false : null;
    _cartPickupEnabled = slug == null ? false : null;
    if (slug != null) unawaited(_loadCartStore(slug));
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollController
      ..removeListener(_loadMoreWhenNearEnd)
      ..dispose();
    _searchController.dispose();
    _locationProvider.removeListener(_onLocationChanged);
    unawaited(_locationProvider.stopMonitoring());
    _pharmacyBloc.close();
    if (_ownsStoreService) _storeService.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    try {
      await _locationProvider.startMonitoring();
      if (!mounted) return;
      _onLocationChanged();
      if (_searchController.text.trim().runes.length >= 2 &&
          _locationMovedSinceSearch) {
        await _loadProducts();
      } else if (_searchController.text.trim().isEmpty &&
          _locationMovedSinceNearbySearch) {
        await _loadNearbyPharmacies();
      }
    } catch (error, stack) {
      if (!mounted) return;
      _onLocationChanged();
      if (_searchController.text.trim().isEmpty &&
          _locationMovedSinceNearbySearch) {
        unawaited(_loadNearbyPharmacies());
      }
      AppLogger.warn(
        'PharmacyScreen',
        'Localização indisponível; usando o centro de Imperatriz.',
        error: error,
        stack: stack,
      );
    }
  }

  void _onLocationChanged() {
    final position = _locationProvider.position;
    if (!mounted || position == null) return;
    setState(() {
      _latitude = position.latitude;
      _longitude = position.longitude;
    });
    if (_locationMovedSinceSearch &&
        _searchController.text.trim().runes.length >= 2) {
      unawaited(_loadProducts());
    } else if (_locationMovedSinceNearbySearch &&
        _searchController.text.trim().isEmpty) {
      unawaited(_loadNearbyPharmacies());
    }
  }

  bool get _locationMovedSinceSearch {
    final center = _lastSearchCenter;
    return center == null ||
        Geolocator.distanceBetween(
              center.latitude,
              center.longitude,
              _latitude,
              _longitude,
            ) >=
            500;
  }

  bool get _locationMovedSinceNearbySearch {
    final center = _lastNearbySearchCenter;
    return center == null ||
        Geolocator.distanceBetween(
              center.latitude,
              center.longitude,
              _latitude,
              _longitude,
            ) >=
            500;
  }

  Future<void> _loadCartStore(String slug) async {
    try {
      final store = await _storeService.getStore(slug);
      if (!mounted || _cartStoreSlug != slug) return;
      setState(() {
        _cartStoreType = store.type;
        _cartBrandColor = store.brandColor;
        _cartDeliveryEnabled = store.deliveryEnabled;
        _cartPickupEnabled = store.pickupEnabled;
        _cartStoreError = null;
      });
    } catch (error, stack) {
      if (!mounted || _cartStoreSlug != slug) return;
      AppLogger.error(
        'PharmacyScreen',
        'Não foi possível carregar as informações da loja da cesta.',
        error: error,
        stack: stack,
      );
      setState(() {
        _cartStoreType = null;
        _cartBrandColor = null;
        _cartStoreError = error.toString();
      });
    }
  }

  void _onSearchChanged() {
    _searchDebounce?.cancel();
    final query = _searchController.text.trim();
    if (query.runes.length < 2) {
      setState(() {
        _products.clear();
        _error = null;
        _loading = false;
        _loadingMore = false;
      });
      if (query.isEmpty) {
        unawaited(_loadNearbyPharmacies());
      } else {
        setState(() {
          _nearbyPharmacies = const [];
          _nearbyError = null;
          _loadingNearby = false;
        });
      }
      return;
    }
    setState(() {
      _products.clear();
      _loading = true;
      _loadingMore = false;
      _error = null;
      _nearbyPharmacies = const [];
      _nearbyError = null;
      _loadingNearby = false;
    });
    _searchDebounce = Timer(
      const Duration(milliseconds: 350),
      () => unawaited(_loadProducts()),
    );
  }

  Future<void> _loadNearbyPharmacies() async {
    if (_searchController.text.trim().isNotEmpty) return;
    _lastNearbySearchCenter = (latitude: _latitude, longitude: _longitude);
    setState(() {
      _nearbyPharmacies = const [];
      _loadingNearby = true;
      _nearbyError = null;
    });
    _pharmacyBloc.add(
      LoadNearbyPharmacies(latitude: _latitude, longitude: _longitude),
    );
  }

  Future<void> _loadProducts({bool append = false}) async {
    final query = _searchController.text.trim();
    if (query.runes.length < 2) {
      return;
    }
    if (!append) {
      _lastSearchCenter = (latitude: _latitude, longitude: _longitude);
    }
    if (append) {
      _pharmacyBloc.add(const LoadMorePharmacyProducts());
    } else {
      _pharmacyBloc.add(
        SearchPharmacyProducts(
          query: query,
          latitude: _latitude,
          longitude: _longitude,
        ),
      );
    }
  }

  void _onPharmacyStateChanged(PharmacyState state) {
    if (!mounted) return;
    if (state is NearbyPharmaciesLoading) {
      setState(() {
        _loadingNearby = true;
        _nearbyError = null;
        _nearbyPharmacies = const [];
      });
    } else if (state is NearbyPharmaciesLoaded) {
      setState(() {
        _nearbyPharmacies = state.pharmacies;
        _nearbyPharmacyWindow.reset();
        _loadingNearby = false;
      });
    } else if (state is NearbyPharmaciesFailure) {
      setState(() {
        _loadingNearby = false;
        _nearbyError = state.error;
      });
    } else if (state is PharmacyLoading) {
      setState(() {
        _loading = true;
        _loadingMore = false;
        _products.clear();
        _error = null;
      });
    } else if (state is PharmacyLoadingMore) {
      setState(() {
        _loadingMore = true;
        _error = null;
      });
    } else if (state is PharmacyLoaded) {
      setState(() {
        _products
          ..clear()
          ..addAll(state.products);
        _error = state.error;
        _loading = false;
        _loadingMore = false;
      });
    } else if (state is PharmacyEmpty) {
      setState(() {
        _products.clear();
        _loading = false;
        _loadingMore = false;
        _error = null;
      });
    } else if (state is PharmacyFailure) {
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = state.error;
      });
    }
  }

  void _loadMoreWhenNearEnd() {
    if (!_scrollController.hasClients ||
        _scrollController.position.extentAfter >= 300) {
      return;
    }
    if (_searchController.text.trim().isEmpty) {
      if (_nearbyPharmacyWindow.revealNext(_nearbyPharmacies.length)) {
        setState(() {});
      }
      return;
    }
    if (!_pharmacyBloc.state.hasMore ||
        _loading ||
        _loadingMore ||
        _error != null) {
      return;
    }
    if (_scrollController.position.extentAfter < 300) {
      unawaited(_loadProducts(append: true));
    }
  }

  Future<void> _addProduct(PharmacyProductSearchResult result) async {
    final cart = context.read<StoreCart?>();
    if (cart == null) {
      _showMessage('A cesta de compras não está disponível.');
      return;
    }

    if (cart.storeKey != null && cart.storeKey != result.store.id) {
      final replace = await showAppFullscreenModal<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Trocar de farmácia?'),
          content: Text(
            'A cesta atual contém itens de ${cart.storeName}. '
            'Deseja esvaziá-la e continuar com ${result.store.name}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Manter cesta'),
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
      storeKey: result.store.id,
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
        category: product.category ?? 'Medicamentos',
        priceCents: product.priceCents,
        ratingAvg: product.ratingAvg,
        ratingCount: product.ratingCount,
      ),
      selectedOptions: const [],
      quantity: 1,
      note: '',
    );
    if (!mounted) return;
    setState(() {
      _addingProductId = null;
      _cartStoreSlug = result.store.slug;
      _cartStoreType = result.store.type;
      _cartBrandColor = result.store.brandColor;
      _cartDeliveryEnabled = result.store.deliveryEnabled;
      _cartPickupEnabled = result.store.pickupEnabled;
      _cartStoreError = null;
    });
    if (!added) {
      _showMessage('Não foi possível adicionar o medicamento à cesta.');
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Medicamento adicionado à cesta.'),
        action: SnackBarAction(label: 'Ver cesta', onPressed: _openCart),
      ),
    );
  }

  void _openCart() {
    final cart = context.read<StoreCart?>();
    final slug = cart?.storeSlug;
    if (cart == null || cart.isEmpty || slug == null) {
      _showMessage('A cesta está vazia ou indisponível.');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StoreCartPage(
          storeSlug: slug,
          deliveryEnabled: _cartDeliveryEnabled ?? false,
          pickupEnabled: _cartPickupEnabled,
          storeType: _cartStoreType,
          storeBrandColor: _cartBrandColor,
          tokenProvider: _tokenProvider,
          storeService: _storeService,
        ),
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => FreshBuyerStorefrontTheme.wrap(
    context,
    BlocListener<PharmacyBloc, PharmacyState>(
      bloc: _pharmacyBloc,
      listener: (_, state) => _onPharmacyStateChanged(state),
      child: Scaffold(
        appBar: AppBar(title: const Text('Pedir remédio')),
        body: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppAppearance.pageGutter(context),
                12,
                AppAppearance.pageGutter(context),
                8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: AppAppearance.layoutSize48,
                        height: AppAppearance.layoutSize48,
                        decoration: const BoxDecoration(
                          color: FreshBuyerStorefrontTheme.pharmacySurface,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.medication_outlined,
                          color: FreshBuyerStorefrontTheme.pharmacyAction,
                        ),
                      ),
                      const SizedBox(width: AppAppearance.layoutSize12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Medicamentos e farmácias',
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(
                                    fontWeight:
                                        AppAppearance.fontWeightExtraBold,
                                  ),
                            ),
                            const SizedBox(height: AppAppearance.layoutSize2),
                            Text(
                              'Busque um produto ou escolha uma loja próxima.',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: FreshBuyerStorefrontTheme.muted,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppAppearance.layoutSize16),
                  TextField(
                    controller: _searchController,
                    maxLength: 120,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => _onSearchChanged(),
                    onSubmitted: (_) => unawaited(_loadProducts()),
                    decoration: InputDecoration(
                      hintText: 'Buscar medicamento ou farmácia',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchController.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Limpar busca',
                              onPressed: () {
                                _searchController.clear();
                                _onSearchChanged();
                              },
                              icon: const Icon(Icons.close_rounded),
                            ),
                      counterText: '',
                      filled: true,
                      fillColor: FreshBuyerStorefrontTheme.pharmacySurface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                        borderSide: const BorderSide(
                          color: FreshBuyerStorefrontTheme.pharmacyBorder,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                        borderSide: const BorderSide(
                          color: FreshBuyerStorefrontTheme.pharmacyBorder,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                        borderSide: const BorderSide(
                          color: FreshBuyerStorefrontTheme.pharmacyAction,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: _buildResults()),
          ],
        ),
        bottomNavigationBar: _buildBottomNavigation(),
      ),
    ),
    storeType: 'pharmacy',
  );

  Widget _buildResults() {
    final query = _searchController.text.trim();
    if (query.isEmpty) return _buildNearbyPharmacies();
    if (query.runes.length < 2 && !_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Digite pelo menos 2 caracteres para buscar medicamentos ou farmácias.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (_loading && _products.isEmpty) {
      return const CustomScrollView(
        slivers: [SliverProductCardSkeletonGrid(itemCount: 4)],
      );
    }
    if (_error != null && _products.isEmpty) {
      return AppStatusView(
        icon: Icons.cloud_off_rounded,
        message: _error!,
        actionLabel: 'Tentar novamente',
        onAction: () => unawaited(_loadProducts()),
      );
    }
    if (_products.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Nenhum medicamento encontrado em farmácias próximas.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadProducts,
      child: CustomScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              AppAppearance.pageGutter(context),
              8,
              AppAppearance.pageGutter(context),
              20,
            ),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                const crossAxisSpacing = 16.0;
                final cardWidth =
                    (constraints.crossAxisExtent - crossAxisSpacing) / 2;
                return SliverGrid(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _productCard(_products[index]),
                    childCount: _products.length,
                  ),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: crossAxisSpacing,
                    mainAxisSpacing: 20,
                    mainAxisExtent: (cardWidth / 1.4 + 210)
                        .clamp(320, 600)
                        .toDouble(),
                  ),
                );
              },
            ),
          ),
          if (_loadingMore)
            const SliverProductCardSkeletonGrid(itemCount: 2)
          else if (_error != null && _pharmacyBloc.state.hasMore)
            SliverToBoxAdapter(
              child: Center(
                child: TextButton.icon(
                  onPressed: () => unawaited(_loadProducts(append: true)),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Tentar novamente'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildNearbyPharmacies() {
    if (_loadingNearby && _nearbyPharmacies.isEmpty) {
      return const Center(
        child: StoreListingCardSkeletonList(itemCount: 2, shrinkWrap: true),
      );
    }
    if (_nearbyError != null && _nearbyPharmacies.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_nearbyError!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => unawaited(_loadNearbyPharmacies()),
                child: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      );
    }
    if (_nearbyPharmacies.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Nenhuma farmácia encontrada em até 20 km da sua localização.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadNearbyPharmacies,
      child: ListView.separated(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppAppearance.pageGutter(context),
          8,
          AppAppearance.pageGutter(context),
          20,
        ),
        itemCount: _nearbyPharmacyWindow.countFor(_nearbyPharmacies.length) + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                'Farmácias próximas',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            );
          }
          return _nearbyPharmacyCard(_nearbyPharmacies[index - 1]);
        },
      ),
    );
  }

  Widget _nearbyPharmacyCard(StoreData store) {
    return StoreDiscoveryCard(
      key: ValueKey('store-discovery-card-${store.id}'),
      store: store,
      homeList: true,
      onDetails: store.slug.isEmpty
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BackendStorefrontPage(
                  slug: store.slug,
                  tokenProvider: _tokenProvider,
                  initialStore: store,
                  loadingWidget: const ClientScreenSkeleton(itemCount: 3),
                ),
              ),
            ),
      onRequestRide: (_) =>
          navigateToStoreDestination(context, store, rideCategory: 'carro'),
    );
  }

  Widget _productCard(PharmacyProductSearchResult result) {
    return StoreProductSearchCard(
      product: result.product,
      store: result.store,
      distanceKm: result.distanceKm,
      actionLabel: 'Adicionar',
      isLoading: _addingProductId == result.product.id,
      imageCategory: 'Farmácia',
      illustrationService: widget.illustrationService,
      onTap: () => _openProductDetails(result),
      onAction: () => _addProduct(result),
    );
  }

  void _openProductDetails(PharmacyProductSearchResult result) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BackendStorefrontPage(
          slug: result.store.slug,
          initialStore: result.store,
          initialProductId: result.product.id,
          tokenProvider: _tokenProvider,
          loadingWidget: const ClientScreenSkeleton(itemCount: 3),
        ),
      ),
    );
  }

  Widget _buildBottomNavigation() {
    final cart = context.watch<StoreCart?>();
    final hasCartItems = cart != null && !cart.isEmpty;
    Widget? cartFooter;
    if (hasCartItems && cart.storeSlug == null && cart.storeKey != null) {
      cartFooter = StoreCartBar(
        storeKey: cart.storeKey!,
        deliveryEnabled: false,
        tokenProvider: _tokenProvider,
        storeType: _cartStoreType,
        brandColor: _cartBrandColor,
      );
    } else if (hasCartItems &&
        cart.storeKey != null &&
        _cartDeliveryEnabled != null) {
      cartFooter = StoreCartBar(
        storeKey: cart.storeKey!,
        storeSlug: cart.storeSlug,
        deliveryEnabled: _cartDeliveryEnabled!,
        pickupEnabled: _cartPickupEnabled,
        tokenProvider: _tokenProvider,
        storeType: _cartStoreType,
        brandColor: _cartBrandColor,
      );
    } else if (hasCartItems && _cartStoreError != null) {
      cartFooter = TextButton(
        onPressed: () {
          final slug = cart.storeSlug;
          if (slug != null) unawaited(_loadCartStore(slug));
        },
        child: const Text(
          'Não foi possível carregar a cesta. Tentar novamente',
        ),
      );
    } else if (hasCartItems) {
      cartFooter = const Padding(
        padding: EdgeInsets.all(AppAppearance.spacing8),
        child: Skeleton(
          width: double.infinity,
          height: AppAppearance.layoutSize52,
          borderRadius: BorderRadius.all(
            Radius.circular(AppAppearance.radiusPill),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?cartFooter,
        ClientSectionNavigationBar(
          currentLocation: '/client/pharmacies',
          hideBagDestination: hasCartItems,
        ),
      ],
    );
  }
}
