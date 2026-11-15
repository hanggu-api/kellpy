import 'package:flutter/material.dart';

import '../../theme/app_appearance.dart';
import 'app_button.dart';

class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    required this.content,
    this.actions = const [],
    this.scrollable = true,
  });

  final Widget title;
  final Widget content;
  final List<Widget> actions;
  final bool scrollable;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: title,
    content: content,
    actions: actions,
    scrollable: scrollable,
    actionsPadding: const EdgeInsets.fromLTRB(
      AppAppearance.spacing16,
      AppAppearance.spacing0,
      AppAppearance.spacing16,
      AppAppearance.spacing16,
    ),
  );
}

Future<T?> showAppDialog<T>({
  required BuildContext context,
  required Widget title,
  required Widget content,
  List<Widget> actions = const [],
  bool barrierDismissible = true,
  bool scrollable = true,
}) => showDialog<T>(
  context: context,
  barrierDismissible: barrierDismissible,
  builder: (_) => AppDialog(
    title: title,
    content: content,
    actions: actions,
    scrollable: scrollable,
  ),
);

Future<bool?> showAppConfirmationDialog({
  required BuildContext context,
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Voltar',
  bool isDestructive = false,
  bool barrierDismissible = true,
}) {
  return showAppDialog<bool>(
    context: context,
    title: Text(title),
    content: Text(message),
    barrierDismissible: barrierDismissible,
    actions: [
      AppButton(
        label: cancelLabel,
        variant: AppButtonVariant.text,
        onPressed: () => Navigator.of(context).pop(false),
      ),
      AppButton(
        label: confirmLabel,
        variant: isDestructive
            ? AppButtonVariant.destructiveFilled
            : AppButtonVariant.primary,
        onPressed: () => Navigator.of(context).pop(true),
      ),
    ],
  );
}

class AppBottomSheet extends StatelessWidget {
  const AppBottomSheet({
    super.key,
    required this.title,
    required this.child,
    this.heightFactor = 0.72,
    this.showCloseButton = true,
    this.handleColor,
  }) : assert(heightFactor > 0 && heightFactor <= 1);

  final String title;
  final Widget child;
  final double heightFactor;
  final bool showCloseButton;
  final Color? handleColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * heightFactor,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppAppearance.radiusDialog),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(
                  top: AppAppearance.spacing12,
                  bottom: AppAppearance.spacing8,
                ),
                child: Center(
                  child: Container(
                    width: AppAppearance.layoutSize40,
                    height: AppAppearance.layoutSize4,
                    decoration: BoxDecoration(
                      color: handleColor ?? theme.colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusPill,
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppAppearance.spacing20,
                  AppAppearance.spacing0,
                  AppAppearance.spacing12,
                  AppAppearance.spacing8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: AppAppearance.fontWeightExtraBold,
                        ),
                      ),
                    ),
                    if (showCloseButton)
                      IconButton(
                        tooltip: 'Fechar',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                  ],
                ),
              ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

Future<T?> showAppBottomSheet<T>({
  Key? key,
  required BuildContext context,
  required String title,
  required Widget child,
  double heightFactor = 0.72,
  bool showCloseButton = true,
  Color? handleColor,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: AppAppearance.paletteTransparent,
  builder: (_) => AppBottomSheet(
    key: key,
    title: title,
    heightFactor: heightFactor,
    showCloseButton: showCloseButton,
    handleColor: handleColor,
    child: child,
  ),
);
