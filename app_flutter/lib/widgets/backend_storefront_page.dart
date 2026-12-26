import 'dart:async';

import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../constants/api_config.dart';
import '../models/store.dart';
import '../providers/auth_provider.dart';
import '../services/maps_service.dart';
import '../services/store_cart.dart';
import '../services/store_service.dart';
import '../theme/app_appearance.dart';
import '../utils/app_logger.dart';
import '../utils/food_store_policy.dart';
import '../services/app_route_link_service.dart';
import '../utils/infinite_pagination.dart';
import 'fresh_buyer_storefront_widgets.dart';
import 'fresh_buyer_search_overlay.dart';
import 'app_ui/app_button.dart';
import 'app_ui/app_dialog.dart';
import 'app_ui/app_date_time_picker.dart';
import 'client_section_navigation_bar.dart';
import 'place_group_config.dart';
import 'optimized_network_image.dart';
import 'storefront_pages.dart';
import 'remote_asset_image.dart';
import 'hours_section.dart';
import 'pharmacy_prescription_page.dart';
import 'skeleton.dart';
import 'store_service_request_page.dart';

class BackendStorefrontPage extends StatefulWidget {
  const BackendStorefrontPage({
    super.key,
    required this.slug,
    this.tokenProvider,
    this.initialProductId,
    this.initialCategorySlug,
    this.initialStore,
    this.storeService,
    this.replacePageWhenOpeningInitialProduct = false,
    this.fallbackToClientHomeOnLoadError = false,
    this.loadingWidget,
  });

  final String slug;
  final TokenProvider? tokenProvider;
  final String? initialProductId;
  final String? initialCategorySlug;
  final StoreData? initialStore;
  final StoreService? storeService;
  final bool replacePageWhenOpeningInitialProduct;
  final bool fallbackToClientHomeOnLoadError;
  final Widget? loadingWidget;

  @override
  State<BackendStorefrontPage> createState() => _BackendStorefrontPageState();
}

class _BackendStorefrontPageState extends State<BackendStorefrontPage> {
  late final StoreService _stores;
  late final bool _ownsStoreService;
  StoreData? _store;
  StoreCatalogData? _catalog;
  List<StoreAvailabilitySlot> _availability = const [];
  List<StoreAppointment> _customerAppointments = const [];
  DateTime _availabilityDate = DateTime.now();
  String? _selectedCategory;
  final TextEditingController _searchController = TextEditingController();
  final _storefrontScrollController = ScrollController();
  final _searchResultsScrollController = ScrollController();
  final InfiniteListWindow _productWindow = InfiniteListWindow();
  final InfiniteListWindow _searchProductWindow = InfiniteListWindow();
  String _searchQuery = '';
  String? _error;
  String? _availabilityError;
  bool _loading = true;
  bool _loadingAvailability = false;
  bool _isFavoriteStore = false;
  bool _storeViewRecorded = false;
  bool _savingStoreFavorite = false;
  bool _showProfileActions = false;
  bool _initialProductOpened = false;
  bool _initialStoreConsumed = false;
  int _selectedProfileTab = 1;
  int _selectedPharmacyDestination = 0;
  int _currentPromoBanner = 0;
  Timer? _promoBannerTimer;
  final PageController _promoBannerController = PageController();
  final Map<String, List<String>> _categoryImageUrls = {};
  final GlobalKey _catalogSectionKey = GlobalKey();
  final GlobalKey _pharmacyCategoriesKey = GlobalKey();
  final GlobalKey _availabilitySectionKey = GlobalKey();
  final Set<String> _favoriteProductIds = {};
  final Set<String> _savingProductFavoriteIds = {};
  final Set<String> _promotionViewsRecorded = {};

  Color get _brandColor => FreshBuyerStorefrontTheme.storeBrandColor(
    storeType: _store?.type,
    brandColor: _store?.brandColor,
  );

  @override
  void initState() {
    super.initState();
    _storefrontScrollController.addListener(_revealMoreProducts);
    _searchResultsScrollController.addListener(_revealMoreSearchProducts);
    _ownsStoreService = widget.storeService == null;
    _stores =
        widget.storeService ??
        StoreService(
          tokenProvider:
              widget.tokenProvider ?? () => context.read<AuthProvider>().token,
        );
    _load();
  }

  @override
  void dispose() {
    _promoBannerTimer?.cancel();
    _promoBannerController.dispose();
    _searchController.dispose();
    _storefrontScrollController
      ..removeListener(_revealMoreProducts)
      ..dispose();
    _searchResultsScrollController
      ..removeListener(_revealMoreSearchProducts)
      ..dispose();
    if (_ownsStoreService) _stores.dispose();
    super.dispose();
  }

  void _revealMoreProducts() {
    if (!_storefrontScrollController.hasClients ||
        _storefrontScrollController.position.extentAfter > 300 ||
        _store == null) {
      return;
    }
    final products = _matchingProducts(_store!, _searchQuery);
    final window = _searchQuery.trim().isEmpty
        ? _productWindow
        : _searchProductWindow;
    if (window.revealNext(products.length)) setState(() {});
  }

  void _revealMoreSearchProducts() {
    if (!_searchResultsScrollController.hasClients ||
        _searchResultsScrollController.position.extentAfter > 300 ||
        _store == null) {
      return;
    }
    final products = _matchingProducts(_store!, _searchController.text);
    if (_searchProductWindow.revealNext(products.length)) setState(() {});
  }

