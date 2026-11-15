import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart'
    show MarkerLayer, PolylineLayer, TileLayer;
import 'package:flutter_test/flutter_test.dart';

import 'package:flowai/constants/api_config.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/osm_map.dart';
import 'package:flowai/widgets/start_trip_pin_entry.dart';

void main() {
  testWidgets('map uses the configured colored tile style and route', (
    tester,
  ) async {
    final controller = MapController();

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          height: 360,
          child: OsmMap(
            controller: controller,
            initialCenter: const LatLng(-5.5, -47.4),
            routePoints: const [LatLng(-5.5, -47.4), LatLng(-5.51, -47.41)],
            routeColor: AppAppearance.origem,
            routeStrokeWidth: 5,
            markers: [
              Marker(
                point: const LatLng(-5.5, -47.4),
                child: const Icon(Icons.location_on, color: Colors.red),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(ColorFiltered), findsNothing);
    final route = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
    final tiles = tester.widget<TileLayer>(find.byType(TileLayer));
    expect(
      tiles.urlTemplate,
      ApiConfig.hasMapboxToken
          ? AppAppearance.mapboxTilesUrl(ApiConfig.mapboxPublicToken)
          : AppAppearance.mapFallbackTilesUrl,
    );
    expect(route.polylines.single.color, AppAppearance.origem);
    expect(route.polylines.single.strokeWidth, 5);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('map splits a route between its start and end colors', (
    tester,
  ) async {
    final controller = MapController();
    const endColor = AppAppearance.destino;

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          height: 360,
          child: OsmMap(
            controller: controller,
            initialCenter: const LatLng(-5.5, -47.4),
            routePoints: const [
              LatLng(-5.5, -47.4),
              LatLng(-5.51, -47.41),
              LatLng(-5.52, -47.42),
              LatLng(-5.53, -47.43),
            ],
            routeColor: AppAppearance.origem,
            routeEndColor: endColor,
          ),
        ),
      ),
    );

    final route = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
    expect(route.polylines, hasLength(2));
    expect(route.polylines.first.color, AppAppearance.origem);
    expect(route.polylines.last.color, endColor);
    expect(route.polylines.first.points.first, const LatLng(-5.5, -47.4));
    expect(route.polylines.last.points.last, const LatLng(-5.53, -47.43));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('vehicle marker smoothly interpolates position and heading', (
    tester,
  ) async {
    final controller = MapController();
    const start = LatLng(-5.5, -47.4);
    const destination = LatLng(-5.51, -47.41);

    Widget buildMap(LatLng position, double heading) => MaterialApp(
      home: SizedBox(
        height: 360,
        child: OsmMap(
          controller: controller,
          initialCenter: start,
          vehicleMarkers: [
            MapboxVehicleMarker(
              id: 'assigned-driver',
              position: position,
              heading: heading,
              assetPath: 'assets/map_markers/car.png',
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(buildMap(start, 0));
    await tester.pumpWidget(buildMap(destination, 90));
    await tester.pump(const Duration(milliseconds: 550));

    final layer = tester.widget<MarkerLayer>(
      find.byKey(const Key('vehicle-marker-layer')),
    );
    expect(layer.markers.single.point.latitude, closeTo(-5.505, 0.0001));
    final direction = tester.widget<Transform>(
      find.byKey(const Key('vehicle-direction-assigned-driver')),
    );
    expect(direction.transform.storage[0], closeTo(0.707, 0.01));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('vehicle keeps moving between one-second location updates', (
    tester,
  ) async {
    final controller = MapController();
    const start = LatLng(-5.5, -47.4);
    const firstUpdate = LatLng(-5.51, -47.41);
    const secondUpdate = LatLng(-5.52, -47.42);

    Widget buildMap(LatLng position) => MaterialApp(
      home: SizedBox(
        height: 360,
        child: OsmMap(
          controller: controller,
          initialCenter: start,
          vehicleMarkers: [
            MapboxVehicleMarker(
              id: 'assigned-driver',
              position: position,
              assetPath: 'assets/map_markers/car.png',
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(buildMap(start));
    await tester.pumpWidget(buildMap(firstUpdate));
    await tester.pump(const Duration(seconds: 1));

    var layer = tester.widget<MarkerLayer>(
      find.byKey(const Key('vehicle-marker-layer')),
    );
    final positionBeforeNextUpdate = layer.markers.single.point.latitude;
    expect(positionBeforeNextUpdate, greaterThan(firstUpdate.latitude));

    await tester.pumpWidget(buildMap(secondUpdate));
    await tester.pump(const Duration(milliseconds: 550));

    layer = tester.widget<MarkerLayer>(
      find.byKey(const Key('vehicle-marker-layer')),
    );
    expect(
      layer.markers.single.point.latitude,
      lessThan(positionBeforeNextUpdate),
    );
    expect(
      layer.markers.single.point.latitude,
      greaterThan(secondUpdate.latitude),
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('camera follows smoothly and rotates by the shortest arc', (
    tester,
  ) async {
    final controller = MapController();
    const start = LatLng(-5.5, -47.4);
    const destination = LatLng(-5.51, -47.41);

    Widget buildMap({LatLng? followPosition, double? followHeading}) =>
        MaterialApp(
          home: SizedBox(
            height: 360,
            child: OsmMap(
              controller: controller,
              initialCenter: start,
              initialZoom: 15,
              cameraFollowPosition: followPosition,
              cameraFollowHeading: followHeading,
              cameraFollowZoom: 15.5,
              vehicleMarkers: [
                MapboxVehicleMarker(
                  id: 'assigned-driver',
                  position: followPosition ?? start,
                  heading: followHeading,
                  keepUpright: true,
                  assetPath: 'assets/map_markers/car.png',
                ),
              ],
            ),
          ),
        );

    await tester.pumpWidget(buildMap());
    await tester.pumpWidget(
      buildMap(followPosition: destination, followHeading: 359),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));

    expect(controller.camera.center.latitude, closeTo(-5.505, 0.0003));
    expect(controller.camera.center.longitude, closeTo(-47.405, 0.0003));
    expect(controller.camera.rotation, closeTo(0.5, 0.1));
    final markerLayer = tester.widget<MarkerLayer>(
      find.byKey(const Key('vehicle-marker-layer')),
    );
    expect(markerLayer.markers.single.rotate, isTrue);
    final vehicleDirection = tester.widget<Transform>(
      find.byKey(const Key('vehicle-direction-assigned-driver')),
    );
    expect(vehicleDirection.transform.storage[0], closeTo(1, 0.01));
    expect(vehicleDirection.transform.storage[1], closeTo(0, 0.01));

    await tester.pump(const Duration(milliseconds: 550));
    expect(controller.camera.center, destination);
    expect(controller.camera.rotation, closeTo(1, 0.1));

    await tester.pumpWidget(
      buildMap(followPosition: destination, followHeading: 1),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    expect(controller.camera.rotation, closeTo(0, 0.1));
    await tester.pump(const Duration(milliseconds: 550));
    expect(controller.camera.rotation, closeTo(-1, 0.1));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('two-point route splits at its midpoint', (tester) async {
    final controller = MapController();
    const start = LatLng(-5.5, -47.4);
    const end = LatLng(-5.52, -47.42);
    const midpoint = LatLng(-5.51, -47.41);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          height: 360,
          child: OsmMap(
            controller: controller,
            initialCenter: start,
            routePoints: const [start, end],
            routeEndColor: AppAppearance.destino,
          ),
        ),
      ),
    );

    final route = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
    expect(route.polylines, hasLength(2));
    expect(route.polylines.first.points.last, midpoint);
    expect(route.polylines.last.points.first, midpoint);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('passenger heading rotates only the location direction marker', (
    tester,
  ) async {
    final controller = MapController();
    const location = LatLng(-5.5, -47.4);

    Widget buildMap(double heading) => MaterialApp(
      home: SizedBox(
        height: 360,
        child: OsmMap(
          controller: controller,
          initialCenter: location,
          myLocationEnabled: true,
          myLocation: location,
          myLocationHeading: heading,
        ),
      ),
    );

    await tester.pumpWidget(buildMap(90));

    final direction = tester.widget<Transform>(
      find.byKey(const Key('passenger-location-direction')),
    );
    expect(direction.transform.storage[0], closeTo(0, 0.001));
    expect(
      tester
          .widget<PassengerLocationMarker>(find.byType(PassengerLocationMarker))
          .headingDegrees,
      90,
    );
    expect(controller.camera.rotation, 0);

    await tester.pumpWidget(buildMap(180));

    final updatedDirection = tester.widget<Transform>(
      find.byKey(const Key('passenger-location-direction')),
    );
    expect(updatedDirection.transform.storage[0], closeTo(-1, 0.001));
    expect(controller.camera.rotation, 0);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('passenger location stays visible without a compass heading', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PassengerLocationMarker()));

    expect(find.byKey(const Key('passenger-location-dot')), findsOneWidget);
    expect(find.byKey(const Key('passenger-location-direction')), findsNothing);
  });

  testWidgets('map pitch control toggles between 3D and 2D', (tester) async {
    var is3D = true;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Center(
              child: MapPitchToggle(
                is3D: is3D,
                onToggle: () => setState(() => is3D = !is3D),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('3D'), findsOneWidget);
    expect(
      tester
          .widget<Semantics>(
            find.byKey(const Key('map-pitch-toggle-semantics')),
          )
          .properties
          .toggled,
      isTrue,
    );

    await tester.tap(find.byKey(const Key('map-pitch-toggle')));
    await tester.pump();

    expect(find.text('2D'), findsOneWidget);
    expect(
      tester
          .widget<Semantics>(
            find.byKey(const Key('map-pitch-toggle-semantics')),
          )
          .properties
          .toggled,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('route endpoint marker displays its label and map color', (
    tester,
  ) async {
    const markerColor = AppAppearance.destino;

    await tester.pumpWidget(
      const MaterialApp(
        home: MapRouteEndpointMarker(label: 'DESTINO', color: markerColor),
      ),
    );

    expect(find.text('DESTINO'), findsOneWidget);
    final marker = tester.widget<Container>(
      find.byKey(const Key('map-route-endpoint-dot')),
    );
    final decoration = marker.decoration! as BoxDecoration;
    expect(decoration.color, markerColor);
  });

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
