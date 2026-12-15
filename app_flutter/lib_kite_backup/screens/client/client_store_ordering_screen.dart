import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/store.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/dish_illustration_service.dart';
import '../../services/store_service.dart';
import '../../theme/app_appearance.dart';
import '../../utils/app_logger.dart';
import '../../utils/food_store_policy.dart';
import '../../utils/infinite_pagination.dart';
import '../../utils/store_navigation.dart';
import '../../widgets/backend_storefront_page.dart';
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/fresh_buyer_storefront_widgets.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/store_discovery_list_card.dart';
import '../../widgets/store_product_search_card.dart';
import 'client_food_social_feed_screen.dart';

class ClientStoreOrderingCopy {
  const ClientStoreOrderingCopy({
    required this.title,
    required this.intro,
    required this.searchHint,
    required this.storePluralTitle,
    required this.storeDescription,
    required this.emptyStoreMessage,
    required this.searchEmptyMessage,
    required this.icon,
  });

  final String title;
  final String intro;
  final String searchHint;
  final String storePluralTitle;
  final String storeDescription;
  final String emptyStoreMessage;
  final String searchEmptyMessage;
  final IconData icon;

  static const food = ClientStoreOrderingCopy(
    title: 'Pedir comida',
    intro: '',
    searchHint: 'Buscar restaurante ou prato',
    storePluralTitle: 'Restaurantes',
    storeDescription:
        'Volte mais tarde para conferir os restaurantes da sua região.',
    emptyStoreMessage: 'Nenhum restaurante disponível por aqui',
    searchEmptyMessage: 'Tente buscar outro restaurante ou prato.',
    icon: Icons.storefront_outlined,
  );

  static const pharmacy = ClientStoreOrderingCopy(
    title: 'Pedir na farmácia',
    intro:
        'Escolha uma farmácia, encontre medicamentos e outros produtos no catálogo e finalize seu pedido.',
    searchHint: 'Buscar farmácia',
    storePluralTitle: 'Farmácias',
    storeDescription:
        'Volte mais tarde para conferir as farmácias da sua região.',
    emptyStoreMessage: 'Nenhuma farmácia disponível por aqui',
    searchEmptyMessage: 'Tente buscar por outro nome ou categoria.',
    icon: Icons.medication_outlined,
  );
}

class ClientStoreOrderingScreen extends StatefulWidget {
  const ClientStoreOrderingScreen({
    super.key,
    required this.storeType,
    required this.copy,
    this.locationProvider,
    this.illustrationService,
    this.storeService,
  });

  final String storeType;
  final ClientStoreOrderingCopy copy;
  final LocationProvider? locationProvider;
  final DishIllustrationService? illustrationService;
  final StoreService? storeService;

  @override
  State<ClientStoreOrderingScreen> createState() =>
      _ClientStoreOrderingScreenState();
}

