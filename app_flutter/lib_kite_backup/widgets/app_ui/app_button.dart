import 'package:flutter/material.dart';

import '../../theme/app_appearance.dart';

enum AppButtonVariant {
  primary,
  secondary,
  destructive,
  destructiveFilled,
  text,
}

class AppButtonContent extends StatelessWidget {
  const AppButtonContent({
    super.key,
    required this.label,
    this.leading,
    this.trailing,
    this.gap = AppAppearance.spacing8,
    this.expandLabel = false,
  });

  final Widget label;
  final Widget? leading;
  final Widget? trailing;
  final double gap;
  final bool expandLabel;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: expandLabel ? MainAxisSize.max : MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      ?leading,
      ?(leading == null ? null : SizedBox(width: gap)),
      if (expandLabel) Expanded(child: Center(child: label)) else label,
      ?(trailing == null ? null : SizedBox(width: gap)),
      ?trailing,
    ],
  );
}

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = AppButtonVariant.primary,
    this.icon,
    this.isLoading = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final AppButtonVariant variant;
  final IconData? icon;
  final bool isLoading;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
    );
    final minimumSize = const Size(0, AppAppearance.buttonHeight);
    final enabled = onPressed != null && !isLoading;
    final child = _buttonChild(theme);
    final button = switch (variant) {
      AppButtonVariant.primary => FilledButton(
        onPressed: enabled ? onPressed : null,
        style: AppAppearance.filledButtonStyle(
          minimumSize: minimumSize,
          shape: shape,
          animationDuration: const Duration(milliseconds: 160),
          enableFeedback: true,
        ),
        child: child,
      ),
      AppButtonVariant.secondary => OutlinedButton(
        onPressed: enabled ? onPressed : null,
        style: AppAppearance.outlinedButtonStyle(
          foregroundColor: theme.colorScheme.primary,
          minimumSize: minimumSize,
          shape: shape,
          animationDuration: const Duration(milliseconds: 160),
          enableFeedback: true,
        ),
        child: child,
      ),
      AppButtonVariant.destructive => OutlinedButton(
        onPressed: enabled ? onPressed : null,
        style: AppAppearance.outlinedButtonStyle(
          foregroundColor: theme.colorScheme.error,
          side: BorderSide(color: theme.colorScheme.error),
          minimumSize: minimumSize,
          shape: shape,
          animationDuration: const Duration(milliseconds: 160),
          enableFeedback: true,
        ),
        child: child,
      ),
      AppButtonVariant.destructiveFilled => FilledButton(
        onPressed: enabled ? onPressed : null,
        style: AppAppearance.filledButtonStyle(
          backgroundColor: theme.colorScheme.error,
          foregroundColor: theme.colorScheme.onError,
          minimumSize: minimumSize,
          shape: shape,
          animationDuration: const Duration(milliseconds: 160),
          enableFeedback: true,
        ),
        child: child,
      ),
      AppButtonVariant.text => TextButton(
        onPressed: enabled ? onPressed : null,
        style: AppAppearance.textButtonStyle(
          foregroundColor: theme.colorScheme.primary,
          minimumSize: minimumSize,
          shape: shape,
          animationDuration: const Duration(milliseconds: 160),
          enableFeedback: true,
        ),
        child: child,
      ),
    };

    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }

  Widget _buttonChild(ThemeData theme) {
    if (isLoading) {
      return AppButtonContent(
        leading: SizedBox.square(
          dimension: AppAppearance.layoutSize18,
          child: CircularProgressIndicator(
            strokeWidth: AppAppearance.layoutSize2,
            color: _foregroundColor(theme),
            semanticsLabel: 'Carregando',
          ),
        ),
        label: Text(label),
      );
    }

    if (icon == null) return Text(label);
    return AppButtonContent(leading: Icon(icon), label: Text(label));
  }

  Color _foregroundColor(ThemeData theme) => switch (variant) {
    AppButtonVariant.primary => theme.colorScheme.onPrimary,
    AppButtonVariant.secondary ||
    AppButtonVariant.text => theme.colorScheme.primary,
    AppButtonVariant.destructive => theme.colorScheme.error,
    AppButtonVariant.destructiveFilled => theme.colorScheme.onError,
  };
}
