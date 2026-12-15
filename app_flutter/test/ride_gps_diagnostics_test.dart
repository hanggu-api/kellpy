import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flowai/utils/ride_gps_diagnostics.dart';
import 'package:flowai/widgets/ride_gps_diagnostics_panel.dart';

void main() {
  test('measures GPS cadence and received payload volume', () {
    final diagnostics = RideGpsDiagnostics();
    final capturedAt = DateTime.utc(2026, 12, 13, 12);
    final receivedAt = DateTime.utc(2026, 12, 13, 12, 0, 1);

    diagnostics.record(
      {
        'lat': -5.5,
        'lng': -47.4,
        'streamId': 'stream-1',
        'sequence': 1,
        'capturedAt': capturedAt.toIso8601String(),
        'receivedAt': capturedAt
            .add(const Duration(milliseconds: 120))
            .toIso8601String(),
        'accuracyM': 4.5,
        'headingDeg': 90,
        'speedMps': 5,
      },
      receivedAt: receivedAt.subtract(const Duration(seconds: 1)),
      payloadBytes: 120,
    );
    diagnostics.record(
      {
        'lat': -5.501,
        'lng': -47.401,
        'streamId': 'stream-1',
        'sequence': 2,
        'capturedAt': capturedAt
            .add(const Duration(seconds: 1))
            .toIso8601String(),
        'receivedAt': capturedAt
            .add(const Duration(seconds: 1, milliseconds: 140))
            .toIso8601String(),
        'accuracyM': 6,
        'headingDeg': 95,
        'speedMps': 6,
      },
      receivedAt: receivedAt,
      payloadBytes: 180,
    );

    expect(diagnostics.receivedUpdates, 2);
    expect(diagnostics.totalPayloadBytes, 300);
    expect(diagnostics.averagePayloadBytes, 150);
    expect(diagnostics.receivedRateHz, 1);
    expect(diagnostics.averageGpsInterval, const Duration(seconds: 1));
    expect(
      diagnostics.estimatedServerLatency,
      const Duration(milliseconds: 140),
    );
    expect(diagnostics.lastAccuracyMeters, 6);
    expect(diagnostics.lastHeadingDegrees, 95);
    expect(diagnostics.lastSpeedMetersPerSecond, 6);
    expect(
      diagnostics.lastPacketAge(receivedAt.add(const Duration(seconds: 2))),
      const Duration(seconds: 2),
    );
  });

  test('counts missing and out-of-order GPS sequence numbers', () {
    final diagnostics = RideGpsDiagnostics();
    final start = DateTime.utc(2026, 12, 13, 12);

    void record(int sequence, int seconds, int payloadBytes) {
      final capturedAt = start.add(Duration(seconds: seconds));
      diagnostics.record(
        {
          'lat': -5.5,
          'lng': -47.4,
          'streamId': 'stream-1',
          'sequence': sequence,
          'capturedAt': capturedAt.toIso8601String(),
          'receivedAt': capturedAt.toIso8601String(),
        },
        receivedAt: capturedAt,
        payloadBytes: payloadBytes,
      );
    }

    record(1, 0, 100);
    record(4, 3, 100);
    record(3, 4, 100);

    expect(diagnostics.sequenceGaps, 2);
    expect(diagnostics.outOfOrderUpdates, 1);
  });

  test('starts a new cadence baseline when the GPS stream changes', () {
    final diagnostics = RideGpsDiagnostics();
    final firstCapture = DateTime.utc(2026, 12, 13, 12, 0, 3);
    final restartedCapture = DateTime.utc(2026, 12, 13, 12, 0, 0);

    diagnostics.record(
      {
        'lat': -5.5,
        'lng': -47.4,
        'streamId': 'stream-1',
        'sequence': 4,
        'capturedAt': firstCapture.toIso8601String(),
      },
      receivedAt: firstCapture,
      payloadBytes: 100,
    );
    diagnostics.record(
      {
        'lat': -5.5,
        'lng': -47.4,
        'streamId': 'stream-2',
        'sequence': 1,
        'capturedAt': restartedCapture.toIso8601String(),
      },
      receivedAt: firstCapture.add(const Duration(seconds: 1)),
      payloadBytes: 100,
    );

    expect(diagnostics.sequenceGaps, 0);
    expect(diagnostics.outOfOrderUpdates, 0);
    expect(diagnostics.averageGpsInterval, isNull);
  });

  testWidgets('shows transfer and GPS quality metrics on the debug panel', (
    tester,
  ) async {
    final diagnostics = RideGpsDiagnostics()
      ..record(
        {
          'lat': -5.5,
          'lng': -47.4,
          'streamId': 'stream-1',
          'sequence': 1,
          'capturedAt': '2026-12-13T12:00:00.000Z',
          'receivedAt': '2026-12-13T12:00:00.120Z',
          'accuracyM': 4.5,
          'headingDeg': 90,
          'speedMps': 5,
        },
        receivedAt: DateTime.utc(2026, 12, 13, 12, 0, 0, 200),
        payloadBytes: 140,
      );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RideGpsDiagnosticsPanel(
            diagnostics: diagnostics,
            webSocketConnected: true,
            now: DateTime.utc(2026, 12, 13, 12, 0, 1),
            routeHeadingDegrees: 90,
            mapRotationDegrees: -90,
            targetRotationDegrees: -90,
            routeGpsHeadingDeltaDegrees: 0,
            cameraRotationDeltaDegrees: 0,
          ),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey('ride-gps-diagnostics-panel')),
      findsOneWidget,
    );
    expect(find.textContaining('WS conectado'), findsOneWidget);
    expect(find.textContaining('140 B'), findsOneWidget);
    expect(find.textContaining('±4.5 m'), findsOneWidget);
    expect(find.textContaining('rumo 90°'), findsOneWidget);
    expect(find.textContaining('18 km/h'), findsOneWidget);
    expect(find.text('Traçado 90° · GPS 90° · Δ 0°'), findsOneWidget);
    expect(find.text('Mapa -90° · alvo -90° · Δ 0°'), findsOneWidget);
  });
}
