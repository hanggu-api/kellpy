import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import 'place_distance_time_metrics.dart';

class RideDistanceTimeLabel extends StatelessWidget {
  final double distanceKm;
  final int minutes;
  final double fontSize;
  final Color color;

  const RideDistanceTimeLabel({
    super.key,
    required this.distanceKm,
    required this.minutes,
    this.fontSize = AppAppearance.fontSizeCaption,
    this.color = AppAppearance.paletteBlack87,
  });

  @override
  Widget build(BuildContext context) => PlaceDistanceTimeMetrics(
    distanceLabel: '${distanceKm.toStringAsFixed(1).replaceAll('.', ',')} km',
    durationLabel: '$minutes min',
    fontSize: fontSize,
    iconSize: fontSize + 2,
    color: color,
  );
}
