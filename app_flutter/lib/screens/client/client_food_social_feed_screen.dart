import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../constants/api_config.dart';
import '../../modules/media/media_selection_service.dart';
import '../../models/store.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/chat_moderation.dart';
import '../../services/dish_illustration_service.dart';
import '../../services/store_service.dart';
import '../../theme/app_appearance.dart';
import '../../utils/address_format.dart';
import '../../utils/app_logger.dart';
import '../../utils/avatar_image.dart';
import '../../utils/known_place_profile_image.dart';
import '../../widgets/backend_storefront_page.dart';
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/hours_section.dart';
import '../../widgets/fresh_buyer_storefront_widgets.dart';
import '../../widgets/optimized_network_image.dart';
import 'client_store_ordering_screen.dart';

enum _FoodFeedFilter { forYou, featured, newest, nearby }

List<String> _profileImageUrls(Iterable<String?> candidates) {
  final urls = <String>[];
  final seen = <String>{};
  for (final candidate in candidates) {
    final value = candidate?.trim();
    if (value == null || value.isEmpty) continue;
    final uri = Uri.tryParse(value);
    final url = uri?.hasScheme == true
        ? value
        : Uri.parse(ApiConfig.baseUrl).resolve(value).toString();
    if (seen.add(url)) urls.add(url);
  }
  return urls;
}

List<StoreCategory> _orderedActiveCategories(
  Iterable<StoreCategory> categories,
) {
  final active = categories
      .where(
        (category) =>
            category.active &&
            category.name.trim().isNotEmpty &&
            category.slug.trim().isNotEmpty,
      )
      .toList();
  active.sort((left, right) => left.order.compareTo(right.order));
  return active;
}

Map<String, List<String>> _categoryProductImageUrls(
  StoreCatalogData catalog,
  Iterable<StoreCategory> categories,
) {
  final images = <String, List<String>>{};
  for (final category in categories) {
    final categoryImages = <String?>[];
    for (final product in catalog.products) {
      final belongsToCategory =
          product.categoryId == category.id ||
          (product.categoryId == null &&
              product.category?.trim().toLowerCase() ==
                  category.name.trim().toLowerCase());
      if (!belongsToCategory) continue;
      categoryImages
        ..add(product.imageUrl)
        ..addAll(
          product.media
              .where((media) => !media.isVideo)
              .map((media) => media.url),
        );
    }
    final imageUrls = _profileImageUrls(categoryImages);
    if (imageUrls.isEmpty) continue;
    images[category.id] = imageUrls;
    images[category.slug] = imageUrls;
  }
  return images;
}

String _restaurantProfileAddress(StoreLocation location) {
  final formatted = normalizeAddressText(
    location.address,
    includePlaceName: false,
  );
  final parts = formatted
      .split(',')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isNotEmpty && RegExp(r'^\d{5}-?\d{3}$').hasMatch(parts.last)) {
    parts.removeLast();
  }
  final city = location.city?.trim().toLowerCase();
  final state = location.state?.trim().toLowerCase();
  parts.removeWhere((part) {
    final value = part.toLowerCase();
    return value == 'brasil' ||
        value == city ||
        value == state ||
        (city != null &&
            state != null &&
            (value == '$city $state' || value == '$city - $state'));
  });
  var address = parts.join(', ');
  final neighborhood = location.neighborhood?.trim();
  if (neighborhood != null &&
      neighborhood.isNotEmpty &&
      !address.toLowerCase().contains(neighborhood.toLowerCase())) {
    address = address.isEmpty ? neighborhood : '$address - $neighborhood';
  }
  return address;
}

class ClientFoodSocialFeedScreen extends StatefulWidget {
  const ClientFoodSocialFeedScreen({
    super.key,
    this.locationProvider,
    this.illustrationService,
    this.storeService,
    this.restaurantPlaceId,
    this.restaurantName,
    this.restaurantStore,
    this.initialProductId,
  });

  final LocationProvider? locationProvider;
  final DishIllustrationService? illustrationService;
  final StoreService? storeService;
  final String? restaurantPlaceId;
  final String? restaurantName;
  final StoreData? restaurantStore;
  final String? initialProductId;

  @override
  State<ClientFoodSocialFeedScreen> createState() =>
      _ClientFoodSocialFeedScreenState();
}

