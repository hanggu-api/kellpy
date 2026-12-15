import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flowai/utils/perf_monitor.dart';
import 'package:flowai/widgets/perf_report_overlay.dart';

void main() {
  setUp(() {
    PerfMonitor.setEnabled(true);
    PerfMonitor.instance.clear();
  });

  tearDown(() {
    PerfMonitor.setEnabled(true);
    PerfMonitor.instance.clear();
  });

  test('aggregates named event counts', () {
    PerfMonitor.countEvent('timer.client.ride_status_tick');
    PerfMonitor.countEvent('timer.client.ride_status_tick');
    PerfMonitor.countEvent('gps.websocket.location_update_sent');

    expect(PerfMonitor.instance.eventCounts, {
      'timer.client.ride_status_tick': 2,
      'gps.websocket.location_update_sent': 1,
    });
  });

  test('disabled monitoring does not count events', () {
    PerfMonitor.setEnabled(false);

    PerfMonitor.countEvent('timer.client.ride_status_tick');

    expect(PerfMonitor.instance.eventCounts, isEmpty);
  });

  test('clear removes timing records and event counts', () {
    PerfMonitor.countEvent('timer.client.ride_status_tick');
    PerfMonitor.record('api_call', microseconds: 1, category: 'api');

    PerfMonitor.instance.clear();

    expect(PerfMonitor.instance.eventCounts, isEmpty);
    expect(PerfMonitor.instance.records, isEmpty);
  });

  testWidgets('performance overlay displays aggregate event counts', (
    tester,
  ) async {
    PerfMonitor.countEvent('timer.client.ride_status_tick');

    await tester.pumpWidget(
      const MaterialApp(home: PerfReportOverlay(child: SizedBox())),
    );
    await tester.tap(find.byIcon(Icons.speed).first);
    await tester.pumpAndSettle();

    expect(find.text('Runtime event counts'), findsOneWidget);
    expect(find.text('timer.client.ride_status_tick'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });
}
