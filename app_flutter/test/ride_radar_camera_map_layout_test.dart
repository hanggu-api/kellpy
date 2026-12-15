import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/ride_radar_camera_map_layout.dart';

void main() {
  testWidgets('allocates 40% to the camera and 60% to the map', (tester) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RideRadarCameraMapLayout(
            camera: ColoredBox(color: Colors.black),
            map: ColoredBox(color: Colors.blue),
          ),
        ),
      ),
    );

    final layoutSize = tester.getSize(find.byType(RideRadarCameraMapLayout));
    final cameraSize = tester.getSize(
      find.byKey(const ValueKey('ride-radar-camera-pane')),
    );
    final mapSize = tester.getSize(
      find.byKey(const ValueKey('ride-radar-map-pane')),
    );

    expect(cameraSize.height, closeTo(layoutSize.height * .4, .01));
    expect(mapSize.height, closeTo(layoutSize.height * .6, .01));
    expect(cameraSize.width, layoutSize.width);
    expect(mapSize.width, layoutSize.width);
  });

  testWidgets('expands the map to the full height when the camera is closed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RideRadarCameraMapLayout(
            cameraVisible: false,
            camera: ColoredBox(
              key: ValueKey('camera-preview'),
              color: Colors.black,
            ),
            map: ColoredBox(color: Colors.blue),
          ),
        ),
      ),
    );

    final layoutSize = tester.getSize(find.byType(RideRadarCameraMapLayout));
    final mapSize = tester.getSize(
      find.byKey(const ValueKey('ride-radar-map-pane')),
    );

    expect(mapSize, layoutSize);
    expect(find.byKey(const ValueKey('camera-preview')), findsNothing);
    expect(find.byKey(const ValueKey('ride-radar-camera-pane')), findsNothing);
  });
}
