import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_appearance.dart';
import '../utils/app_logger.dart';
import '../utils/store_category_images.dart';
import 'remote_asset_image.dart';

class StoreCategoryPhoto extends StatelessWidget {
  const StoreCategoryPhoto({
    super.key,
    required this.image,
    required this.fit,
    required this.errorBuilder,
    this.width,
    this.height,
    this.cacheWidth,
  });

  final StoreCategoryImage image;
  final BoxFit fit;
  final ImageErrorWidgetBuilder errorBuilder;
  final double? width;
  final double? height;
  final int? cacheWidth;

  @override
  Widget build(BuildContext context) {
    final attributionLabel = image.attributionLabel;
    final attributionUrl = image.attributionUrl;
    return Stack(
      fit: StackFit.expand,
      children: [
        RemoteAssetImage(
          assetPath: image.assetPath,
          key: ValueKey('store-category-photo-${image.category}'),
          width: width,
          height: height,
          fit: fit,
          cacheWidth: cacheWidth ?? (fit == BoxFit.cover ? 960 : 240),
          semanticLabel: 'Imagem ilustrativa para ${image.category}',
          errorBuilder: errorBuilder,
        ),
        if (attributionLabel != null && attributionUrl != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _StorePhotoCredit(
              label: attributionLabel,
              url: attributionUrl,
            ),
          ),
      ],
    );
  }
}

class _StorePhotoCredit extends StatelessWidget {
  const _StorePhotoCredit({required this.label, required this.url});

  final String label;
  final String url;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppAppearance.paletteBlack54,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppAppearance.spacing4),
      child: Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          onPressed: () async {
            final opened = await launchUrl(
              Uri.parse(url),
              mode: LaunchMode.externalApplication,
            );
            if (!opened) {
              AppLogger.warn(
                'StoreCategoryPhoto',
                'Não foi possível abrir o crédito da imagem.',
              );
            }
          },
          style: AppAppearance.textButtonStyle(
            foregroundColor: AppAppearance.paletteWhite,
            minimumSize: const Size(44, 44),
            padding: const EdgeInsets.symmetric(
              horizontal: AppAppearance.spacing6,
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppAppearance.paletteWhite,
              fontSize: AppAppearance.fontSizeCaption,
              fontWeight: AppAppearance.fontWeightSemiBold,
            ),
          ),
        ),
      ),
    ),
  );
}
