import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../constants/api_config.dart';
import '../../models/store.dart';
import '../../providers/auth_provider.dart';
import '../../services/store_cart.dart';
import '../../services/store_service.dart';
import '../../theme/app_appearance.dart';
import '../../utils/app_logger.dart';
import '../../widgets/backend_storefront_page.dart';
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/skeleton.dart';

class ClientFavoritesScreen extends StatefulWidget {
  const ClientFavoritesScreen({super.key});

  @override
  State<ClientFavoritesScreen> createState() => _ClientFavoritesScreenState();
}

class _ClientFavoritesScreenState extends State<ClientFavoritesScreen>
    with SingleTickerProviderStateMixin {
  late final StoreService _storeService;
  late final TabController _tabController;
  ClientFavorites? _favorites;
  final Set<String> _savingFavorites = {};
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    final auth = context.read<AuthProvider>();
    _storeService = StoreService(tokenProvider: () => auth.token);
    unawaited(_load());
  }

  @override
  void dispose() {
    _tabController.dispose();
    _storeService.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final favorites = await _storeService.getClientFavorites();
      if (!mounted) return;
      setState(() {
        _favorites = favorites;
        _loading = false;
      });
    } catch (error, stack) {
      AppLogger.warn(
        'ClientFavorites',
        'Não foi possível carregar os favoritos do cliente.',
        error: error,
        stack: stack,
      );
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível carregar seus favoritos.';
        _loading = false;
      });
    }
  }

  Future<void> _removeStore(StoreData store) async {
    final key = 'store:${store.id}';
    setState(() => _savingFavorites.add(key));
    try {
      await _storeService.setStoreFavorite(storeId: store.id, favorite: false);
      if (!mounted) return;
      setState(() {
        final favorites = _favorites!;
        _favorites = ClientFavorites(
          stores: favorites.stores
              .where((favorite) => favorite.id != store.id)
              .toList(growable: false),
          products: favorites.products,
        );
      });
    } catch (error, stack) {
      AppLogger.warn(
        'ClientFavorites',
        'Não foi possível remover a loja dos favoritos.',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível remover favorito: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingFavorites.remove(key));
    }
  }

  Future<void> _removeProduct(StoreProductFavorite favorite) async {
    final key = 'product:${favorite.product.id}';
    setState(() => _savingFavorites.add(key));
    try {
      await _storeService.setProductFavorite(
        productId: favorite.product.id,
        favorite: false,
      );
      if (!mounted) return;
      setState(() {
        final current = _favorites!;
        _favorites = ClientFavorites(
          stores: current.stores,
          products: current.products
              .where((item) => item.product.id != favorite.product.id)
              .toList(growable: false),
        );
      });
    } catch (error, stack) {
      AppLogger.warn(
        'ClientFavorites',
        'Não foi possível remover o produto dos favoritos.',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível remover favorito: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingFavorites.remove(key));
    }
  }

  Future<void> _openStore(String slug, {String? productId}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BackendStorefrontPage(
          slug: slug,
          initialProductId: productId,
          tokenProvider: () => context.read<AuthProvider>().token,
          loadingWidget: const ClientScreenSkeleton(itemCount: 3),
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => FreshBuyerStorefrontTheme.wrap(
    context,
    Scaffold(
      appBar: AppBar(
        title: const Text('Favoritos'),
        actions: [
          IconButton(
            tooltip: 'Atualizar favoritos',
            onPressed: _loading ? null : () => unawaited(_load()),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Lojas'),
            Tab(text: 'Produtos'),
          ],
        ),
      ),
      body: _loading && _favorites == null
          ? const Center(child: ClientListCardSkeletonList(itemCount: 3))
          : _error != null && _favorites == null
          ? _loadError()
          : TabBarView(
              controller: _tabController,
              children: [
                _storeList(_favorites?.stores ?? const []),
                _productList(_favorites?.products ?? const []),
              ],
            ),
      bottomNavigationBar: const ClientSectionNavigationBar(
        currentLocation: '/client/favorites',
      ),
    ),
  );

  Widget _loadError() => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppAppearance.spacing24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, size: AppAppearance.layoutSize42),
          const SizedBox(height: AppAppearance.layoutSize10),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: AppAppearance.layoutSize8),
          FilledButton.icon(
            onPressed: () => unawaited(_load()),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    ),
  );

  Widget _storeList(List<StoreData> stores) {
    if (stores.isEmpty) {
      return _emptyState(
        icon: Icons.storefront_outlined,
        message: 'Suas lojas favoritas aparecerão aqui.',
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppAppearance.pageGutter(context),
          AppAppearance.spacing16,
          AppAppearance.pageGutter(context),
          AppAppearance.spacing16,
        ),
        itemCount: stores.length,
        separatorBuilder: (_, _) =>
            const SizedBox(height: AppAppearance.layoutSize8),
        itemBuilder: (context, index) {
          final store = stores[index];
          final key = 'store:${store.id}';
          final image = store.heroImage ?? store.coverImage;
          return Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              minVerticalPadding: 12,
              leading: _thumbnail(image, Icons.storefront_outlined),
              title: Text(
                store.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
              subtitle: Text(
                [
                  store.type.replaceAll('_', ' '),
                  if (store.ratingAvg != null)
                    '${store.ratingAvg!.toStringAsFixed(1)} ★',
                ].join(' • '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: _removeButton(
                key,
                () => _removeStore(store),
                'Remover loja dos favoritos',
              ),
              onTap: () => _openStore(store.slug),
            ),
          );
        },
      ),
    );
  }

  Widget _productList(List<StoreProductFavorite> products) {
    if (products.isEmpty) {
      return _emptyState(
        icon: Icons.favorite_border_rounded,
        message: 'Seus produtos favoritos aparecerão aqui.',
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppAppearance.pageGutter(context),
          AppAppearance.spacing16,
          AppAppearance.pageGutter(context),
          AppAppearance.spacing16,
        ),
        itemCount: products.length,
        separatorBuilder: (_, _) =>
            const SizedBox(height: AppAppearance.layoutSize8),
        itemBuilder: (context, index) {
          final favorite = products[index];
          final product = favorite.product;
          final key = 'product:${product.id}';
          return Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              minVerticalPadding: 12,
              leading: _thumbnail(product.imageUrl, Icons.inventory_2_outlined),
              title: Text(
                product.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
              subtitle: Text(
                '${favorite.storeName} • '
                '${formatStorePrice(product.priceCents)}'
                '${product.ratingAvg == null ? '' : ' • ${product.ratingAvg!.toStringAsFixed(1)} ★'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: _removeButton(
                key,
                () => _removeProduct(favorite),
                'Remover produto dos favoritos',
              ),
              onTap: () =>
                  _openStore(favorite.storeSlug, productId: product.id),
            ),
          );
        },
      ),
    );
  }

  Widget _removeButton(String key, VoidCallback onPressed, String tooltip) =>
      IconButton(
        tooltip: tooltip,
        onPressed: _savingFavorites.contains(key) ? null : onPressed,
        icon: _savingFavorites.contains(key)
            ? const SizedBox(
                width: AppAppearance.layoutSize20,
                height: AppAppearance.layoutSize20,
                child: CircularProgressIndicator(
                  strokeWidth: AppAppearance.layoutSize2,
                ),
              )
            : const Icon(
                Icons.favorite_rounded,
                color: AppAppearance.palettePink,
              ),
      );

  Widget _thumbnail(String? image, IconData fallback) {
    final source = image?.trim();
    if (source == null || source.isEmpty) {
      return CircleAvatar(
        backgroundColor: FreshBuyerStorefrontTheme.canvas,
        child: Icon(fallback),
      );
    }
    final uri = Uri.tryParse(source);
    final imageUrl = uri?.hasScheme == true
        ? source
        : Uri.parse(ApiConfig.baseUrl).resolve(source).toString();
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppAppearance.radiusSmall),
      child: SizedBox(
        width: AppAppearance.layoutSize52,
        height: AppAppearance.layoutSize52,
        child: Image.network(
          imageUrl,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => ColoredBox(
            color: FreshBuyerStorefrontTheme.canvas,
            child: Icon(fallback),
          ),
        ),
      ),
    );
  }

  Widget _emptyState({required IconData icon, required String message}) =>
      Center(
        child: Padding(
          padding: const EdgeInsets.all(AppAppearance.spacing24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: AppAppearance.layoutSize42,
                color: FreshBuyerStorefrontTheme.muted,
              ),
              const SizedBox(height: AppAppearance.layoutSize10),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: AppAppearance.layoutSize8),
              TextButton(
                onPressed: () => context.go('/client/explore'),
                child: const Text('Explorar lojas'),
              ),
            ],
          ),
        ),
      );
}