class _ClientStoreOrderingScreenState extends State<ClientStoreOrderingScreen> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  final InfiniteListWindow _storeWindow = InfiniteListWindow();
  late final LocationProvider _location;
  late final bool _ownsLocation;
  late final StoreService _stores;
  late final bool _ownsStoreService;

  List<StoreData> _storesList = const [];
  List<StoreProductSearchResult> _dishResults = const [];
  String? _selectedCategory;
  String? _error;
  Timer? _searchDebounce;
  Future<void>? _locationInitialization;
  bool _loading = true;
  bool _loadingMoreDishes = false;
  bool _hasMoreDishes = false;
  bool _usingFallbackLocation = true;
  int _nextDishOffset = 0;
  int _request = 0;
  double _lat = -5.5266;
  double _lng = -47.4777;

  @override
  void initState() {
    super.initState();
    final sharedLocation = context.read<LocationProvider?>();
    _location = widget.locationProvider ?? sharedLocation ?? LocationProvider();
    _ownsLocation = widget.locationProvider == null && sharedLocation == null;
    _ownsStoreService = widget.storeService == null;
    _stores =
        widget.storeService ??
        StoreService(tokenProvider: () => context.read<AuthProvider>().token);
    _scrollController.addListener(_loadMoreDishesWhenNearEnd);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _locationInitialization = _locate();
      unawaited(_load());
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollController
      ..removeListener(_loadMoreDishesWhenNearEnd)
      ..dispose();
    _searchController.dispose();
    if (_ownsLocation) _location.dispose();
    if (_ownsStoreService) _stores.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    try {
      final position = (await _location.getCurrentLocation()).position;
      if (!mounted) return;
      _lat = position.latitude;
      _lng = position.longitude;
      setState(() => _usingFallbackLocation = false);
    } catch (error, stack) {
      _usingFallbackLocation = true;
      AppLogger.warn(
        'ClientFoodOrdering',
        'Localização indisponível; usando a região padrão: $error',
        error: error,
        stack: stack,
      );
    }
  }

  bool get _supportsDishSearch => widget.storeType == 'food';

  String get _searchHint => _supportsDishSearch
      ? 'Buscar restaurante ou prato'
      : widget.copy.searchHint;

  Future<void> _load({bool append = false}) async {
    if (!mounted) return;
    if (!append) _storeWindow.reset();
    final query = _searchController.text.trim();
    if (append &&
        (!_supportsDishSearch ||
            query.runes.length < 2 ||
            !_hasMoreDishes ||
            _loadingMoreDishes ||
            _loading)) {
      return;
    }
    final request = ++_request;
    await _locationInitialization;
    if (!mounted || request != _request) return;
    setState(() {
      if (!append) _loading = true;
      _loadingMoreDishes = append;
      _error = null;
    });
    try {
      if (_supportsDishSearch && query.runes.length >= 2) {
        if (append) {
          final page = await _stores.searchFoodProducts(
            query: query,
            lat: _lat,
            lng: _lng,
            limit: InfinitePagination.nextPageSize,
            offset: _nextDishOffset,
          );
          if (!mounted || request != _request) return;
          setState(() {
            _dishResults = [..._dishResults, ...page.products];
            _hasMoreDishes = page.hasMore;
            _nextDishOffset = page.nextOffset;
            _loadingMoreDishes = false;
          });
          return;
        }

        late final List<StoreData> stores;
        late final StoreProductSearchPage page;
        await Future.wait<void>([
          _stores
              .searchStores(
                query: query,
                lat: _lat,
                lng: _lng,
                type: widget.storeType,
                limit: 30,
              )
              .then<void>((result) {
                stores = result;
              }),
          _stores
              .searchFoodProducts(
                query: query,
                lat: _lat,
                lng: _lng,
                limit: InfinitePagination.initialPageSize,
              )
              .then<void>((result) {
                page = result;
              }),
        ]);
        if (!mounted || request != _request) return;
        setState(() {
          _storesList = stores;
          _dishResults = page.products;
          _hasMoreDishes = page.hasMore;
          _nextDishOffset = page.nextOffset;
          _loading = false;
        });
        return;
      }

      final stores = await _stores.searchStores(
        query: query,
        lat: _lat,
        lng: _lng,
        type: widget.storeType,
        limit: 30,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _storesList = stores;
        _dishResults = const [];
        _hasMoreDishes = false;
        _nextDishOffset = 0;
        _loading = false;
        _loadingMoreDishes = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = _supportsDishSearch && query.runes.length >= 2
            ? 'Não foi possível pesquisar restaurantes e pratos. Verifique a conexão e tente novamente.'
            : 'Não foi possível carregar as lojas. Verifique a conexão e tente novamente.';
        _loading = false;
        _loadingMoreDishes = false;
      });
    }
  }

  void _onSearchChanged() {
    _request++;
    setState(() {
      if (_supportsDishSearch) {
        _dishResults = const [];
        _hasMoreDishes = false;
        _nextDishOffset = 0;
        _selectedCategory = null;
        _loading = true;
        _error = null;
      }
    });
    _searchDebounce?.cancel();
    _searchDebounce = Timer(
      const Duration(milliseconds: 350),
      () => unawaited(_load()),
    );
  }

  void _loadMoreDishesWhenNearEnd() {
    if (!_scrollController.hasClients ||
        _scrollController.position.extentAfter >= 300) {
      return;
    }
    final stores = _visibleStores;
    if (_storeWindow.revealNext(stores.length)) setState(() {});
    if (_supportsDishSearch &&
        _searchController.text.trim().runes.length >= 2 &&
        _hasMoreDishes &&
        !_loadingMoreDishes &&
        !_loading) {
      unawaited(_load(append: true));
    }
  }

  List<StoreCategory> get _categories {
    final categories = <String, StoreCategory>{};
    for (final store in _storesList) {
      for (final category in store.categories) {
        categories.putIfAbsent(category.slug, () => category);
      }
    }
    final result = categories.values.toList()
      ..sort((left, right) => left.order.compareTo(right.order));
    return result;
  }

  List<StoreData> get _visibleStores {
    final category = _selectedCategory;
    if (category == null) return _storesList;
    return _storesList
        .where((store) => store.categories.any((item) => item.slug == category))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) => FreshBuyerStorefrontTheme.wrap(
    context,
    Scaffold(
      appBar: AppBar(title: Text(widget.copy.title)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                AppAppearance.pageGutter(context),
                AppAppearance.spacing12,
                AppAppearance.pageGutter(context),
                AppAppearance.spacing20,
              ),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Text(
                    widget.copy.intro,
                    style: TextStyle(
                      fontSize: AppAppearance.fontSizeDisplaySmall,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize8),
                  Text(
                    _usingFallbackLocation
                        ? '${_supportsDishSearch ? 'Restaurantes e pratos' : widget.copy.storePluralTitle} próximos ao centro de Imperatriz.'
                        : '${_supportsDishSearch ? 'Restaurantes e pratos' : widget.copy.storePluralTitle} próximos de você.',
                    style: const TextStyle(
                      color: FreshBuyerStorefrontTheme.muted,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize18),
                  TextField(
                    controller: _searchController,
                    maxLength: 100,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => _onSearchChanged(),
                    onSubmitted: (_) => unawaited(_load()),
                    decoration: InputDecoration(
                      hintText: _searchHint,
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
                    ),
                  ),
                  if ((!_supportsDishSearch ||
                          _searchController.text.trim().runes.length < 2) &&
                      _categories.isNotEmpty) ...[
                    const SizedBox(height: AppAppearance.layoutSize18),
                    const FreshBuyerSectionTitle('Categorias'),
                    const SizedBox(height: AppAppearance.layoutSize10),
                    SizedBox(
                      height: AppAppearance.layoutSize44,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(
                              right: AppAppearance.spacing8,
                            ),
                            child: ChoiceChip(
                              label: const Text('Todas'),
                              selected: _selectedCategory == null,
                              onSelected: (_) =>
                                  setState(() => _selectedCategory = null),
                            ),
                          ),
                          for (final category in _categories)
                            Padding(
                              padding: const EdgeInsets.only(
                                right: AppAppearance.spacing8,
                              ),
                              child: ChoiceChip(
                                label: Text(category.name),
                                selected: _selectedCategory == category.slug,
                                onSelected: (_) => setState(
                                  () => _selectedCategory =
                                      _selectedCategory == category.slug
                                      ? null
                                      : category.slug,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AppAppearance.layoutSize20),
                  FreshBuyerSectionTitle(
                    _supportsDishSearch &&
                            _searchController.text.trim().runes.length >= 2
                        ? 'Resultados para "${_searchController.text.trim()}"'
                        : '${widget.copy.storePluralTitle} disponíveis',
                  ),
                ]),
              ),
            ),
            if (_supportsDishSearch &&
                _searchController.text.trim().runes.length >= 2)
              ..._buildFoodSearchSlivers()
            else if (_loading)
              const SliverStoreListingCardSkeletonList(itemCount: 3)
            else if (_error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppAppearance.pageGutter(context),
                  ),
                  child: FreshBuyerEmptyState(
                    title: 'Não foi possível carregar as lojas',
                    message: _error!,
                    icon: Icons.cloud_off_outlined,
                  ),
                ),
              )
            else if (_visibleStores.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppAppearance.pageGutter(context),
                  ),
                  child: FreshBuyerEmptyState(
                    title: _searchController.text.trim().isEmpty
                        ? widget.copy.emptyStoreMessage
                        : '${widget.copy.storePluralTitle} não encontradas',
                    message: _searchController.text.trim().isEmpty
                        ? widget.copy.storeDescription
                        : widget.copy.searchEmptyMessage,
                    icon: widget.copy.icon,
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing0,
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing28,
                ),
                sliver: SliverList.separated(
                  itemCount: _storeWindow.countFor(_visibleStores.length),
                  itemBuilder: (context, index) =>
                      _storeTile(_visibleStores[index]),
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppAppearance.layoutSize10),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: const ClientSectionNavigationBar(
        currentLocation: '/client/food',
      ),
    ),
  );

  Widget _storeTile(StoreData store) {
    return StoreDiscoveryListCard.fromStore(
      key: ValueKey('store-discovery-card-${store.id}'),
      store: store,
      onDetails: () => _openStore(store),
      onRequestCar: () =>
          navigateToStoreDestination(context, store, rideCategory: 'carro'),
      onRequestMoto: () =>
          navigateToStoreDestination(context, store, rideCategory: 'moto'),
    );
  }

  List<Widget> _buildFoodSearchSlivers() {
    if (_loading && _dishResults.isEmpty) {
      return const [SliverProductCardSkeletonGrid(itemCount: 4)];
    }

    if (_error != null && _dishResults.isEmpty) {
      return [
        _dishEmptyState(
          title: 'Não foi possível pesquisar',
          message: _error!,
          icon: Icons.cloud_off_outlined,
          action: TextButton.icon(
            onPressed: () => unawaited(_load()),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Tentar novamente'),
          ),
        ),
      ];
    }

    final stores = _visibleStores;
    if (_dishResults.isEmpty && stores.isEmpty) {
      return [
        _dishEmptyState(
          title: 'Nenhum restaurante ou prato encontrado',
          message: widget.copy.searchEmptyMessage,
          icon: Icons.search_off_rounded,
        ),
      ];
    }

    final slivers = <Widget>[];
    if (_dishResults.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppAppearance.pageGutter(context),
              AppAppearance.spacing4,
              AppAppearance.pageGutter(context),
              AppAppearance.spacing10,
            ),
            child: FreshBuyerSectionTitle('Pratos encontrados'),
          ),
        ),
      );
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.symmetric(
            horizontal: AppAppearance.pageGutter(context),
          ),
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) {
              const crossAxisSpacing = 16.0;
              final cardWidth =
                  (constraints.crossAxisExtent - crossAxisSpacing) / 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final result = _dishResults[index];
                  return StoreProductSearchCard(
                    product: result.product,
                    store: result.store,
                    distanceKm: result.distanceKm,
                    actionLabel: 'Ver prato',
                    imageCategory: 'Comida',
                    illustrationService: widget.illustrationService,
                    onTap: () => _openDish(result),
                  );
                }, childCount: _dishResults.length),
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
      );
    }

    if (stores.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppAppearance.pageGutter(context),
              _dishResults.isEmpty
                  ? AppAppearance.spacing4
                  : AppAppearance.spacing20,
              AppAppearance.pageGutter(context),
              AppAppearance.spacing10,
            ),
            child: const FreshBuyerSectionTitle('Restaurantes encontrados'),
          ),
        ),
      );
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.pageGutter(context),
            AppAppearance.spacing0,
            AppAppearance.pageGutter(context),
            AppAppearance.spacing20,
          ),
          sliver: SliverList.separated(
            itemCount: _storeWindow.countFor(stores.length),
            itemBuilder: (context, index) => _storeTile(stores[index]),
            separatorBuilder: (_, _) =>
                const SizedBox(height: AppAppearance.layoutSize10),
          ),
        ),
      );
    }

    if (_loadingMoreDishes) {
      slivers.add(const SliverProductCardSkeletonGrid(itemCount: 2));
    } else if (_error != null && _hasMoreDishes) {
      slivers.add(
        SliverToBoxAdapter(
          child: Center(
            child: TextButton.icon(
              onPressed: () => unawaited(_load(append: true)),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Tentar novamente'),
            ),
          ),
        ),
      );
    }
    return slivers;
  }

  Widget _dishEmptyState({
    required String title,
    required String message,
    required IconData icon,
    Widget? action,
  }) => SliverFillRemaining(
    hasScrollBody: false,
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AppAppearance.pageGutter(context),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FreshBuyerEmptyState(title: title, message: message, icon: icon),
          if (action != null) ...[
            const SizedBox(height: AppAppearance.spacing8),
            action,
          ],
        ],
      ),
    ),
  );

  void _openDish(StoreProductSearchResult result) {
    final openFoodFeed =
        widget.storeType.trim().toLowerCase() == 'food' ||
        isFoodMenuStore(result.store);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => openFoodFeed
            ? ClientFoodSocialFeedScreen(
                restaurantPlaceId: result.store.placeId ?? result.store.id,
                restaurantName: result.store.name,
                restaurantStore: result.store,
                initialProductId: result.product.id,
                locationProvider: widget.locationProvider,
                storeService: _stores,
              )
            : BackendStorefrontPage(
                slug: result.store.slug,
                initialStore: result.store,
                initialProductId: result.product.id,
                tokenProvider: () => context.read<AuthProvider>().token,
                loadingWidget: const ClientScreenSkeleton(itemCount: 3),
              ),
      ),
    );
  }

  void _openStore(StoreData store) {
    final openFoodFeed =
        widget.storeType.trim().toLowerCase() == 'food' ||
        isFoodMenuStore(store);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => openFoodFeed
            ? ClientFoodSocialFeedScreen(
                restaurantPlaceId: store.placeId ?? store.id,
                restaurantName: store.name,
                restaurantStore: store,
                locationProvider: widget.locationProvider,
                storeService: _stores,
              )
            : BackendStorefrontPage(
                slug: store.slug,
                tokenProvider: () => context.read<AuthProvider>().token,
                loadingWidget: const ClientScreenSkeleton(itemCount: 3),
              ),
      ),
    );
  }
}
