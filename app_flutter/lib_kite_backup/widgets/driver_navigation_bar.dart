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
    this.selectedColor,
    this.iconWidget,
    this.customChild,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final int flex;
  final String? semanticLabel;
  final String? semanticHint;
  final Color? selectedColor;
  final Widget? iconWidget;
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
    margin: const EdgeInsets.fromLTRB(5, 0, 5, 4),
    decoration: const BoxDecoration(
      color: AppAppearance.driverNavigationSurface,
      borderRadius: BorderRadius.all(Radius.circular(AppAppearance.radiusPill)),
      boxShadow: [AppAppearance.componentShadow15],
    ),
    child: ClipRRect(
      borderRadius: const BorderRadius.all(
        Radius.circular(AppAppearance.radiusPill),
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
  Widget build(BuildContext context) {
    final iconScale = destination.selected
        ? AppAppearance.layoutSize1_5
        : AppAppearance.layoutSize0_8;
    return Material(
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
                SizedBox(
                  width: AppAppearance.driverNavigationIconContainerSize,
                  height: AppAppearance.driverNavigationIconContainerSize,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (destination.selected)
                        Positioned(
                          top: AppAppearance.spacing2,
                          child: Container(
                            key: ValueKey(
                              'driver-navigation-selected-indicator-${destination.label}',
                            ),
                            width: 44,
                            height: 3,
                            decoration: BoxDecoration(
                              color:
                                  destination.selectedColor ??
                                  Theme.of(context).colorScheme.primary,
                              borderRadius: BorderRadius.circular(
                                AppAppearance.radiusPill,
                              ),
                            ),
                          ),
                        ),
                      Center(
                        child: Transform.scale(
                          key: ValueKey(
                            'driver-navigation-scale-${destination.label}',
                          ),
                          scale: iconScale,
                          child:
                              destination.iconWidget ??
                              Icon(
                                destination.icon,
                                size: AppAppearance.iconMedium,
                                color: destination.selected
                                    ? destination.selectedColor ??
                                          Theme.of(context).colorScheme.primary
                                    : Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    ],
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
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: AppAppearance.fontSizeCaption,
                    fontWeight: destination.selected
                        ? AppAppearance.fontWeightBold
                        : AppAppearance.fontWeightSemiBold,
                    color: destination.selected
                        ? destination.selectedColor ??
                              Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
