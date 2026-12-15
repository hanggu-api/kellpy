import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';

class RidePointPassengerInstruction extends StatelessWidget {
  const RidePointPassengerInstruction({
    super.key,
    required this.status,
    required this.paymentMethod,
    required this.paymentStatus,
  });

  final String status;
  final String paymentMethod;
  final String paymentStatus;

  @override
  Widget build(BuildContext context) {
    if (status != 'IN_PROGRESS' ||
        paymentMethod != 'MERCADOPAGO_POINT' ||
        paymentStatus == 'PAID') {
      return const SizedBox.shrink();
    }

    final paymentFailed = paymentStatus == 'FAILED';
    return Container(
      key: const ValueKey('ride-point-passenger-instruction'),
      width: double.infinity,
      padding: const EdgeInsets.all(AppAppearance.spacing12),
      decoration: BoxDecoration(
        color: AppAppearance.surfaceHigh,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(color: AppAppearance.inputBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.point_of_sale_rounded),
          const SizedBox(width: AppAppearance.spacing8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  paymentFailed
                      ? 'A cobrança não foi concluída na maquininha.'
                      : 'Realize o pagamento na maquininha do motorista.',
                  style: const TextStyle(
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
                const SizedBox(height: AppAppearance.spacing4),
                Text(
                  paymentFailed
                      ? 'Peça ao motorista para trocar o meio de pagamento.'
                      : 'Se não puder pagar por essa opção, peça ao motorista para trocar o meio de pagamento.',
                  style: const TextStyle(
                    color: AppAppearance.muted,
                    fontSize: AppAppearance.fontSizeSmall,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
