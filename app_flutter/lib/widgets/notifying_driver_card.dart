import 'package:flutter/material.dart';

import '../models/service_model.dart';
import '../theme/brand_theme.dart';
import 'remote_asset_image.dart';

/// Card exibido ao passageiro enquanto a corrida está sendo notificada.
///
/// Mostra o veículo do prestador que recebeu a notificação e, logo abaixo,
/// um círculo pulsante indicando que o prestador ainda não respondeu.
/// Não aparece quando a corrida já tem motorista atribuído.
class NotifyingDriverCard extends StatefulWidget {
  final List<NotifiedDriver> drivers;

  /// Texto do estágio exibido no cabeçalho (ex.: "Aguardando resposta").
  final String statusLabel;

  const NotifyingDriverCard({
    super.key,
    required this.drivers,
    required this.statusLabel,
  });

  @override
  State<NotifyingDriverCard> createState() => _NotifyingDriverCardState();
}

class _NotifyingDriverCardState extends State<NotifyingDriverCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.drivers.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppAppearance.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppAppearance.inputBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'MOTORISTA NOTIFICADO',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                  color: BrandColors.muted,
                ),
              ),
              const Spacer(),
              Text(
                widget.statusLabel,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: BrandColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...widget.drivers.map(_driverRow),
          _pulseFooter(),
        ],
      ),
    );
  }

  Widget _driverRow(NotifiedDriver driver) {
    final color = driver.isMoto ? BrandColors.success : BrandColors.warning;
    final description = [
      driver.vehicleColor,
      driver.vehicleModel,
    ].whereType<String>().where((value) => value.isNotEmpty).join(' • ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 44,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: AppAppearance.surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: RemoteAssetImage(
              assetPath: driver.isMoto
                  ? 'assets/map_markers/motorcycle.png'
                  : 'assets/map_markers/car.png',
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  driver.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: BrandColors.ink,
                  ),
                ),
                Text(
                  [
                    driver.isMoto ? 'Moto' : 'Carro',
                    if (description.isNotEmpty) description,
                    if (driver.vehiclePlate != null &&
                        driver.vehiclePlate!.isNotEmpty)
                      driver.vehiclePlate!,
                  ].join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: BrandColors.muted,
                  ),
                ),
              ],
            ),
          ),
          // Ponto pulsante por motorista: confirma que a notificação saiu.
          _PulseDot(color: color, animation: _pulse),
        ],
      ),
    );
  }

  /// Rodapé com círculo pulsante grande + texto do estágio.
  Widget _pulseFooter() {
    return Column(
      children: [
        SizedBox(
          width: 64,
          height: 64,
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) {
              // Três ondas defasadas criam o efeito pulsante/"embaçado".
              return Stack(
                alignment: Alignment.center,
                children: List.generate(3, (index) {
                  final t = (_pulse.value + index / 3) % 1;
                  final alpha = ((1 - t) * 0.35).clamp(0.0, 1.0);
                  return Transform.scale(
                    scale: 0.55 + t * 0.85,
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: BrandColors.primary.withValues(alpha: alpha),
                        boxShadow: [
                          BoxShadow(
                            color: BrandColors.primary.withValues(
                              alpha: (alpha * 0.5).clamp(0.0, 1.0),
                            ),
                            blurRadius: 18,
                            spreadRadius: 4,
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Notificando o prestador…',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: BrandColors.ink,
          ),
        ),
        const SizedBox(height: 2),
        const Text(
          'Assim que ele aceitar, o veículo aparece no mapa.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: BrandColors.muted),
        ),
      ],
    );
  }
}

/// Ponto pulsante compacto usado ao lado de cada motorista notificado.
class _PulseDot extends StatelessWidget {
  final Color color;
  final Animation<double> animation;

  const _PulseDot({required this.color, required this.animation});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 22,
    height: 22,
    child: AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = animation.value;
        return Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 8 + 14 * t,
              height: 8 + 14 * t,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: (0.45 * (1 - t)).clamp(0, 1)),
              ),
            ),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
          ],
        );
      },
    ),
  );
}
