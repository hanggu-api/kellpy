import 'package:flutter/material.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../constants/api_config.dart';
import 'optimized_network_image.dart';
import 'place_distance_time_metrics.dart';
import 'package:flowai/widgets/skeleton.dart';
import 'remote_asset_image.dart';

String? storeListingImageAsset(String name, {String identity = ''}) {
  final normalized = '$identity $name'.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]+'),
    ' ',
  );
  if (normalized.contains('smille')) return 'assets/icon/icone2/smille.webp';
  if (normalized.contains('vitta farma')) return 'assets/icon/icone2/vittafarma.webp';
  return null;
}

class StoreListingCard extends StatelessWidget {
  const StoreListingCard({
    super.key,
    required this.name,
    required this.category,
    required this.onDetails,
    required this.onGoThere,
    this.address,
    this.imageUrl,
    this.imageAsset,
    this.deliveryEnabled,
    this.detailsLabel = 'Ver detalhes',
    this.distanceLabel = '',
    this.durationLabel = '',
    this.statusLabel,
    this.imageFallback,
    this.detailsKey,
    this.goThereKey,
  });

  final String name;
  final String category;
  final String? address;
  final String? imageUrl;
  final String? imageAsset;
  final bool? deliveryEnabled;
  final String detailsLabel;
  final String distanceLabel;
  final String durationLabel;
  final String? statusLabel;
  final Widget? imageFallback;
  final Key? detailsKey;
  final Key? goThereKey;
  final VoidCallback? onDetails;
  final VoidCallback? onGoThere;
  final bool isLoading = false;

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const StoreListingCardSkeleton();
    }

    final visibleAddress = address?.trim();
    return Card(
      margin: EdgeInsets.zero,
      color: AppAppearance.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        side: const BorderSide(color: AppAppearance.colorFFE7E3EB),
      ),
      child: InkWell(
        onTap: onDetails,
        child: Padding(
          padding: const EdgeInsets.all(AppAppearance.spacing9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppAppearance.colorFF211A2B,
                  fontSize: AppAppearance.fontSizeBody,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
              ),
              const SizedBox(height: AppAppearance.layoutSize4),
              if (category.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppAppearance.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusPill,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppAppearance.spacing8,
                        vertical: AppAppearance.layoutSize3,
                      ),
                      child: Text(
                        category,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppAppearance.primary,
                          fontSize: AppAppearance.fontSizeCaption,
                          fontWeight: AppAppearance.fontWeightSemiBold,
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: AppAppearance.layoutSize4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _StoreListingImage(
                    imageUrl: imageUrl,
                    imageAsset: imageAsset,
                    fallback: imageFallback,
                  ),
                  const SizedBox(width: AppAppearance.layoutSize10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            if (distanceLabel.isNotEmpty ||
                                durationLabel.isNotEmpty) ...[
                              Row(
                                children: [
                                  PlaceDistanceTimeMetrics(
                                    distanceLabel: distanceLabel,
                                    durationLabel: durationLabel,
                                    color: AppAppearance.colorFF777180,
                                    fontSize: AppAppearance.fontSizeMicro,
                                    iconSize: 12,
                                    spacing: 4,
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppAppearance.layoutSize2),
                            ],
                          ],
                        ),
                        if (visibleAddress?.isNotEmpty == true) ...[
                          const SizedBox(height: AppAppearance.layoutSize2),
                          Text(
                            visibleAddress!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppAppearance.colorFF777180,
                              fontSize: AppAppearance.fontSizeCaptionSmall,
                            ),
                          ),
                        ],
                        if (statusLabel?.isNotEmpty == true) ...[
                          const SizedBox(height: AppAppearance.layoutSize2),
                          Text(
                            statusLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppAppearance.colorFF777180,
                              fontSize: AppAppearance.fontSizeMicro,
                              fontWeight: AppAppearance.fontWeightSemiBold,
                            ),
                          ),
                        ],
                        if (deliveryEnabled != null) ...[
                          const SizedBox(height: AppAppearance.layoutSize2),
                          Text(
                            deliveryEnabled! ? 'Faz entrega' : 'Sem entrega',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: deliveryEnabled!
                                  ? AppAppearance.colorFF2E7D32
                                  : AppAppearance.colorFF777180,
                              fontSize: AppAppearance.fontSizeMicro,
                              fontWeight: AppAppearance.fontWeightSemiBold,
                            ),
                          ),
                        ],
                        const SizedBox(height: AppAppearance.layoutSize5),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                key: detailsKey,
                                onPressed: onDetails,
                                style: AppAppearance.outlinedButtonStyle(
                                  minimumSize: const Size(
                                    AppAppearance.layoutSize0,
                                    AppAppearance.layoutSize40,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppAppearance.spacing6,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  foregroundColor: AppAppearance.primary,
                                  side: const BorderSide(
                                    color: AppAppearance.primary,
                                  ),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(detailsLabel),
                                ),
                              ),
                            ),
                            const SizedBox(width: AppAppearance.layoutSize6),
                            Expanded(
                              child: Semantics(
                                button: true,
                                enabled: onGoThere != null,
                                label: 'Ir até lá de carro',
                                child: Tooltip(
                                  message: 'Ir até lá de carro',
                                  child: InkWell(
                                    key: goThereKey,
                                    onTap: onGoThere,
                                    borderRadius: BorderRadius.circular(
                                      AppAppearance.radiusSmall,
                                    ),
                                    child: SizedBox(
                                      height: AppAppearance.layoutSize48,
                                      child: Row(
                                        children: [
                                          RemoteAssetImage(
                                            assetPath: 'assets/icon/icone2/carro.webp',
                                            width: AppAppearance.layoutSize32,
                                            height: AppAppearance.layoutSize32,
                                            fit: BoxFit.contain,
                                            excludeFromSemantics: true,
                                            fallbackToLocal: false,
                                          ),
                                          const SizedBox(
                                            width: AppAppearance.layoutSize4,
                                          ),
                                          const Expanded(
                                            child: Text(
                                              'Pedir carro',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color:
                                                    AppAppearance.paletteBlack,
                                                fontSize:
                                                    AppAppearance.fontSizeBody,
                                                height: AppAppearance
                                                    .layoutSize1_15,
                                                fontWeight: AppAppearance
                                                    .fontWeightBold,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoreListingImage extends StatelessWidget {
  const _StoreListingImage({
    required this.imageUrl,
    required this.imageAsset,
    required this.fallback,
  });

  final String? imageUrl;
  final String? imageAsset;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final value = imageUrl?.trim();
    final parsed = value == null ? null : Uri.tryParse(value);
    final resolvedUrl = value == null || value.isEmpty
        ? null
        : parsed?.hasScheme == true
        ? value
        : Uri.parse(ApiConfig.baseUrl).resolve(value).toString();

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
      child: SizedBox(
        width: AppAppearance.layoutSize68,
        height: AppAppearance.layoutSize68,
        child: resolvedUrl != null
            ? OptimizedNetworkImage.network(
                resolvedUrl,
                fit: BoxFit.cover,
                cacheWidth: 240,
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : _fallback(),
                errorBuilder: (_, _, _) => _fallback(),
              )
            : _fallback(),
      ),
    );
  }

  Widget _fallback() {
    final asset = imageAsset;
    if (asset != null) {
      return RemoteAssetImage(
        assetPath: asset,
        fit: BoxFit.cover,
        fallbackToLocal: false,
        errorBuilder: (_, _, _) => _placeholder(),
      );
    }
    return _placeholder();
  }

  Widget _placeholder() => ColoredBox(
    color: AppAppearance.neutralSurface,
    child: Center(
      child:
          fallback ??
          const Icon(
            Icons.storefront_rounded,
            size: AppAppearance.layoutSize28,
            color: AppAppearance.primary,
          ),
    ),
  );
}
