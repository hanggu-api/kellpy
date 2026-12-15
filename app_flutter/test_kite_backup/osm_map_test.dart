import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart'
    show MarkerLayer, PolylineLayer, TileLayer;
import 'package:flutter_test/flutter_test.dart';

import 'package:flowai/constants/api_config.dart';
import 'package:flowai/screens/provider/provider_home.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/osm_map.dart';
import 'package:flowai/widgets/start_trip_pin_entry.dart';

void main() {
  test('ride endpoint pins use pickup and dropoff marker assets', () {
    const point = LatLng(-5.5, -47.4);

    final pickup = homeMapPickupPin(point: point, semanticLabel: 'Embarque');
    final dropoff = homeMapDropoffPin(
      point: point,
      semanticLabel: 'Desembarque',
    );

    final pickupImage = (pickup.child as Semantics).child as Image;
    final dropoffImage = (dropoff.child as Semantics).child as Image;

    expect((pickupImage.image as AssetImage).assetName, homeMapPickupPinAsset);
    expect(
      (dropoffImage.image as AssetImage).assetName,
      homeMapDropoffPinAsset,
    );
  });

  test('driver offer endpoints use green pickup and red dropoff dots', () {
    const point = LatLng(-5.5, -47.4);
    final pickup = homeMapPickupDot(
      point: point,
      semanticLabel: 'Embarque do passageiro',
    );
    final dropoff = homeMapDropoffDot(
      point: point,
      semanticLabel: 'Desembarque do passageiro',
    );

    expect(pickup.width, 20);
    expect(pickup.height, 20);
    expect(dropoff.width, 20);
    expect(dropoff.height, 20);

    final pickupSemantics = pickup.child as Semantics;
    final dropoffSemantics = dropoff.child as Semantics;
    expect(pickupSemantics.properties.label, 'Embarque do passageiro');
    expect(dropoffSemantics.properties.label, 'Desembarque do passageiro');

    final pickupDecoration =
        (pickupSemantics.child as Container).decoration! as BoxDecoration;
    final dropoffDecoration =
        (dropoffSemantics.child as Container).decoration! as BoxDecoration;
    expect(pickupDecoration.color, AppAppearance.paletteGreen);
    expect(pickupDecoration.shape, BoxShape.circle);
    expect(dropoffDecoration.color, AppAppearance.appRed);
    expect(dropoffDecoration.shape, BoxShape.circle);
  });

  test('arrival guidance is a dotted line that follows passenger GPS', () {
    const carStop = LatLng(-5.5, -47.4);
    const passengerPosition = LatLng(-5.51, -47.41);
    const movedPassengerPosition = LatLng(-5.511, -47.412);
    final arrivalGuidanceLine = rideArrivalGuidanceLine(
      status: 'ARRIVED',
      carStop: carStop,
      passengerPosition: passengerPosition,
    );
    final movedGuidanceLine = rideArrivalGuidanceLine(
      status: 'ARRIVED',
      carStop: carStop,
      passengerPosition: movedPassengerPosition,
    );
    final polylines = rideTrackingRoutePolylines(
      toPassenger: const [LatLng(-5.49, -47.39), carStop],
      passengerTrip: const [],
      arrivalGuidanceLine: arrivalGuidanceLine,
      showToPassenger: false,
    );

    expect(arrivalGuidanceLine, [carStop, passengerPosition]);
    expect(movedGuidanceLine.last, movedPassengerPosition);
    expect(
      rideArrivalGuidanceLine(
        status: 'ACCEPTED',
        carStop: carStop,
        passengerPosition: passengerPosition,
      ),
      isEmpty,
    );
    expect(
      rideArrivalGuidanceLine(
        status: 'ARRIVED',
        carStop: carStop,
        passengerPosition: null,
      ),
      isEmpty,
    );
    expect(polylines.single.points, [carStop, passengerPosition]);
    expect(polylines.single.color, AppAppearance.mapArrivalGuidanceColor);
    expect(polylines.single.pattern.spacingFactor, 2);
  });

  testWidgets('map uses the configured colored tile style and route', (
    tester,
  ) async {
    final controller = MapController();
    var interactions = 0;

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
            onUserInteraction: () => interactions++,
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
    final initialZoom = controller.camera.zoom;
    expect(find.byTooltip('Aumentar zoom'), findsOneWidget);
    expect(find.byTooltip('Diminuir zoom'), findsOneWidget);
    await tester.tap(find.byTooltip('Aumentar zoom'));
    await tester.pump();
    expect(controller.camera.zoom, closeTo(initialZoom + 1, 0.01));
    expect(interactions, 1);
    await tester.tap(find.byTooltip('Diminuir zoom'));
    await tester.pump();
    expect(controller.camera.zoom, closeTo(initialZoom, 0.01));
    expect(interactions, 2);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('compact maps keep both zoom controls within the map', (
    tester,
  ) async {
    final controller = MapController();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              height: 108,
              child: OsmMap(
                controller: controller,
                initialCenter: const LatLng(-5.5, -47.4),
                pitch: 0,
                showTiles: false,
              ),
            ),
          ),
        ),
      ),
    );

    final mapRect = tester.getRect(find.byType(OsmMap));
    expect(mapRect.height, 108);
    for (final key in const [
      ValueKey('osm-map-zoom-in'),
      ValueKey('osm-map-zoom-out'),
    ]) {
      final rect = tester.getRect(find.byKey(key));
      expect(rect.left, greaterThanOrEqualTo(mapRect.left));
      expect(rect.top, greaterThanOrEqualTo(mapRect.top));
      expect(rect.right, lessThanOrEqualTo(mapRect.right));
      expect(rect.bottom, lessThanOrEqualTo(mapRect.bottom));
      expect(rect.size, const Size(48, 48));
    }

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('fit points frames the entire static route', (tester) async {
    final controller = MapController();
    const origin = LatLng(-5.5, -47.4);
    const destination = LatLng(-5.6, -47.5);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 360,
          height: 360,
          child: OsmMap(
            controller: controller,
            initialCenter: origin,
            fitPoints: const [origin, destination],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(Duration.zero);

    await tester.pump(const Duration(milliseconds: 400));
    final intermediateCenter = controller.camera.center;
    expect(
      intermediateCenter.latitude,
      isNot(closeTo(origin.latitude, 0.0001)),
    );
    expect(intermediateCenter.latitude, isNot(closeTo(-5.55, 0.001)));

    await tester.pumpAndSettle();
    expect(controller.camera.center.latitude, closeTo(-5.55, 0.001));
    expect(controller.camera.center.longitude, closeTo(-47.45, 0.001));
    expect(controller.camera.zoom, lessThan(homeMapZoom));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('single fit point is centered in the padded map viewport', (
    tester,
  ) async {
    final controller = MapController();
    const point = LatLng(-5.5, -47.4);
    const padding = EdgeInsets.fromLTRB(48, 120, 48, 240);
    const mapHeight = 600.0;

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 360,
          height: mapHeight,
          child: OsmMap(
            controller: controller,
            initialCenter: point,
            fitPoints: const [point],
            fitPadding: padding,
            pitch: 0,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      controller.camera.latLngToScreenOffset(point).dy,
      closeTo((mapHeight + padding.top - padding.bottom) / 2, 1),
    );
    expect(controller.camera.zoom, closeTo(homeMapZoom, 0.01));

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

  test('ride routes share the same line shape and separate leg colors', () {
    const pickup = [LatLng(-5.5, -47.4), LatLng(-5.51, -47.41)];
    const passengerTrip = [LatLng(-5.51, -47.41), LatLng(-5.52, -47.42)];

    final routes = rideTrackingRoutePolylines(
      toPassenger: pickup,
      passengerTrip: passengerTrip,
    );

    expect(routes, hasLength(2));
    expect(routes[0].points, pickup);
    expect(routes[0].color, AppAppearance.mapToPassengerRouteColor);
    expect(routes[1].points, passengerTrip);
    expect(routes[1].color, AppAppearance.mapPassengerTripRouteColor);
    for (final route in routes) {
      expect(route.strokeWidth, AppAppearance.mapTrackingRouteWidth);
      expect(route.borderColor, AppAppearance.mapRouteBorderColor);
      expect(route.borderStrokeWidth, AppAppearance.mapRouteBorderWidth);
    }

    final tripOnly = rideTrackingRoutePolylines(
      toPassenger: pickup,
      passengerTrip: passengerTrip,
      showToPassenger: false,
    );
    expect(tripOnly, hasLength(1));
    expect(tripOnly.single.color, AppAppearance.mapPassengerTripRouteColor);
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

  testWidgets('pulsing vehicle uses a gray circle and soft black border', (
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
            vehicleMarkers: const [
              MapboxVehicleMarker(
                id: 'assigned-driver',
                position: LatLng(-5.5, -47.4),
                assetPath: 'assets/map_markers/car.png',
                pulsing: true,
              ),
            ],
          ),
        ),
      ),
    );

    final pulse = tester.widget<Container>(
      find.byKey(const Key('vehicle-pulse-circle')),
    );
    final decoration = pulse.decoration! as BoxDecoration;
    final fill = decoration.color!;
    final border = decoration.border! as Border;

    expect(decoration.shape, BoxShape.circle);
    expect(
      fill.toARGB32() & 0x00FFFFFF,
      AppAppearance.mapPulseColor.toARGB32() & 0x00FFFFFF,
    );
    expect(fill.a, AppAppearance.mapPulseFillOpacity);
    expect(
      border.top.color.toARGB32() & 0x00FFFFFF,
      AppAppearance.mapPulseBorderColor.toARGB32() & 0x00FFFFFF,
    );
    expect(border.top.color.a, AppAppearance.mapPulseBorderOpacity);
    expect(border.top.width, AppAppearance.mapPulseBorderWidth);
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

  testWidgets('camera follow keeps its marker centered above the overlay', (
    tester,
  ) async {
    final controller = MapController();
    const point = LatLng(-5.5, -47.4);
    const padding = EdgeInsets.fromLTRB(48, 120, 48, 240);
    const mapHeight = 600.0;

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 360,
          height: mapHeight,
          child: OsmMap(
            controller: controller,
            initialCenter: point,
            cameraFollowPosition: point,
            cameraFollowPadding: padding,
            cameraFollowZoom: homeMapFollowZoom,
            pitch: 0,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      controller.camera.latLngToScreenOffset(point).dy,
      closeTo((mapHeight + padding.top - padding.bottom) / 2, 1),
    );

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
