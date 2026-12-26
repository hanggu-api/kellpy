import 'package:flutter/material.dart';

import '../models/store.dart';
import '../services/dish_illustration_service.dart';
import '../services/store_cart.dart' show formatStorePrice;
import '../theme/app_appearance.dart';
import 'fresh_buyer_storefront_widgets.dart'
    show FreshBuyerProductCard, StorefrontProductImage;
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
    this.horizontal = false,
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
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final isPharmacy = FreshBuyerStorefrontTheme.isPharmacyType(store.type);
    if (horizontal) return _horizontalCard(context);
    return FreshBuyerProductCard(
      product: _catalogItem,
      onTap: onTap,
      onAction: onAction,
      actionTooltip: actionLabel,
      isActionLoading: isLoading,
      actionIcon: isPharmacy ? Icons.add_rounded : null,
      actionColor: isPharmacy ? FreshBuyerStorefrontTheme.pharmacyAction : null,
      imageCategory: imageCategory,
      illustrationService: illustrationService,
      supportingText: '${store.name} · ${distanceKm.toStringAsFixed(1)} km',
    );
  }

  PlaceCatalogItem get _catalogItem => PlaceCatalogItem(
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
  );

  Widget _horizontalCard(BuildContext context) => Material(
    color: AppAppearance.surface,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        height: AppAppearance.layoutSize160,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 122,
              child: Center(
                child: SizedBox(
                  width: AppAppearance.layoutSize112,
                  height: AppAppearance.layoutSize112,
                  child: StorefrontProductImage(
                    productName: product.name,
                    category: imageCategory ?? product.category ?? 'Produto',
                    imageUrl: product.imageUrl,
                    illustrationService: illustrationService,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppAppearance.spacing12,
                  AppAppearance.spacing4,
                  AppAppearance.spacing8,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeSmall,
                        fontWeight: AppAppearance.fontWeightBold,
                      ),
                    ),
                    const SizedBox(height: AppAppearance.spacing2),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            store.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppAppearance.appRed,
                              fontSize: AppAppearance.fontSizeCaption,
                              fontWeight: AppAppearance.fontWeightBold,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppAppearance.spacing4),
                        Text(
                          '${distanceKm.toStringAsFixed(1)} km',
                          style: const TextStyle(
                            color: AppAppearance.paletteBlack54,
                            fontSize: AppAppearance.fontSizeCaption,
                          ),
                        ),
                      ],
                    ),
                    if (store.deliveryEnabled || store.pickupEnabled) ...[
                      const SizedBox(height: AppAppearance.spacing2),
                      Wrap(
                        spacing: AppAppearance.spacing8,
                        runSpacing: AppAppearance.spacing4,
                        children: [
                          if (store.deliveryEnabled)
                            _serviceOption(
                              Image.asset(
                                'assets/icon/icone2/entrega-de-alimentos.webp',
                                width: AppAppearance.layoutSize20,
                                height: AppAppearance.layoutSize20,
                                excludeFromSemantics: true,
                              ),
                              'Entrega',
                            ),
                          if (store.pickupEnabled)
                            _serviceOption(
                              const Icon(
                                Icons.storefront_outlined,
                                size: AppAppearance.layoutSize20,
                              ),
                              'Retirada',
                            ),
                        ],
                      ),
                    ],
                    const Spacer(),
                    Text(
                      formatStorePrice(product.priceCents),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppAppearance.positive,
                        fontSize: AppAppearance.fontSizeBodyLarge,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton.icon(
                            onPressed: onTap,
                            icon: const Icon(
                              Icons.info_outline_rounded,
                              size: AppAppearance.layoutSize18,
                            ),
                            label: const Text(
                              'Ver detalhes',
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppAppearance.fontSizeCaption,
                              ),
                            ),
                            style: AppAppearance.textButtonStyle(
                              minimumSize: const Size(0, 48),
                              padding: EdgeInsets.zero,
                              alignment: Alignment.centerLeft,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          key: ValueKey('add-search-product-${product.id}'),
                          onPressed: isLoading ? null : onAction ?? onTap,
                          style: AppAppearance.textButtonStyle(
                            foregroundColor:
                                FreshBuyerStorefrontTheme.isPharmacyType(
                                  store.type,
                                )
                                ? FreshBuyerStorefrontTheme.pharmacyAction
                                : AppAppearance.paletteBlack,
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppAppearance.spacing4,
                            ),
                          ),
                          icon: isLoading
                              ? const SizedBox(
                                  width: AppAppearance.layoutSize20,
                                  height: AppAppearance.layoutSize20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: AppAppearance.layoutSize2,
                                    color: AppAppearance.colorFF1DB56A,
                                  ),
                                )
                              : FreshBuyerStorefrontTheme.isPharmacyType(
                                  store.type,
                                )
                              ? const Icon(Icons.add_rounded)
                              : Image.asset(
                                  'assets/icon/icone2/sacolas-de-compras.webp',
                                  width: AppAppearance.layoutSize34,
                                  height: AppAppearance.layoutSize34,
                                  excludeFromSemantics: true,
                                ),
                          label: Text(isLoading ? 'Adicionando' : 'Adicionar'),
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
  );

  Widget _serviceOption(Widget icon, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      icon,
      const SizedBox(width: AppAppearance.spacing4),
      Text(
        label,
        style: const TextStyle(
          color: AppAppearance.paletteBlack54,
          fontSize: AppAppearance.fontSizeBody,
          fontWeight: AppAppearance.fontWeightSemiBold,
        ),
      ),
    ],
  );
}
