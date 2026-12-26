import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import '../utils/ride_gps_diagnostics.dart';

class RideGpsDiagnosticsPanel extends StatelessWidget {
  const RideGpsDiagnosticsPanel({
    required this.diagnostics,
    required this.webSocketConnected,
    required this.now,
    required this.routeHeadingDegrees,
    required this.mapRotationDegrees,
    required this.targetRotationDegrees,
    required this.routeGpsHeadingDeltaDegrees,
    required this.cameraRotationDeltaDegrees,
    super.key,
  });

  final RideGpsDiagnostics diagnostics;
  final bool webSocketConnected;
  final DateTime now;
  final double? routeHeadingDegrees;
  final double? mapRotationDegrees;
  final double? targetRotationDegrees;
  final double? routeGpsHeadingDeltaDegrees;
  final double? cameraRotationDeltaDegrees;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Semantics(
      key: const ValueKey('ride-gps-diagnostics-panel'),
      label: 'Diagnóstico GPS do motorista',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppAppearance.paletteBlack.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(AppAppearance.radiusSmall),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          child: DefaultTextStyle(
            style: const TextStyle(
              color: AppAppearance.paletteWhite,
              fontSize: AppAppearance.fontSizeMicro,
              height: AppAppearance.layoutSize1_25,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'GPS motorista · WS ${webSocketConnected ? 'conectado' : 'desconectado'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Cadência: ${_rate(diagnostics.receivedRateHz)} · GPS '
                  '${_duration(diagnostics.averageGpsInterval)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'Dados JSON aprox.: ${diagnostics.receivedUpdates} pacotes · '
                  '${_bytes(diagnostics.totalPayloadBytes)} · '
                  '${diagnostics.averagePayloadBytes} B/pacote',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'Atraso captura→servidor: ${_latency(diagnostics)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'Sequência: ${diagnostics.sequenceGaps} lacunas · '
                  '${diagnostics.outOfOrderUpdates} fora de ordem · '
                  '${diagnostics.invalidGpsSamples} inválidos',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'GPS: ${_accuracy(diagnostics.lastAccuracyMeters)} · '
                  '${_heading(diagnostics.lastHeadingDegrees)} · '
                  '${_speed(diagnostics.lastSpeedMetersPerSecond)} · '
                  'último ${_age(diagnostics.lastPacketAge(now))}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'Traçado ${_bearing(routeHeadingDegrees)} · '
                  'GPS ${_bearing(diagnostics.lastHeadingDegrees)} · '
                  'Δ ${_angle(routeGpsHeadingDeltaDegrees)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'Mapa ${_angle(mapRotationDegrees)} · '
                  'alvo ${_angle(targetRotationDegrees)} · '
                  'Δ ${_angle(cameraRotationDeltaDegrees)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  static String _rate(double? rate) =>
      rate == null ? '-- Hz' : '${rate.toStringAsFixed(1)} Hz';

  static String _duration(Duration? duration) =>
      duration == null ? '-- ms' : '${duration.inMilliseconds} ms';

  static String _latency(RideGpsDiagnostics diagnostics) {
    if (diagnostics.clockSkewDetected) return 'relógio divergente';
    final latency = diagnostics.estimatedServerLatency;
    return latency == null ? '--' : '${latency.inMilliseconds} ms (estimado)';
  }

  static String _bytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }

  static String _accuracy(double? accuracy) =>
      accuracy == null ? 'precisão n/d' : '±${accuracy.toStringAsFixed(1)} m';

  static String _heading(double? heading) =>
      heading == null ? 'rumo n/d' : 'rumo ${heading.toStringAsFixed(0)}°';

  static String _bearing(double? heading) =>
      heading == null ? 'n/d' : '${heading.toStringAsFixed(0)}°';

  static String _angle(double? angle) {
    if (angle == null || !angle.isFinite) return 'n/d';
    final normalized = ((angle + 180) % 360 + 360) % 360 - 180;
    final sign = normalized > 0 ? '+' : '';
    return '$sign${normalized.toStringAsFixed(0)}°';
  }

  static String _speed(double? speedMps) => speedMps == null
      ? 'velocidade n/d'
      : '${(speedMps * 3.6).toStringAsFixed(0)} km/h';

  static String _age(Duration? age) {
    if (age == null) return 'aguardando';
    return age.inMilliseconds < 1000
        ? '${age.inMilliseconds} ms'
        : '${(age.inMilliseconds / 1000).toStringAsFixed(1)} s';
  }
}