class _ClientFoodSocialFeedScreenState
    extends State<ClientFoodSocialFeedScreen> {
  static const _fallbackLat = -5.5266;
  static const _fallbackLng = -47.4777;

  final _scrollController = ScrollController();
  final _restaurantDishSearchController = TextEditingController();
  late final LocationProvider _location;
  late final StoreService _stores;
  late final bool _ownsLocation;
  late final bool _ownsStoreService;
  List<StoreFoodSocialFeedItem> _items = const [];
  Future<void>? _locationInitialization;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _usingFallbackLocation = true;
  String? _error;
  String? _nearbyRestaurantsError;
  bool _loadingNearbyRestaurants = false;
  bool _restaurantDishSearchActive = false;
  String? _selectedRestaurantCategorySlug;
  List<StoreData> _nearbyRestaurants = const [];
  _FoodFeedFilter _selectedFeedFilter = _FoodFeedFilter.forYou;
  List<StoreCategory> _profileCategories = const [];
  Map<String, List<String>> _profileCategoryImageUrls = const {};
  String? _profileCategoryStoreSlug;
  String _restaurantDishQuery = '';
  double _lat = _fallbackLat;
  double _lng = _fallbackLng;
  int _nextOffset = 0;
  int _request = 0;
  final Set<String> _savingLikes = {};

  @override
  void initState() {
    super.initState();
    final sharedLocation = context.read<LocationProvider?>();
    _ownsLocation = widget.locationProvider == null && sharedLocation == null;
    _location = widget.locationProvider ?? sharedLocation ?? LocationProvider();
    _ownsStoreService = widget.storeService == null;
    _stores =
        widget.storeService ??
        StoreService(tokenProvider: () => context.read<AuthProvider>().token);
    _scrollController.addListener(_loadMoreWhenNearEnd);
    // Inicia o carregamento imediatamente para que o primeiro frame já tenha
    // um ciclo de dados associado. Deixar esta chamada apenas no callback de
    // pós-frame permite que pumpAndSettle encerre antes da requisição começar.
    if (widget.restaurantPlaceId == null) {
      _locationInitialization = _locate();
    }
    unawaited(_load());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.restaurantPlaceId != null && widget.restaurantStore != null) {
        unawaited(_loadRestaurantCategories(widget.restaurantStore!));
      }
      if (widget.initialProductId != null && widget.restaurantStore != null) {
        _openInitialProduct();
      }
    });
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_loadMoreWhenNearEnd)
      ..dispose();
    _restaurantDishSearchController.dispose();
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
    } catch (error) {
      _usingFallbackLocation = true;
      AppLogger.warn('FoodSocialFeed', 'Localização indisponível: $error');
    }
  }

  Future<void> _loadRestaurantCategories(StoreData store) async {
    final slug = store.slug.trim();
    if (slug.isEmpty || _profileCategoryStoreSlug == slug) return;
    _profileCategoryStoreSlug = slug;
    final existingCategories = _orderedActiveCategories(store.categories);
    if (existingCategories.isNotEmpty) {
      if (mounted) setState(() => _profileCategories = existingCategories);
      if (existingCategories.every(
        (category) => category.imageUrl?.trim().isNotEmpty == true,
      )) {
        return;
      }
    }

    try {
      final catalog = await _stores.getCatalog(slug);
      if (!mounted) return;
      final catalogCategories = _orderedActiveCategories(catalog.categories);
      final categories = catalogCategories.isEmpty
          ? existingCategories
          : catalogCategories;
      setState(() {
        _profileCategories = categories;
        _profileCategoryImageUrls = _categoryProductImageUrls(
          catalog,
          categories,
        );
      });
    } catch (error, stack) {
      AppLogger.warn(
        'FoodSocialFeed',
        'Não foi possível carregar as categorias do restaurante.',
        error: error,
        stack: stack,
      );
    }
  }

  Future<void> _loadNearbyRestaurants() async {
    if (!mounted || _loadingNearbyRestaurants) return;
    setState(() {
      _loadingNearbyRestaurants = true;
      _nearbyRestaurantsError = null;
    });
    try {
      final page = await _stores.searchExplorePlaces(
        lat: _lat,
        lng: _lng,
        type: 'food',
        limit: 10,
      );
      if (!mounted) return;
      setState(() {
        _nearbyRestaurants = page.stores;
        _loadingNearbyRestaurants = false;
      });
    } catch (error, stack) {
      AppLogger.warn(
        'FoodSocialFeed',
        'Não foi possível carregar os restaurantes próximos.',
        error: error,
        stack: stack,
      );
      if (!mounted) return;
      setState(() {
        _nearbyRestaurantsError =
            'Não foi possível carregar os restaurantes próximos.';
        _loadingNearbyRestaurants = false;
      });
    }
  }

  Future<void> _load({bool append = false}) async {
    if (!mounted ||
        _loadingMore ||
        (!append && _loading && _items.isNotEmpty)) {
      return;
    }
    final request = ++_request;
    setState(() {
      if (append) {
        _loadingMore = true;
      } else {
        _loading = true;
        _error = null;
      }
    });

    try {
      if (widget.restaurantPlaceId == null) {
        await (_locationInitialization ??= _locate());
        if (!append) unawaited(_loadNearbyRestaurants());
      }
      final page = await _stores.getFoodSocialFeed(
        lat: _lat,
        lng: _lng,
        limit: 20,
        offset: append ? _nextOffset : 0,
        placeId: widget.restaurantPlaceId,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _items = append ? [..._items, ...page.items] : page.items;
        _hasMore = page.hasMore;
        _nextOffset = page.nextOffset;
        _loading = false;
        _loadingMore = false;
        _error = null;
      });
      if (widget.restaurantPlaceId != null) {
        final profileStore =
            widget.restaurantStore ?? page.items.firstOrNull?.store;
        if (profileStore != null) {
          unawaited(_loadRestaurantCategories(profileStore));
        }
      }
    } catch (error, stack) {
      AppLogger.warn(
        'FoodSocialFeed',
        'Falha ao carregar o feed: $error',
        error: error,
        stack: stack,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = 'Não foi possível carregar os pratos. Tente novamente.';
      });
    }
  }

  void _loadMoreWhenNearEnd() {
    if (_scrollController.position.extentAfter < 500 &&
        _hasMore &&
        !_loadingMore &&
        !_loading) {
      unawaited(_load(append: true));
    }
  }

  Future<void> _openSearch() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ClientStoreOrderingScreen(
          storeType: 'food',
          copy: ClientStoreOrderingCopy.food,
          locationProvider: _location,
          illustrationService: widget.illustrationService,
          storeService: _stores,
        ),
      ),
    );
  }

  void _toggleRestaurantDishSearch() {
    if (_restaurantDishSearchActive) {
      _restaurantDishSearchController.clear();
      setState(() {
        _restaurantDishQuery = '';
        _restaurantDishSearchActive = false;
      });
      return;
    }

    setState(() => _restaurantDishSearchActive = true);
  }

  void _selectRestaurantCategory(String? categorySlug) {
    setState(() {
      _selectedRestaurantCategorySlug =
          _selectedRestaurantCategorySlug == categorySlug ? null : categorySlug;
    });
  }

  void _openRestaurantFeed(StoreData store) {
    if (store.id.trim().isEmpty) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ClientFoodSocialFeedScreen(
          restaurantPlaceId: store.placeId ?? store.id,
          restaurantName: store.name,
          restaurantStore: store,
          locationProvider: _location,
          storeService: _stores,
        ),
      ),
    );
  }

  void _openProduct(StoreFoodSocialFeedItem item) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BackendStorefrontPage(
          slug: item.store.slug,
          initialStore: item.store,
          initialProductId: item.product.id,
          replacePageWhenOpeningInitialProduct: true,
          storeService: _stores,
          tokenProvider: () => context.read<AuthProvider>().token,
        ),
      ),
    );
  }

  void _openInitialProduct() {
    final store = widget.restaurantStore!;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BackendStorefrontPage(
          slug: store.slug,
          initialStore: store,
          initialProductId: widget.initialProductId,
          replacePageWhenOpeningInitialProduct: true,
          storeService: _stores,
          tokenProvider: () => context.read<AuthProvider>().token,
        ),
      ),
    );
  }

  Future<void> _setLiked(StoreFoodSocialFeedItem item) async {
    if (_savingLikes.contains(item.product.id)) return;
    final liked = !item.likedByMe;
    final previous = item;
    setState(() {
      _savingLikes.add(item.product.id);
      _replaceItem(
        item.product.id,
        _copyWithLike(
          item,
          liked: liked,
          count: item.likeCount + (liked ? 1 : -1),
        ),
      );
    });
    try {
      await _stores.setFoodProductLiked(
        productId: item.product.id,
        liked: liked,
      );
    } catch (error) {
      AppLogger.warn('FoodSocialFeed', 'Falha ao atualizar curtida: $error');
      if (mounted) {
        setState(() => _replaceItem(item.product.id, previous));
        _showMessage('Não foi possível salvar sua curtida.');
      }
    } finally {
      if (mounted) setState(() => _savingLikes.remove(item.product.id));
    }
  }

  void _replaceItem(String productId, StoreFoodSocialFeedItem updated) {
    _items = _items
        .map((item) => item.product.id == productId ? updated : item)
        .toList(growable: false);
  }

  StoreFoodSocialFeedItem _copyWithLike(
    StoreFoodSocialFeedItem item, {
    required bool liked,
    required int count,
  }) => StoreFoodSocialFeedItem(
    product: item.product,
    store: item.store,
    distanceKm: item.distanceKm,
    likeCount: count,
    commentCount: item.commentCount,
    likedByMe: liked,
  );

  Future<void> _openComments(StoreFoodSocialFeedItem item) async {
    final added = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppAppearance.paletteTransparent,
      builder: (_) => _FoodSocialCommentsSheet(
        product: item.product,
        storeService: _stores,
      ),
    );
    if (added != null && added > 0 && mounted) {
      setState(() {
        _replaceItem(
          item.product.id,
          StoreFoodSocialFeedItem(
            product: item.product,
            store: item.store,
            distanceKm: item.distanceKm,
            likeCount: item.likeCount,
            commentCount: item.commentCount + added,
            likedByMe: item.likedByMe,
          ),
        );
      });
    }
  }

  Future<void> _share(StoreFoodSocialFeedItem item) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: 'Olha esse prato do ${item.store.name}: ${item.product.name}',
        ),
      );
    } catch (error) {
      AppLogger.warn('FoodSocialFeed', 'Falha ao compartilhar prato: $error');
      if (mounted) _showMessage('Não foi possível compartilhar este prato.');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  List<StoreData> get _restaurantStories {
    final stories = <StoreData>[];
    final seen = <String>{};
    for (final store in [
      ..._nearbyRestaurants,
      ..._items.map((item) => item.store),
    ]) {
      final id = store.id.trim().isNotEmpty ? store.id.trim() : store.slug;
      if (id.isEmpty || !seen.add(id)) continue;
      stories.add(store);
      if (stories.length == 10) break;
    }
    return stories;
  }

  List<StoreFoodSocialFeedItem> get _visibleFeedItems {
    final query = _restaurantDishQuery.trim().toLowerCase();
    final selectedCategory = _profileCategories
        .where((category) => category.slug == _selectedRestaurantCategorySlug)
        .firstOrNull;
    final items = _items.where((item) {
      if (selectedCategory != null &&
          item.product.categoryId != selectedCategory.id &&
          item.product.category?.trim().toLowerCase() !=
              selectedCategory.name.trim().toLowerCase()) {
        return false;
      }
      if (query.isEmpty) return true;
      return [
        item.product.name,
        item.product.description,
        item.product.category ?? '',
      ].any((value) => value.toLowerCase().contains(query));
    }).toList();
    switch (_selectedFeedFilter) {
      case _FoodFeedFilter.forYou:
      case _FoodFeedFilter.newest:
        return items;
      case _FoodFeedFilter.featured:
        items.sort((left, right) {
          if (left.product.featured != right.product.featured) {
            return right.product.featured ? 1 : -1;
          }
          return right.likeCount.compareTo(left.likeCount);
        });
        return items;
      case _FoodFeedFilter.nearby:
        items.sort(
          (left, right) => left.distanceKm.compareTo(right.distanceKm),
        );
        return items;
    }
  }

  String get _discoveryLocationLabel {
    final store = _nearbyRestaurants.firstOrNull ?? _items.firstOrNull?.store;
    final city = store?.location.city?.trim();
    final state = store?.location.state?.trim();
    if (city?.isNotEmpty == true && state?.isNotEmpty == true) {
      return '$city, $state';
    }
    return 'Restaurantes perto de você';
  }

  @override
  Widget build(BuildContext context) {
    final appearance = AppAppearanceConfig.defaults('CLIENT');
    final trimmedRestaurantName =
        (_restaurantProfile?.name ?? widget.restaurantName)?.trim();
    final title = widget.restaurantPlaceId == null
        ? 'Pratos para descobrir'
        : trimmedRestaurantName?.isNotEmpty == true
        ? trimmedRestaurantName!
        : 'Restaurante';
    return Scaffold(
      backgroundColor: appearance.background,
      appBar: widget.restaurantPlaceId == null
          ? AppBar(
              backgroundColor: appearance.surface,
              surfaceTintColor: AppAppearance.paletteTransparent,
              toolbarHeight: 72,
              titleSpacing: 18,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'perto.',
                    style: TextStyle(
                      color: appearance.primary,
                      fontSize: AppAppearance.fontSizeDisplaySmall,
                      fontWeight: AppAppearance.fontWeightBlack,
                      height: 1,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.location_on_rounded,
                        color: appearance.muted,
                        size: 12,
                      ),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          _discoveryLocationLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: appearance.muted,
                            fontSize: AppAppearance.fontSizeCaptionSmall,
                            fontWeight: AppAppearance.fontWeightMedium,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                IconButton(
                  key: const ValueKey('food-social-search'),
                  tooltip: 'Buscar restaurantes e pratos',
                  onPressed: _openSearch,
                  icon: const Icon(Icons.search_rounded),
                ),
                IconButton(
                  key: const ValueKey('food-social-dining-scan'),
                  tooltip: 'Escanear QR da mesa',
                  onPressed: () => context.push('/client/dining-scan'),
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                ),
                IconButton(
                  key: const ValueKey('food-social-favorites'),
                  tooltip: 'Favoritos',
                  onPressed: () => context.push('/client/favorites'),
                  icon: const Icon(Icons.favorite_border_rounded),
                ),
                const SizedBox(width: 8),
              ],
            )
          : AppBar(
              backgroundColor: appearance.surface,
              surfaceTintColor: AppAppearance.paletteTransparent,
              titleSpacing: 20,
              title: _restaurantDishSearchActive
                  ? TextField(
                      key: const ValueKey('restaurant-dish-search'),
                      controller: _restaurantDishSearchController,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      style: TextStyle(
                        color: appearance.text,
                        fontSize: AppAppearance.fontSizeBodyCompact,
                      ),
                      onChanged: (value) =>
                          setState(() => _restaurantDishQuery = value),
                      decoration: InputDecoration(
                        hintText: 'Buscar pratos deste restaurante',
                        hintStyle: TextStyle(
                          color: appearance.muted,
                          fontSize: AppAppearance.fontSizeBody,
                        ),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          color: appearance.text,
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 40,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 10,
                        ),
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: appearance.text,
                            fontSize: AppAppearance.fontSizeTitle,
                            fontWeight: AppAppearance.fontWeightExtraBold,
                          ),
                        ),
                        Text(
                          'Pratos, vídeos e novidades',
                          style: TextStyle(
                            color: appearance.muted,
                            fontSize: AppAppearance.fontSizeCaption,
                          ),
                        ),
                      ],
                    ),
              actions: [
                IconButton(
                  key: const ValueKey('restaurant-dining-scan'),
                  tooltip: 'Escanear QR da mesa',
                  onPressed: () => context.push('/client/dining-scan'),
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                ),
                IconButton(
                  key: const ValueKey('food-social-search'),
                  tooltip: _restaurantDishSearchActive
                      ? 'Fechar busca'
                      : 'Buscar pratos deste restaurante',
                  onPressed: _toggleRestaurantDishSearch,
                  icon: Icon(
                    _restaurantDishSearchActive
                        ? Icons.close_rounded
                        : Icons.search_rounded,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
      body: RefreshIndicator(
        onRefresh: () => _load(),
        child: CustomScrollView(
          key: const ValueKey('food-social-feed-scroll'),
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (widget.restaurantPlaceId != null && _restaurantProfile != null)
              SliverToBoxAdapter(
                child: _RestaurantProfileHeader(
                  store: _restaurantProfile!,
                  coverImageUrls: _profileCoverImageUrls,
                  avatarImageUrls: _profileAvatarImageUrls,
                  categories: _profileCategories,
                  categoryImageUrls: _profileCategoryImageUrls,
                  selectedCategorySlug: _selectedRestaurantCategorySlug,
                  onCategoryTap: _selectRestaurantCategory,
                ),
              ),
            if (widget.restaurantPlaceId == null && !_usingFallbackLocation)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.near_me_rounded,
                        size: 15,
                        color: appearance.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Restaurantes da sua região',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: appearance.muted,
                            fontSize: AppAppearance.fontSizeSmall,
                            fontWeight: AppAppearance.fontWeightSemiBold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (widget.restaurantPlaceId == null) ...[
              if (_restaurantStories.isNotEmpty)
                SliverToBoxAdapter(
                  child: _NearbyRestaurantStories(
                    stores: _restaurantStories,
                    onTap: _openRestaurantFeed,
                  ),
                )
              else if (_loadingNearbyRestaurants)
                const SliverToBoxAdapter(
                  child: SizedBox(
                    height: 104,
                    child: Center(
                      child: Icon(
                        Icons.restaurant_outlined,
                        color: AppAppearance.muted,
                      ),
                    ),
                  ),
                )
              else if (_nearbyRestaurantsError != null)
                SliverToBoxAdapter(
                  child: TextButton.icon(
                    onPressed: _loadNearbyRestaurants,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Tentar carregar restaurantes próximos'),
                  ),
                ),
              SliverToBoxAdapter(
                child: _FoodFeedFilters(
                  selected: _selectedFeedFilter,
                  onSelected: (filter) =>
                      setState(() => _selectedFeedFilter = filter),
                ),
              ),
            ],
            if (_loading && _items.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Icon(
                    Icons.restaurant_menu_rounded,
                    color: AppAppearance.muted,
                    size: 28,
                  ),
                ),
              )
            else if (_items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _emptyState(appearance),
              )
            else if ((_restaurantDishQuery.trim().isNotEmpty ||
                    _selectedRestaurantCategorySlug != null) &&
                _visibleFeedItems.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Nenhum prato encontrado neste restaurante.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              )
            else ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                sliver: SliverList.separated(
                  itemCount: _visibleFeedItems.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 16),
                  itemBuilder: (context, index) {
                    final item = _visibleFeedItems[index];
                    return _FoodSocialPostCard(
                      key: ValueKey('food-social-post-${item.product.id}'),
                      item: item,
                      storeAvatarImageUrls: widget.restaurantPlaceId == null
                          ? const []
                          : _profileAvatarImageUrls,
                      savingLike: _savingLikes.contains(item.product.id),
                      onOpen: () => _openProduct(item),
                      onLike: () => _setLiked(item),
                      onComments: () => _openComments(item),
                      onShare: () => _share(item),
                    );
                  },
                ),
              ),
              if (_loadingMore)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: 24),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
              if (_error != null)
                SliverToBoxAdapter(child: _errorMessage(appearance)),
            ],
          ],
        ),
      ),
      bottomNavigationBar: const ClientSectionNavigationBar(
        currentLocation: '/client/food',
        hideBagDestination: true,
      ),
    );
  }

  StoreData? get _restaurantProfile =>
      widget.restaurantStore ?? _feedRestaurantProfile;

  StoreData? get _feedRestaurantProfile =>
      _items.isNotEmpty ? _items.first.store : null;

  String? get _knownRestaurantProfileImageUrl {
    final restaurant = _restaurantProfile;
    return knownPlaceProfileImageUrl(
      placeId: widget.restaurantPlaceId ?? restaurant?.id,
      name: restaurant?.name ?? widget.restaurantName,
    );
  }

  List<String> get _profileCoverImageUrls => _profileImageUrls([
    widget.restaurantStore?.coverImage,
    _feedRestaurantProfile?.coverImage,
    widget.restaurantStore?.heroImage,
    _feedRestaurantProfile?.heroImage,
    widget.restaurantStore?.logoImage,
    _feedRestaurantProfile?.logoImage,
    _knownRestaurantProfileImageUrl,
  ]);

  List<String> get _profileAvatarImageUrls => _profileImageUrls([
    widget.restaurantStore?.logoImage,
    _feedRestaurantProfile?.logoImage,
    _knownRestaurantProfileImageUrl,
    widget.restaurantStore?.heroImage,
    _feedRestaurantProfile?.heroImage,
    widget.restaurantStore?.coverImage,
    _feedRestaurantProfile?.coverImage,
  ]);

  Widget _emptyState(AppAppearanceConfig appearance) {
    final restaurantFeed = widget.restaurantPlaceId != null;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.restaurant_menu_rounded,
              size: 48,
              color: appearance.muted,
            ),
            const SizedBox(height: 16),
            Text(
              _error ??
                  (restaurantFeed
                      ? 'Este restaurante ainda não publicou pratos'
                      : 'Ainda não há pratos por aqui'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: appearance.text,
                fontSize: AppAppearance.fontSizeLarge,
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              restaurantFeed
                  ? 'As publicações deste restaurante aparecerão aqui.'
                  : 'Busque restaurantes e descubra o que estão preparando.',
              textAlign: TextAlign.center,
              style: TextStyle(color: appearance.muted),
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: _error != null
                  ? () => _load()
                  : restaurantFeed
                  ? () => Navigator.of(context).maybePop()
                  : _openSearch,
              icon: Icon(
                _error != null
                    ? Icons.refresh
                    : restaurantFeed
                    ? Icons.arrow_back_rounded
                    : Icons.search,
              ),
              label: Text(
                _error != null
                    ? 'Tentar novamente'
                    : restaurantFeed
                    ? 'Voltar aos restaurantes'
                    : 'Buscar restaurantes',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorMessage(AppAppearanceConfig appearance) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: TextStyle(color: appearance.muted),
          ),
        ),
        TextButton(
          onPressed: () => _load(),
          child: const Text('Tentar novamente'),
        ),
      ],
    ),
  );
}

