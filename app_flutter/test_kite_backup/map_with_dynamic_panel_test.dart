import 'package:flowai/widgets/map_with_dynamic_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('sizes the panel to its content and gives the rest to the map', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> pumpLayout(double panelHeight) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapWithDynamicPanel(
              mapBuilder: (_, constraints) => SizedBox(
                key: const ValueKey('dynamic-map'),
                height: constraints.maxHeight,
                child: const ColoredBox(color: Colors.blue),
              ),
              panel: SizedBox(
                key: const ValueKey('dynamic-panel'),
                height: panelHeight,
              ),
            ),
          ),
        ),
      );
    }

    await pumpLayout(180);
    var mapRect = tester.getRect(find.byKey(const ValueKey('dynamic-map')));
    var panelRect = tester.getRect(find.byKey(const ValueKey('dynamic-panel')));
    expect(panelRect.height, 180);
    expect(mapRect.bottom, panelRect.top);
    expect(panelRect.bottom, 800);

    await pumpLayout(260);
    mapRect = tester.getRect(find.byKey(const ValueKey('dynamic-map')));
    panelRect = tester.getRect(find.byKey(const ValueKey('dynamic-panel')));
    expect(panelRect.height, 260);
    expect(mapRect.height, 540);
    expect(mapRect.bottom, panelRect.top);
    expect(panelRect.bottom, 800);
  });

  testWidgets('caps a tall panel while preserving the map viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapWithDynamicPanel(
            mapBuilder: (_, constraints) => SizedBox(
              key: const ValueKey('dynamic-map'),
              height: constraints.maxHeight,
              child: const ColoredBox(color: Colors.blue),
            ),
            panel: const SizedBox(height: 700),
          ),
        ),
      ),
    );

    final mapRect = tester.getRect(find.byKey(const ValueKey('dynamic-map')));
    final panelViewport = tester.getRect(
      find.byKey(const ValueKey('map-dynamic-panel-scroll-view')),
    );
    expect(
      panelViewport.height,
      closeTo(800 - minimumRideMapViewportHeight, 1),
    );
    expect(mapRect.height, closeTo(minimumRideMapViewportHeight, 1));
    expect(tester.takeException(), isNull);
  });
}
