import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import '../theme/brand_theme.dart';

const _rideRadarArcVerticalScale = .5;

class RideRadarDirectionIndicator extends StatelessWidget {
  const RideRadarDirectionIndicator({
    super.key,
    required this.relativeBearing,
    required this.targetAligned,
    this.arrowSize = 30,
    this.dialHeight,
  });

  final double relativeBearing;
  final bool targetAligned;
  final double arrowSize;
  final double? dialHeight;

  @override
  Widget build(BuildContext context) {
    final dialHeight =
        this.dialHeight ?? MediaQuery.sizeOf(context).width / 2 + 20;

    return Semantics(
      container: true,
      label:
          'Indicador de alinhamento na câmera. A seta verde marca o centro '
          'do visor. A seta azul indica a direção aproximada do veículo e '
          'para onde girar o telefone.',
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              key: const ValueKey('ride-radar-direction-indicator-dial'),
              width: double.infinity,
              height: dialHeight,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final center = Offset(
                    constraints.maxWidth / 2,
                    dialHeight - 8,
                  );
                  final horizontalRadius = math.min(
                    constraints.maxWidth / 2 - 10,
                    dialHeight - 20,
                  );
                  if (horizontalRadius <= 0) return const SizedBox.shrink();

                  const arrowInset = 33.0;
                  final arrowSize = this.arrowSize;
                  final verticalRadius =
                      horizontalRadius * _rideRadarArcVerticalScale;
                  final markerHorizontalRadius = horizontalRadius - arrowInset;
                  final markerVerticalRadius = verticalRadius - arrowInset;
                  final targetCenter = Offset(
                    center.dx,
                    center.dy - markerVerticalRadius,
                  );
                  final markerAngle =
                      math.pi * 1.5 - relativeBearing * math.pi / 360;
                  final radial = Offset(
                    math.cos(markerAngle),
                    math.sin(markerAngle),
                  );
                  final tangent = Offset(
                    -math.sin(markerAngle) * horizontalRadius,
                    math.cos(markerAngle) * verticalRadius,
                  );
                  final turnDirection = relativeBearing >= 0
                      ? tangent
                      : tangent * -1;
                  final turnRotation = targetAligned
                      ? 0.0
                      : math.atan2(turnDirection.dy, turnDirection.dx) +
                            math.pi / 2;
                  final turnCenter = Offset(
                    center.dx + radial.dx * markerHorizontalRadius,
                    center.dy + radial.dy * markerVerticalRadius,
                  );

                  return Stack(
                    children: [
                      const Positioned.fill(
                        child: CustomPaint(
                          painter: _RideRadarDirectionIndicatorPainter(),
                        ),
                      ),
                      Positioned(
                        left: turnCenter.dx - arrowSize / 2,
                        top: turnCenter.dy - arrowSize / 2,
                        child: Transform.rotate(
                          angle: turnRotation,
                          child: Icon(
                            Icons.navigation_rounded,
                            key: ValueKey('ride-radar-blue-arrow'),
                            color: BrandColors.primary,
                            size: arrowSize,
                          ),
                        ),
                      ),
                      Positioned(
                        left: targetCenter.dx - arrowSize / 2,
                        top: targetCenter.dy - arrowSize / 2,
                        child: Icon(
                          Icons.navigation_rounded,
                          key: ValueKey('ride-radar-green-arrow'),
                          color: AppAppearance.paletteGreen,
                          size: arrowSize,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RideRadarDirectionMessage extends StatelessWidget {
  const RideRadarDirectionMessage({
    super.key,
    required this.relativeBearing,
    required this.targetAligned,
    this.alignmentUncertain = false,
    this.alignedTitle,
    this.alignedInstruction,
    this.uncertainTitle,
    this.uncertainInstruction,
  });

  final double relativeBearing;
  final bool targetAligned;
  final bool alignmentUncertain;
  final String? alignedTitle;
  final String? alignedInstruction;
  final String? uncertainTitle;
  final String? uncertainInstruction;

  @override
  Widget build(BuildContext context) {
    final turnDirection = relativeBearing >= 0 ? 'direita' : 'esquerda';
    final turnMessage = targetAligned
        ? alignedTitle ?? 'Direção do carro encontrada'
        : alignmentUncertain
        ? uncertainTitle ?? 'Direção quase alinhada'
        : 'Gire para a $turnDirection';
    final instruction = targetAligned
        ? alignedInstruction ?? 'Siga nessa direção para chegar ao carro.'
        : alignmentUncertain
        ? uncertainInstruction ??
              'Mantenha o celular apontado enquanto o GPS atualiza.'
        : 'A seta ao lado indica para que lado girar o celular.';

    return Semantics(
      container: true,
      label: '$turnMessage. $instruction',
      child: ExcludeSemantics(
        child: SizedBox(
          width: double.infinity,
          child: Row(
            mainAxisSize: MainAxisSize.max,
            children: [
              Icon(
                targetAligned
                    ? Icons.check_rounded
                    : alignmentUncertain
                    ? Icons.gps_not_fixed_rounded
                    : relativeBearing >= 0
                    ? Icons.arrow_forward_rounded
                    : Icons.arrow_back_rounded,
                color: targetAligned || !alignmentUncertain
                    ? AppAppearance.paletteGreen
                    : BrandColors.primary,
                size: 36,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      turnMessage,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppAppearance.ink,
                        fontSize: AppAppearance.fontSizeHeading,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      instruction,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppAppearance.ink,
                        fontSize: AppAppearance.fontSizeBody,
                        fontWeight: AppAppearance.fontWeightSemiBold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RideRadarDirectionIndicatorPainter extends CustomPainter {
  const _RideRadarDirectionIndicatorPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 8);
    final horizontalRadius = math.min(size.width / 2 - 10, size.height - 20);
    if (horizontalRadius <= 0) return;
    final verticalRadius = horizontalRadius * _rideRadarArcVerticalScale;

    final arcRect = Rect.fromCenter(
      center: center,
      width: horizontalRadius * 2,
      height: verticalRadius * 2,
    );
    canvas.drawArc(
      arcRect,
      math.pi,
      math.pi,
      false,
      Paint()
        ..color = AppAppearance.rideRadarDirectionArcColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawArc(
      arcRect,
      math.pi,
      math.pi,
      false,
      Paint()
        ..color = AppAppearance.paletteWhite
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );

    for (var degrees = -180; degrees <= 180; degrees += 15) {
      final angle = math.pi * 1.5 + degrees * math.pi / 360;
      final direction = Offset(math.cos(angle), math.sin(angle));
      final isMajorTick = degrees % 45 == 0;
      canvas.drawLine(
        Offset(
          center.dx +
              direction.dx * (horizontalRadius - (isMajorTick ? 11 : 6)),
          center.dy + direction.dy * (verticalRadius - (isMajorTick ? 11 : 6)),
        ),
        Offset(
          center.dx + direction.dx * horizontalRadius,
          center.dy + direction.dy * verticalRadius,
        ),
        Paint()
          ..color = AppAppearance.paletteBlack
          ..strokeWidth = isMajorTick ? 2 : 1.2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_RideRadarDirectionIndicatorPainter oldDelegate) => false;
}