  void _returnToClientHome() {
    if (!mounted) return;
    context.go('/client/home?cartCatalogUnavailable=1');
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final initialStore = _initialStoreConsumed ? null : widget.initialStore;
      _initialStoreConsumed = true;
      final store = initialStore ?? await _stores.getStore(widget.slug);
      if (widget.fallbackToClientHomeOnLoadError && !_isStoreActive(store)) {
        _returnToClientHome();
        return;
      }
      late final StoreCatalogData catalog;
      final requestedCategory = widget.initialCategorySlug?.trim();
      try {
        catalog = await _stores.getCatalog(
          widget.slug,
          category: requestedCategory?.isNotEmpty == true
              ? requestedCategory
              : null,
        );
      } on StoreApiException catch (error, stack) {
        if (error.statusCode != 404) rethrow;
        if (widget.fallbackToClientHomeOnLoadError) rethrow;
        AppLogger.warn(
          'BackendStorefrontPage',
          'Catálogo não encontrado para ${widget.slug}; exibindo o perfil da loja.',
          error: error,
          stack: stack,
        );
        catalog = StoreCatalogData(
          storeId: store.id,
          slug: store.slug,
          name: store.name,
        );
      }
      ClientFavorites? favorites;
      try {
        favorites = await _stores.getClientFavorites();
      } catch (error, stack) {
        AppLogger.warn(
          'BackendStorefrontPage',
          'Não foi possível carregar o estado dos favoritos.',
          error: error,
          stack: stack,
        );
      }
      List<StoreAppointment> appointments = const [];
      try {
        appointments = await _stores.getCustomerStoreAppointments();
      } catch (error, stack) {
        AppLogger.warn(
          'BackendStorefrontPage',
          'Não foi possível carregar os agendamentos do cliente.',
          error: error,
          stack: stack,
        );
      }
      if (!_storeViewRecorded) {
        try {
          await _stores.recordStoreView(store.slug);
          _storeViewRecorded = true;
        } catch (error, stack) {
          AppLogger.warn(
            'BackendStorefrontPage',
            'Não foi possível registrar a visualização da loja.',
            error: error,
            stack: stack,
          );
        }
      }
      List<StoreAvailabilitySlot> availability = const [];
      String? availabilityError;
      if (store.bookingEnabled) {
        try {
          availability = await _stores.getAvailability(
            widget.slug,
            date: _availabilityDate,
          );
        } catch (error, stack) {
          AppLogger.warn(
            'BackendStorefrontPage',
            'Falha ao carregar horários: $error',
            error: error,
            stack: stack,
          );
          availabilityError = error.toString();
        }
      }
      if (!mounted) return;
      setState(() {
        _store = store;
        _catalog = catalog;
        _selectedCategory =
            catalog.categories.any(
              (category) => category.slug == requestedCategory,
            )
            ? requestedCategory
            : null;
        _productWindow.reset();
        _searchProductWindow.reset();
        _categoryImageUrls
          ..clear()
          ..addAll(_categoryImages(catalog));
        _availability = availability;
        _customerAppointments = appointments;
        _availabilityError = availabilityError;
        _isFavoriteStore =
            favorites?.stores.any((favorite) => favorite.id == store.id) ??
            false;
        _favoriteProductIds
          ..clear()
          ..addAll(
            favorites?.products.map((favorite) => favorite.product.id) ??
                const <String>[],
          );
        _loading = false;
      });
      _schedulePromoBannerRotation(store);
      final initialProductId = widget.initialProductId;
      if (!_initialProductOpened && initialProductId != null) {
        final product = catalog.products
            .where((item) => item.id == initialProductId)
            .firstOrNull;
        if (product != null) {
          _initialProductOpened = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _openProduct(
                store,
                _catalogItem(product),
                replaceCurrentRoute:
                    widget.replacePageWhenOpeningInitialProduct,
              );
            }
          });
        }
      }
    } catch (error, stack) {
      AppLogger.error(
        'BackendStorefrontPage',
        'Falha ao carregar a loja ${widget.slug}',
        error: error,
        stack: stack,
      );
      if (!mounted) return;
      if (widget.fallbackToClientHomeOnLoadError) {
        _returnToClientHome();
        return;
      }
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadAvailability(DateTime date) async {
    setState(() {
      _availabilityDate = date;
      _loadingAvailability = true;
      _availabilityError = null;
    });
    try {
      final availability = await _stores.getAvailability(
        widget.slug,
        date: date,
      );
      if (!mounted) return;
      setState(() {
        _availability = availability;
        _loadingAvailability = false;
      });
    } catch (error, stack) {
      AppLogger.warn(
        'BackendStorefrontPage',
        'Falha ao atualizar horários: $error',
        error: error,
        stack: stack,
      );
      if (!mounted) return;
      setState(() {
        _availability = const [];
        _availabilityError = error.toString();
        _loadingAvailability = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    return FreshBuyerStorefrontTheme.wrap(
      context,
      Scaffold(
        appBar: store == null
            ? AppBar(
                title: const Text('Loja'),
                backgroundColor: _brandColor,
                foregroundColor: AppAppearance.paletteWhite,
              )
            : null,
        body: _loading
            ? widget.loadingWidget ??
                  const Center(child: CircularProgressIndicator())
            : _error != null || store == null
            ? _loadError()
            : CustomScrollView(
                controller: _storefrontScrollController,
                slivers: _storefrontSlivers(context, store),
              ),
        bottomNavigationBar: store == null ? null : _storeActionsBar(store),
      ),
      brandColor: store?.brandColor,
      storeType: store?.type,
    );
  }

  Widget _loadError() => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppAppearance.spacing24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, size: AppAppearance.layoutSize44),
          const SizedBox(height: AppAppearance.spacing12),
          Text(
            _error ?? 'Não foi possível carregar esta loja.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppAppearance.spacing12),
          FilledButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    ),
  );

  List<Widget> _storefrontSlivers(BuildContext context, StoreData store) =>
      FreshBuyerStorefrontTheme.isPharmacyType(store.type)
      ? _pharmacyStorefrontSlivers(context, store)
      : _standardStorefrontSlivers(context, store);

  List<Widget> _standardStorefrontSlivers(
    BuildContext context,
    StoreData store,
  ) => [
    SliverAppBar(
      expandedHeight: 220,
      pinned: false,
      automaticallyImplyLeading: false,
      backgroundColor: _brandColor,
      foregroundColor: AppAppearance.paletteWhite,
      flexibleSpace: FlexibleSpaceBar(background: _storeCover(store)),
      leading: IconButton(
        tooltip: 'Voltar',
        onPressed: () => Navigator.of(context).maybePop(),
        style: _coverActionStyle,
        icon: const Icon(Icons.arrow_back_rounded),
      ),
      actions: [
        IconButton(
          tooltip: 'Compartilhar loja',
          onPressed: () => _shareStore(store),
          style: _coverActionStyle,
          icon: const Icon(Icons.share_outlined),
        ),
        IconButton(
          tooltip: 'Atualizar loja',
          onPressed: _loading ? null : _load,
          style: _coverActionStyle,
          icon: const Icon(Icons.refresh_rounded),
        ),
        IconButton(
          tooltip: _isFavoriteStore
              ? 'Remover loja dos favoritos'
              : 'Favoritar loja',
          onPressed: !_isStoreActive(store) || _savingStoreFavorite
              ? null
              : _toggleStoreFavorite,
          style: _coverActionStyle,
          icon: _savingStoreFavorite
              ? const SizedBox(
                  width: AppAppearance.layoutSize20,
                  height: AppAppearance.layoutSize20,
                  child: CircularProgressIndicator(
                    strokeWidth: AppAppearance.layoutSize2,
                    color: AppAppearance.surface,
                  ),
                )
              : Icon(
                  _isFavoriteStore
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                ),
        ),
      ],
    ),
    SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppAppearance.pageGutter(context),
          AppAppearance.spacing6,
          AppAppearance.pageGutter(context),
          AppAppearance.spacing6,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _hero(store),
            const SizedBox(height: AppAppearance.layoutSize6),
            _profileActions(store),
            const SizedBox(height: AppAppearance.layoutSize4),
            _profileTabs(store),
            const SizedBox(height: AppAppearance.layoutSize4),
          ],
        ),
      ),
    ),
    if (_selectedProfileTab == 0)
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppAppearance.pageGutter(context),
          ),
          child: _aboutStoreDetails(store),
        ),
      )
    else if (_selectedProfileTab == 1)
      ..._productSlivers(context, store)
    else if (_selectedProfileTab == 2)
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.pageGutter(context),
            AppAppearance.spacing0,
            AppAppearance.pageGutter(context),
            AppAppearance.spacing28,
          ),
          child: _reviewsTab(store),
        ),
      )
    else
      ..._photosSlivers(context, store),
    const SliverToBoxAdapter(
      child: SizedBox(height: AppAppearance.layoutSize28),
    ),
  ];

  List<Widget> _pharmacyStorefrontSlivers(
    BuildContext context,
    StoreData store,
  ) {
    final slivers = <Widget>[
      SliverToBoxAdapter(child: _pharmacyHeader(context, store)),
    ];

    if (_selectedProfileTab == 1) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppAppearance.pageGutter(context),
              AppAppearance.spacing4,
              AppAppearance.pageGutter(context),
              AppAppearance.spacing0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _searchField(store),
                const SizedBox(height: AppAppearance.spacing16),
                _pharmacyPromoBanner(),
                const SizedBox(height: AppAppearance.spacing20),
              ],
            ),
          ),
        ),
      );
      slivers.addAll(_pharmacyProductSlivers(context, store));
    } else if (_selectedProfileTab == 0) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppAppearance.pageGutter(context),
            ),
            child: _aboutStoreDetails(store),
          ),
        ),
      );
    } else if (_selectedProfileTab == 2) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppAppearance.pageGutter(context),
              AppAppearance.spacing12,
              AppAppearance.pageGutter(context),
              AppAppearance.spacing28,
            ),
            child: _reviewsTab(store),
          ),
        ),
      );
    } else {
      slivers.addAll(_photosSlivers(context, store));
    }

    slivers.add(
      const SliverToBoxAdapter(
        child: SizedBox(height: AppAppearance.layoutSize28),
      ),
    );
    return slivers;
  }

  Widget _pharmacyHeader(BuildContext context, StoreData store) => SafeArea(
    bottom: false,
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        AppAppearance.pageGutter(context),
        AppAppearance.spacing4,
        AppAppearance.pageGutter(context),
        AppAppearance.spacing8,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Voltar',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          Container(
            width: AppAppearance.layoutSize40,
            height: AppAppearance.layoutSize40,
            decoration: BoxDecoration(
              color: FreshBuyerStorefrontTheme.pharmacySurface,
              borderRadius: BorderRadius.circular(
                AppAppearance.radiusCardSmall,
              ),
            ),
            child: Icon(
              Icons.local_pharmacy_outlined,
              color: _brandColor,
              size: AppAppearance.layoutSize24,
            ),
          ),
          const SizedBox(width: AppAppearance.spacing8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  store.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: FreshBuyerStorefrontTheme.ink,
                    fontSize: AppAppearance.fontSizeBody,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
                Text(
                  store.openNow == null
                      ? 'Farmácia'
                      : store.openNow!
                      ? 'Aberta agora'
                      : 'Fechada agora',
                  maxLines: 1,
                  style: TextStyle(
                    color: store.openNow == false
                        ? FreshBuyerStorefrontTheme.muted
                        : FreshBuyerStorefrontTheme.positive,
                    fontSize: AppAppearance.fontSizeCaption,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: _isFavoriteStore
                ? 'Remover farmácia dos favoritos'
                : 'Favoritar farmácia',
            onPressed: !_isStoreActive(store) || _savingStoreFavorite
                ? null
                : _toggleStoreFavorite,
            icon: Icon(
              _isFavoriteStore
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: _isFavoriteStore
                  ? AppAppearance.palettePink
                  : FreshBuyerStorefrontTheme.ink,
            ),
          ),
          Consumer<StoreCart?>(
            builder: (context, cart, _) {
              final itemCount = cart != null && cart.storeKey == store.id
                  ? cart.itemCount
                  : 0;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    tooltip: 'Abrir sacola',
                    onPressed: () => context.push('/cart'),
                    icon: const Icon(Icons.shopping_cart_outlined),
                  ),
                  if (itemCount > 0)
                    Positioned(
                      top: AppAppearance.spacing4,
                      right: AppAppearance.spacing3,
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: AppAppearance.layoutSize18,
                          minHeight: AppAppearance.layoutSize18,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppAppearance.spacing4,
                        ),
                        decoration: const BoxDecoration(
                          color: AppAppearance.freshBuyerPharmacyAction,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '$itemCount',
                          style: const TextStyle(
                            color: AppAppearance.paletteWhite,
                            fontSize: AppAppearance.fontSizeCaptionSmall,
                            fontWeight: AppAppearance.fontWeightBold,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          PopupMenuButton<int>(
            tooltip: 'Mais opções da farmácia',
            onSelected: (tab) => setState(() => _selectedProfileTab = tab),
            itemBuilder: (context) => const [
              PopupMenuItem(value: 1, child: Text('Produtos')),
              PopupMenuItem(value: 0, child: Text('Sobre a farmácia')),
              PopupMenuItem(value: 2, child: Text('Avaliações')),
              PopupMenuItem(value: 3, child: Text('Fotos')),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _pharmacyPromoBanner() => Container(
    key: const ValueKey('pharmacy-promo-banner'),
    constraints: const BoxConstraints(minHeight: 176),
    padding: const EdgeInsets.all(AppAppearance.spacing18),
    decoration: BoxDecoration(
      color: FreshBuyerStorefrontTheme.pharmacySurface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
      border: Border.all(color: FreshBuyerStorefrontTheme.pharmacyBorder),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'Cuidado e bem-estar para sua rotina',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: FreshBuyerStorefrontTheme.ink,
                  fontSize: AppAppearance.fontSizeHeading,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                  height: AppAppearance.layoutSize1_1,
                ),
              ),
              const SizedBox(height: AppAppearance.spacing8),
              const Text(
                'Encontre medicamentos e itens de cuidado em um só lugar.',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: FreshBuyerStorefrontTheme.muted,
                  fontSize: AppAppearance.fontSizeCaption,
                  height: AppAppearance.layoutSize1_3,
                ),
              ),
              const SizedBox(height: AppAppearance.spacing12),
              FilledButton(
                onPressed: () => _scrollTo(_catalogSectionKey),
                style: AppAppearance.filledButtonStyle(
                  backgroundColor: _brandColor,
                  foregroundColor: AppAppearance.paletteWhite,
                  minimumSize: const Size(48, AppAppearance.layoutSize40),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing12,
                  ),
                ),
                child: const Text('Ver produtos'),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppAppearance.spacing8),
        Container(
          width: AppAppearance.layoutSize88,
          height: AppAppearance.layoutSize88,
          decoration: const BoxDecoration(
            color: AppAppearance.paletteWhite,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(
            Icons.health_and_safety_outlined,
            size: AppAppearance.layoutSize48,
            color: AppAppearance.freshBuyerPharmacyAction,
          ),
        ),
      ],
    ),
  );

  List<Widget> _pharmacyProductSlivers(BuildContext context, StoreData store) {
    final query = _searchQuery.trim();
    final products = _matchingProducts(store, query);
    final featured = query.isEmpty
        ? products.where((product) => product.featured).toList()
        : const <StoreProduct>[];
    final spotlight = featured.isNotEmpty ? featured : products;
    final spotlightIds = spotlight.map((product) => product.id).toSet();
    final remaining = featured.isEmpty
        ? const <StoreProduct>[]
        : products
              .where((product) => !spotlightIds.contains(product.id))
              .toList(growable: false);

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.pageGutter(context),
            AppAppearance.spacing0,
            AppAppearance.pageGutter(context),
            AppAppearance.spacing16,
          ),
          child: KeyedSubtree(
            key: _pharmacyCategoriesKey,
            child: _pharmacyCategoryStrip(store),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.pageGutter(context),
            AppAppearance.spacing0,
            AppAppearance.pageGutter(context),
            AppAppearance.spacing12,
          ),
          child: Column(
            key: _catalogSectionKey,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FreshBuyerSectionTitle(
                query.isNotEmpty
                    ? 'Resultados'
                    : featured.isNotEmpty
                    ? 'Produtos em destaque'
                    : 'Produtos',
                trailing: '${products.length} itens',
              ),
              if (products.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppAppearance.spacing12),
                  child: _emptySection(
                    title: query.isEmpty
                        ? 'Catálogo ainda não disponível'
                        : 'Nenhum produto encontrado',
                    message: query.isEmpty
                        ? 'Esta farmácia ainda não publicou produtos.'
                        : 'Tente outra busca ou categoria.',
                    icon: Icons.search_off_rounded,
                  ),
                ),
            ],
          ),
        ),
      ),
      if (spotlight.isNotEmpty)
        _pharmacyProductGrid(
          context,
          store,
          spotlight,
          keyPrefix: featured.isNotEmpty ? 'pharmacy-featured' : 'pharmacy',
        ),
      if (remaining.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppAppearance.pageGutter(context),
              AppAppearance.spacing20,
              AppAppearance.pageGutter(context),
              AppAppearance.spacing12,
            ),
            child: FreshBuyerSectionTitle(
              'Todos os produtos',
              trailing: '${remaining.length} itens',
            ),
          ),
        ),
        _pharmacyProductGrid(
          context,
          store,
          remaining,
          keyPrefix: 'pharmacy-catalog',
        ),
      ],
    ];
  }

  Widget _pharmacyCategoryStrip(StoreData store) {
    final catalogCategories = _catalog?.categories ?? const <StoreCategory>[];
    final categories = catalogCategories.isNotEmpty
        ? catalogCategories
        : store.categories;
    final options = categories
        .where(
          (category) =>
              category.active &&
              category.name.trim().isNotEmpty &&
              category.slug.trim().isNotEmpty,
        )
        .toList(growable: false);
    if (options.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      key: const ValueKey('pharmacy-category-carousel'),
      height: 116,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: options.length + 1,
        separatorBuilder: (_, _) =>
            const SizedBox(width: AppAppearance.spacing8),
        itemBuilder: (context, index) {
          final isAll = index == 0;
          final category = isAll ? null : options[index - 1];
          final value = category?.slug;
          final label = category?.name ?? 'Todas';
          final selected = _selectedCategory == value;

          return Semantics(
            button: true,
            selected: selected,
            label: 'Categoria $label',
            child: SizedBox(
              width: 92,
              child: InkWell(
                key: ValueKey('pharmacy-category-${value ?? 'all'}'),
                borderRadius: BorderRadius.circular(
                  AppAppearance.radiusCardSmall,
                ),
                onTap: () => _selectCategory(value),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing8,
                    vertical: AppAppearance.spacing10,
                  ),
                  decoration: BoxDecoration(
                    color: AppAppearance.paletteWhite,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusCardSmall,
                    ),
                    border: Border.all(
                      color: selected
                          ? _brandColor
                          : FreshBuyerStorefrontTheme.border,
                      width: selected ? 1.5 : 1,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x0A20243A),
                        blurRadius: AppAppearance.layoutSize10,
                        offset: Offset(0, AppAppearance.layoutSize3),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FaIcon(
                        key: ValueKey(
                          'pharmacy-category-icon-${value ?? 'all'}',
                        ),
                        isAll
                            ? FontAwesomeIcons.tableCellsLarge
                            : _pharmacyCategoryIcon(label),
                        color: _brandColor,
                        size: AppAppearance.layoutSize24,
                      ),
                      const SizedBox(height: AppAppearance.spacing6),
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: FreshBuyerStorefrontTheme.ink,
                          fontSize: AppAppearance.fontSizeCaptionSmall,
                          height: AppAppearance.layoutSize1_1,
                          fontWeight: selected
                              ? AppAppearance.fontWeightBold
                              : AppAppearance.fontWeightMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  FaIconData _pharmacyCategoryIcon(String label) {
    final normalized = label.toLowerCase();
    if (normalized.contains('beb') ||
        normalized.contains('mam') ||
        normalized.contains('infantil')) {
      return FontAwesomeIcons.baby;
    }
    if (normalized.contains('pele') ||
        normalized.contains('beleza') ||
        normalized.contains('higiene') ||
        normalized.contains('cuidado')) {
      return FontAwesomeIcons.handSparkles;
    }
    if (normalized.contains('vitamina') || normalized.contains('suplement')) {
      return FontAwesomeIcons.pills;
    }
    if (normalized.contains('medic') ||
        normalized.contains('remed') ||
        normalized.contains('farm')) {
      return FontAwesomeIcons.pills;
    }
    return FontAwesomeIcons.prescriptionBottleMedical;
  }

  Widget _pharmacyProductGrid(
    BuildContext context,
    StoreData store,
    List<StoreProduct> products, {
    required String keyPrefix,
  }) => SliverPadding(
    padding: EdgeInsets.fromLTRB(
      AppAppearance.pageGutter(context),
      AppAppearance.spacing0,
      AppAppearance.pageGutter(context),
      AppAppearance.spacing24,
    ),
    sliver: SliverLayoutBuilder(
      builder: (context, constraints) {
        const columns = 2;
        const crossAxisSpacing = 12.0;
        final cardWidth =
            (constraints.crossAxisExtent - crossAxisSpacing * (columns - 1)) /
            columns;
        return SliverGrid(
          delegate: SliverChildBuilderDelegate(
            (context, index) => _productCard(
              store,
              products[index],
              exposureKey: '$keyPrefix-${products[index].id}',
            ),
            childCount: _productWindow.countFor(products.length),
          ),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: crossAxisSpacing,
            mainAxisSpacing: 16,
            mainAxisExtent: (cardWidth / 1.4 + 226).clamp(340, 620).toDouble(),
          ),
        );
      },
    ),
  );

  static final ButtonStyle _coverActionStyle = AppAppearance.iconButtonStyle(
    foregroundColor: AppAppearance.paletteWhite,
    backgroundColor: AppAppearance.paletteBlack.withValues(alpha: 0.3),
    minimumSize: const Size(
      AppAppearance.layoutSize44,
      AppAppearance.layoutSize44,
    ),
  );

  static const _smillePromoBanners = [
    'assets/fresh_buyer/promo_banners/smille_foods_combo.svg',
    'assets/fresh_buyer/promo_banners/smille_foods_batata.svg',
    'assets/fresh_buyer/promo_banners/smille_foods_feito_na_hora.svg',
  ];
  static const _smillePromoBannerLabels = [
    'Combo que dá sorriso',
    'Batata que todo mundo ama',
    'Feito na hora, do seu jeito',
  ];

  bool _isSmilleFoods(StoreData store) =>
      store.slug.trim().toLowerCase() == 'smille-foods' ||
      store.name.toLowerCase().contains('smille foods');

  void _schedulePromoBannerRotation(StoreData store) {
    _promoBannerTimer?.cancel();
    if (!_isSmilleFoods(store)) return;
    _promoBannerTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted || !_promoBannerController.hasClients) return;
      final nextPage =
          (_currentPromoBanner + 1) % (_smillePromoBanners.length + 1);
      _promoBannerController.animateToPage(
        nextPage,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
      );
    });
  }

  Widget _storeCover(StoreData store) {
    final imageUrl = _storeImageUrl(store);
    if (_isSmilleFoods(store)) {
      return Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            key: const ValueKey('smille-foods-promo-carousel'),
            controller: _promoBannerController,
            itemCount: _smillePromoBanners.length + 1,
            onPageChanged: (index) {
              _schedulePromoBannerRotation(store);
              if (_currentPromoBanner != index) {
                setState(() => _currentPromoBanner = index);
              }
            },
            itemBuilder: (context, index) => Semantics(
              key: ValueKey('smille-foods-promo-$index'),
              image: true,
              label: index == 0
                  ? 'Banner da loja Smille Foods'
                  : 'Promoção Smille Foods: '
                        '${_smillePromoBannerLabels[index - 1]}',
              child: index == 0
                  ? _storeCoverPhoto(store, imageUrl)
                  : RemoteSvgImage(
                      assetPath: _smillePromoBanners[index - 1],
                      fit: BoxFit.cover,
                    ),
            ),
          ),
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppAppearance.color55000000,
                    AppAppearance.color00000000,
                    AppAppearance.color44000000,
                  ],
                  stops: [0, 0.48, 1],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 10,
            child: Semantics(
              label:
                  'Banner ${_currentPromoBanner + 1} de '
                  '${_smillePromoBanners.length + 1}. Deslize para ver outras promoções.',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (
                    var index = 0;
                    index < _smillePromoBanners.length + 1;
                    index++
                  )
                    AnimatedContainer(
                      key: ValueKey('smille-promo-indicator-$index'),
                      duration: const Duration(milliseconds: 150),
                      margin: const EdgeInsets.symmetric(
                        horizontal: AppAppearance.spacing3,
                      ),
                      width: _currentPromoBanner == index ? 16 : 6,
                      height: AppAppearance.layoutSize6,
                      decoration: BoxDecoration(
                        color: _currentPromoBanner == index
                            ? AppAppearance.paletteWhite
                            : AppAppearance.paletteWhite.withValues(
                                alpha: 0.55,
                              ),
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusThin,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        _storeCoverPhoto(store, imageUrl),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppAppearance.color55000000,
                AppAppearance.color00000000,
                AppAppearance.color44000000,
              ],
              stops: [0, 0.48, 1],
            ),
          ),
        ),
      ],
    );
  }

  Widget _storeCoverPhoto(StoreData store, String? imageUrl) => imageUrl == null
      ? _storeCoverFallback(store)
      : OptimizedNetworkImage.network(
          imageUrl,
          fit: BoxFit.cover,
          cacheWidth: 1200,
          errorBuilder: (_, _, _) => _storeCoverFallback(store),
        );

  Widget _storeCoverFallback(StoreData store) {
    final isPharmacy = FreshBuyerStorefrontTheme.isPharmacyType(store.type);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isPharmacy
              ? [
                  AppAppearance.freshBuyerPharmacyAction,
                  AppAppearance.freshBuyerBrand,
                ]
              : [AppAppearance.freshBuyerBrand, AppAppearance.colorFF321071],
        ),
      ),
      child: Center(
        child: Icon(
          storefrontCategoryIcon(store.type),
          size: AppAppearance.layoutSize72,
          color: AppAppearance.paletteWhite.withValues(alpha: 0.9),
        ),
      ),
    );
  }

  Widget _hero(StoreData store) {
    final isPharmacy = FreshBuyerStorefrontTheme.isPharmacyType(store.type);
    final subtitle = store.location.address.trim().isNotEmpty
        ? store.location.address
        : store.type.replaceAll('_', ' ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          key: const ValueKey('store-profile-card'),
          padding: const EdgeInsets.fromLTRB(
            AppAppearance.spacing14,
            AppAppearance.spacing14,
            AppAppearance.spacing14,
            AppAppearance.spacing8,
          ),
          decoration: BoxDecoration(
            color: FreshBuyerStorefrontTheme.card,
            borderRadius: BorderRadius.circular(AppAppearance.radiusCard),
            border: Border.all(color: FreshBuyerStorefrontTheme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isPharmacy) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing10,
                    vertical: AppAppearance.spacing6,
                  ),
                  decoration: BoxDecoration(
                    color: FreshBuyerStorefrontTheme.pharmacySurface,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusPill,
                    ),
                    border: Border.all(
                      color: FreshBuyerStorefrontTheme.pharmacyBorder,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.medication_outlined,
                        size: AppAppearance.layoutSize18,
                        color: _brandColor,
                      ),
                      const SizedBox(width: AppAppearance.layoutSize4),
                      Text(
                        'Farmácia',
                        style: TextStyle(
                          color: _brandColor,
                          fontSize: AppAppearance.fontSizeCaption,
                          fontWeight: AppAppearance.fontWeightBold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize10),
              ],
              Text(
                store.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: FreshBuyerStorefrontTheme.ink,
                  fontSize: AppAppearance.fontSizeHeadingSmall,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
              ),
              if (_storeHoursStatus(store).isOpen == false) ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                _closedStoreNotice(store),
              ],
              if (store.ratingAvg != null && store.ratingCount > 0) ...[
                const SizedBox(height: AppAppearance.layoutSize7),
                Row(
                  children: [
                    const Icon(
                      Icons.star_rounded,
                      size: AppAppearance.layoutSize19,
                      color: AppAppearance.colorFFE0A100,
                    ),
                    const SizedBox(width: AppAppearance.layoutSize4),
                    Text(
                      store.ratingAvg!.toStringAsFixed(1),
                      style: const TextStyle(
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
                    ),
                    const SizedBox(width: AppAppearance.layoutSize5),
                    Text(
                      '(${store.ratingCount} avaliações)',
                      style: const TextStyle(
                        color: FreshBuyerStorefrontTheme.muted,
                        fontSize: AppAppearance.fontSizeSmall,
                      ),
                    ),
                  ],
                ),
              ],
              if (subtitle.trim().isNotEmpty) ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.location_on_outlined,
                      size: AppAppearance.layoutSize18,
                      color: FreshBuyerStorefrontTheme.muted,
                    ),
                    const SizedBox(width: AppAppearance.layoutSize4),
                    Expanded(
                      child: Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: FreshBuyerStorefrontTheme.muted,
                          fontSize: AppAppearance.fontSizeBody,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: AppAppearance.layoutSize12),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        _StoreBadge(
                          icon: _isStoreActive(store)
                              ? Icons.check_circle_outline_rounded
                              : Icons.visibility_outlined,
                          label: _isStoreActive(store)
                              ? 'Loja ativa'
                              : 'Somente consulta',
                          positive: _isStoreActive(store),
                          brandColor: _brandColor,
                        ),
                        if (store.deliveryEnabled)
                          _StoreBadge(
                            icon: Icons.delivery_dining_rounded,
                            label: 'Entrega',
                            brandColor: _brandColor,
                          ),
                        if (store.bookingEnabled)
                          _StoreBadge(
                            icon: Icons.calendar_month_rounded,
                            label: 'Agendamento',
                            brandColor: _brandColor,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppAppearance.layoutSize8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Tooltip(
                        message: 'Pedir carro',
                        child: InkWell(
                          key: const ValueKey('request-ride-action'),
                          onTap: _canRequestRide(store)
                              ? () => unawaited(_requestRide(store))
                              : null,
                          borderRadius: BorderRadius.circular(
                            AppAppearance.radiusCardSmall,
                          ),
                          child: SizedBox(
                            height: AppAppearance.layoutSize48,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                RemoteAssetImage(
                                  assetPath: 'assets/icon/icone2/carro.webp',
                                  width: AppAppearance.layoutSize28,
                                  height: AppAppearance.layoutSize28,
                                  fit: BoxFit.contain,
                                  excludeFromSemantics: true,
                                  fallbackToLocal: false,
                                ),
                                const SizedBox(
                                  width: AppAppearance.layoutSize4,
                                ),
                                Text(
                                  'Pedir carro',
                                  style: TextStyle(
                                    color: _brandColor,
                                    fontSize: AppAppearance.fontSizeCaption,
                                    fontWeight: AppAppearance.fontWeightBold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('store-actions-toggle'),
                        tooltip: _showProfileActions
                            ? 'Ocultar ações da loja'
                            : 'Mostrar ações da loja',
                        onPressed: () => setState(
                          () => _showProfileActions = !_showProfileActions,
                        ),
                        style: AppAppearance.iconButtonStyle(
                          foregroundColor: _brandColor,
                          minimumSize: const Size(
                            AppAppearance.layoutSize48,
                            AppAppearance.layoutSize48,
                          ),
                        ),
                        icon: Icon(
                          _showProfileActions
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (!_isStoreActive(store)) ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                const Text(
                  'Pedidos e agendamentos indisponíveis enquanto a loja estiver inativa.',
                  style: TextStyle(
                    color: FreshBuyerStorefrontTheme.muted,
                    fontSize: AppAppearance.fontSizeSmall,
                    height: AppAppearance.layoutSize1_35,
                  ),
                ),
              ],
              if (store.description?.trim().isNotEmpty == true) ...[
                const SizedBox(height: AppAppearance.layoutSize10),
                Text(
                  store.description!,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: FreshBuyerStorefrontTheme.muted,
                    fontSize: AppAppearance.fontSizeBody,
                    height: AppAppearance.layoutSize1_4,
                  ),
                ),
              ],
              if (_selectedProfileTab == 1 &&
                  (_catalog?.products.isNotEmpty ?? false))
                _searchField(store),
            ],
          ),
        ),
      ],
    );
  }

  BusinessHoursStatus _storeHoursStatus(StoreData store) {
    final schedule = BusinessHoursSchedule.resolve(store.openingHours);
    final openNow = store.openNow;
    if (openNow == null) return schedule;
    return BusinessHoursStatus(
      openNow ? 'Aberta agora' : 'Fechada no momento',
      openNow,
      minutesUntilChange: !openNow && schedule.isOpen == false
          ? schedule.minutesUntilChange
          : null,
    );
  }

  Widget _closedStoreNotice(StoreData store) {
    final status = _storeHoursStatus(store);
    final minutes = status.minutesUntilChange;
    final opening = minutes == null
        ? 'Fechada'
        : minutes < 60
        ? 'Fechada · abre em $minutes ${minutes == 1 ? 'minuto' : 'minutos'}'
        : 'Fechada · abre em ${minutes ~/ 60} '
              '${minutes ~/ 60 == 1 ? 'hora' : 'horas'}'
              '${minutes % 60 == 0 ? '' : ' e ${minutes % 60} minutos'}';
    return Row(
      children: [
        const Icon(
          Icons.schedule_rounded,
          size: AppAppearance.layoutSize18,
          color: AppAppearance.colorFFC62828,
        ),
        const SizedBox(width: AppAppearance.layoutSize6),
        Expanded(
          child: Text(
            opening,
            style: const TextStyle(
              color: AppAppearance.colorFFC62828,
              fontWeight: AppAppearance.fontWeightBold,
            ),
          ),
        ),
      ],
    );
  }

  Widget _profileActions(StoreData store) {
    final phone = _storePhone(store);
    final actions = <({String label, IconData icon, VoidCallback? onTap})>[
      (
        label: 'Ligar',
        icon: Icons.call_outlined,
        onTap: phone?.trim().isNotEmpty == true
            ? () => _openExternalLink(
                'tel:${phone!.replaceAll(RegExp(r'[^0-9+]'), '')}',
              )
            : null,
      ),
      (
        label: 'Rotas',
        icon: Icons.directions_outlined,
        onTap: store.location.lat != null && store.location.lng != null
            ? () => _openDirections(store)
            : null,
      ),
      (
        label: 'Enviar',
        icon: Icons.share_outlined,
        onTap: () => _shareStore(store),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: _showProfileActions
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppAppearance.spacing6,
                    horizontal: AppAppearance.spacing4,
                  ),
                  decoration: BoxDecoration(
                    color: FreshBuyerStorefrontTheme.card,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusXLarge,
                    ),
                    border: Border.all(color: FreshBuyerStorefrontTheme.border),
                  ),
                  child: Row(
                    children: [
                      for (final action in actions)
                        Expanded(
                          child: _StoreProfileAction(
                            label: action.label,
                            icon: action.icon,
                            onTap: action.onTap,
                            brandColor: _brandColor,
                          ),
                        ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  bool _canRequestRide(StoreData store) {
    final lat = store.location.lat;
    final lng = store.location.lng;
    return lat != null &&
        lng != null &&
        lat.isFinite &&
        lng.isFinite &&
        lat.abs() <= 90 &&
        lng.abs() <= 180;
  }

  Future<void> _requestRide(StoreData store) async {
    if (!_canRequestRide(store)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Esta loja não tem localização para pedir um carro.'),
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
    final destination = await resolveAppRouteLink(
      context,
      'client.request_car',
      queryParameters: {
        'rideLat': '${store.location.lat}',
        'rideLng': '${store.location.lng}',
        'rideAddress': address.isEmpty ? store.name : address,
      },
    );
    if (mounted) context.go(destination);
  }

  Widget _profileTabs(StoreData store) {
    final selectedColor = FreshBuyerStorefrontTheme.isPharmacyType(store.type)
        ? _brandColor
        : FreshBuyerStorefrontTheme.profileTabSelected;
    final tabs = [
      'Visão geral',
      _catalogTabLabel(store),
      'Avaliações',
      'Fotos',
    ];
    return SizedBox(
      height: AppAppearance.layoutSize48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: tabs.length,
        separatorBuilder: (_, _) =>
            const SizedBox(width: AppAppearance.layoutSize8),
        itemBuilder: (context, index) => Semantics(
          button: true,
          selected: _selectedProfileTab == index,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
            onTap: () => setState(() => _selectedProfileTab = index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing16,
              ),
              decoration: BoxDecoration(
                color: _selectedProfileTab == index
                    ? selectedColor
                    : AppAppearance.paletteWhite,
                borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
                border: Border.all(
                  color: _selectedProfileTab == index
                      ? selectedColor
                      : FreshBuyerStorefrontTheme.border,
                ),
              ),
              child: Text(
                tabs[index],
                maxLines: 1,
                style: TextStyle(
                  color: _selectedProfileTab == index
                      ? AppAppearance.paletteWhite
                      : FreshBuyerStorefrontTheme.muted,
                  fontWeight: _selectedProfileTab == index
                      ? AppAppearance.fontWeightBold
                      : AppAppearance.fontWeightMedium,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _catalogTabLabel(StoreData store) {
    final hasProducts =
        store.deliveryEnabled || (_catalog?.products.isNotEmpty ?? false);
    if (hasProducts && _isFoodStore(store)) return 'Cardápio';
    if (store.bookingEnabled && hasProducts) return 'Catálogo';
    if (store.bookingEnabled) return 'Serviços';
    if (hasProducts) return 'Produtos';
    return 'Catálogo';
  }

  bool _isFoodStore(StoreData store) {
    return isFoodMenuStore(store);
  }

  Widget _aboutStoreDetails(StoreData store) {
    final hasAddress = store.location.address.trim().isNotEmpty;
    final hasContact =
        _storePhone(store)?.trim().isNotEmpty == true ||
        (store.website ?? store.location.website)?.trim().isNotEmpty == true ||
        (store.instagram ?? store.location.instagram)?.trim().isNotEmpty ==
            true ||
        (store.facebook ?? store.location.facebook)?.trim().isNotEmpty == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (store.description?.trim().isNotEmpty == true) ...[
          const FreshBuyerSectionTitle('Sobre a loja'),
          const SizedBox(height: AppAppearance.layoutSize8),
          Text(
            store.description!,
            style: const TextStyle(
              color: FreshBuyerStorefrontTheme.muted,
              fontSize: AppAppearance.fontSizeBodyCompact,
              height: AppAppearance.layoutSize1_45,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize18),
        ],
        if (hasAddress || hasContact) ...[
          const FreshBuyerSectionTitle('Informações'),
          if (hasAddress)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.location_on_outlined),
              title: Text(store.location.address),
              subtitle: const Text('Endereço'),
              onTap: store.location.lat != null && store.location.lng != null
                  ? () => _openDirections(store)
                  : null,
            ),
          if (hasContact) _contactLinks(store),
          const SizedBox(height: AppAppearance.layoutSize16),
        ],
        if (!hasAddress &&
            !hasContact &&
            store.description?.trim().isNotEmpty != true)
          const FreshBuyerEmptyState(
            title: 'Informações em breve',
            message: 'Esta loja ainda não publicou detalhes.',
            icon: Icons.storefront_outlined,
          ),
      ],
    );
  }

  Widget _reviewsTab(StoreData store) {
    final rating = store.ratingAvg;
    if (rating == null || store.ratingCount == 0) {
      return const FreshBuyerEmptyState(
        title: 'Ainda sem avaliações',
        message: 'As avaliações dos clientes aparecerão aqui.',
        icon: Icons.star_outline_rounded,
      );
    }
    return Container(
      padding: const EdgeInsets.all(AppAppearance.spacing20),
      decoration: BoxDecoration(
        color: FreshBuyerStorefrontTheme.card,
        borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.star_rounded,
            color: AppAppearance.colorFFFFB400,
            size: AppAppearance.layoutSize38,
          ),
          const SizedBox(width: AppAppearance.layoutSize12),
          Text(
            rating.toStringAsFixed(1),
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeDisplayHeading,
              fontWeight: AppAppearance.fontWeightExtraBold,
            ),
          ),
          const SizedBox(width: AppAppearance.layoutSize12),
          Expanded(
            child: Text(
              'Média de ${store.ratingCount} '
              '${store.ratingCount == 1 ? 'avaliação' : 'avaliações'}',
              style: const TextStyle(
                color: FreshBuyerStorefrontTheme.muted,
                fontWeight: AppAppearance.fontWeightSemiBold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _photosSlivers(BuildContext context, StoreData store) {
    final urls = <String>[];
    for (final url in [
      store.coverImage,
      store.heroImage,
      ...?_catalog?.products.map((product) => product.imageUrl),
    ]) {
      final resolved = _imageUrl(url);
      if (resolved != null && !urls.contains(resolved)) urls.add(resolved);
    }
    if (urls.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppAppearance.pageGutter(context),
              AppAppearance.spacing0,
              AppAppearance.pageGutter(context),
              AppAppearance.spacing28,
            ),
            child: FreshBuyerEmptyState(
              title: 'Nenhuma foto disponível',
              message: 'As fotos desta loja serão exibidas aqui.',
              icon: Icons.photo_library_outlined,
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          AppAppearance.pageGutter(context),
          AppAppearance.spacing0,
          AppAppearance.pageGutter(context),
          AppAppearance.spacing28,
        ),
        sliver: SliverGrid(
          delegate: SliverChildBuilderDelegate((context, index) {
            final width = (MediaQuery.sizeOf(context).width - 60) / 3;
            return ClipRRect(
              borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
              child: OptimizedNetworkImage.network(
                urls[index],
                width: width,
                height: width,
                cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const ColoredBox(
                  color: FreshBuyerStorefrontTheme.canvas,
                  child: Icon(Icons.broken_image_outlined),
                ),
              ),
            );
          }, childCount: urls.length),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
          ),
        ),
      ),
    ];
  }

  Widget _contactLinks(StoreData store) {
    final website = store.website ?? store.location.website;
    final instagram = store.instagram ?? store.location.instagram;
    final facebook = store.facebook ?? store.location.facebook;
    final links = <({String label, IconData icon, String? url})>[
      if (website?.trim().isNotEmpty == true)
        (label: 'Site', icon: Icons.language_rounded, url: website),
      if (instagram?.trim().isNotEmpty == true)
        (label: 'Instagram', icon: Icons.camera_alt_outlined, url: instagram),
      if (facebook?.trim().isNotEmpty == true)
        (label: 'Facebook', icon: Icons.facebook_rounded, url: facebook),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (_storePhone(store)?.trim().isNotEmpty == true)
          OutlinedButton.icon(
            onPressed: () => _openExternalLink(
              'https://wa.me/${_storePhone(store)!.replaceAll(RegExp(r'[^0-9]'), '')}',
            ),
            icon: const Icon(
              Icons.chat_bubble_outline_rounded,
              size: AppAppearance.layoutSize18,
            ),
            label: const Text('WhatsApp'),
          ),
        for (final link in links)
          OutlinedButton.icon(
            onPressed: () => _openExternalLink(link.url!),
            icon: Icon(link.icon, size: AppAppearance.layoutSize18),
            label: Text(link.label),
          ),
      ],
    );
  }

  Widget _storeActionsBar(StoreData store) {
    final canRequestQuote =
        _isStoreActive(store) && store.capabilities.contains('quotes');
    final canRequestEmergency =
        _isStoreActive(store) && store.capabilities.contains('emergency');

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_isStoreActive(store) &&
            (store.bookingEnabled || canRequestQuote || canRequestEmergency))
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(
              AppAppearance.spacing16,
              AppAppearance.spacing8,
              AppAppearance.spacing16,
              AppAppearance.spacing12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: AppAppearance.spacing8,
                  runSpacing: AppAppearance.spacing8,
                  alignment: WrapAlignment.center,
                  children: [
                    if (store.bookingEnabled)
                      FilledButton.icon(
                        onPressed: () => _scrollTo(_availabilitySectionKey),
                        icon: const Icon(Icons.calendar_month_rounded),
                        label: const Text('Agendar horário'),
                      ),
                    if (canRequestQuote)
                      OutlinedButton.icon(
                        onPressed: () => _openServiceRequest(store, 'QUOTE'),
                        icon: const Icon(Icons.request_quote_outlined),
                        label: const Text('Pedir orçamento'),
                      ),
                    if (canRequestEmergency)
                      FilledButton.icon(
                        onPressed: () =>
                            _openServiceRequest(store, 'EMERGENCY'),
                        icon: const Icon(Icons.emergency_outlined),
                        label: const Text('Urgente'),
                      ),
                  ],
                ),
                if (canRequestQuote || canRequestEmergency)
                  TextButton.icon(
                    onPressed: () => _openCustomerServiceRequests(store),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Acompanhar solicitações'),
                  ),
              ],
            ),
          ),
        if (FreshBuyerStorefrontTheme.isPharmacyType(store.type))
          _pharmacyNavigationBar(store)
        else
          Consumer<StoreCart?>(
            builder: (context, cart, _) {
              final hasCurrentStoreCart =
                  cart != null && !cart.isEmpty && cart.storeKey == store.id;
              return ClientSectionNavigationBar(
                currentLocation: '/loja',
                checkoutAction: hasCurrentStoreCart
                    ? StoreCartBar(
                        key: const ValueKey('store-cart-footer-action'),
                        storeKey: store.id,
                        storeSlug: store.slug,
                        deliveryEnabled: store.deliveryEnabled,
                        pickupEnabled: store.pickupEnabled,
                        tokenProvider: widget.tokenProvider,
                        compactFooter: true,
                        storeType: store.type,
                        brandColor: store.brandColor,
                      )
                    : null,
              );
            },
          ),
      ],
    );
  }

  Widget _pharmacyNavigationBar(StoreData store) => Consumer<StoreCart?>(
    builder: (context, cart, _) {
      final hasCurrentStoreCart =
          cart != null && !cart.isEmpty && cart.storeKey == store.id;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasCurrentStoreCart)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing16,
                AppAppearance.spacing8,
                AppAppearance.spacing16,
                AppAppearance.spacing4,
              ),
              child: StoreCartBar(
                key: const ValueKey('pharmacy-store-cart-footer-action'),
                storeKey: store.id,
                storeSlug: store.slug,
                deliveryEnabled: store.deliveryEnabled,
                pickupEnabled: store.pickupEnabled,
                tokenProvider: widget.tokenProvider,
                compactFooter: true,
                storeType: store.type,
                brandColor: store.brandColor,
              ),
            ),
          Container(
            decoration: const BoxDecoration(
              color: AppAppearance.paletteWhite,
              border: Border(
                top: BorderSide(color: AppAppearance.colorFFE7E3EB),
              ),
            ),
            child: SafeArea(
              top: false,
              child: NavigationBarTheme(
                data: NavigationBarThemeData(
                  height: AppAppearance.layoutSize72,
                  backgroundColor: AppAppearance.paletteWhite,
                  indicatorColor: Colors.transparent,
                  labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                  iconTheme: WidgetStateProperty.resolveWith((states) {
                    final selected = states.contains(WidgetState.selected);
                    return IconThemeData(
                      color: selected
                          ? _brandColor
                          : FreshBuyerStorefrontTheme.muted,
                      size: AppAppearance.layoutSize22,
                    );
                  }),
                  labelTextStyle: WidgetStateProperty.resolveWith((states) {
                    final selected = states.contains(WidgetState.selected);
                    return TextStyle(
                      color: selected
                          ? _brandColor
                          : FreshBuyerStorefrontTheme.muted,
                      fontSize: AppAppearance.fontSizeCaptionSmall,
                      fontWeight: selected
                          ? AppAppearance.fontWeightBold
                          : AppAppearance.fontWeightMedium,
                    );
                  }),
                ),
                child: NavigationBar(
                  key: const ValueKey('pharmacy-bottom-navigation'),
                  selectedIndex: _selectedPharmacyDestination,
                  onDestinationSelected: (index) =>
                      _onPharmacyDestinationSelected(index, store),
                  destinations: const [
                    NavigationDestination(
                      key: ValueKey('pharmacy-navigation-home'),
                      icon: FaIcon(FontAwesomeIcons.house),
                      label: 'Início',
                    ),
                    NavigationDestination(
                      key: ValueKey('pharmacy-navigation-categories'),
                      icon: FaIcon(FontAwesomeIcons.tableCellsLarge),
                      label: 'Categorias',
                    ),
                    NavigationDestination(
                      key: ValueKey('pharmacy-navigation-prescription'),
                      icon: FaIcon(FontAwesomeIcons.prescriptionBottleMedical),
                      tooltip: 'Enviar receita',
                      label: 'Receita',
                    ),
                    NavigationDestination(
                      key: ValueKey('pharmacy-navigation-cart'),
                      icon: FaIcon(FontAwesomeIcons.basketShopping),
                      label: 'Cesta',
                    ),
                    NavigationDestination(
                      key: ValueKey('pharmacy-navigation-profile'),
                      icon: FaIcon(FontAwesomeIcons.user),
                      label: 'Perfil',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  void _onPharmacyDestinationSelected(int index, StoreData store) {
    switch (index) {
      case 0:
        context.go('/client/home');
      case 1:
        setState(() => _selectedPharmacyDestination = index);
        _scrollTo(_pharmacyCategoriesKey);
      case 2:
        unawaited(_openPrescriptionRequest(store));
      case 3:
        context.push('/cart');
      case 4:
        context.go('/client/profile');
    }
  }

  Future<void> _openPrescriptionRequest(StoreData store) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PharmacyPrescriptionPage(
          storeService: _stores,
          storeId: store.id,
          storeName: store.name,
        ),
      ),
    );
  }

  Future<void> _openServiceRequest(StoreData store, String requestType) async {
    final categoryId = store.businessCategoryId;
    if (categoryId == null || categoryId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Este estabelecimento ainda não configurou os serviços.',
          ),
        ),
      );
      return;
    }
    final submitted = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => StoreServiceRequestPage(
          storeService: _stores,
          businessCategoryId: categoryId,
          businessCategoryName:
              store.businessCategoryName ?? store.categoryName ?? store.name,
          requestType: requestType,
          serviceCity: store.location.city,
          storeId: requestType == 'QUOTE' ? store.id : null,
          tokenProvider: widget.tokenProvider,
        ),
      ),
    );
    if (submitted == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Solicitação enviada. Sem cobrança antecipada.'),
        ),
      );
    }
  }

  Future<void> _openCustomerServiceRequests(StoreData store) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => StoreServiceRequestsPage(storeService: _stores),
      ),
    );
  }

  void _scrollTo(GlobalKey key) {
    setState(() => _selectedProfileTab = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = key.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeInOut,
          alignment: 0.1,
        );
      }
    });
  }

  Future<void> _shareStore(StoreData store) async {
    try {
      final url =
          '${ApiConfig.publicWebBaseUrl}/${Uri.encodeComponent(store.slug)}';
      await SharePlus.instance.share(
        ShareParams(text: 'Confira ${store.name}: $url'),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível compartilhar a loja: $error')),
      );
    }
  }

  Future<void> _openDirections(StoreData store) async {
    final lat = store.location.lat;
    final lng = store.location.lng;
    if (lat == null || lng == null) return;
    final uri = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': '$lat,$lng',
    });
    await _openExternalLink(uri.toString());
  }

  Future<void> _openExternalLink(String value) async {
    final uri = Uri.tryParse(value);
    if (uri == null) return;
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
          mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível abrir este link.')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível abrir este link: $error')),
      );
    }
  }

  Widget _categories(StoreData store) {
    final products = _catalog?.products ?? const <StoreProduct>[];
    final categories = _categoryOptions();
    final offers = products
        .where((product) {
          final original = product.compareAtPriceCents;
          return original != null && original > product.priceCents;
        })
        .take(5)
        .map(_catalogItem)
        .toList(growable: false);
    if (categories.isEmpty && offers.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (offers.isNotEmpty) ...[
          const SizedBox(height: AppAppearance.layoutSize20),
          const FreshBuyerSectionTitle('Ofertas especiais'),
          const SizedBox(height: AppAppearance.layoutSize10),
          FreshBuyerOfferCarousel(
            products: offers,
            onProductTap: (product) => _openProduct(store, product),
          ),
        ],
        if (categories.isNotEmpty) ...[
          const SizedBox(height: AppAppearance.layoutSize8),
          const FreshBuyerSectionTitle('Categorias'),
          const SizedBox(height: AppAppearance.layoutSize12),
          FreshBuyerCategoryCarousel(
            categories: categories,
            allImageUrl: _categoryImageUrls.values.firstOrNull?.firstOrNull,
            selected: _selectedCategory,
            onSelected: _selectCategory,
            includeAll: true,
            allLabel: 'Todos',
            useCircularImages: true,
          ),
        ],
      ],
    );
  }

  List<FreshBuyerCategoryOption> _categoryOptions() {
    final catalogCategories = _catalog?.categories ?? const <StoreCategory>[];
    return [
      for (final category in catalogCategories)
        if (category.name.trim().isNotEmpty && category.slug.trim().isNotEmpty)
          FreshBuyerCategoryOption(
            label: category.name.trim(),
            value: category.slug.trim(),
            imageUrl:
                _categoryImageUrls[category.id]?.firstOrNull ??
                _categoryImageUrls[category.slug]?.firstOrNull,
            imageUrls:
                _categoryImageUrls[category.id] ??
                _categoryImageUrls[category.slug] ??
                const [],
          ),
    ];
  }

  Map<String, List<String>> _categoryImages(StoreCatalogData catalog) {
    final images = <String, List<String>>{};
    for (final category in catalog.categories) {
      final categoryImages = <String>[];
      for (final product in catalog.products) {
        final belongsToCategory =
            product.categoryId == category.id ||
            (product.categoryId == null &&
                product.category?.trim().toLowerCase() ==
                    category.name.trim().toLowerCase());
        if (!belongsToCategory) continue;
        final imageUrl = _imageUrl(product.imageUrl);
        if (imageUrl == null) continue;
        if (!categoryImages.contains(imageUrl)) categoryImages.add(imageUrl);
      }
      if (categoryImages.isNotEmpty) {
        images[category.id] = categoryImages;
        images[category.slug] = categoryImages;
      }
    }
    return images;
  }

  void _selectCategory(String? slug) {
    final selectedSlug = slug == _selectedCategory ? null : slug;
    setState(() {
      _selectedCategory = selectedSlug;
      _productWindow.reset();
    });
    final catalogCategories = _catalog?.categories ?? const <StoreCategory>[];
    if (selectedSlug == null ||
        catalogCategories.any((category) => category.slug == selectedSlug)) {
      _loadCategory(selectedSlug);
    }
  }

  Widget _searchField(StoreData store) => Padding(
    padding: const EdgeInsets.only(top: AppAppearance.spacing12),
    child: FreshBuyerSearchField(
      controller: _searchController,
      query: _searchQuery,
      hint: store.searchHint?.trim().isNotEmpty == true
          ? store.searchHint!.trim()
          : _isFoodStore(store)
          ? 'Buscar no cardápio'
          : 'Buscar no catálogo',
      readOnly: true,
      onTap: () => _openSearch(store),
      onChanged: (value) => setState(() {
        _searchQuery = value;
        _productWindow.reset();
        _searchProductWindow.reset();
      }),
    ),
  );

  Future<void> _openSearch(StoreData store) async {
    final selected = await showFreshBuyerSearch<StoreProduct>(
      context: context,
      controller: _searchController,
      hint: store.searchHint?.trim().isNotEmpty == true
          ? store.searchHint!.trim()
          : _isFoodStore(store)
          ? 'Buscar no cardápio'
          : 'Buscar produtos',
      onChanged: (query) async {
        if (!mounted) return;
        final categories = _catalog?.categories ?? store.categories;
        final reloadAllCategories =
            _selectedCategory != null &&
            categories.any((category) => category.slug == _selectedCategory);
        setState(() {
          _searchQuery = query;
          _selectedCategory = null;
          _productWindow.reset();
          _searchProductWindow.reset();
        });
        if (reloadAllCategories) await _loadCategory(null);
      },
      resultsBuilder: (context, query, _) =>
          _searchResults(store, context, query),
    );
    if (selected != null) _openProduct(store, _catalogItem(selected));
  }

  Widget _searchResults(StoreData store, BuildContext context, String query) {
    final products = _matchingProducts(store, query);
    if (products.isEmpty) {
      return FreshBuyerEmptyState(
        title: query.trim().isEmpty
            ? (_isFoodStore(store) ? 'Cardápio vazio' : 'Catálogo vazio')
            : _isFoodStore(store)
            ? 'Nenhum item encontrado'
            : 'Nenhum produto encontrado',
        message: query.trim().isEmpty
            ? _isFoodStore(store)
                  ? 'Esta loja ainda não publicou itens no cardápio.'
                  : 'Esta loja ainda não cadastrou produtos.'
            : 'Tente outra busca.',
        icon: Icons.search_off_rounded,
      );
    }

    return ListView.separated(
      controller: _searchResultsScrollController,
      padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing8),
      itemCount: _searchProductWindow.countFor(products.length),
      separatorBuilder: (_, _) =>
          const Divider(height: AppAppearance.layoutSize1, indent: 76),
      itemBuilder: (context, index) {
        final product = products[index];
        final imageUrl = _imageUrl(product.imageUrl);
        final price = formatStorePrice(product.priceCents);
        return ListTile(
          minVerticalPadding: 12,
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(AppAppearance.radiusSmall),
            child: SizedBox(
              width: AppAppearance.layoutSize52,
              height: AppAppearance.layoutSize52,
              child: StorefrontProductImage(
                productName: product.name,
                category: product.category ?? '',
                imageUrl: imageUrl,
              ),
            ),
          ),
          title: Text(
            product.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: AppAppearance.fontWeightBold),
          ),
          subtitle: Text(
            [
              product.category,
              price,
            ].where((value) => value?.trim().isNotEmpty == true).join(' • '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: _favoriteProductIds.contains(product.id)
                    ? 'Remover produto dos favoritos'
                    : 'Favoritar produto',
                onPressed:
                    !_isStoreActive(store) ||
                        _savingProductFavoriteIds.contains(product.id)
                    ? null
                    : () => _toggleProductFavorite(product.id),
                icon: Icon(
                  _favoriteProductIds.contains(product.id)
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: _favoriteProductIds.contains(product.id)
                      ? AppAppearance.palettePink
                      : null,
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
          onTap: () => Navigator.of(context).pop(product),
        );
      },
    );
  }

  Future<void> _loadCategory(String? slug) async {
    try {
      final catalog = await _stores.getCatalog(widget.slug, category: slug);
      if (mounted) {
        setState(() {
          _catalog = catalog;
        });
      }
    } catch (error, stack) {
      AppLogger.warn(
        'BackendStorefrontPage',
        'Falha ao filtrar catálogo: $error',
        error: error,
        stack: stack,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível filtrar o catálogo.')),
      );
    }
  }

  List<Widget> _productSlivers(BuildContext context, StoreData store) {
    final query = _searchQuery.trim().toLowerCase();
    final products = _matchingProducts(store, _searchQuery);
    final hasProducts = _catalog?.products.isNotEmpty ?? false;
    final featured = query.isEmpty
        ? products.where((product) => product.featured).toList()
        : const <StoreProduct>[];
    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.pageGutter(context),
            AppAppearance.spacing0,
            AppAppearance.pageGutter(context),
            AppAppearance.spacing14,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                key: _catalogSectionKey,
                height: AppAppearance.layoutSize0,
              ),
              if (hasProducts) _categories(store),
              if (featured.isNotEmpty) ...[
                const FreshBuyerSectionTitle('Destaques da loja'),
                const SizedBox(height: AppAppearance.layoutSize14),
                SizedBox(
                  height: AppAppearance.layoutSize312,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: _productWindow.countFor(featured.length),
                    itemBuilder: (context, index) => Padding(
                      padding: const EdgeInsets.only(
                        right: AppAppearance.spacing14,
                      ),
                      child: SizedBox(
                        width: AppAppearance.layoutSize176,
                        child: _productCard(
                          store,
                          featured[index],
                          exposureKey: 'featured-${featured[index].id}',
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize24),
              ],
              if (hasProducts)
                FreshBuyerSectionTitle(
                  _catalogTabLabel(store),
                  trailing:
                      '${products.length} '
                      '${products.length == 1 ? 'item' : 'itens'}',
                ),
              if (hasProducts && products.isEmpty)
                _emptySection(
                  title: _isFoodStore(store)
                      ? 'Nenhum item encontrado'
                      : 'Nenhum produto encontrado',
                  message:
                      'Tente outra busca ou escolha uma categoria diferente.',
                  icon: Icons.search_off_rounded,
                ),
              if (!hasProducts && !store.bookingEnabled)
                _emptySection(
                  title: _isFoodStore(store)
                      ? 'Cardápio ainda não disponível'
                      : 'Catálogo ainda não disponível',
                  message: _isFoodStore(store)
                      ? 'Esta loja ainda não publicou itens no cardápio.'
                      : 'Esta loja ainda não publicou produtos ou serviços.',
                  icon: storefrontCategoryIcon(store.type),
                ),
            ],
          ),
        ),
      ),
      if (products.isNotEmpty)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.pageGutter(context),
            AppAppearance.spacing0,
            AppAppearance.pageGutter(context),
            AppAppearance.spacing24,
          ),
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) {
              const columns = 2;
              const crossAxisSpacing = 16.0;
              final cardWidth =
                  (constraints.crossAxisExtent -
                      crossAxisSpacing * (columns - 1)) /
                  columns;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _productCard(
                    store,
                    products[index],
                    exposureKey: 'catalog-${products[index].id}',
                  ),
                  childCount: _productWindow.countFor(products.length),
                ),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: crossAxisSpacing,
                  mainAxisSpacing: 20,
                  mainAxisExtent: (cardWidth / 1.4 + 190)
                      .clamp(300, 600)
                      .toDouble(),
                ),
              );
            },
          ),
        ),
    ];
    if (store.bookingEnabled) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppAppearance.pageGutter(context),
              AppAppearance.spacing0,
              AppAppearance.pageGutter(context),
              AppAppearance.spacing24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _services(store),
                const SizedBox(height: AppAppearance.layoutSize8),
                Container(
                  key: _availabilitySectionKey,
                  child: _availabilitySection(store),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return slivers;
  }

  List<StoreProduct> _matchingProducts(StoreData store, String query) {
    final normalizedQuery = query.trim().toLowerCase();
    final catalogCategories = _catalog?.categories ?? const <StoreCategory>[];
    final availableCategories = catalogCategories.isNotEmpty
        ? catalogCategories
        : store.categories;
    final localCategory =
        _selectedCategory != null &&
        !availableCategories.any(
          (category) => category.slug == _selectedCategory,
        );
    return (_catalog?.products ?? const <StoreProduct>[])
        .where(
          (product) =>
              (normalizedQuery.isEmpty ||
                  [
                    if (store.searchFields.contains('name')) product.name,
                    if (store.searchFields.contains('description'))
                      product.description,
                    if (store.searchFields.contains('category'))
                      product.category ?? '',
                  ].join(' ').toLowerCase().contains(normalizedQuery)) &&
              (!localCategory ||
                  product.categoryId == _selectedCategory ||
                  product.category == _selectedCategory),
        )
        .toList(growable: false);
  }

  Widget _productCard(
    StoreData store,
    StoreProduct product, {
    required String exposureKey,
  }) {
    final catalogItem = _catalogItem(product);
    final isPharmacy = FreshBuyerStorefrontTheme.isPharmacyType(store.type);
    final isFavorite = _favoriteProductIds.contains(product.id);
    final saving = _savingProductFavoriteIds.contains(product.id);
    final card = Stack(
      children: [
        Positioned.fill(
          child: FreshBuyerProductCard(
            product: catalogItem,
            onTap: () => _openProduct(store, catalogItem),
            actionIcon: isPharmacy ? Icons.shopping_bag_outlined : null,
            actionColor: isPharmacy ? _brandColor : null,
            actionLabel: isPharmacy ? 'Ver produto' : null,
          ),
        ),
        Positioned(
          top: 6,
          right: 6,
          child: _isStoreActive(store)
              ? Material(
                  color: AppAppearance.paletteWhite,
                  shape: const CircleBorder(),
                  elevation: AppAppearance.layoutSize2,
                  child: SizedBox(
                    width: AppAppearance.layoutSize48,
                    height: AppAppearance.layoutSize48,
                    child: IconButton(
                      tooltip: isFavorite
                          ? 'Remover produto dos favoritos'
                          : 'Favoritar produto',
                      onPressed: saving
                          ? null
                          : () => _toggleProductFavorite(product.id),
                      icon: saving
                          ? const SizedBox(
                              width: AppAppearance.layoutSize18,
                              height: AppAppearance.layoutSize18,
                              child: CircularProgressIndicator(
                                strokeWidth: AppAppearance.layoutSize2,
                              ),
                            )
                          : Icon(
                              isFavorite
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: isFavorite
                                  ? AppAppearance.palettePink
                                  : null,
                            ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
    final promotionId = product.promotionId;
    if (promotionId == null) return card;
    return VisibilityDetector(
      key: ValueKey('promotion-impression-$exposureKey'),
      onVisibilityChanged: (info) {
        if (info.visibleFraction >= 0.5 &&
            _promotionViewsRecorded.add(promotionId)) {
          unawaited(_recordPromotionEvent(store.slug, promotionId, 'VIEW'));
        }
      },
      child: card,
    );
  }

  PlaceCatalogItem _catalogItem(StoreProduct product) => PlaceCatalogItem(
    productKey: product.id,
    name: product.name,
    description: product.description,
    image: _imageUrl(product.imageUrl) ?? '',
    price: formatStorePrice(product.priceCents),
    priceOriginal: product.compareAtPriceCents == null
        ? null
        : formatStorePrice(product.compareAtPriceCents!),
    priceCents: product.priceCents,
    featured: product.featured,
    promotionId: product.promotionId,
    ratingAvg: product.ratingAvg,
    ratingCount: product.ratingCount,
    category: product.category ?? 'Outros',
    media: product.media,
  );

  Future<void> _toggleStoreFavorite() async {
    final nextFavorite = !_isFavoriteStore;
    setState(() => _savingStoreFavorite = true);
    try {
      await _stores.setStoreFavorite(
        storeId: _store!.id,
        favorite: nextFavorite,
      );
      if (mounted) setState(() => _isFavoriteStore = nextFavorite);
    } catch (error, stack) {
      AppLogger.warn(
        'BackendStorefrontPage',
        'Não foi possível atualizar o favorito da loja.',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível atualizar favorito: $error'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingStoreFavorite = false);
    }
  }

  Future<void> _toggleProductFavorite(String productId) async {
    final nextFavorite = !_favoriteProductIds.contains(productId);
    setState(() => _savingProductFavoriteIds.add(productId));
    try {
      await _stores.setProductFavorite(
        productId: productId,
        favorite: nextFavorite,
      );
      if (mounted) {
        setState(() {
          if (nextFavorite) {
            _favoriteProductIds.add(productId);
          } else {
            _favoriteProductIds.remove(productId);
          }
        });
      }
    } catch (error, stack) {
      AppLogger.warn(
        'BackendStorefrontPage',
        'Não foi possível atualizar o favorito do produto.',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível atualizar favorito: $error'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _savingProductFavoriteIds.remove(productId));
      }
    }
  }

  String? _storePhone(StoreData store) =>
      store.whatsapp ?? store.location.whatsapp ?? store.location.phone;

  bool _isStoreActive(StoreData store) =>
      store.status.trim().toLowerCase() == 'active';

  String? _storeImageUrl(StoreData store) {
    for (final image in [
      store.coverImage,
      store.heroImage,
      ...?_catalog?.products.map((product) => product.imageUrl),
    ]) {
      final resolved = _imageUrl(image);
      if (resolved != null) return resolved;
    }
    return null;
  }

  void _openProduct(
    StoreData store,
    PlaceCatalogItem product, {
    bool replaceCurrentRoute = false,
  }) {
    final promotionId = product.promotionId;
    if (promotionId != null) {
      unawaited(_recordPromotionEvent(store.slug, promotionId, 'CLICK'));
    }
    final route = MaterialPageRoute<void>(
      builder: (_) => StoreProductPage(
        product: product,
        storeKey: store.id,
        storeSlug: store.slug,
        storeName: store.name,
        storePhone: _storePhone(store),
        storeType: store.type,
        storeBrandColor: store.brandColor,
        foodMenuStore: _isFoodStore(store),
        storeOpenNow: store.openNow,
        storeOpeningHours: store.openingHours,
        deliveryEnabled: store.deliveryEnabled,
        pickupEnabled: store.pickupEnabled,
        storeService: _stores,
        readOnly: !_isStoreActive(store),
        isFavorite: _favoriteProductIds.contains(product.productKey),
        onFavoriteChanged: (productId, favorite) async {
          if (_favoriteProductIds.contains(productId) == favorite) return true;
          await _toggleProductFavorite(productId);
          return _favoriteProductIds.contains(productId) == favorite;
        },
      ),
    );
    final navigator = Navigator.of(context);
    if (replaceCurrentRoute) {
      navigator.pushReplacement(route);
    } else {
      navigator.push(route);
    }
  }

  Future<void> _recordPromotionEvent(
    String slug,
    String promotionId,
    String eventType,
  ) async {
    try {
      await _stores.recordPromotionEvent(
        slug: slug,
        promotionId: promotionId,
        eventType: eventType,
      );
    } catch (error, stack) {
      AppLogger.warn(
        'BackendStorefrontPage',
        'Não foi possível registrar a interação da promoção.',
        error: error,
        stack: stack,
      );
    }
  }

  Widget _services(StoreData store) {
    final services = _catalog?.services ?? const <StoreOffering>[];
    if (services.isEmpty) {
      return _emptySection(
        title: 'Serviços',
        message: 'Esta loja ainda não cadastrou serviços.',
        icon: Icons.event_busy_rounded,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Serviços e profissionais'),
        for (final service in services) _serviceCard(service),
      ],
    );
  }

  Widget _serviceCard(StoreOffering service) {
    final imageUrl = _imageUrl(service.professional?.photoUrl);
    return Card(
      child: ListTile(
        leading: ClipOval(
          child: SizedBox(
            width: AppAppearance.layoutSize48,
            height: AppAppearance.layoutSize48,
            child: imageUrl == null
                ? const ColoredBox(
                    color: FreshBuyerStorefrontTheme.canvas,
                    child: Icon(Icons.spa_outlined),
                  )
                : OptimizedNetworkImage.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    cacheWidth: 144,
                    errorBuilder: (_, _, _) => const ColoredBox(
                      color: FreshBuyerStorefrontTheme.canvas,
                      child: Icon(Icons.spa_outlined),
                    ),
                  ),
          ),
        ),
        title: Text(
          service.name,
          style: const TextStyle(fontWeight: AppAppearance.fontWeightExtraBold),
        ),
        subtitle: Text(
          [
            ?service.professional?.name,
            '${service.durationMinutes} min',
            if (service.description.isNotEmpty) service.description,
          ].join(' • '),
        ),
        trailing: Text(
          formatStorePrice(service.priceCents),
          style: const TextStyle(fontWeight: AppAppearance.fontWeightExtraBold),
        ),
      ),
    );
  }

  Widget _availabilitySection(StoreData store) {
    if (!store.bookingEnabled) return const SizedBox.shrink();
    final canBook = _isStoreActive(store);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Horários disponíveis'),
        if (!canBook)
          const Padding(
            padding: EdgeInsets.only(bottom: AppAppearance.spacing8),
            child: Text(
              'A agenda está disponível apenas para consulta nesta loja.',
              style: TextStyle(color: FreshBuyerStorefrontTheme.muted),
            ),
          ),
        adaptiveDateTimeField(
          context: context,
          label: 'Data',
          value: _dateLabel(_availabilityDate),
          icon: Icons.calendar_today_rounded,
          onTap: _pickAvailabilityDate,
          enabled: !_loadingAvailability,
          nonAndroidField: OutlinedButton.icon(
            onPressed: _loadingAvailability ? null : _pickAvailabilityDate,
            icon: const Icon(Icons.calendar_today_rounded),
            label: Text(_dateLabel(_availabilityDate)),
          ),
        ),
        if (_loadingAvailability)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppAppearance.spacing12),
            child: Wrap(
              spacing: AppAppearance.spacing8,
              runSpacing: AppAppearance.spacing8,
              children: [
                Skeleton(
                  width: 76,
                  height: 40,
                  borderRadius: BorderRadius.all(
                    Radius.circular(AppAppearance.radiusPill),
                  ),
                ),
                Skeleton(
                  width: 76,
                  height: 40,
                  borderRadius: BorderRadius.all(
                    Radius.circular(AppAppearance.radiusPill),
                  ),
                ),
                Skeleton(
                  width: 76,
                  height: 40,
                  borderRadius: BorderRadius.all(
                    Radius.circular(AppAppearance.radiusPill),
                  ),
                ),
                Skeleton(
                  width: 76,
                  height: 40,
                  borderRadius: BorderRadius.all(
                    Radius.circular(AppAppearance.radiusPill),
                  ),
                ),
              ],
            ),
          )
        else if (_availabilityError != null)
          _emptySection(
            title: 'Agenda indisponível',
            message: 'Não foi possível carregar os horários. Tente novamente.',
            icon: Icons.cloud_off_rounded,
            action: TextButton(
              onPressed: () => _loadAvailability(_availabilityDate),
              child: const Text('Tentar novamente'),
            ),
          )
        else if (_availability.isEmpty)
          _emptySection(
            title: 'Sem horários neste dia',
            message: 'Escolha outra data para consultar a agenda.',
            icon: Icons.event_busy_rounded,
          )
        else
          for (final slot in _availability)
            Card(
              child: ListTile(
                leading: const Icon(Icons.access_time_rounded),
                title: Text(
                  '${slot.startTime} – ${slot.endTime}',
                  style: const TextStyle(
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
                subtitle: Text(
                  [?slot.serviceName, ?slot.professional?.name].join(' • '),
                ),
                trailing: Icon(
                  canBook && slot.status == 'AVAILABLE'
                      ? Icons.calendar_month_rounded
                      : Icons.visibility_outlined,
                ),
                onTap: canBook && slot.status == 'AVAILABLE'
                    ? () => _requestAppointment(store, slot)
                    : null,
              ),
            ),
        _customerAppointmentSection(store),
      ],
    );
  }

  Future<void> _pickAvailabilityDate() async {
    final picked = await showAppDatePicker(
      context: context,
      initialDate: _availabilityDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 90)),
    );
    if (picked != null) await _loadAvailability(picked);
  }

  Future<void> _requestAppointment(
    StoreData store,
    StoreAvailabilitySlot slot,
  ) async {
    if (!_isStoreActive(store)) return;
    final noteController = TextEditingController();
    final note = await showAppFullscreenModal<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Agendar horário'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${slot.serviceName ?? 'Atendimento'} · '
              '${_dateLabel(slot.date ?? _availabilityDate)} às ${slot.startTime}',
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
            TextField(
              controller: noteController,
              maxLength: 500,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Observação (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
            const Text(
              'O horário será confirmado automaticamente se ainda estiver disponível.',
              style: TextStyle(color: FreshBuyerStorefrontTheme.muted),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, noteController.text),
            child: const Text('Confirmar agendamento'),
          ),
        ],
      ),
    );
    noteController.dispose();
    if (note == null || !mounted) return;
    try {
      final appointment = await _stores.requestStoreAppointment(
        slug: store.slug,
        slotId: slot.id,
        customerNote: note,
      );
      if (!mounted) return;
      setState(() {
        _customerAppointments = [
          appointment,
          ..._customerAppointments.where((item) => item.id != appointment.id),
        ];
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            appointment.status == 'CONFIRMED'
                ? 'Agendamento confirmado.'
                : 'Solicitação enviada. Aguarde a confirmação da loja.',
          ),
        ),
      );
      await _loadAvailability(_availabilityDate);
    } catch (error, stack) {
      AppLogger.error(
        'BackendStorefrontPage',
        'Não foi possível solicitar o agendamento.',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is StoreApiException
                  ? error.message
                  : 'Não foi possível solicitar o horário. Tente novamente.',
            ),
          ),
        );
      }
    }
  }

  Widget _customerAppointmentSection(StoreData store) {
    final appointments = _customerAppointments
        .where((appointment) => appointment.storeId == store.id)
        .toList(growable: false);
    if (appointments.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Meus agendamentos'),
        for (final appointment in appointments)
          Card(
            child: ListTile(
              leading: Icon(
                appointment.status == 'CONFIRMED'
                    ? Icons.event_available_rounded
                    : appointment.status == 'REJECTED'
                    ? Icons.event_busy_rounded
                    : Icons.hourglass_top_rounded,
                color: _brandColor,
              ),
              title: Text(
                '${appointment.serviceName} · ${_appointmentStatusLabel(appointment.status)}',
                style: const TextStyle(
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
              subtitle: Text(
                '${_dateLabel(appointment.date)} às ${appointment.startTime}'
                '${appointment.merchantNote == null ? '' : '\n${appointment.merchantNote}'}',
              ),
              trailing:
                  appointment.status == 'PENDING' ||
                      appointment.status == 'CONFIRMED'
                  ? IconButton(
                      tooltip: 'Cancelar solicitação',
                      onPressed: () => _cancelAppointment(appointment),
                      icon: const Icon(Icons.close_rounded),
                    )
                  : null,
            ),
          ),
      ],
    );
  }

  Future<void> _cancelAppointment(StoreAppointment appointment) async {
    final confirmed = await showAppConfirmationDialog(
      context: context,
      title: 'Cancelar agendamento?',
      message: 'A loja poderá liberar esse horário para outra pessoa.',
      confirmLabel: 'Cancelar agendamento',
      isDestructive: true,
    );
    if (confirmed != true || !mounted) return;
    try {
      await _stores.cancelCustomerStoreAppointment(appointment.id);
      if (!mounted) return;
      setState(() {
        _customerAppointments = [
          for (final item in _customerAppointments)
            if (item.id == appointment.id)
              StoreAppointment(
                id: item.id,
                storeId: item.storeId,
                storeName: item.storeName,
                serviceName: item.serviceName,
                date: item.date,
                startTime: item.startTime,
                endTime: item.endTime,
                status: 'CANCELLED',
                professionalName: item.professionalName,
                priceCents: item.priceCents,
                durationMinutes: item.durationMinutes,
                customerNote: item.customerNote,
                merchantNote: item.merchantNote,
              )
            else
              item,
        ];
      });
      await _loadAvailability(_availabilityDate);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is StoreApiException
                ? error.message
                : 'Não foi possível cancelar o agendamento.',
          ),
        ),
      );
    }
  }

  String _appointmentStatusLabel(String status) => switch (status) {
    'PENDING' => 'Aguardando aprovação',
    'CONFIRMED' => 'Confirmado',
    'REJECTED' => 'Recusado',
    'CANCELLED' => 'Cancelado',
    'COMPLETED' => 'Concluído',
    _ => status,
  };

  Widget _emptySection({
    required String title,
    required String message,
    required IconData icon,
    Widget? action,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing14),
    child: Container(
      padding: const EdgeInsets.all(AppAppearance.spacing20),
      decoration: BoxDecoration(
        color: FreshBuyerStorefrontTheme.canvas,
        borderRadius: BorderRadius.circular(AppAppearance.radiusDialog),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(title),
          Row(
            children: [
              Icon(icon, color: FreshBuyerStorefrontTheme.muted),
              const SizedBox(width: AppAppearance.layoutSize8),
              Expanded(child: Text(message)),
              ?action,
            ],
          ),
        ],
      ),
    ),
  );

  Widget _sectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(
      top: AppAppearance.spacing18,
      bottom: AppAppearance.spacing8,
    ),
    child: FreshBuyerSectionTitle(title),
  );

  String? _imageUrl(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final uri = Uri.tryParse(value);
    if (uri == null) return null;
    if (uri.hasScheme) return uri.toString();
    return Uri.parse(ApiConfig.baseUrl).resolve(value).toString();
  }

  String _dateLabel(DateTime? date) {
    if (date == null) return 'Data indisponível';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }
}

