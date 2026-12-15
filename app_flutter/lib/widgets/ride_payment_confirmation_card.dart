import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import 'payment_method_info.dart';

class RidePaymentConfirmationCard extends StatelessWidget {
  const RidePaymentConfirmationCard({
    super.key,
    required this.fare,
    required this.paymentMethod,
    this.pointTender = 'PIX',
    this.cashTendered,
    this.changeDue,
  });

  final double fare;
  final String paymentMethod;
  final String pointTender;
  final double? cashTendered;
  final double? changeDue;

  String _money(double value) =>
      'R\$ ${value.toStringAsFixed(2).replaceAll('.', ',')}';

  Widget _detail(String label, String value) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: const TextStyle(
            color: AppAppearance.muted,
            fontSize: AppAppearance.fontSizeSmall,
          ),
        ),
      ),
      const SizedBox(width: AppAppearance.spacing8),
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(
            color: AppAppearance.ink,
            fontSize: AppAppearance.fontSizeSmall,
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final isCash = paymentMethod == 'CASH';
    final hasCashDetails = cashTendered != null && changeDue != null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppAppearance.spacing12),
      decoration: BoxDecoration(
        color: AppAppearance.positiveSurface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(
          color: AppAppearance.positive.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(
                Icons.check_circle_rounded,
                color: AppAppearance.positive,
                size: AppAppearance.layoutSize20,
              ),
              SizedBox(width: AppAppearance.spacing8),
              Text(
                'Pagamento confirmado',
                style: TextStyle(
                  color: AppAppearance.positive,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppAppearance.spacing10),
          _detail(isCash ? 'Valor da corrida' : 'Valor pago', _money(fare)),
          const SizedBox(height: AppAppearance.spacing4),
          _detail(
            'Forma de pagamento',
            PaymentMethodInfo.compactLabelFor(
              paymentMethod,
              pointTender: pointTender,
            ),
          ),
          if (isCash) ...[
            const SizedBox(height: AppAppearance.spacing4),
            if (hasCashDetails) ...[
              _detail('Dinheiro recebido', _money(cashTendered!)),
              const SizedBox(height: AppAppearance.spacing4),
              _detail('Troco', _money(changeDue!)),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: AppAppearance.spacing4),
                child: Text(
                  'Detalhes do dinheiro recebido indisponíveis nesta sessão.',
                  style: TextStyle(
                    color: AppAppearance.muted,
                    fontSize: AppAppearance.fontSizeSmall,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