class _RestaurantProfileHeader extends StatelessWidget {
  const _RestaurantProfileHeader({
    required this.store,
    required this.coverImageUrls,
    required this.avatarImageUrls,
    required this.categories,
    required this.categoryImageUrls,
    required this.selectedCategorySlug,
    required this.onCategoryTap,
  });

  final StoreData store;
  final List<String> coverImageUrls;
  final List<String> avatarImageUrls;
  final List<StoreCategory> categories;
  final Map<String, List<String>> categoryImageUrls;
  final String? selectedCategorySlug;
  final ValueChanged<String?> onCategoryTap;

  @override
  Widget build(BuildContext context) {
    final appearance = AppAppearanceConfig.defaults('CLIENT');
    final address = _restaurantProfileAddress(store.location);
    final rating = store.ratingAvg;
    final categoryOptions = [
      for (final category in categories)
        FreshBuyerCategoryOption(
          label: category.name.trim(),
          value: category.slug.trim(),
          imageUrl: _profileImageUrls([category.imageUrl]).firstOrNull,
          imageUrls:
              categoryImageUrls[category.id] ??
              categoryImageUrls[category.slug] ??
              const [],
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 190,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 150,
                child: _RestaurantProfileImage(
                  key: const ValueKey('restaurant-profile-cover'),
                  imageUrls: coverImageUrls,
                  fit: BoxFit.cover,
                  cacheWidth:
                      (MediaQuery.sizeOf(context).width *
                              MediaQuery.devicePixelRatioOf(context))
                          .round(),
                  placeholder: ColoredBox(
                    color: AppAppearance.foodPrimarySurface,
                    child: Icon(
                      Icons.restaurant_rounded,
                      size: 44,
                      color: appearance.primary,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 20,
                bottom: 0,
                child: Container(
                  width: 92,
                  height: 92,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: appearance.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: appearance.surface, width: 2),
                  ),
                  child: ClipOval(
                    child: _RestaurantProfileImage(
                      key: const ValueKey('restaurant-profile-logo'),
                      imageUrls: avatarImageUrls,
                      fit: BoxFit.cover,
                      cacheWidth: (100 * MediaQuery.devicePixelRatioOf(context))
                          .round(),
                      placeholder: ColoredBox(
                        color: AppAppearance.foodPrimarySurface,
                        child: Icon(
                          Icons.restaurant_rounded,
                          color: appearance.primary,
                          size: 38,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          store.name,
                          key: const ValueKey('restaurant-profile-name'),
                          style: TextStyle(
                            color: appearance.text,
                            fontSize: AppAppearance.fontSizeHeadingSmall,
                            fontWeight: AppAppearance.fontWeightExtraBold,
                          ),
                        ),
                        if (store.categoryName?.trim().isNotEmpty == true)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              store.categoryName!,
                              style: TextStyle(
                                color: appearance.muted,
                                fontSize: AppAppearance.fontSizeSmall,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (store.openNow != null ||
                      store.openingHours.any(
                        (hour) => hour.trim().isNotEmpty,
                      )) ...[
                    const SizedBox(width: 8),
                    _RestaurantStatus(store: store),
                  ],
                ],
              ),
              if (rating != null && store.ratingCount > 0) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    _RestaurantProfileStat(
                      value: rating.toStringAsFixed(1).replaceFirst('.', ','),
                      label: 'nota',
                      icon: Icons.star_rounded,
                    ),
                    Container(
                      height: 34,
                      width: 1,
                      margin: const EdgeInsets.symmetric(horizontal: 20),
                      color: appearance.border,
                    ),
                    _RestaurantProfileStat(
                      value: '${store.ratingCount}',
                      label: 'avaliações',
                    ),
                  ],
                ),
              ],
              if (store.description?.trim().isNotEmpty == true) ...[
                const SizedBox(height: 12),
                Text(
                  store.description!,
                  key: const ValueKey('restaurant-profile-description'),
                  style: TextStyle(
                    color: appearance.text,
                    height: 1.4,
                    fontSize: AppAppearance.fontSizeBody,
                  ),
                ),
              ],
              if (store.deliveryEnabled || store.pickupEnabled) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (store.deliveryEnabled)
                      const _RestaurantProfileChip(
                        icon: Icons.delivery_dining_rounded,
                        label: 'Entrega',
                      ),
                    if (store.pickupEnabled)
                      const _RestaurantProfileChip(
                        icon: Icons.storefront_outlined,
                        label: 'Retirada',
                      ),
                  ],
                ),
              ],
              if (address.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 18,
                      color: appearance.muted,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        address,
                        key: const ValueKey('restaurant-profile-address'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: appearance.muted,
                          fontSize: AppAppearance.fontSizeSmall,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (categoryOptions.isNotEmpty &&
                  store.slug.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                FreshBuyerCategoryCarousel(
                  key: const ValueKey('restaurant-profile-categories'),
                  categories: categoryOptions,
                  selected: selectedCategorySlug,
                  onSelected: onCategoryTap,
                  includeAll: false,
                  useCircularImages: true,
                  selectedColor: appearance.primary,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _NearbyRestaurantStories extends StatelessWidget {
  const _NearbyRestaurantStories({required this.stores, required this.onTap});

  final List<StoreData> stores;
  final ValueChanged<StoreData> onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 104,
    child: ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      scrollDirection: Axis.horizontal,
      itemCount: stores.length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (context, index) {
        final store = stores[index];
        final imageUrl = _profileImageUrls([
          store.logoImage,
          store.heroImage,
          store.coverImage,
        ]).firstOrNull;
        return Semantics(
          button: true,
          label: 'Abrir vitrine de ${store.name}',
          child: InkWell(
            key: ValueKey('restaurant-story-${store.id}'),
            borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
            onTap: () => onTap(store),
            child: SizedBox(
              width: 66,
              child: Column(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: AppAppearance.appRed, width: 2),
                    ),
                    child: ClipOval(
                      child: imageUrl == null
                          ? ColoredBox(
                              color: AppAppearance.foodPrimarySurface,
                              child: Center(
                                child: Text(
                                  store.name.isEmpty
                                      ? '?'
                                      : store.name
                                            .substring(0, 1)
                                            .toUpperCase(),
                                  style: const TextStyle(
                                    color: AppAppearance.foodPrimary,
                                    fontWeight:
                                        AppAppearance.fontWeightExtraBold,
                                  ),
                                ),
                              ),
                            )
                          : OptimizedNetworkImage.network(
                              imageUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const ColoredBox(
                                color: AppAppearance.foodPrimarySurface,
                                child: Icon(
                                  Icons.restaurant_rounded,
                                  color: AppAppearance.foodPrimary,
                                ),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    store.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeMicro,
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

class _FoodFeedFilters extends StatelessWidget {
  const _FoodFeedFilters({required this.selected, required this.onSelected});

  final _FoodFeedFilter selected;
  final ValueChanged<_FoodFeedFilter> onSelected;

  static const _filters = [
    (_FoodFeedFilter.forYou, 'Para você'),
    (_FoodFeedFilter.featured, 'Destaques'),
    (_FoodFeedFilter.newest, 'Novidades'),
    (_FoodFeedFilter.nearby, 'Perto de mim'),
  ];

  @override
  Widget build(BuildContext context) {
    final appearance = AppAppearanceConfig.defaults('CLIENT');
    return SizedBox(
      height: 52,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        scrollDirection: Axis.horizontal,
        itemCount: _filters.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final (filter, label) = _filters[index];
          final isSelected = filter == selected;
          return ChoiceChip(
            key: ValueKey('food-feed-filter-$filter'),
            label: Text(label),
            selected: isSelected,
            onSelected: (_) => onSelected(filter),
            showCheckmark: false,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            backgroundColor: appearance.surface,
            selectedColor: appearance.primary,
            side: BorderSide(
              color: isSelected ? appearance.primary : appearance.border,
            ),
            shape: const StadiumBorder(),
            labelStyle: TextStyle(
              color: isSelected ? AppAppearance.paletteWhite : appearance.text,
              fontSize: AppAppearance.fontSizeCaption,
              fontWeight: AppAppearance.fontWeightSemiBold,
            ),
          );
        },
      ),
    );
  }
}

class _RestaurantProfileImage extends StatelessWidget {
  const _RestaurantProfileImage({
    super.key,
    required this.imageUrls,
    required this.fit,
    required this.cacheWidth,
    required this.placeholder,
  });

  final List<String> imageUrls;
  final BoxFit fit;
  final int cacheWidth;
  final Widget placeholder;

  @override
  Widget build(BuildContext context) => _buildImage(context, 0);

  Widget _buildImage(BuildContext context, int index) {
    if (index >= imageUrls.length) return placeholder;
    return OptimizedNetworkImage.network(
      imageUrls[index],
      fit: fit,
      cacheWidth: cacheWidth,
      errorBuilder: (_, _, _) => _buildImage(context, index + 1),
    );
  }
}

class _RestaurantProfileStat extends StatelessWidget {
  const _RestaurantProfileStat({
    required this.value,
    required this.label,
    this.icon,
  });

  final String value;
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final appearance = AppAppearanceConfig.defaults('CLIENT');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 17,
                color: AppAppearance.appearanceColorFFFFB648,
              ),
              const SizedBox(width: 3),
            ],
            Text(
              value,
              style: TextStyle(
                color: appearance.text,
                fontSize: AppAppearance.fontSizeBodyLarge,
                fontWeight: AppAppearance.fontWeightExtraBold,
              ),
            ),
          ],
        ),
        Text(
          label,
          style: TextStyle(
            color: appearance.muted,
            fontSize: AppAppearance.fontSizeCaption,
          ),
        ),
      ],
    );
  }
}

class _RestaurantProfileChip extends StatelessWidget {
  const _RestaurantProfileChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final appearance = AppAppearanceConfig.defaults('CLIENT');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: AppAppearance.foodPrimarySurface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: appearance.primary),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: appearance.text,
              fontSize: AppAppearance.fontSizeCaption,
              fontWeight: AppAppearance.fontWeightSemiBold,
            ),
          ),
        ],
      ),
    );
  }
}

