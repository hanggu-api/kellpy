import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';

/// Badge vermelho circular com número (idêntico à imagem de referência).
class DestinationBadge extends StatelessWidget {
  final int number;
  const DestinationBadge({required this.number});

  @override
  Widget build(BuildContext context) => Container(
    width: 24,
    height: 24,
    decoration: const BoxDecoration(
      color: AppAppearance.destinationBadgeAccent,
      shape: BoxShape.circle,
    ),
    child: Center(
      child: Text(
        number.toString(),
        style: const TextStyle(
          color: AppAppearance.paletteWhite,
          fontSize: AppAppearance.fontSizeCaption,
          fontWeight: AppAppearance.fontWeightBold,
        ),
      ),
    ),
  );
}

/// Chip de preço com ícone de ônibus (idêntico à imagem de referência).
class DestinationBusFare extends StatelessWidget {
  final String label;
  const DestinationBusFare({required this.label});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: AppAppearance.destinationFareSurface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusTightest),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.directions_bus_rounded,
          size: 14,
          color: AppAppearance.destinationBadgeAccent,
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            color: AppAppearance.destinationBadgeAccent,
            fontSize: AppAppearance.fontSizeCaption,
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
      ],
    ),
  );
}
