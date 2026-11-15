import 'package:flutter/material.dart';

import '../../theme/app_appearance.dart';

class AppQuantityStepper extends StatelessWidget {
  const AppQuantityStepper({
    super.key,
    required this.value,
    required this.onDecrement,
    required this.onIncrement,
    this.minimumSize = const Size(
      AppAppearance.layoutSize48,
      AppAppearance.layoutSize48,
    ),
  });

  final int value;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;
  final Size minimumSize;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Quantidade: $value',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Diminuir quantidade',
          onPressed: onDecrement,
          style: AppAppearance.iconButtonStyle(
            foregroundColor: AppAppearance.ink,
            disabledForegroundColor: AppAppearance.muted,
            backgroundColor: AppAppearance.neutralSurface,
            minimumSize: minimumSize,
            padding: EdgeInsets.zero,
            shape: const CircleBorder(),
          ),
          icon: const Icon(Icons.remove_rounded),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppAppearance.spacing4,
          ),
          child: Text(
            '$value',
            style: const TextStyle(
              fontWeight: AppAppearance.fontWeightExtraBold,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Aumentar quantidade',
          onPressed: onIncrement,
          style: AppAppearance.iconButtonStyle(
            foregroundColor: AppAppearance.ink,
            disabledForegroundColor: AppAppearance.muted,
            backgroundColor: AppAppearance.neutralSurface,
            minimumSize: minimumSize,
            padding: EdgeInsets.zero,
            shape: const CircleBorder(),
          ),
          icon: const Icon(Icons.add_rounded),
        ),
      ],
    ),
  );
}