class _RestaurantStatus extends StatelessWidget {
  const _RestaurantStatus({required this.store});

  final StoreData store;

  @override
  Widget build(BuildContext context) {
    final isOpen = BusinessHoursSchedule.resolve(
      store.openingHours,
      fallbackOpenNow: store.openNow,
    ).isOpen;
    if (isOpen == null) return const SizedBox.shrink();

    final color = isOpen ? AppAppearance.positive : AppAppearance.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: isOpen
            ? AppAppearance.positiveSurface
            : AppAppearance.foodPrimarySurface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
      ),
      child: Text(
        isOpen ? 'Aberto' : 'Fechado',
        style: TextStyle(
          color: color,
          fontSize: AppAppearance.fontSizeCaption,
          fontWeight: AppAppearance.fontWeightBold,
        ),
      ),
    );
  }
}

class _FoodSocialPostCard extends StatelessWidget {
  const _FoodSocialPostCard({
    super.key,
    required this.item,
    this.storeAvatarImageUrls = const [],
    required this.savingLike,
    required this.onOpen,
    required this.onLike,
    required this.onComments,
    required this.onShare,
  });

  final StoreFoodSocialFeedItem item;
  final List<String> storeAvatarImageUrls;
  final bool savingLike;
  final VoidCallback onOpen;
  final VoidCallback onLike;
  final VoidCallback onComments;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final product = item.product;
    final store = item.store;
    final media = [...product.media];
    if (product.imageUrl != null &&
        !media.any((item) => item.url == product.imageUrl)) {
      media.insert(
        0,
        StoreProductMedia(
          id: 'legacy-${product.id}',
          mediaType: 'IMAGE',
          url: product.imageUrl!,
          position: -1,
        ),
      );
    }
    final location = [
      if (store.location.city?.isNotEmpty == true) store.location.city,
      if (item.distanceKm >= 0) '${item.distanceKm.toStringAsFixed(1)} km',
    ].whereType<String>().join(' · ');
    final appearance = AppAppearanceConfig.defaults('CLIENT');
    final configuredHours = store.name.toLowerCase().contains('fuma')
        ? const ['Mo-Su 20:00-23:00']
        : store.openingHours;
    final hours = BusinessHoursSchedule.resolve(
      configuredHours,
      fallbackOpenNow: store.openNow,
    );
    final hasHoursReference =
        configuredHours.any((hour) => hour.trim().isNotEmpty) ||
        store.openNow != null;
    final isOpen = hours.isOpen == true;
    final remaining = hours.minutesUntilChange;
    final closedLabel = remaining == null
        ? 'Fechado'
        : remaining < 60
        ? 'Fechado · abre em $remaining ${remaining == 1 ? 'minuto' : 'minutos'}'
        : 'Fechado · abre em ${remaining ~/ 60} '
              '${remaining ~/ 60 == 1 ? 'hora' : 'horas'}'
              '${remaining % 60 == 0 ? '' : ' e ${remaining % 60} minutos'}';

