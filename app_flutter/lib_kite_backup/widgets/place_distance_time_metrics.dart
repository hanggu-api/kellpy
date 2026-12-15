import 'package:flutter/material.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../theme/brand_theme.dart';

class PlaceDistanceTimeMetrics extends StatelessWidget {
  const PlaceDistanceTimeMetrics({
    super.key,
    required this.distanceLabel,
    required this.durationLabel,
    this.color = BrandColors.muted,
    this.fontSize = 12,
    this.iconSize = 15,
    this.spacing = 10,
  });

  final String distanceLabel;
  final String durationLabel;
  final Color color;
  final double fontSize;
  final double iconSize;
  final double spacing;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: spacing,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      if (distanceLabel.isNotEmpty)
        _Metric(
          icon: Icons.place_outlined,
          label: distanceLabel,
          color: color,
          fontSize: fontSize,
          iconSize: iconSize,
        ),
      if (durationLabel.isNotEmpty)
        _Metric(
          icon: Icons.access_time_rounded,
          label: durationLabel,
          color: color,
          fontSize: fontSize,
          iconSize: iconSize,
        ),
    ],
  );
}

class PlaceDistanceMetric extends StatelessWidget {
  const PlaceDistanceMetric({
    super.key,
    required this.label,
    this.color = BrandColors.muted,
    this.fontSize = 12,
    this.iconSize = 15,
    this.spacing = 4,
  });

  final String label;
  final Color color;
  final double fontSize;
  final double iconSize;
  final double spacing;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.place_outlined, size: iconSize, color: color),
      SizedBox(width: spacing),
      Text(
        label,
        style: TextStyle(
          fontSize: fontSize,
          color: color,
          fontWeight: AppAppearance.fontWeightSemiBold,
        ),
      ),
    ],
  );
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.label,
    required this.color,
    required this.fontSize,
    required this.iconSize,
  });

  final IconData icon;
  final String label;
  final Color color;
  final double fontSize;
  final double iconSize;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: iconSize, color: color),
      const SizedBox(width: AppAppearance.layoutSize4),
      Text(
        label,
        style: TextStyle(
          fontSize: fontSize,
          color: color,
          fontWeight: AppAppearance.fontWeightSemiBold,
        ),
      ),
    ],
  );
}
