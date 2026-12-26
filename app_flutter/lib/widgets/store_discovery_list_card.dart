import 'package:flutter/material.dart';

import '../models/store.dart';
import '../theme/app_appearance.dart';
import '../utils/place_category_translation.dart';
import '../utils/store_category_images.dart';
import '../utils/store_image_helpers.dart';
import 'optimized_network_image.dart';
import 'remote_asset_image.dart';
import 'store_category_photo.dart';
import 'hours_section.dart';

class StoreDiscoveryListCard extends StatelessWidget {
  const StoreDiscoveryListCard({
    super.key,
    required this.store,
    this.categoryLabel,
    this.distanceLabel,
    this.address,
    this.imageUrl,
    this.imageAsset,
    this.categoryImage,
    this.showStatus = true,
    this.now,
    this.fallbackIcon = Icons.storefront_rounded,
    this.onDetails,
    this.onRequestCar,
    this.onRequestMoto,
    this.trailingAction,
  });

  factory StoreDiscoveryListCard.fromStore({
    Key? key,
    required StoreData store,
    VoidCallback? onDetails,
    VoidCallback? onRequestCar,
    VoidCallback? onRequestMoto,
    Widget? trailingAction,
  }) {
    final rawCategory = store.categoryName?.trim().isNotEmpty == true
        ? store.categoryName!.trim()
        : store.type;
    final category = translatePlaceCategory(rawCategory);
    final address =
        [
              store.location.address,
              store.location.neighborhood,
              store.location.city,
            ]
            .whereType<String>()
            .map((value) => value.trim())
            .where((value) {
              return value.isNotEmpty;
            })
            .toSet()
            .join(' • ');
    final distance = store.distanceKm == null
        ? null
        : '${store.distanceKm!.toStringAsFixed(1).replaceAll('.', ',')} km';

    return StoreDiscoveryListCard(
      key: key,
      store: store,
      categoryLabel: category,
      distanceLabel: distance,
      address: address,
      imageUrl: store.heroImage ?? store.coverImage,
      imageAsset: storeCardImageAsset(store),
      categoryImage:
          StoreCategoryImages.forCategory(rawCategory) ??
          StoreCategoryImages.forCategory(category),
      onDetails: onDetails,
      onRequestCar: onRequestCar,
      onRequestMoto: onRequestMoto,
      trailingAction: trailingAction,
    );
  }

  final StoreData store;
  final String? categoryLabel;
  final String? distanceLabel;
  final String? address;
  final String? imageUrl;
  final String? imageAsset;
  final StoreCategoryImage? categoryImage;
  final bool showStatus;
  final DateTime? now;
  final IconData fallbackIcon;
  final VoidCallback? onDetails;
  final VoidCallback? onRequestCar;
  final VoidCallback? onRequestMoto;
  final Widget? trailingAction;

