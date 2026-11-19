import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import 'app_ui/app_dialog.dart';
import 'app_ui/app_selection_tile.dart';
import 'payment_method_info.dart';

class RidePaymentMethodOption {
  const RidePaymentMethodOption({
    required this.key,
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.color,
    this.useMachineIcon = false,
    this.amountLabel,
    this.detail,
  });

  final String key;
  final String label;
  final String subtitle;
  final IconData icon;
  final Color color;
  final bool useMachineIcon;
  final String? amountLabel;
  final String? detail;
}

class RidePaymentMethodSelector extends StatelessWidget {
  const RidePaymentMethodSelector({
    super.key,
    required this.selectedMethod,
    required this.methods,
    required this.onChanged,
    this.title = 'Forma de pagamento',
    this.changeLabel = 'Alterar',
    this.showTitle = true,
    this.activeColor = AppAppearance.ridePaymentGreen,
  });

  final String selectedMethod;
  final List<RidePaymentMethodOption> methods;
  final ValueChanged<String> onChanged;
  final String title;
  final String changeLabel;
  final bool showTitle;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    if (methods.isEmpty) {
      return const Text('Nenhuma forma de pagamento disponível.');
    }

    final selected = methods.firstWhere(
      (method) => method.key == selectedMethod,
      orElse: () => methods.first,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTitle) ...[
          Text(
            title,
            style: const TextStyle(
              fontWeight: AppAppearance.fontWeightExtraBold,
            ),
          ),
          const SizedBox(height: AppAppearance.spacing8),
        ],
        Material(
          color: AppAppearance.paletteTransparent,
          child: InkWell(
            key: const ValueKey('payment-method-row'),
            borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
            onTap: () => _showMethods(context),
            child: Container(
              key: const ValueKey('selected-payment-card'),
              width: double.infinity,
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing14,
                vertical: AppAppearance.spacing10,
              ),
              decoration: BoxDecoration(
                color: AppAppearance.background,
                borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
                border: Border.all(color: AppAppearance.ridePaymentBorder),
              ),
              child: Row(
                children: [
                  _methodIcon(
                    selected,
                    size: AppAppearance.layoutSize24,
                    imageKey: const ValueKey('selected-payment-icon'),
                  ),
                  const SizedBox(width: AppAppearance.spacing12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          selected.label,
                          style: const TextStyle(
                            fontSize: AppAppearance.fontSizeBodyCompact,
                            fontWeight: AppAppearance.fontWeightExtraBold,
                          ),
                        ),
                        Text(
                          selected.subtitle,
                          style: const TextStyle(
                            fontSize: AppAppearance.fontSizeCaption,
                            color: AppAppearance.ridePaymentMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => _showMethods(context),
                    child: Text(changeLabel),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: AppAppearance.layoutSize20,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showMethods(BuildContext context) async {
    final selected = await showAppBottomSheet<String>(
      key: const ValueKey('payment-method-sheet'),
      context: context,
      title: title,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(
          AppAppearance.spacing16,
          AppAppearance.spacing0,
          AppAppearance.spacing16,
          AppAppearance.spacing20,
        ),
        itemCount: methods.length,
        separatorBuilder: (_, _) =>
            const SizedBox(height: AppAppearance.layoutSize8),
        itemBuilder: (context, index) {
          final method = methods[index];
          return AppSelectionTile(
            key: ValueKey('payment-method-${method.key}'),
            selected: method.key == selectedMethod,
            onTap: () => Navigator.of(context).pop(method.key),
            minHeight: AppAppearance.layoutSize76,
            padding: const EdgeInsets.symmetric(
              horizontal: AppAppearance.spacing16,
              vertical: AppAppearance.spacing12,
            ),
            activeColor: activeColor,
            selectedBackgroundColor: AppAppearance.background,
            unselectedBorderColor: AppAppearance.ridePaymentDivider,
            leading: method.useMachineIcon
                ? PaymentMachineIcon(
                    color: AppAppearance.ridePaymentText,
                    size: AppAppearance.layoutSize24,
                    imageKey: ValueKey('payment-machine-${method.key}'),
                  )
                : Icon(
                    method.icon,
                    size: AppAppearance.layoutSize24,
                    color: AppAppearance.ridePaymentText,
                  ),
            title: Text(
              method.label,
              style: const TextStyle(
                color: AppAppearance.ridePaymentText,
                fontWeight: AppAppearance.fontWeightExtraBold,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  method.subtitle,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeCaption,
                    color: AppAppearance.ridePaymentText,
                  ),
                ),
                if (method.amountLabel != null)
                  Text(
                    method.amountLabel!,
                    style: const TextStyle(
                      color: AppAppearance.ridePaymentText,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                if (method.detail != null)
                  Text(
                    method.detail!,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeCaptionSmall,
                      color: AppAppearance.ridePaymentText,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
    if (selected != null && selected != selectedMethod) onChanged(selected);
  }

  Widget _methodIcon(
    RidePaymentMethodOption method, {
    required double size,
    Key? imageKey,
  }) {
    if (method.useMachineIcon) {
      return PaymentMachineIcon(
        color: activeColor,
        size: size,
        imageKey: imageKey ?? ValueKey('payment-machine-${method.key}'),
      );
    }
    return Icon(method.icon, key: imageKey, size: size, color: activeColor);
  }
}
