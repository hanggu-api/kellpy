import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/osm_map.dart';
import 'package:flowai/widgets/start_trip_pin_entry.dart';

void main() {
  testWidgets(
    'OsmMap keeps flutter_map options stable across parent rebuilds',
    (tester) async {
      final controller = MapController();

      Widget buildMap(double longitude) {
        return MaterialApp(
          home: LayoutBuilder(
            builder: (context, constraints) => SizedBox(
              width: constraints.maxWidth,
              height: 360,
              child: OsmMap(
                controller: controller,
                initialCenter: LatLng(0, longitude),
                onTap: (_) {},
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildMap(0));
      await tester.pumpWidget(buildMap(1));

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('separate map controllers keep overlaid maps independent', (
    tester,
  ) async {
    final radarController = MapController();
    final offerController = MapController();

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox.expand(
          child: Stack(
            children: [
              Positioned.fill(
                child: OsmMap(
                  controller: radarController,
                  initialCenter: const LatLng(-5.5, -47.4),
                ),
              ),
              Positioned.fill(
                child: OsmMap(
                  controller: offerController,
                  initialCenter: const LatLng(-7.1, -48.2),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final offerCenterBeforeMove = offerController.camera.center;
    radarController.move(const LatLng(-5.6, -47.5), 14);
    await tester.pump();

    expect(radarController.camera.center, const LatLng(-5.6, -47.5));
    expect(offerController.camera.center, offerCenterBeforeMove);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    radarController.dispose();
    offerController.dispose();
  });

  testWidgets('map layout remains stable when the PIN keyboard opens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(432, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = MapController();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: [
              Positioned.fill(
                child: OsmMap(
                  controller: controller,
                  initialCenter: const LatLng(-5.5, -47.4),
                  pitch: 42,
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: StartTripPinEntry(enabled: true, onSubmit: (_) {}),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final mapSizeBeforeKeyboard = tester.getSize(find.byType(OsmMap));
    await tester.tap(find.byKey(const Key('start-trip-pin-field')));
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('start-trip-pin-field')),
      '1234',
    );
    await tester.pumpAndSettle();

    expect(tester.getSize(find.byType(OsmMap)), mapSizeBeforeKeyboard);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