  @override
  Widget build(BuildContext context) {
    final rawCategory = store.categoryName?.trim().isNotEmpty == true
        ? store.categoryName!.trim()
        : store.type;
    final category = categoryLabel ?? translatePlaceCategory(rawCategory);
    final image = imageUrl ?? store.heroImage ?? store.coverImage;
    final active = showStatus && store.status.toLowerCase() == 'active';
    final hours = BusinessHoursSchedule.resolve(store.openingHours, now: now);
    final isOpen = hours.isOpen;
    final statusLabel = isOpen == true ? 'Aberta' : 'Fechada';
    final visibleAddress = address ?? _storeAddress(store);
    final visibleDistance = distanceLabel ?? _storeDistance(store);
    final resolvedCategoryImage =
        categoryImage ??
        StoreCategoryImages.forCategory(rawCategory) ??
        StoreCategoryImages.forCategory(category);

    return Semantics(
      button: onDetails != null,
      enabled: onDetails != null,
      label: 'Abrir ${store.name}',
      child: Card(
        margin: EdgeInsets.zero,
        color: AppAppearance.paletteWhite,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppAppearance.radiusLargeSmall),
          side: const BorderSide(color: AppAppearance.colorFFEAE6EF),
        ),
        child: InkWell(
          onTap: onDetails,
          child: Container(
            key: ValueKey('store-discovery-card-${store.id}'),
            padding: const EdgeInsets.all(AppAppearance.spacing8),
            decoration: const BoxDecoration(
              boxShadow: [AppAppearance.componentShadow01],
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 96,
                  height: 96,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipOval(
                        child: _StoreDiscoveryImage(
                          url: image,
                          asset: imageAsset ?? storeCardImageAsset(store),
                          categoryImage: resolvedCategoryImage,
                          fallbackIcon: fallbackIcon,
                          size: 96,
                        ),
                      ),
                      if (showStatus && isOpen != null)
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              color: isOpen == true
                                  ? AppAppearance.storeOpenIndicatorColor
                                  : AppAppearance.storeClosedIndicatorColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppAppearance.paletteWhite,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppAppearance.spacing10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              store.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppAppearance.colorFF211A2B,
                                fontSize: AppAppearance.fontSizeSmall,
                                fontWeight: AppAppearance.fontWeightExtraBold,
                              ),
                            ),
                          ),
                          ?trailingAction,
                        ],
                      ),
                      if (category.isNotEmpty) ...[
                        const SizedBox(height: AppAppearance.layoutSize2),
                        Text(
                          category,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppAppearance.colorFF777180,
                            fontSize: AppAppearance.fontSizeCaptionSmall,
                          ),
                        ),
                      ],
                      if (store.ratingAvg != null && store.ratingCount > 0) ...[
                        const SizedBox(height: AppAppearance.layoutSize3),
                        Row(
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              size: AppAppearance.layoutSize14,
                              color: AppAppearance.rideRatingStar,
                            ),
                            const SizedBox(width: AppAppearance.layoutSize2),
                            Expanded(
                              child: Text(
                                '${store.ratingAvg!.toStringAsFixed(1).replaceAll('.', ',')} '
                                '(${_reviewCountLabel(store.ratingCount)})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppAppearance.colorFF211A2B,
                                  fontSize: AppAppearance.fontSizeCaptionSmall,
                                  fontWeight: AppAppearance.fontWeightSemiBold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (visibleDistance != null ||
                          visibleAddress.isNotEmpty) ...[
                        const SizedBox(height: AppAppearance.layoutSize2),
                        Text(
                          [
                            ?visibleDistance,
                            if (visibleAddress.isNotEmpty) visibleAddress,
                          ].join(' • '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppAppearance.colorFF777180,
                            fontSize: AppAppearance.fontSizeCaptionSmall,
                          ),
                        ),
                      ],
                      if (active && isOpen != null) ...[
                        const SizedBox(height: AppAppearance.layoutSize2),
                        Text(
                          statusLabel,
                          style: TextStyle(
                            color: isOpen == true
                                ? AppAppearance.colorFF11663B
                                : AppAppearance.colorFFC62828,
                            fontSize: AppAppearance.fontSizeMicro,
                            fontWeight: AppAppearance.fontWeightBold,
                          ),
                        ),
                      ],
                      if (onDetails != null ||
                          onRequestCar != null ||
                          onRequestMoto != null) ...[
                        const SizedBox(height: AppAppearance.layoutSize4),
                        Row(
                          children: [
                            if (onDetails case final onDetails?)
                              _action(
                                label: 'Ver detalhes',
                                icon: Icons.info_outline_rounded,
                                onPressed: onDetails,
                              ),
                            if (onRequestCar case final onRequestCar?)
                              _action(
                                label: 'Ir até lá',
                                icon: Icons.directions_car_filled_rounded,
                                onPressed: onRequestCar,
                              ),
                            if (onRequestMoto case final onRequestMoto?)
                              _action(
                                label: 'Moto',
                                icon: Icons.two_wheeler_rounded,
                                onPressed: onRequestMoto,
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _action({
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
  }) => Expanded(
    child: TextButton(
      onPressed: onPressed,
      style: AppAppearance.textButtonStyle(
        minimumSize: const Size(0, AppAppearance.layoutSize48),
        padding: EdgeInsets.zero,
        foregroundColor: AppAppearance.primary,
        textStyle: const TextStyle(
          fontSize: AppAppearance.fontSizeBody,
          fontWeight: AppAppearance.fontWeightBold,
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: AppAppearance.layoutSize22),
            const SizedBox(width: AppAppearance.layoutSize3),
            Text(label, maxLines: 1),
          ],
        ),
      ),
    ),
  );
}

class _StoreDiscoveryImage extends StatelessWidget {
  const _StoreDiscoveryImage({
    required this.url,
    required this.asset,
    required this.categoryImage,
    required this.fallbackIcon,
    required this.size,
  });

  final String? url;
  final String? asset;
  final StoreCategoryImage? categoryImage;
  final IconData fallbackIcon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context) * 1.25)
        .ceil()
        .clamp(1, 520)
        .toInt();
    if (asset case final asset?) {
      return ColoredBox(
        color: AppAppearance.appRed,
        child: RemoteAssetImage(
          assetPath: asset,
          key: ValueKey(asset),
          width: size,
          height: size,
          fit: asset == 'assets/icon/icone2/smille.webp'
              ? BoxFit.contain
              : BoxFit.cover,
          fallbackToLocal: false,
          cacheWidth: cacheWidth,
          errorBuilder: (_, _, _) => _categoryPhotoOrPlaceholder(cacheWidth),
        ),
      );
    }

    final imageUrl = resolveStoreImageUrl(url);
    if (imageUrl == null) return _categoryPhotoOrPlaceholder(cacheWidth);
    return OptimizedNetworkImage.network(
      imageUrl,
      width: size,
      height: size,
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      errorBuilder: (_, _, _) => _categoryPhotoOrPlaceholder(cacheWidth),
    );
  }

  Widget _categoryPhotoOrPlaceholder(int cacheWidth) {
    final image = categoryImage ?? StoreCategoryImages.defaultStore;
    return StoreCategoryPhoto(
      image: image,
      width: size,
      height: size,
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      errorBuilder: (_, _, _) => ColoredBox(
        color: AppAppearance.colorFFF3EFF7,
        child: Center(
          child: Icon(
            fallbackIcon,
            size: AppAppearance.layoutSize34,
            color: AppAppearance.primary,
          ),
        ),
      ),
    );
  }
}

String _storeAddress(StoreData store) =>
    [store.location.address, store.location.neighborhood, store.location.city]
        .whereType<String>()
        .map((value) => value.trim())
        .where((value) {
          return value.isNotEmpty;
        })
        .toSet()
        .join(' • ');

String? _storeDistance(StoreData store) {
  final distance = store.distanceKm;
  return distance == null
      ? null
      : '${distance.toStringAsFixed(1).replaceAll('.', ',')} km';
}

String _reviewCountLabel(int count) {
  if (count < 1000) return '$count avaliações';
  final thousands = count / 1000;
  final formatted = thousands == thousands.roundToDouble()
      ? thousands.toStringAsFixed(0)
      : thousands.toStringAsFixed(1).replaceAll('.', ',');
  return '$formatted mil avaliações';
}
