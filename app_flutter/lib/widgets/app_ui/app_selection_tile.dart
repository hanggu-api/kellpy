import 'package:flutter/material.dart';

import '../../theme/app_appearance.dart';
import 'app_button.dart';

class AppSelectionTile extends StatelessWidget {
  const AppSelectionTile({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.leading,
    this.trailing,
    this.activeColor,
    this.selectedBackgroundColor,
    this.unselectedBorderColor,
    this.minHeight = AppAppearance.controlTouchTarget,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppAppearance.spacing16,
      vertical: AppAppearance.spacing12,
    ),
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool selected;
  final VoidCallback? onTap;
  final Color? activeColor;
  final Color? selectedBackgroundColor;
  final Color? unselectedBorderColor;
  final double minHeight;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selectedColor = activeColor ?? colors.primary;
    final borderColor = selected
        ? selectedColor
        : unselectedBorderColor ?? colors.outlineVariant;
    final backgroundColor =
        selectedBackgroundColor ??
        (selected ? selectedColor.withValues(alpha: 0.06) : colors.surface);

    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      child: Material(
        color: AppAppearance.paletteTransparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
          child: Container(
            constraints: BoxConstraints(minHeight: minHeight),
            padding: padding,
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
              border: Border.all(
                color: borderColor,
                width: selected ? AppAppearance.layoutSize2 : 1,
              ),
            ),
            child: AppButtonContent(
              leading: leading,
              label: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Center(child: title),
                  if (subtitle != null) Center(child: subtitle!),
                ],
              ),
              trailing:
                  trailing ??
                  Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected ? selectedColor : colors.outline,
                    size: AppAppearance.layoutSize22,
                  ),
              gap: AppAppearance.spacing12,
              expandLabel: true,
            ),
          ),
        ),
      ),
    );
  }
}
