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
    ('PENDING', 'Aguardando resposta da loja'),
    ('ACCEPTED', 'Pedido recebido'),
    ('PREPARING', 'Pedido em preparação'),
    ('READY_FOR_PICKUP', 'Pedido pronto para envio'),
    ('OUT_FOR_DELIVERY', 'Pedido a caminho'),
    ('COMPLETED', 'Pedido entregue'),
  ];

  static const _pickupStages = [
    ('PENDING', 'Aguardando resposta da loja'),
    ('ACCEPTED', 'Pedido recebido'),
    ('PREPARING', 'Pedido em preparação'),
    ('READY_FOR_PICKUP', 'Pronto para retirada'),
    ('COMPLETED', 'Pedido retirado'),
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
                if (index == activeIndex && stages[index].$1 != 'COMPLETED')
                  _ProcessingStatusIndicator(
                    key: ValueKey(
                      'store-order-active-stage-${stages[index].$1}',
                    ),
                  )
                else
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

class _ProcessingStatusIndicator extends StatefulWidget {
  const _ProcessingStatusIndicator({super.key});

  @override
  State<_ProcessingStatusIndicator> createState() =>
      _ProcessingStatusIndicatorState();
}

class _ProcessingStatusIndicatorState extends State<_ProcessingStatusIndicator>
    with TickerProviderStateMixin {
  static const _progressBlue = AppAppearance.foodPrimary;
  static const _completedGreen = AppAppearance.positive;

  late final AnimationController _introController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );
  late final AnimationController _pulseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  bool? _animationsDisabled;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animationsDisabled = MediaQuery.of(context).disableAnimations;
    if (_animationsDisabled == animationsDisabled) return;
    _animationsDisabled = animationsDisabled;

    if (animationsDisabled) {
      _introController.value = 1;
      _pulseController.stop();
    } else {
      _introController.forward();
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _introController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([_introController, _pulseController]),
    builder: (context, child) {
      final intro = Curves.easeOutCubic.transform(_introController.value);
      final pulse = Curves.easeInOut.transform(_pulseController.value);
      final color = Color.lerp(_completedGreen, _progressBlue, intro)!;
      final borderWidth = 2 * (1 - intro);
      final scale = 1 + (0.08 * pulse);
      final opacity = 0.8 + (0.2 * pulse);

      return Transform.scale(
        key: const ValueKey('store-order-processing-pulse'),
        scale: scale,
        child: Opacity(
          opacity: opacity,
          child: Container(
            key: const ValueKey('store-order-processing-indicator'),
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: _progressBlue, width: borderWidth),
            ),
            child: const Icon(
              Icons.circle,
              size: 8,
              color: AppAppearance.paletteWhite,
            ),
          ),
        ),
      );
    },
  );
}
