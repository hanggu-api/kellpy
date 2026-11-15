import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../../models/store.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/maps_service.dart' show TokenProvider;
import '../../services/store_cart.dart';
import '../../services/store_service.dart';
import '../../theme/app_appearance.dart';
import '../../utils/app_logger.dart';
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/backend_storefront_page.dart';
import '../../widgets/place_group_config.dart';
import '../../widgets/storefront_pages.dart' show StoreCartBar, StoreCartPage;

class PharmacyScreen extends StatefulWidget {
  const PharmacyScreen({super.key, this.storeService, this.locationProvider});

  final StoreService? storeService;
  final LocationProvider? locationProvider;

  @override
  State<PharmacyScreen> createState() => _PharmacyScreenState();
}

class _PharmacyScreenState extends State<PharmacyScreen> {
  static const _defaultLatitude = -5.5266;
  static const _defaultLongitude = -47.4777;
  static const _nearbySearchRadiusKm = 20.0;
  static const _pageSize = 30;

  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  late final StoreService _storeService;
  late final LocationProvider _locationProvider;
  late final TokenProvider _tokenProvider;
  late final bool _ownsStoreService;

  final List<PharmacyProductSearchResult> _products = [];
  List<StoreData> _nearbyPharmacies = const [];
  Timer? _searchDebounce;
  String? _error;
  String? _nearbyError;
  String? _cartStoreError;
  String? _cartStoreSlug;
  bool? _cartDeliveryEnabled;
  bool _loading = false;
  bool _loadingNearby = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _usingFallbackLocation = true;
  int _nextOffset = 0;
  int _request = 0;
  int _nearbyRequest = 0;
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
    _cartStoreError = null;
    _cartDeliveryEnabled = slug == null ? false : null;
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
      _usingFallbackLocation = false;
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
        _cartDeliveryEnabled = store.deliveryEnabled;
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
      setState(() => _cartStoreError = error.toString());
    }
  }

  void _onSearchChanged() {
    _searchDebounce?.cancel();
    final query = _searchController.text.trim();
    if (query.runes.length < 2) {
      _request++;
      setState(() {
        _products.clear();
        _error = null;
        _loading = false;
        _loadingMore = false;
        _hasMore = false;
        _nextOffset = 0;
      });
      if (query.isEmpty) {
        unawaited(_loadNearbyPharmacies());
      } else {
        _nearbyRequest++;
        setState(() {
          _nearbyPharmacies = const [];
          _nearbyError = null;
          _loadingNearby = false;
        });
      }
      return;
    }
    _nearbyRequest++;
    setState(() {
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
    final request = ++_nearbyRequest;
    _lastNearbySearchCenter = (latitude: _latitude, longitude: _longitude);
    setState(() {
      _nearbyPharmacies = const [];
      _loadingNearby = true;
      _nearbyError = null;
    });
    try {
      final snapshot = await _storeService.searchNearbyStores(
        lat: _latitude,
        lng: _longitude,
        type: 'pharmacy',
        radiusKm: _nearbySearchRadiusKm,
        limit: 50,
      );
      if (!mounted || request != _nearbyRequest) return;
      setState(() {
        _nearbyPharmacies = snapshot.stores
            .where((store) => store.type.toLowerCase() == 'pharmacy')
            .toList(growable: false);
        _loadingNearby = false;
      });
    } catch (error, stack) {
      if (!mounted || request != _nearbyRequest) return;
      AppLogger.error(
        'PharmacyScreen',
        'Não foi possível carregar as farmácias próximas.',
        error: error,
        stack: stack,
      );
      setState(() {
        _loadingNearby = false;
        _nearbyError =
            'Não foi possível carregar as farmácias próximas. Verifique a conexão e tente novamente.';
      });
    }
  }

  Future<void> _loadProducts({bool append = false}) async {
    final query = _searchController.text.trim();
    if (query.runes.length < 2) return;
    final request = ++_request;
    if (!append) {
      _lastSearchCenter = (latitude: _latitude, longitude: _longitude);
    }
    setState(() {
      if (append) {
        _loadingMore = true;
      } else {
        _loading = true;
        _products.clear();
        _nextOffset = 0;
      }
      _error = null;
    });
    try {
      final page = await _storeService.searchPharmacyProducts(
        query: query,
        lat: _latitude,
        lng: _longitude,
        limit: _pageSize,
        offset: append ? _nextOffset : 0,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _products.addAll(page.products);
        _hasMore = page.hasMore;
        _nextOffset = page.nextOffset;
      });
    } catch (error, stack) {
      if (!mounted || request != _request) return;
      AppLogger.error(
        'PharmacyScreen',
        'Não foi possível buscar medicamentos nas farmácias.',
        error: error,
        stack: stack,
      );
      setState(() {
        _error =
            'Não foi possível carregar os resultados. Verifique a conexão e tente novamente.';
      });
    } finally {
      if (mounted && request == _request) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _loadMoreWhenNearEnd() {
    if (!_scrollController.hasClients ||
        !_hasMore ||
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
      final replace = await showDialog<bool>(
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
      _cartDeliveryEnabled = result.store.deliveryEnabled;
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
    Scaffold(
      appBar: AppBar(title: const Text('Pedir remédio')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _searchController,
                  maxLength: 120,
                  textInputAction: TextInputAction.search,
                  onChanged: (_) => _onSearchChanged(),
                  onSubmitted: (_) => unawaited(_loadProducts()),
                  decoration: InputDecoration(
                    hintText: 'Nome do remédio ou da farmácia',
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
                const SizedBox(height: 8),
                Text(
                  _usingFallbackLocation
                      ? 'Busca em até 20 km do centro de Imperatriz.'
                      : 'Busca em até 20 km da sua localização.',
                  style: const TextStyle(
                    color: FreshBuyerStorefrontTheme.muted,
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
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _products.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => unawaited(_loadProducts()),
                child: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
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
      child: ListView.separated(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        itemCount:
            _products.length +
            (_loadingMore || (_error != null && _hasMore) ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index >= _products.length) {
            if (_error != null) {
              return TextButton.icon(
                onPressed: () => unawaited(_loadProducts(append: true)),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text(
                  'Não foi possível carregar mais. Tentar novamente',
                ),
              );
            }
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          return _productCard(_products[index]);
        },
      ),
    );
  }

  Widget _buildNearbyPharmacies() {
    if (_loadingNearby && _nearbyPharmacies.isEmpty) {
      return const Center(child: CircularProgressIndicator());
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
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        itemCount: _nearbyPharmacies.length + 1,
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
    final neighborhood = store.location.neighborhood?.trim();
    final city = store.location.city?.trim();
    final location = [neighborhood, city]
        .whereType<String>()
        .where((value) => value.isNotEmpty)
        .toSet()
        .join(' • ');
    final distance = store.distanceKm;
    final details = [
      if (distance != null)
        '${distance.toStringAsFixed(1).replaceAll('.', ',')} km',
      if (location.isNotEmpty) location,
    ].join(' • ');

    return Card(
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.local_pharmacy_outlined)),
        title: Text(store.name),
        subtitle: details.isEmpty ? null : Text(details),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: store.slug.isEmpty
            ? null
            : () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BackendStorefrontPage(
                    slug: store.slug,
                    tokenProvider: _tokenProvider,
                    initialStore: store,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _productCard(PharmacyProductSearchResult result) {
    final product = result.product;
    final address = [
      result.store.location.address,
      result.store.location.neighborhood,
      result.store.location.city,
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(', ');
    final isAdding = _addingProductId == product.id;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _productImage(product.imageUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        result.store.name,
                        style: const TextStyle(
                          color: FreshBuyerStorefrontTheme.muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (address.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          address,
                          style: const TextStyle(
                            color: FreshBuyerStorefrontTheme.muted,
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text('${result.distanceKm.toStringAsFixed(1)} km'),
                    ],
                  ),
                ),
              ],
            ),
            if (product.description.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(product.description),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatStorePrice(product.priceCents),
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (product.compareAtPriceCents != null)
                        Text(
                          formatStorePrice(product.compareAtPriceCents!),
                          style: const TextStyle(
                            decoration: TextDecoration.lineThrough,
                            color: FreshBuyerStorefrontTheme.muted,
                          ),
                        ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: isAdding ? null : () => _addProduct(result),
                  icon: isAdding
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_shopping_cart_rounded),
                  label: const Text('Adicionar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _productImage(String? imageUrl) {
    if (imageUrl == null || imageUrl.trim().isEmpty) {
      return const SizedBox(
        width: 56,
        height: 56,
        child: Icon(Icons.medication_outlined, size: 32),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        imageUrl,
        width: 56,
        height: 56,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox(
          width: 56,
          height: 56,
          child: Icon(Icons.medication_outlined, size: 32),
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
      );
    } else if (hasCartItems &&
        cart.storeKey != null &&
        _cartDeliveryEnabled != null) {
      cartFooter = StoreCartBar(
        storeKey: cart.storeKey!,
        storeSlug: cart.storeSlug,
        deliveryEnabled: _cartDeliveryEnabled!,
        tokenProvider: _tokenProvider,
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
        padding: EdgeInsets.all(8),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?cartFooter,
        const ClientSectionNavigationBar(currentLocation: '/client/pharmacies'),
      ],
    );
  }
}
