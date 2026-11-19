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
      horizontal: AppAppearance.spacing12,
      vertical: AppAppearance.spacing8,
    ),
  });

  final List<DriverNavigationDestination> destinations;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      color: AppAppearance.driverNavigationSurface,
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppAppearance.radiusSheet),
      ),
      boxShadow: [AppAppearance.componentShadow15],
    ),
    child: ClipRRect(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppAppearance.radiusSheet),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: padding,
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
        ),
      ),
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
              Container(
                width: AppAppearance.driverNavigationIconContainerSize,
                height: AppAppearance.driverNavigationIconContainerSize,
                alignment: Alignment.center,
                child: Icon(
                  destination.icon,
                  size: AppAppearance.iconMedium,
                  color: destination.selected
                      ? AppAppearance.paletteBlue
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
                  fontSize: AppAppearance.fontSizeCaption,
                  fontWeight: destination.selected
                      ? AppAppearance.fontWeightBold
                      : AppAppearance.fontWeightSemiBold,
                  color: destination.selected
                      ? AppAppearance.paletteBlue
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
