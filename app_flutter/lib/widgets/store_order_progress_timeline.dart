import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';

class StoreOrderProgressTimeline extends StatelessWidget {
  const StoreOrderProgressTimeline({
    super.key,
    required this.status,
    required this.deliveryMethod,
    this.showCurrentAndNextOnly = false,
  });

  final String status;
  final String deliveryMethod;
  final bool showCurrentAndNextOnly;

  static const _progressBlue = AppAppearance.foodPrimary;
  static const _completedGreen = AppAppearance.positive;

  static const _deliveryStages = [
    ('PENDING', 'Pedido enviado'),
    ('ACCEPTED', 'Aceito pela loja'),
    ('PREPARING', 'Em preparo'),
    ('READY_FOR_PICKUP', 'Aguardando entregador'),
    ('OUT_FOR_DELIVERY', 'Saiu para entrega'),
    ('COMPLETED', 'Entregue'),
  ];

  static const _pickupStages = [
    ('PENDING', 'Pedido enviado'),
    ('ACCEPTED', 'Aceito pela loja'),
    ('PREPARING', 'Em preparo'),
    ('READY_FOR_PICKUP', 'Pronto para retirada'),
    ('COMPLETED', 'Retirado'),
  ];

  @override
  Widget build(BuildContext context) {
    if (status == 'CANCELLATION_PENDING') {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppAppearance.spacing12),
        child: Text(
          'Cancelamento solicitado. Aguardando confirmação do pagamento.',
        ),
      );
    }
    if (status == 'CANCELLED') {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppAppearance.spacing12),
        child: Text('Este pedido foi cancelado.'),
      );
    }

    final stages = deliveryMethod == 'PICKUP' ? _pickupStages : _deliveryStages;
    final activeIndex = stages.indexWhere((stage) => stage.$1 == status);
    final visibleStart = showCurrentAndNextOnly && activeIndex >= 0
        ? activeIndex
        : 0;
    final visibleEnd = showCurrentAndNextOnly && activeIndex >= 0
        ? (activeIndex < stages.length - 1 ? activeIndex + 1 : activeIndex)
        : stages.length - 1;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing14),
      child: Column(
        children: [
          for (var index = visibleStart; index <= visibleEnd; index++) ...[
            Row(
              children: [
                CircleAvatar(
                  radius: 12,
                  backgroundColor: index < activeIndex
                      ? _completedGreen
                      : index == activeIndex
                      ? _progressBlue
                      : AppAppearance.paletteBlack12,
                  child: Icon(
                    index < activeIndex ? Icons.check : Icons.circle,
                    size: index < activeIndex ? 14 : 8,
                    color: index <= activeIndex
                        ? AppAppearance.paletteWhite
                        : AppAppearance.paletteBlack38,
                  ),
                ),
                const SizedBox(width: AppAppearance.layoutSize10),
                Expanded(
                  child: Text(
                    stages[index].$2,
                    style: TextStyle(
                      fontWeight: index == activeIndex
                          ? AppAppearance.fontWeightExtraBold
                          : AppAppearance.fontWeightMedium,
                      color: index < activeIndex
                          ? AppAppearance.ink
                          : index == activeIndex
                          ? _progressBlue
                          : AppAppearance.paletteBlack45,
                    ),
                  ),
                ),
              ],
            ),
            if (index < visibleEnd)
              Padding(
                padding: const EdgeInsets.only(
                  left: AppAppearance.spacing11,
                  top: AppAppearance.spacing3,
                  bottom: AppAppearance.spacing3,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: AppAppearance.layoutSize2,
                    height: AppAppearance.layoutSize12,
                    color: index < activeIndex
                        ? _completedGreen
                        : AppAppearance.paletteBlack12,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
