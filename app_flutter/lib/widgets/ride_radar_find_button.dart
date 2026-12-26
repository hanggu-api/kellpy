import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_appearance.dart';
import '../utils/ride_radar_geometry.dart';

class RideRadarFindButton extends StatelessWidget {
  const RideRadarFindButton({
    super.key,
    required this.rideId,
    required this.category,
    this.compact = false,
  });

  final String rideId;
  final String category;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final label = 'Localizar ${rideRadarFindLabel(category: category)}';
    void openRideRadar() =>
        context.push('/client/ride-radar/${Uri.encodeComponent(rideId)}');
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
    );

    return SizedBox(
      width: double.infinity,
      child: compact
          ? OutlinedButton(
              key: const ValueKey('client-home-find-driver-ar'),
              onPressed: openRideRadar,
              style: AppAppearance.outlinedButtonStyle(
                backgroundColor: AppAppearance.paletteTransparent,
                foregroundColor: BrandColors.primary,
                side: const BorderSide(color: BrandColors.primary, width: 1.5),
                minimumSize: const Size.fromHeight(48),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                textStyle: const TextStyle(
                  fontSize: AppAppearance.fontSizeSmall,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
                shape: shape,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const RideRadarLocateIcon(size: 22),
                  const SizedBox(width: 3),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            )
          : OutlinedButton.icon(
              key: const ValueKey('client-home-find-driver-ar'),
              onPressed: openRideRadar,
              icon: const RideRadarLocateIcon(),
              label: Text(label),
              style: AppAppearance.outlinedButtonStyle(
                backgroundColor: AppAppearance.paletteTransparent,
                foregroundColor: BrandColors.primary,
                side: const BorderSide(color: BrandColors.primary, width: 1.5),
                minimumSize: const Size.fromHeight(54),
                textStyle: const TextStyle(
                  fontSize: AppAppearance.fontSizeBodyLarge,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
                shape: shape,
              ),
            ),
    );
  }
}

class RideRadarLocateIcon extends StatelessWidget {
  const RideRadarLocateIcon({super.key, this.size = 354});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/icon/icone2/ride_radar_pedestrian.webp',
    width: size,
    height: size,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );
}