class _StoreBadge extends StatelessWidget {
  const _StoreBadge({
    required this.icon,
    required this.label,
    required this.brandColor,
    this.positive = false,
  });

  final IconData icon;
  final String label;
  final Color brandColor;
  final bool positive;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: FreshBuyerStorefrontTheme.canvas,
      borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
      border: Border.all(
        color: (positive ? FreshBuyerStorefrontTheme.positive : brandColor)
            .withValues(alpha: 0.12),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppAppearance.spacing10,
        vertical: AppAppearance.spacing7,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: AppAppearance.layoutSize16,
            color: positive ? FreshBuyerStorefrontTheme.positive : brandColor,
          ),
          const SizedBox(width: AppAppearance.layoutSize5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: FreshBuyerStorefrontTheme.ink,
                fontSize: AppAppearance.fontSizeCaption,
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _StoreProfileAction extends StatelessWidget {
  const _StoreProfileAction({
    required this.label,
    required this.icon,
    required this.onTap,
    required this.brandColor,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final Color brandColor;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
    child: SizedBox(
      height: AppAppearance.layoutSize74,
      child: AppButtonContent(
        leading: Container(
          width: AppAppearance.layoutSize42,
          height: AppAppearance.layoutSize42,
          decoration: const BoxDecoration(
            color: FreshBuyerStorefrontTheme.canvas,
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            size: AppAppearance.layoutSize20,
            color: brandColor,
          ),
        ),
        label: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: FreshBuyerStorefrontTheme.muted,
            fontSize: AppAppearance.fontSizeCaption,
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
        gap: AppAppearance.spacing4,
        expandLabel: true,
      ),
    ),
  );
}
