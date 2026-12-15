import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';

class RideRouteProgress extends StatelessWidget {
  final String originAddress;
  final String destinationAddress;
  final String? originDetail;
  final String? destinationDetail;
  final VoidCallback? onDestinationTap;
  final bool showLabels;
  final int maxLines;

  const RideRouteProgress({
    super.key,
    required this.originAddress,
    required this.destinationAddress,
    this.originDetail,
    this.destinationDetail,
    this.onDestinationTap,
    this.showLabels = false,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final stopHeight = (showLabels ? 58.0 : 48.0) * textScale;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: AppAppearance.layoutSize18,
          child: CustomPaint(
            key: const Key('route-progress-line'),
            painter: _RouteProgressPainter(stopHeight: stopHeight),
            child: Column(
              children: [
                SizedBox(
                  height: stopHeight,
                  child: Center(
                    child: _stopDot(
                      key: const Key('route-origin-dot'),
                      color: AppAppearance.origem,
                    ),
                  ),
                ),
                SizedBox(
                  height: stopHeight,
                  child: Center(
                    child: _stopDot(
                      key: const Key('route-destination-dot'),
                      color: AppAppearance.destino,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: AppAppearance.layoutSize8),
        Expanded(
          child: Column(
            children: [
              _addressRow(
                semanticLabel: 'Origem',
                address: originAddress,
                detail: originDetail,
                showLabel: showLabels,
                maxLines: maxLines,
                stopHeight: stopHeight,
              ),
              InkWell(
                onTap: onDestinationTap,
                borderRadius: BorderRadius.circular(AppAppearance.radiusTight),
                child: _addressRow(
                  semanticLabel: 'Destino',
                  address: destinationAddress,
                  detail: destinationDetail,
                  showLabel: showLabels,
                  maxLines: maxLines,
                  stopHeight: stopHeight,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static Widget _stopDot({required Key key, required Color color}) =>
      DecoratedBox(
        key: key,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: const SizedBox(
          width: AppAppearance.layoutSize12,
          height: AppAppearance.layoutSize12,
        ),
      );

  static Widget _addressRow({
    required String semanticLabel,
    required String address,
    required String? detail,
    required bool showLabel,
    required int maxLines,
    required double stopHeight,
  }) => Semantics(
    label: '$semanticLabel: $address',
    child: SizedBox(
      height: stopHeight,
      width: double.infinity,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showLabel)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      semanticLabel,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeCaptionSmall,
                        fontWeight: AppAppearance.fontWeightBold,
                        color: AppAppearance.muted,
                      ),
                    ),
                  ),
                  if (detail != null)
                    Flexible(
                      child: Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          fontSize: AppAppearance.fontSizeCaptionSmall,
                          fontWeight: AppAppearance.fontWeightBold,
                          color: AppAppearance.ink,
                        ),
                      ),
                    ),
                ],
              )
            else if (detail != null)
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppAppearance.fontSizeCaptionSmall,
                  fontWeight: AppAppearance.fontWeightBold,
                  color: AppAppearance.ink,
                ),
              ),
            Text(
              address,
              maxLines: maxLines,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppAppearance.fontSizeBody,
                fontWeight: AppAppearance.fontWeightSemiBold,
                color: AppAppearance.ink,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _RouteProgressPainter extends CustomPainter {
  final double stopHeight;

  const _RouteProgressPainter({required this.stopHeight});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [AppAppearance.origem, AppAppearance.destino],
      ).createShader(Offset.zero & size)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(size.width / 2, stopHeight / 2),
      Offset(size.width / 2, size.height - stopHeight / 2),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _RouteProgressPainter oldDelegate) =>
      oldDelegate.stopHeight != stopHeight;
}
