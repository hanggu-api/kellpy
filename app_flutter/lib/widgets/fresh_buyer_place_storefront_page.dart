import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/maps_service.dart';
import '../services/store_cart.dart';
import '../theme/app_appearance.dart';
import 'fresh_buyer_storefront_widgets.dart';
import 'fresh_buyer_search_overlay.dart';
import 'place_group_config.dart';
import 'skeleton.dart';
import 'storefront_pages.dart';

class FreshBuyerPlaceStorefrontPage extends StatefulWidget {
  const FreshBuyerPlaceStorefrontPage({
    super.key,
    required this.prediction,
    required this.group,
    required this.profile,
    required this.catalog,
    required this.loading,
    required this.catalogLoadFailed,
    required this.storeKey,
    this.tokenProvider,
    this.onRideHere,
    this.onShare,
  });

  final PlacePrediction prediction;
  final PlaceGroup group;
  final PlaceProfileData? profile;
  final List<PlaceCatalogItem> catalog;
  final bool loading;
  final bool catalogLoadFailed;
  final String storeKey;
  final TokenProvider? tokenProvider;
  final VoidCallback? onRideHere;
  final VoidCallback? onShare;

  @override
  State<FreshBuyerPlaceStorefrontPage> createState() =>
      _FreshBuyerPlaceStorefrontPageState();
}

