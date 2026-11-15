import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';

class DriverNavigationDestination {
  const DriverNavigationDestination({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.flex = 1,
    this.semanticLabel,
    this.semanticHint,
    this.customChild,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final int flex;
  final String? semanticLabel;
  final String? semanticHint;
  final Widget? customChild;
}

class DriverNavigationBar extends StatelessWidget {
  const DriverNavigationBar({
    super.key,
    required this.destinations,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppAppearance.spacing10,
      vertical: AppAppearance.spacing4,
    ),
  });

  final List<DriverNavigationDestination> destinations;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: AppAppearance.driverNavigationSurface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
      boxShadow: const [AppAppearance.componentShadow16],
    ),
    child: Row(
      children: [
        for (final destination in destinations)
          Expanded(
            flex: destination.flex,
            child:
                destination.customChild ??
                _DriverNavigationItem(destination: destination),
          ),
      ],
    ),
  );
}

class _DriverNavigationItem extends StatelessWidget {
  const _DriverNavigationItem({required this.destination});

  final DriverNavigationDestination destination;

  @override
  Widget build(BuildContext context) => Material(
    color: AppAppearance.paletteTransparent,
    child: InkWell(
      borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
      onTap: destination.onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing2),
        child: Semantics(
          button: true,
          selected: destination.selected,
          label: destination.semanticLabel ?? destination.label,
          hint: destination.semanticHint,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                width: AppAppearance.driverNavigationIconContainerSize,
                height: AppAppearance.driverNavigationIconContainerSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: destination.selected
                      ? DriverColors.primary
                      : AppAppearance.paletteTransparent,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  destination.icon,
                  size: AppAppearance.iconSmall,
                  color: destination.selected
                      ? AppAppearance.background
                      : DriverColors.muted,
                ),
              ),
              const SizedBox(
                height: AppAppearance.driverNavigationItemLabelGap,
              ),
              Text(
                destination.label,
                maxLines: 1,
                overflow: TextOverflow.clip,
                softWrap: false,
                style: TextStyle(
                  fontSize: AppAppearance.fontSizeMicro,
                  fontWeight: destination.selected
                      ? AppAppearance.fontWeightBold
                      : AppAppearance.fontWeightSemiBold,
                  color: destination.selected
                      ? AppAppearance.paletteTransparent
                      : DriverColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
