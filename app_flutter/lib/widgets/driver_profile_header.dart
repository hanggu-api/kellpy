import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';

class DriverProfileHeader extends StatelessWidget {
  const DriverProfileHeader({
    super.key,
    required this.name,
    required this.subtitle,
    required this.avatar,
    required this.onChangePhoto,
    this.avatarRadius = AppAppearance.layoutSize38,
    this.uploading = false,
    this.subtitleIcon,
    this.subtitleColor,
  });

  final String name;
  final String subtitle;
  final ImageProvider<Object>? avatar;
  final VoidCallback onChangePhoto;
  final double avatarRadius;
  final bool uploading;
  final IconData? subtitleIcon;
  final Color? subtitleColor;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Stack(
        clipBehavior: Clip.none,
        children: [
          CircleAvatar(
            radius: avatarRadius,
            backgroundColor: DriverColors.surfaceHigh,
            backgroundImage: avatar,
            child: avatar == null
                ? Icon(
                    Icons.person_rounded,
                    size: avatarRadius,
                    color: DriverColors.muted,
                  )
                : null,
          ),
          if (uploading)
            Positioned.fill(
              child: CircleAvatar(
                radius: avatarRadius,
                backgroundColor: AppAppearance.paletteBlack.withValues(
                  alpha: 0.35,
                ),
                child: const SizedBox(
                  width: AppAppearance.layoutSize20,
                  height: AppAppearance.layoutSize20,
                  child: CircularProgressIndicator(
                    strokeWidth: AppAppearance.layoutSize2,
                    color: AppAppearance.paletteWhite,
                  ),
                ),
              ),
            ),
          Positioned(
            right: -4,
            bottom: -4,
            child: IconButton.filled(
              tooltip: 'Alterar foto do perfil',
              onPressed: uploading ? null : onChangePhoto,
              icon: const Icon(
                Icons.photo_camera_outlined,
                size: AppAppearance.layoutSize20,
                color: AppAppearance.paletteWhite,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(width: AppAppearance.layoutSize16),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AppAppearance.layoutSize4),
            Row(
              children: [
                if (subtitleIcon != null) ...[
                  Icon(
                    subtitleIcon,
                    size: AppAppearance.layoutSize18,
                    color: subtitleColor ?? DriverColors.muted,
                  ),
                  const SizedBox(width: AppAppearance.layoutSize6),
                ],
                Flexible(
                  child: Text(
                    subtitle,
                    style: TextStyle(
                      color: subtitleColor ?? DriverColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}