    return Card(
      margin: EdgeInsets.zero,
      color: appearance.surface,
      elevation: 1,
      shadowColor: AppAppearance.paletteBlack.withValues(alpha: 0.07),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(appearance.cardRadius),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Row(
              children: [
                _StoreAvatar(store: store, imageUrls: storeAvatarImageUrls),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        store.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: appearance.text,
                          fontSize: AppAppearance.fontSizeBody,
                          fontWeight: AppAppearance.fontWeightExtraBold,
                        ),
                      ),
                      if (location.isNotEmpty)
                        Text(
                          location,
                          style: TextStyle(
                            color: appearance.muted,
                            fontSize: AppAppearance.fontSizeCaption,
                          ),
                        ),
                    ],
                  ),
                ),
                if (store.openNow != null)
                  Icon(
                    store.openNow! ? Icons.circle : Icons.circle_outlined,
                    size: 9,
                    color: store.openNow!
                        ? AppAppearance.appearanceColorFF28A66A
                        : appearance.muted,
                  ),
              ],
            ),
          ),
          Stack(
            children: [
              _FoodSocialMediaGallery(
                key: ValueKey('food-social-gallery-${product.id}'),
                product: product,
                media: media,
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          AppAppearance.paletteTransparent,
                          AppAppearance.paletteTransparent,
                          AppAppearance.paletteBlack.withValues(alpha: 0.72),
                        ],
                        stops: const [0, 0.48, 1],
                      ),
                    ),
                  ),
                ),
              ),
              if (product.featured)
                Positioned(
                  top: 14,
                  left: 14,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppAppearance.paletteWhite,
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusXLarge,
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.star_rounded,
                            color: AppAppearance.appearanceColorFFE99B21,
                            size: 15,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'DESTAQUE DA CASA',
                            style: TextStyle(
                              color: AppAppearance.ink,
                              fontSize: AppAppearance.fontSizeMicro,
                              fontWeight: AppAppearance.fontWeightExtraBold,
                              letterSpacing: AppAppearance.letterSpacing0_2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 30,
                child: IgnorePointer(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              product.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppAppearance.paletteWhite,
                                fontSize: AppAppearance.fontSizeDisplaySmall,
                                height: 1.12,
                                fontWeight: AppAppearance.fontWeightBlack,
                                shadows: [
                                  Shadow(
                                    color: AppAppearance.paletteBlack54,
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                            ),
                            if (product.description.trim().isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Text(
                                product.description,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppAppearance.paletteWhite,
                                  fontSize: AppAppearance.fontSizeCaption,
                                  height: 1.3,
                                  shadows: [
                                    Shadow(
                                      color: AppAppearance.paletteBlack54,
                                      blurRadius: 7,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppAppearance.paletteWhite,
                          borderRadius: BorderRadius.circular(
                            AppAppearance.radiusXLarge,
                          ),
                        ),
                        child: Text(
                          _formatPrice(product.priceCents),
                          style: TextStyle(
                            color: appearance.primary,
                            fontSize: AppAppearance.fontSizeBody,
                            fontWeight: AppAppearance.fontWeightBlack,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (product.ratingAvg != null && product.ratingCount > 0) ...[
                  Row(
                    children: [
                      const Icon(
                        Icons.star_rounded,
                        color: AppAppearance.appearanceColorFFFFB648,
                        size: 18,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        product.ratingAvg!
                            .toStringAsFixed(1)
                            .replaceFirst('.', ','),
                        style: TextStyle(
                          color: appearance.text,
                          fontSize: AppAppearance.fontSizeSmall,
                          fontWeight: AppAppearance.fontWeightExtraBold,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '(${product.ratingCount} avaliações)',
                        style: TextStyle(
                          color: appearance.muted,
                          fontSize: AppAppearance.fontSizeCaption,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 2),
                Row(
                  children: [
                    IconButton(
                      key: ValueKey('food-social-like-${product.id}'),
                      onPressed: savingLike ? null : onLike,
                      tooltip: item.likedByMe ? 'Descurtir' : 'Curtir',
                      icon: Icon(
                        item.likedByMe
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: item.likedByMe
                            ? AppAppearance.appRed
                            : appearance.text,
                      ),
                    ),
                    Text(
                      '${item.likeCount}',
                      key: ValueKey('food-social-like-count-${product.id}'),
                      style: TextStyle(color: appearance.text),
                    ),
                    const SizedBox(width: 12),
                    IconButton(
                      key: ValueKey('food-social-comments-${product.id}'),
                      onPressed: onComments,
                      tooltip: 'Ver comentários',
                      icon: Icon(
                        Icons.mode_comment_outlined,
                        color: appearance.text,
                      ),
                    ),
                    Text(
                      '${item.commentCount}',
                      key: ValueKey('food-social-comment-count-${product.id}'),
                      style: TextStyle(color: appearance.text),
                    ),
                    const Spacer(),
                    IconButton(
                      key: ValueKey('food-social-share-${product.id}'),
                      onPressed: onShare,
                      tooltip: 'Compartilhar prato',
                      icon: Icon(Icons.share_outlined, color: appearance.text),
                    ),
                  ],
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: !hasHoursReference || isOpen ? onOpen : null,
                    child: Text(
                      !hasHoursReference || isOpen
                          ? 'Ver prato e opções'
                          : closedLabel,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _formatPrice(int cents) {
    return NumberFormat.currency(
      locale: 'pt_BR',
      symbol: 'R\$',
    ).format(cents / 100);
  }
}

class _StoreAvatar extends StatelessWidget {
  const _StoreAvatar({required this.store, this.imageUrls = const []});

  final StoreData store;
  final List<String> imageUrls;

  @override
  Widget build(BuildContext context) {
    final logoCandidates = imageUrls.isEmpty
        ? _profileImageUrls([store.logoImage])
        : imageUrls;
    final placeholder = Center(
      child: Text(
        store.name.isEmpty ? '?' : store.name.substring(0, 1).toUpperCase(),
        style: const TextStyle(
          color: AppAppearance.primary,
          fontWeight: AppAppearance.fontWeightExtraBold,
        ),
      ),
    );
    return CircleAvatar(
      key: ValueKey('food-social-store-avatar-${store.id}'),
      radius: 21,
      backgroundColor: AppAppearance.primary.withValues(alpha: 0.1),
      child: ClipOval(
        child: logoCandidates.isEmpty
            ? placeholder
            : _RestaurantProfileImage(
                imageUrls: logoCandidates,
                fit: BoxFit.cover,
                cacheWidth: 126,
                placeholder: placeholder,
              ),
      ),
    );
  }
}

class _FoodSocialMediaGallery extends StatefulWidget {
  const _FoodSocialMediaGallery({
    super.key,
    required this.product,
    required this.media,
  });

  final StoreProduct product;
  final List<StoreProductMedia> media;

  @override
  State<_FoodSocialMediaGallery> createState() =>
      _FoodSocialMediaGalleryState();
}

class _FoodSocialMediaGalleryState extends State<_FoodSocialMediaGallery> {
  final _pageController = PageController();
  int _currentPage = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appearance = AppAppearanceConfig.defaults('CLIENT');
    return AspectRatio(
      aspectRatio: 0.95,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _pageController,
            itemCount: widget.media.length,
            onPageChanged: (index) => setState(() => _currentPage = index),
            itemBuilder: (context, index) {
              final media = widget.media[index];
              return media.isVideo
                  ? _FoodSocialVideo(media: media)
                  : _FoodSocialImage(media: media);
            },
          ),
          if (widget.media.length > 1)
            Positioned(
              top: 12,
              right: 12,
              child: Container(
                key: ValueKey(
                  'food-social-page-indicator-${widget.product.id}',
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppAppearance.paletteBlack.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusXLarge,
                  ),
                ),
                child: Text(
                  '${_currentPage + 1} / ${widget.media.length}',
                  style: const TextStyle(
                    color: AppAppearance.paletteWhite,
                    fontSize: AppAppearance.fontSizeCaption,
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ),
            ),
          if (widget.media.length > 1)
            Positioned(
              bottom: 12,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  widget.media.length,
                  (index) => AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: index == _currentPage ? 16 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: index == _currentPage
                          ? AppAppearance.paletteWhite
                          : AppAppearance.paletteWhite.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusTiny,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (widget.media.isEmpty)
            ColoredBox(
              color: appearance.background,
              child: Center(
                child: Icon(
                  Icons.restaurant_rounded,
                  size: 48,
                  color: appearance.muted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FoodSocialImage extends StatelessWidget {
  const _FoodSocialImage({required this.media});

  final StoreProductMedia media;

  @override
  Widget build(BuildContext context) => OptimizedNetworkImage.network(
    media.url,
    key: ValueKey('food-social-media-${media.id}'),
    fit: BoxFit.cover,
    errorBuilder: (_, _, _) => const ColoredBox(
      color: AppAppearance.appearanceColorFFF0F1F4,
      child: Center(child: Icon(Icons.broken_image_outlined, size: 36)),
    ),
    loadingBuilder: (context, child, progress) {
      if (progress == null) return child;
      // O placeholder não deve criar uma animação contínua enquanto uma
      // imagem remota está pendente. Além de consumir frames sem necessidade,
      // isso impede que testes e telas offline atinjam um estado estável.
      return const ColoredBox(
        color: AppAppearance.appearanceColorFFF0F1F4,
        child: Center(child: Icon(Icons.image_outlined, size: 32)),
      );
    },
  );
}

class _FoodSocialVideo extends StatefulWidget {
  const _FoodSocialVideo({required this.media});

  final StoreProductMedia media;

  @override
  State<_FoodSocialVideo> createState() => _FoodSocialVideoState();
}

class _FoodSocialVideoState extends State<_FoodSocialVideo>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  bool _visible = false;
  bool _initializing = false;
  bool _muted = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    unawaited(_syncPlayback());
  }

  void _onVisibilityChanged(VisibilityInfo info) {
    final visible = info.visibleFraction >= 0.6;
    if (visible == _visible) return;
    _visible = visible;
    if (visible) {
      unawaited(_initialize());
    } else {
      unawaited(_syncPlayback());
    }
  }

  Future<void> _initialize() async {
    if (_initializing || _controller != null || !_visible) return;
    _initializing = true;
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.media.url),
    );
    _controller = controller;
    try {
      await controller.initialize();
      await controller.setLooping(true);
      await controller.setVolume(_muted ? 0 : 1);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _error = null);
      await _syncPlayback();
    } catch (error) {
      AppLogger.warn('FoodSocialFeed', 'Falha ao abrir vídeo do prato: $error');
      await controller.dispose();
      if (identical(_controller, controller)) _controller = null;
      _error = 'Não foi possível reproduzir este vídeo.';
      if (mounted) setState(() {});
    } finally {
      _initializing = false;
    }
  }

  Future<void> _syncPlayback() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final appIsVisible =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (_visible && appIsVisible) {
      if (!controller.value.isPlaying) await controller.play();
    } else if (controller.value.isPlaying) {
      await controller.pause();
    }
  }

  Future<void> _togglePlayback() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (controller.value.isPlaying) {
      await controller.pause();
    } else if (_visible) {
      await controller.play();
    }
    if (mounted) setState(() {});
  }

  Future<void> _toggleMute() async {
    _muted = !_muted;
    await _controller?.setVolume(_muted ? 0 : 1);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => VisibilityDetector(
    key: ValueKey('food-social-video-${widget.media.id}'),
    onVisibilityChanged: _onVisibilityChanged,
    child: GestureDetector(
      onTap: _togglePlayback,
      child: ColoredBox(
        color: AppAppearance.paletteBlack,
        child: Stack(
          alignment: Alignment.center,
          fit: StackFit.expand,
          children: [
            if (_controller?.value.isInitialized == true)
              FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: _controller!.value.size.width,
                  height: _controller!.value.size.height,
                  child: VideoPlayer(_controller!),
                ),
              )
            else if (_error != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppAppearance.paletteWhite),
                  ),
                ),
              )
            else
              const Center(
                child: CircularProgressIndicator(
                  color: AppAppearance.paletteWhite,
                ),
              ),
            if (_controller?.value.isInitialized == true &&
                !_controller!.value.isPlaying)
              const Icon(
                Icons.play_circle_fill_rounded,
                color: AppAppearance.paletteWhite,
                size: 60,
              ),
            Positioned(
              right: 12,
              bottom: 12,
              child: IconButton.filledTonal(
                onPressed: _toggleMute,
                tooltip: _muted ? 'Ativar som' : 'Silenciar',
                icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
                style: AppAppearance.iconButtonStyle(
                  backgroundColor: AppAppearance.paletteBlack.withValues(
                    alpha: 0.55,
                  ),
                  foregroundColor: AppAppearance.paletteWhite,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _FoodSocialCommentsSheet extends StatefulWidget {
  const _FoodSocialCommentsSheet({
    required this.product,
    required this.storeService,
  });

  final StoreProduct product;
  final StoreService storeService;

  @override
  State<_FoodSocialCommentsSheet> createState() =>
      _FoodSocialCommentsSheetState();
}

class _FoodSocialCommentsSheetState extends State<_FoodSocialCommentsSheet> {
  final _controller = TextEditingController();
  final _mediaSelectionService = MediaSelectionService();
  List<StoreFoodSocialComment> _comments = const [];
  List<String>? _prohibitedTerms;
  XFile? _attachment;
  String? _attachmentMediaType;
  StoreFoodSocialComment? _replyTo;
  String? _moderationError;
  String? _moderationWarning;
  int _addedCount = 0;
  double? _uploadProgress;
  bool _loading = true;
  bool _sending = false;
  bool _loadingModerationTerms = false;
  bool _moderationRequestStarted = false;
  final Set<String> _updatingLikes = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_validateCommentText);
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.read<AuthProvider>().isAuthenticated &&
        !_moderationRequestStarted) {
      unawaited(_loadModerationTerms());
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_validateCommentText);
    _controller.dispose();
    super.dispose();
  }

  void _validateCommentText() {
    final terms = _prohibitedTerms;
    final warning =
        terms != null &&
            ChatModeration.containsProhibitedText(_controller.text, terms)
        ? 'Remova as palavras proibidas antes de enviar.'
        : null;
    if (warning != _moderationWarning && mounted) {
      setState(() => _moderationWarning = warning);
    }
  }

  Future<void> _loadModerationTerms() async {
    _moderationRequestStarted = true;
    setState(() {
      _loadingModerationTerms = true;
      _moderationError = null;
    });
    try {
      final terms = await widget.storeService.getChatModerationTerms();
      if (!mounted) return;
      setState(() {
        _prohibitedTerms = terms;
        _loadingModerationTerms = false;
        _moderationRequestStarted = false;
      });
      _validateCommentText();
    } catch (error) {
      AppLogger.warn(
        'FoodSocialFeed',
        'Falha ao carregar os termos de moderação: $error',
      );
      if (!mounted) return;
      setState(() {
        _loadingModerationTerms = false;
        _moderationError =
            'Não foi possível carregar o filtro de palavras. Tente novamente.';
        _moderationRequestStarted = false;
      });
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final comments = await widget.storeService.getFoodProductComments(
        widget.product.id,
      );
      if (!mounted) return;
      setState(() {
        _comments = comments;
        _loading = false;
      });
    } catch (error) {
      AppLogger.warn('FoodSocialFeed', 'Falha ao carregar comentários: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Não foi possível carregar os comentários.';
      });
    }
  }

  void _requireLogin() {
    context.go('/login');
  }

  String? _contentTypeFor(XFile file) {
    final name = file.name.toLowerCase();
    if (name.endsWith('.jpg') || name.endsWith('.jpeg')) return 'image/jpeg';
    if (name.endsWith('.png')) return 'image/png';
    if (name.endsWith('.webp')) return 'image/webp';
    if (name.endsWith('.mp4')) return 'video/mp4';
    if (name.endsWith('.mov')) return 'video/quicktime';
    return null;
  }

  Future<void> _selectAttachment({required bool video}) async {
    if (!context.read<AuthProvider>().isAuthenticated) {
      _requireLogin();
      return;
    }
    try {
      final file = video
          ? await _mediaSelectionService.pickVideo(
              maxDuration: const Duration(seconds: 60),
            )
          : await _mediaSelectionService.pickImage(
              imageQuality: 85,
              maxWidth: 2048,
              maxHeight: 2048,
            );
      if (file == null || !mounted) return;
      final contentType = _contentTypeFor(file);
      if (contentType == null || (video != contentType.startsWith('video/'))) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Escolha uma imagem JPG, PNG, WEBP ou vídeo MP4/MOV.',
            ),
          ),
        );
        return;
      }
      setState(() {
        _attachment = file;
        _attachmentMediaType = video ? 'VIDEO' : 'IMAGE';
      });
    } catch (error) {
      AppLogger.warn('FoodSocialFeed', 'Falha ao selecionar anexo: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível selecionar o arquivo.'),
          ),
        );
      }
    }
  }

  Future<void> _submit() async {
    final comment = _controller.text.trim();
    final attachment = _attachment;
    if (comment.isEmpty || _sending) return;
    if (!context.read<AuthProvider>().isAuthenticated) {
      _requireLogin();
      return;
    }
    if (_prohibitedTerms == null || _moderationError != null) {
      if (!_loadingModerationTerms) unawaited(_loadModerationTerms());
      return;
    }
    if (ChatModeration.containsProhibitedText(comment, _prohibitedTerms!)) {
      setState(
        () => _moderationWarning =
            'Remova as palavras proibidas antes de enviar.',
      );
      return;
    }
    setState(() {
      _sending = true;
      _uploadProgress = attachment == null ? null : 0;
    });
    String? uploadSessionId;
    try {
      if (attachment != null) {
        final contentType = _contentTypeFor(attachment);
        final mediaType = _attachmentMediaType;
        if (contentType == null || mediaType == null) {
          throw const FormatException('O arquivo selecionado não é válido.');
        }
        final sizeBytes = await attachment.length();
        uploadSessionId = await widget.storeService.uploadFoodCommentAttachment(
          productId: widget.product.id,
          mediaType: mediaType,
          contentType: contentType,
          sizeBytes: sizeBytes,
          openRead: (start, end) => attachment.openRead(start, end),
          onProgress: (sent, total) {
            if (mounted) setState(() => _uploadProgress = sent / total);
          },
        );
      }
      final created = await widget.storeService.createFoodProductComment(
        productId: widget.product.id,
        comment: comment,
        parentId: _replyTo?.id,
        uploadSessionId: uploadSessionId,
      );
      if (!mounted) return;
      setState(() {
        _comments = [created, ..._comments];
        _addedCount += 1;
        _controller.clear();
        _attachment = null;
        _attachmentMediaType = null;
        _replyTo = null;
        _sending = false;
        _uploadProgress = null;
      });
    } catch (error) {
      AppLogger.warn('FoodSocialFeed', 'Falha ao publicar comentário: $error');
      if (uploadSessionId != null) {
        try {
          await widget.storeService.cancelFoodCommentAttachment(
            productId: widget.product.id,
            uploadSessionId: uploadSessionId,
          );
        } catch (cleanupError) {
          AppLogger.warn(
            'FoodSocialFeed',
            'Não foi possível remover o anexo não publicado: $cleanupError',
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _sending = false;
        _uploadProgress = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is StoreApiException
                ? error.message
                : 'Não foi possível publicar o comentário.',
          ),
        ),
      );
    }
  }

  Future<void> _toggleLike(StoreFoodSocialComment comment) async {
    if (!context.read<AuthProvider>().isAuthenticated) {
      _requireLogin();
      return;
    }
    if (!_updatingLikes.add(comment.id)) return;
    final liked = !comment.likedByMe;
    final updated = comment.copyWith(
      likedByMe: liked,
      likeCount: comment.likeCount + (liked ? 1 : -1),
    );
    setState(() => _replaceComment(updated));
    try {
      await widget.storeService.setFoodProductCommentLiked(
        commentId: comment.id,
        liked: liked,
      );
    } catch (error) {
      AppLogger.warn('FoodSocialFeed', 'Falha ao apoiar comentário: $error');
      if (mounted) {
        setState(() => _replaceComment(comment));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível atualizar o apoio.')),
        );
      }
    } finally {
      _updatingLikes.remove(comment.id);
    }
  }

  void _replaceComment(StoreFoodSocialComment updated) {
    _comments = _comments
        .map((comment) => comment.id == updated.id ? updated : comment)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final appearance = AppAppearanceConfig.defaults('CLIENT');
    final isAuthenticated = context.watch<AuthProvider>().isAuthenticated;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Container(
          height: MediaQuery.sizeOf(context).height * 0.78,
          decoration: BoxDecoration(
            color: appearance.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppAppearance.radiusDialog),
            ),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 12, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Comentários',
                            style: TextStyle(
                              color: appearance.text,
                              fontSize: AppAppearance.fontSizeTitleLarge,
                              fontWeight: AppAppearance.fontWeightExtraBold,
                            ),
                          ),
                          Text(
                            widget.product.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: appearance.muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Fechar comentários',
                      onPressed: () => Navigator.of(context).pop(_addedCount),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: appearance.border),
              Expanded(child: _commentsBody(appearance)),
              Divider(height: 1, color: appearance.border),
              if (!isAuthenticated)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Entre para comentar, responder ou apoiar.',
                        ),
                      ),
                      TextButton(
                        onPressed: _requireLogin,
                        child: const Text('Entrar'),
                      ),
                    ],
                  ),
                )
              else
                _commentComposer(appearance),
            ],
          ),
        ),
      ),
    );
  }

  Widget _commentComposer(AppAppearanceConfig appearance) {
    if (_moderationError != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Row(
          children: [
            Expanded(child: Text(_moderationError!)),
            TextButton(
              onPressed: _loadingModerationTerms
                  ? null
                  : () => unawaited(_loadModerationTerms()),
              child: const Text('Tentar novamente'),
            ),
          ],
        ),
      );
    }
    if (_loadingModerationTerms || _prohibitedTerms == null) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: LinearProgressIndicator(),
      );
    }
    final replyTo = _replyTo;
    final attachment = _attachment;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (replyTo != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Respondendo a ${replyTo.authorName ?? 'Cliente'}',
                    style: TextStyle(color: appearance.muted),
                  ),
                ),
                IconButton(
                  tooltip: 'Cancelar resposta',
                  onPressed: _sending
                      ? null
                      : () => setState(() => _replyTo = null),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          if (attachment != null)
            Row(
              children: [
                Icon(
                  _attachmentMediaType == 'VIDEO'
                      ? Icons.video_file_outlined
                      : Icons.image_outlined,
                  color: appearance.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    attachment.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: 'Remover anexo',
                  onPressed: _sending
                      ? null
                      : () => setState(() {
                          _attachment = null;
                          _attachmentMediaType = null;
                        }),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          if (_moderationWarning != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  _moderationWarning!,
                  style: TextStyle(color: AppAppearance.error),
                ),
              ),
            ),
          if (_uploadProgress != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LinearProgressIndicator(value: _uploadProgress),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                tooltip: 'Anexar foto',
                onPressed: _sending || attachment != null
                    ? null
                    : () => _selectAttachment(video: false),
                icon: const Icon(Icons.add_photo_alternate_outlined),
              ),
              IconButton(
                tooltip: 'Anexar vídeo',
                onPressed: _sending || attachment != null
                    ? null
                    : () => _selectAttachment(video: true),
                icon: const Icon(Icons.video_call_outlined),
              ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  onChanged: (_) => setState(() {}),
                  enabled: !_sending,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 500,
                  decoration: InputDecoration(
                    hintText: 'Escreva um comentário...',
                    counterText: '',
                    border: const OutlineInputBorder(),
                    errorText: _moderationWarning,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _sending || _controller.text.trim().isEmpty
                    ? null
                    : _submit,
                tooltip: 'Enviar comentário',
                icon: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _commentsBody(AppAppearanceConfig appearance) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: TextStyle(color: appearance.muted)),
            TextButton(onPressed: _load, child: const Text('Tentar novamente')),
          ],
        ),
      );
    }
    if (_comments.isEmpty) {
      return Center(
        child: Text(
          'Seja a primeira pessoa a comentar.',
          style: TextStyle(color: appearance.muted),
        ),
      );
    }
    final roots = _comments
        .where((comment) => comment.parentId == null)
        .toList(growable: false);
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: roots.length,
      itemBuilder: (context, index) {
        final root = roots[index];
        final replies = _comments
            .where((comment) => comment.parentId == root.id)
            .toList(growable: false);
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            children: [
              _buildComment(root, appearance),
              for (final reply in replies)
                Padding(
                  padding: const EdgeInsets.only(left: 30, top: 12),
                  child: _buildComment(reply, appearance, isReply: true),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildComment(
    StoreFoodSocialComment comment,
    AppAppearanceConfig appearance, {
    bool isReply = false,
  }) {
    final author = comment.authorName?.trim();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: isReply ? 14 : 17,
          backgroundColor: appearance.primary.withValues(alpha: 0.1),
          backgroundImage: avatarImageProvider(comment.authorAvatarUrl),
          child: comment.authorAvatarUrl == null
              ? Text(
                  (author?.isNotEmpty == true ? author!.substring(0, 1) : 'C')
                      .toUpperCase(),
                  style: TextStyle(
                    color: appearance.primary,
                    fontSize: AppAppearance.fontSizeCaption,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                )
              : null,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                author?.isNotEmpty == true ? author! : 'Cliente',
                style: TextStyle(
                  color: appearance.text,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
              if (comment.comment.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  comment.comment,
                  style: TextStyle(color: appearance.text, height: 1.35),
                ),
              ],
              if (comment.attachmentUrl != null) ...[
                const SizedBox(height: 8),
                if (comment.attachmentMediaType == 'VIDEO')
                  _FoodSocialCommentVideo(
                    key: ValueKey('food-comment-video-${comment.id}'),
                    url: comment.attachmentUrl!,
                  )
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusMedium,
                    ),
                    child: OptimizedNetworkImage.network(
                      comment.attachmentUrl!,
                      width: double.infinity,
                      height: 220,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox(
                        height: 100,
                        child: Center(
                          child: Text('Não foi possível carregar a foto.'),
                        ),
                      ),
                    ),
                  ),
              ],
              Row(
                children: [
                  TextButton.icon(
                    onPressed: _updatingLikes.contains(comment.id)
                        ? null
                        : () => _toggleLike(comment),
                    icon: Icon(
                      comment.likedByMe
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      size: 17,
                      color: comment.likedByMe ? AppAppearance.error : null,
                    ),
                    label: Text('${comment.likeCount}'),
                  ),
                  if (!isReply)
                    TextButton(
                      onPressed: _sending
                          ? null
                          : () {
                              if (!context
                                  .read<AuthProvider>()
                                  .isAuthenticated) {
                                _requireLogin();
                                return;
                              }
                              setState(() => _replyTo = comment);
                            },
                      child: const Text('Responder'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FoodSocialCommentVideo extends StatefulWidget {
  const _FoodSocialCommentVideo({super.key, required this.url});

  final String url;

  @override
  State<_FoodSocialCommentVideo> createState() =>
      _FoodSocialCommentVideoState();
}

class _FoodSocialCommentVideoState extends State<_FoodSocialCommentVideo> {
  late final VideoPlayerController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      await _controller.initialize();
      if (mounted) setState(() {});
    } catch (error) {
      AppLogger.warn(
        'FoodSocialFeed',
        'Falha ao carregar vídeo do comentário: $error',
      );
      if (mounted) {
        setState(() => _error = 'Não foi possível carregar o vídeo.');
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
    child: GestureDetector(
      onTap: _controller.value.isInitialized
          ? () {
              if (_controller.value.isPlaying) {
                unawaited(_controller.pause());
              } else {
                unawaited(_controller.play());
              }
              setState(() {});
            }
          : null,
      child: AspectRatio(
        aspectRatio: _controller.value.isInitialized
            ? _controller.value.aspectRatio
            : 16 / 9,
        child: ColoredBox(
          color: AppAppearance.paletteBlack,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (_controller.value.isInitialized)
                VideoPlayer(_controller)
              else if (_error != null)
                Text(
                  _error!,
                  style: const TextStyle(color: AppAppearance.paletteWhite),
                )
              else
                const CircularProgressIndicator(
                  color: AppAppearance.paletteWhite,
                ),
              if (_controller.value.isInitialized)
                Icon(
                  _controller.value.isPlaying
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_fill,
                  size: 54,
                  color: AppAppearance.paletteWhite,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