class _FreshBuyerPlaceStorefrontPageState
    extends State<FreshBuyerPlaceStorefrontPage> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String? _selectedCategory;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<FreshBuyerCategoryOption> get _categories {
    final options = <FreshBuyerCategoryOption>[];
    final names = <String>{};
    for (final item in widget.catalog) {
      final name = item.category.trim();
      if (name.isEmpty || !names.add(name)) continue;
      options.add(
        FreshBuyerCategoryOption(
          label: name,
          value: name,
          imageUrl: item.image.trim().isEmpty ? null : item.image,
        ),
      );
    }
    return options;
  }

  List<PlaceCatalogItem> get _filteredProducts {
    final query = _query.trim().toLowerCase();
    return widget.catalog
        .where((item) {
          final matchesCategory =
              _selectedCategory == null ||
              item.category.trim() == _selectedCategory;
          final matchesQuery =
              query.isEmpty ||
              '${item.name} ${item.description} ${item.category}'
                  .toLowerCase()
                  .contains(query);
          return matchesCategory && matchesQuery;
        })
        .toList(growable: false);
  }

  List<PlaceCatalogItem> get _offers => widget.catalog
      .where((item) {
        final current = item.priceCents ?? parseStorePriceCents(item.price);
        final original = item.priceOriginal == null
            ? null
            : parseStorePriceCents(item.priceOriginal!);
        return current != null && original != null && original > current;
      })
      .take(5)
      .toList(growable: false);

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final groupConfig = PlaceGroupConfig.of(widget.group);
    final title = profile?.name.trim().isNotEmpty == true
        ? profile!.name
        : widget.prediction.mainText ?? widget.prediction.description;
    final phone = profile?.social.whatsapp ?? profile?.phone;
    final categories = _categories;
    final products = _filteredProducts;

    return FreshBuyerStorefrontTheme.wrap(
      context,
      Scaffold(
        backgroundColor: FreshBuyerStorefrontTheme.surface,
        body: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                if (widget.onShare != null)
                  IconButton(
                    tooltip: 'Compartilhar loja',
                    onPressed: widget.onShare,
                    icon: const Icon(Icons.share_outlined),
                  ),
              ],
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                AppAppearance.pageGutter(context),
                AppAppearance.spacing5,
                AppAppearance.pageGutter(context),
                AppAppearance.spacing5,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FreshBuyerStoreIdentity(
                      name: title,
                      subtitle: profile?.category?.trim().isNotEmpty == true
                          ? profile!.category!
                          : groupConfig.catalogTitle,
                      imageUrl: profile?.profileImageUrl ?? profile?.coverUrl,
                      status:
                          profile?.openStatusLabel ??
                          widget.prediction.openStatusLabel,
                    ),
                    if (profile?.ratingLabel != null ||
                        widget.prediction.distanceLabel.isNotEmpty ||
                        widget.prediction.durationLabel.isNotEmpty) ...[
                      const SizedBox(height: AppAppearance.layoutSize14),
                      Wrap(
                        spacing: 14,
                        runSpacing: 8,
                        children: [
                          if (profile?.ratingLabel != null)
                            _StoreMeta(
                              icon: Icons.star_rounded,
                              label:
                                  '${profile!.ratingLabel}'
                                  '${profile.userRatingsTotal == null ? '' : ' (${profile.userRatingsTotal})'}',
                              iconColor: AppAppearance.colorFFFFB400,
                            ),
                          if (widget.prediction.distanceLabel.isNotEmpty)
                            _StoreMeta(
                              icon: Icons.place_outlined,
                              label: widget.prediction.distanceLabel,
                            ),
                          if (widget.prediction.durationLabel.isNotEmpty)
                            _StoreMeta(
                              icon: Icons.access_time_rounded,
                              label: widget.prediction.durationLabel,
                            ),
                        ],
                      ),
                    ],
                    if (profile?.editorial?.trim().isNotEmpty == true) ...[
                      const SizedBox(height: AppAppearance.layoutSize12),
                      Text(
                        profile!.editorial!,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: FreshBuyerStorefrontTheme.muted,
                          height: AppAppearance.layoutSize1_4,
                          fontSize: AppAppearance.fontSizeBodyCompact,
                        ),
                      ),
                    ],
                    if (widget.onRideHere != null) ...[
                      const SizedBox(height: AppAppearance.layoutSize14),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: widget.onRideHere,
                          icon: const Icon(Icons.directions_car_rounded),
                          label: const Text('Chamar carro até aqui'),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppAppearance.layoutSize20),
                    FreshBuyerSearchField(
                      controller: _searchController,
                      query: _query,
                      hint: groupConfig.searchHint,
                      readOnly: true,
                      onTap: () => _openSearch(title, phone),
                      onChanged: (value) => setState(() {
                        _query = value;
                        _selectedCategory = null;
                      }),
                    ),
                    if (_offers.isNotEmpty) ...[
                      const SizedBox(height: AppAppearance.layoutSize5),
                      FreshBuyerOfferCarousel(
                        products: _offers,
                        onProductTap: (product) =>
                            _openProduct(product, title, phone),
                      ),
                    ],
                    if (categories.isNotEmpty) ...[
                      const SizedBox(height: AppAppearance.layoutSize24),
                      const FreshBuyerSectionTitle('Categorias'),
                      const SizedBox(height: AppAppearance.layoutSize12),
                      FreshBuyerCategoryCarousel(
                        categories: categories,
                        selected: _selectedCategory,
                        selectedColor: widget.group == PlaceGroup.food
                            ? AppAppearance.freshBuyerFood
                            : null,
                        onSelected: (category) =>
                            setState(() => _selectedCategory = category),
                      ),
                    ],
                    const SizedBox(height: AppAppearance.layoutSize22),
                    FreshBuyerSectionTitle(
                      _selectedCategory ?? groupConfig.catalogTitle,
                      trailing:
                          '${products.length} ${products.length == 1 ? 'item' : 'itens'}',
                    ),
                    if (_selectedCategory == null) ...[
                      const SizedBox(height: AppAppearance.layoutSize3),
                      Text(
                        groupConfig.catalogDescription,
                        style: const TextStyle(
                          color: FreshBuyerStorefrontTheme.muted,
                          fontSize: AppAppearance.fontSizeBody,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppAppearance.layoutSize14),
                  ],
                ),
              ),
            ),
            if (widget.loading)
              const SliverProductCardSkeletonGrid(itemCount: 4)
            else if (widget.catalogLoadFailed)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  AppAppearance.spacing10,
                  AppAppearance.spacing10,
                  AppAppearance.spacing10,
                  AppAppearance.spacing10,
                ),
                sliver: SliverToBoxAdapter(
                  child: FreshBuyerEmptyState(
                    title: 'Não foi possível carregar o catálogo',
                    message:
                        'Verifique sua conexão e tente novamente mais tarde.',
                    icon: Icons.cloud_off_rounded,
                  ),
                ),
              )
            else if (products.isEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing5,
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing5,
                ),
                sliver: SliverToBoxAdapter(
                  child: FreshBuyerEmptyState(
                    title: _query.isEmpty
                        ? groupConfig.emptyCatalogTitle
                        : 'Nenhum item encontrado',
                    message: _query.isEmpty
                        ? groupConfig.emptyCatalogMessage
                        : 'Tente outra busca ou escolha uma categoria diferente.',
                    icon: _query.isEmpty
                        ? Icons.inventory_2_outlined
                        : Icons.search_off_rounded,
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing0,
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing18,
                ),
                sliver: SliverLayoutBuilder(
                  builder: (context, constraints) {
                    const crossAxisSpacing = 16.0;
                    final cardWidth =
                        (constraints.crossAxisExtent - crossAxisSpacing) / 2;
                    return SliverGrid.builder(
                      itemCount: products.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisExtent: (cardWidth + 152)
                            .clamp(336, 600)
                            .toDouble(),
                        mainAxisSpacing: 20,
                        crossAxisSpacing: crossAxisSpacing,
                      ),
                      itemBuilder: (context, index) {
                        final product = products[index];
                        return FreshBuyerProductCard(
                          product: product,
                          onTap: () => _openProduct(product, title, phone),
                        );
                      },
                    );
                  },
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                AppAppearance.pageGutter(context),
                AppAppearance.spacing10,
                AppAppearance.pageGutter(context),
                AppAppearance.spacing28,
              ),
              sliver: SliverToBoxAdapter(
                child: _storeInformation(profile, phone),
              ),
            ),
          ],
        ),
        bottomNavigationBar: StoreCartBar(
          storeKey: widget.storeKey,
          tokenProvider: widget.tokenProvider,
        ),
      ),
    );
  }

  Future<void> _openSearch(String storeName, String? phone) async {
    final selected = await showFreshBuyerSearch<PlaceCatalogItem>(
      context: context,
      controller: _searchController,
      hint: PlaceGroupConfig.of(widget.group).searchHint,
      onChanged: (query) {
        if (!mounted) return;
        setState(() {
          _query = query;
          _selectedCategory = null;
        });
      },
      resultsBuilder: _searchResults,
    );
    if (selected != null) _openProduct(selected, storeName, phone);
  }

  Widget _searchResults(
    BuildContext context,
    String query,
    VoidCallback onRetry,
  ) {
    if (widget.loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppAppearance.spacing8),
        child: ClientListCardSkeletonList(itemCount: 2),
      );
    }
    if (widget.catalogLoadFailed) {
      return const FreshBuyerEmptyState(
        title: 'Não foi possível carregar o catálogo',
        message: 'Verifique sua conexão e tente novamente mais tarde.',
        icon: Icons.cloud_off_rounded,
      );
    }

    final normalizedQuery = query.trim().toLowerCase();
    final products = widget.catalog
        .where(
          (item) =>
              normalizedQuery.isEmpty ||
              '${item.name} ${item.description} ${item.category}'
                  .toLowerCase()
                  .contains(normalizedQuery),
        )
        .toList(growable: false);
    if (products.isEmpty) {
      return FreshBuyerEmptyState(
        title: normalizedQuery.isEmpty
            ? 'Catálogo vazio'
            : 'Nenhum item encontrado',
        message: normalizedQuery.isEmpty
            ? 'Esta loja ainda não cadastrou produtos.'
            : 'Tente outra busca.',
        icon: Icons.search_off_rounded,
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing8),
      itemCount: products.length,
      separatorBuilder: (_, _) =>
          const Divider(height: AppAppearance.layoutSize1, indent: 76),
      itemBuilder: (context, index) {
        final product = products[index];
        final imageUrl = product.image.trim();
        return ListTile(
          minVerticalPadding: 12,
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(AppAppearance.radiusSmall),
            child: SizedBox(
              width: AppAppearance.layoutSize52,
              height: AppAppearance.layoutSize52,
              child: StorefrontProductImage(
                productName: product.name,
                category: product.category,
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
              product.price,
            ].where((value) => value.trim().isNotEmpty).join(' • '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).pop(product),
        );
      },
    );
  }

  Widget _storeInformation(PlaceProfileData? profile, String? phone) {
    if (profile == null) return const SizedBox.shrink();
    final hasAddress = profile.address.trim().isNotEmpty;
    final hasHours = profile.openingHours.isNotEmpty;
    final hasContacts =
        phone?.trim().isNotEmpty == true ||
        profile.website?.trim().isNotEmpty == true ||
        profile.social.instagram?.trim().isNotEmpty == true ||
        profile.social.facebook?.trim().isNotEmpty == true;
    if (!hasAddress && !hasHours && !hasContacts) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const FreshBuyerSectionTitle('Informações da loja'),
        if (hasAddress) ...[
          const SizedBox(height: AppAppearance.layoutSize8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.location_on_outlined),
            title: Text(profile.address),
            subtitle: const Text('Endereço'),
            onTap: profile.directionsUrl.isEmpty
                ? null
                : () => _openLink(profile.directionsUrl),
          ),
        ],
        if (hasHours) ...[
          const SizedBox(height: AppAppearance.layoutSize8),
          const FreshBuyerSectionTitle('Horários'),
          const SizedBox(height: AppAppearance.layoutSize6),
          for (final hours in profile.openingHours)
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppAppearance.spacing3,
              ),
              child: Text(
                hours,
                style: const TextStyle(
                  color: FreshBuyerStorefrontTheme.muted,
                  fontSize: AppAppearance.fontSizeBody,
                ),
              ),
            ),
        ],
        if (hasContacts) ...[
          const SizedBox(height: AppAppearance.layoutSize18),
          _contactActions(profile, phone),
        ],
      ],
    );
  }

  Widget _contactActions(PlaceProfileData profile, String? phone) {
    final actions = <({String label, IconData icon, String? url})>[
      if (phone?.trim().isNotEmpty == true)
        (
          label: 'WhatsApp',
          icon: Icons.chat_bubble_outline_rounded,
          url: _whatsAppUrl(phone!),
        ),
      if (profile.website?.trim().isNotEmpty == true)
        (label: 'Site', icon: Icons.language_rounded, url: profile.website),
      if (profile.social.instagram?.trim().isNotEmpty == true)
        (
          label: 'Instagram',
          icon: Icons.camera_alt_outlined,
          url: profile.social.instagram,
        ),
      if (profile.social.facebook?.trim().isNotEmpty == true)
        (
          label: 'Facebook',
          icon: Icons.facebook_rounded,
          url: profile.social.facebook,
        ),
    ];
    if (actions.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final action in actions)
          OutlinedButton.icon(
            onPressed: action.url == null ? null : () => _openLink(action.url!),
            icon: Icon(action.icon, size: AppAppearance.layoutSize18),
            label: Text(action.label),
          ),
      ],
    );
  }

  void _openProduct(PlaceCatalogItem product, String storeName, String? phone) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StoreProductPage(
          product: product,
          storeKey: widget.storeKey,
          storeName: storeName,
          storePhone: phone,
          storeType:
              widget.prediction.meta?['storeType'] as String? ??
              widget.prediction.meta?['category'] as String? ??
              (widget.prediction.types.isNotEmpty
                  ? widget.prediction.types.join(' ')
                  : widget.group.name),
        ),
      ),
    );
  }

  String? _whatsAppUrl(String phone) {
    final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    return Uri.https('wa.me', '/$digits').toString();
  }

  Future<void> _openLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !const {'http', 'https'}.contains(uri.scheme)) {
      _showLinkError();
      return;
    }
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
          mounted) {
        _showLinkError();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível abrir o link: $error')),
        );
      }
    }
  }

  void _showLinkError() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Não foi possível abrir este link.')),
    );
  }
}

class _StoreMeta extends StatelessWidget {
  const _StoreMeta({required this.icon, required this.label, this.iconColor});

  final IconData icon;
  final String label;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: AppAppearance.layoutSize17, color: iconColor),
      const SizedBox(width: AppAppearance.layoutSize5),
      Text(
        label,
        style: const TextStyle(
          color: FreshBuyerStorefrontTheme.muted,
          fontSize: AppAppearance.fontSizeSmall,
          fontWeight: AppAppearance.fontWeightSemiBold,
        ),
      ),
    ],
  );
}
