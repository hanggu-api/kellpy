import 'package:flutter/material.dart';

import '../models/store.dart';
import '../services/dish_illustration_service.dart';
import '../services/store_cart.dart' show formatStorePrice;
import 'fresh_buyer_storefront_widgets.dart' show FreshBuyerProductCard;
import 'place_group_config.dart' show PlaceCatalogItem;

class StoreProductSearchCard extends StatelessWidget {
  const StoreProductSearchCard({
    super.key,
    required this.product,
    required this.store,
    required this.distanceKm,
    required this.actionLabel,
    required this.onTap,
    this.onAction,
    this.isLoading = false,
    this.imageCategory,
    this.illustrationService,
  });

  final StoreProduct product;
  final StoreData store;
  final double distanceKm;
  final String actionLabel;
  final VoidCallback onTap;
  final VoidCallback? onAction;
  final bool isLoading;
  final String? imageCategory;
  final DishIllustrationService? illustrationService;

  @override
  Widget build(BuildContext context) => FreshBuyerProductCard(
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
      category: product.category ?? imageCategory ?? 'Outros',
    ),
    onTap: onTap,
    onAction: onAction,
    actionTooltip: actionLabel,
    isActionLoading: isLoading,
    imageCategory: imageCategory,
    illustrationService: illustrationService,
    supportingText: '${store.name} · ${distanceKm.toStringAsFixed(1)} km',
  );
}
