import 'package:flutter/material.dart';

import '../services/maps_service.dart';
import '../theme/app_appearance.dart';
import 'group_place_page.dart';
import 'place_detail_scaffold.dart';
import 'place_group_config.dart';
import 'fresh_buyer_storefront_widgets.dart';
import 'skeleton.dart';
import 'storefront_pages.dart';

/// Perfil e cardápio de restaurantes, lanchonetes, padarias e lojas de comida.
class FoodPlacePage extends StatefulWidget {
  final PlacePrediction prediction;
  final TokenProvider? tokenProvider;
  final String? publicSlug;
  final void Function(double lat, double lng)? onRideHere;

  const FoodPlacePage({
    super.key,
    required this.prediction,
    this.tokenProvider,
    this.publicSlug,
    this.onRideHere,
  });

  @override
  State<FoodPlacePage> createState() => _FoodPlacePageState();
}

class _FoodPlacePageState extends State<FoodPlacePage> {
  String? _selectedCategory;

  @override
  Widget build(BuildContext context) {
    return GroupPlacePage(
      prediction: widget.prediction,
      group: PlaceGroup.food,
      tokenProvider: widget.tokenProvider,
      publicSlug: widget.publicSlug,
      onRideHere: widget.onRideHere,
      sectionBuilder: (profile, catalog, loading, catalogLoadFailed) =>
          _menuSection(profile, catalog, loading, catalogLoadFailed),
    );
  }

  Widget _menuSection(
    PlaceProfileData? profile,
    List<PlaceCatalogItem> catalog,
    bool loading,
    bool catalogLoadFailed,
  ) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppAppearance.spacing12),
        child: ClientListCardSkeletonList(itemCount: 3),
      );
    }
    if (catalogLoadFailed) {
      return const PlaceCatalogEmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'Não foi possível carregar o cardápio',
        message: 'Verifique sua conexão e tente novamente mais tarde.',
      );
    }
    if (catalog.isEmpty) {
      return const PlaceCatalogEmptyState(
        icon: Icons.restaurant_menu_rounded,
        title: 'Cardápio ainda não disponível',
        message:
            'Este estabelecimento ainda não cadastrou produtos para consulta pelo app.',
      );
    }

    final storeKey = profile?.placeId.isNotEmpty == true
        ? profile!.placeId
        : widget.prediction.placeId;
    final storeName = profile?.name.isNotEmpty == true
        ? profile!.name
        : (widget.prediction.mainText ?? widget.prediction.description);
    final storePhone = profile?.social.whatsapp ?? profile?.phone;
    final categories = <String, List<PlaceCatalogItem>>{};
    for (final item in catalog) {
      final category = item.category.trim().isEmpty ? 'Outros' : item.category;
      categories.putIfAbsent(category, () => []).add(item);
    }
    final visibleCategories = _selectedCategory == null
        ? categories.entries
        : categories.entries.where((entry) => entry.key == _selectedCategory);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cardápio',
                    style: TextStyle(
                      fontSize: AppAppearance.fontSizeDisplaySmall,
                      fontWeight: AppAppearance.fontWeightBlack,
                      color: PlaceDetailColors.ink,
                    ),
                  ),
                  SizedBox(height: AppAppearance.layoutSize3),
                  Text(
                    'Escolha o que vai pedir',
                    style: TextStyle(
                      fontSize: AppAppearance.fontSizeSmall,
                      color: PlaceDetailColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${catalog.length} ${catalog.length == 1 ? 'item' : 'itens'}',
              style: const TextStyle(
                fontSize: AppAppearance.fontSizeCaption,
                fontWeight: AppAppearance.fontWeightBold,
                color: PlaceDetailColors.muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppAppearance.layoutSize12),
        FreshBuyerCategoryCarousel(
          categories: [
            for (final entry in categories.entries)
              FreshBuyerCategoryOption(
                label: entry.key,
                value: entry.key,
                imageUrl: entry.value.first.image.trim().isEmpty
                    ? null
                    : entry.value.first.image,
              ),
          ],
          selected: _selectedCategory,
          selectedColor: AppAppearance.freshBuyerFood,
          allLabel: 'Tudo',
          onSelected: (category) =>
              setState(() => _selectedCategory = category),
        ),
        const SizedBox(height: AppAppearance.layoutSize10),
        for (final category in visibleCategories) ...[
          Padding(
            padding: const EdgeInsets.only(
              top: AppAppearance.spacing8,
              bottom: AppAppearance.spacing10,
            ),
            child: Text(
              category.key,
              style: const TextStyle(
                fontSize: AppAppearance.fontSizeBodyLarge,
                fontWeight: AppAppearance.fontWeightBlack,
                color: PlaceDetailColors.ink,
              ),
            ),
          ),
          for (final item in category.value) ...[
            _dishCard(context, item, storeKey, storeName, storePhone),
            const SizedBox(height: AppAppearance.layoutSize10),
          ],
        ],
      ],
    );
  }

  Widget _dishCard(
    BuildContext context,
    PlaceCatalogItem item,
    String storeKey,
    String storeName,
    String? storePhone,
  ) {
    return Container(
      padding: const EdgeInsets.all(AppAppearance.spacing12),
      decoration: BoxDecoration(
        color: AppAppearance.surface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
        border: Border.all(color: AppAppearance.colorFFE8E8E8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeBody,
                    height: AppAppearance.layoutSize1_25,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                    color: PlaceDetailColors.ink,
                  ),
                ),
                if (item.description.isNotEmpty) ...[
                  const SizedBox(height: AppAppearance.layoutSize5),
                  Text(
                    item.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeCaption,
                      height: AppAppearance.layoutSize1_35,
                      color: PlaceDetailColors.muted,
                    ),
                  ),
                ],
                const SizedBox(height: AppAppearance.layoutSize9),
                Text(
                  item.price,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeBody,
                    fontWeight: AppAppearance.fontWeightBlack,
                    color: PlaceDetailColors.ink,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppAppearance.layoutSize12),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppAppearance.radiusSmall),
            child: SizedBox(
              width: AppAppearance.layoutSize96,
              height: AppAppearance.layoutSize96,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  StorefrontProductImage(
                    productName: item.name,
                    category: item.category,
                    imageUrl: item.image,
                  ),
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: IconButton.filled(
                      tooltip: 'Adicionar ${item.name} à sacola',
                      onPressed: () => _openProduct(
                        context,
                        item,
                        storeKey,
                        storeName,
                        storePhone,
                      ),
                      style: AppAppearance.iconButtonStyle(
                        backgroundColor: AppAppearance.surface,
                        foregroundColor: AppAppearance.foodPrimary,
                        minimumSize: const Size(
                          AppAppearance.layoutSize48,
                          AppAppearance.layoutSize48,
                        ),
                      ),
                      icon: const Icon(
                        Icons.add_rounded,
                        size: AppAppearance.layoutSize22,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openProduct(
    BuildContext context,
    PlaceCatalogItem item,
    String storeKey,
    String storeName,
    String? storePhone,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StoreProductPage(
          product: item,
          storeKey: storeKey,
          storeName: storeName,
          storePhone: storePhone,
          storeType: 'food',
        ),
      ),
    );
  }
}
