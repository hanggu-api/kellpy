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
  Widget build(BuildContext context) => Scaffold(
    key: const ValueKey('app-dialog-surface'),
    backgroundColor: AppAppearance.background,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth > 640
              ? 640.0
              : constraints.maxWidth;
          final dialogContent = SizedBox(
            key: const ValueKey('app-dialog-content'),
            width: width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppAppearance.spacing24,
                    AppAppearance.spacing24,
                    AppAppearance.spacing24,
                    AppAppearance.spacing16,
                  ),
                  child: DefaultTextStyle(
                    style:
                        Theme.of(context).textTheme.titleLarge ??
                        const TextStyle(),
                    child: title,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing24,
                  ),
                  child: DefaultTextStyle(
                    style:
                        Theme.of(context).textTheme.bodyMedium ??
                        const TextStyle(),
                    child: content,
                  ),
                ),
                if (actions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppAppearance.spacing16,
                      AppAppearance.spacing16,
                      AppAppearance.spacing16,
                      AppAppearance.spacing16,
                    ),
                    child: OverflowBar(
                      alignment: MainAxisAlignment.end,
                      spacing: AppAppearance.spacing8,
                      overflowSpacing: AppAppearance.spacing8,
                      children: actions,
                    ),
                  ),
              ],
            ),
          );
          if (!scrollable) return Center(child: dialogContent);

          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(child: dialogContent),
            ),
          );
        },
      ),
    ),
  );
}

class AppFullscreenModalSurface extends StatelessWidget {
  const AppFullscreenModalSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    key: const ValueKey('app-fullscreen-modal-surface'),
    backgroundColor: AppAppearance.background,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth > 640
              ? 640.0
              : constraints.maxWidth;
          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: width,
                maxHeight: constraints.maxHeight,
              ),
              child: child,
            ),
          );
        },
      ),
    ),
  );
}

Future<T?> showAppFullscreenModal<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
}) => showDialog<T>(
  context: context,
  barrierDismissible: barrierDismissible,
  barrierColor: AppAppearance.paletteTransparent,
  useRootNavigator: useRootNavigator,
  useSafeArea: false,
  routeSettings: routeSettings,
  builder: (context) => AppFullscreenModalSurface(child: builder(context)),
);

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
  barrierColor: AppAppearance.paletteTransparent,
  useSafeArea: false,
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
    this.showCloseButton = true,
  });

  final String title;
  final Widget child;
  final bool showCloseButton;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: theme.colorScheme.surface),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing20,
                AppAppearance.spacing12,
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
    );
  }
}

Future<T?> showAppFullScreenBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
  Color? barrierColor,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  RouteSettings? routeSettings,
}) => showModalBottomSheet<T>(
  context: context,
  builder: (context) => SizedBox.expand(
    child: LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth > 640 ? 640.0 : constraints.maxWidth;
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: builder(context),
          ),
        );
      },
    ),
  ),
  backgroundColor: backgroundColor ?? AppAppearance.background,
  barrierColor: barrierColor,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
  clipBehavior: Clip.hardEdge,
  constraints: const BoxConstraints(maxWidth: double.infinity),
  isScrollControlled: true,
  useSafeArea: true,
  useRootNavigator: useRootNavigator,
  isDismissible: isDismissible,
  enableDrag: enableDrag,
  routeSettings: routeSettings,
);

Future<T?> showAppBottomSheet<T>({
  Key? key,
  required BuildContext context,
  required String title,
  required Widget child,
  bool showCloseButton = true,
}) => showAppFullScreenBottomSheet<T>(
  context: context,
  builder: (_) => AppBottomSheet(
    key: key,
    title: title,
    showCloseButton: showCloseButton,
    child: child,
  ),
);
