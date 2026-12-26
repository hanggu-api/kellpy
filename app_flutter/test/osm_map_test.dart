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
  test('camera rotation is the inverse of travel bearing', () {
    expect(mapRotationForHeading(234), closeTo(126, 0.001));
    expect(mapRotationForHeading(90), closeTo(-90, 0.001));
    expect(shortestAngleDeltaDegrees(179, -179), closeTo(2, 0.001));
  });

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

  test('driver vehicle pin stays upright during heading-up follow', () {
    final marker = homeMapVehiclePin(
      point: const LatLng(-5.5, -47.4),
      headingDegrees: 90,
      keepUpright: true,
    );

    expect(marker.rotate, isTrue);
    final transform = marker.child as Transform;
    expect(transform.transform.storage[0], closeTo(1, 0.01));
    expect(transform.transform.storage[1], closeTo(0, 0.01));
  });

  test('car vehicle markers use the isolated car icon', () {
    expect(homeMapVehicleAssetPath('car'), 'assets/icon/ride_radar_car.png');
    expect(
      homeMapVehicleAssetPath('moto'),
      'assets/icon/icone2/motorcycle.webp',
    );
  });

  test(
    'arrival guidance draws the pedestrian route without a straight-line fallback',
    () {
      const carStop = LatLng(-5.5, -47.4);
      const passengerPosition = LatLng(-5.51, -47.41);
      const walkingRoute = [
        passengerPosition,
        LatLng(-5.505, -47.406),
        carStop,
      ];
      final arrivalGuidanceRoute = rideArrivalGuidanceRoute(
        status: 'ARRIVED',
        walkingRoute: walkingRoute,
      );
      final polylines = rideTrackingRoutePolylines(
        toPassenger: const [LatLng(-5.49, -47.39), carStop],
        passengerTrip: const [],
        arrivalGuidanceLine: arrivalGuidanceRoute,
        showToPassenger: false,
      );

      expect(arrivalGuidanceRoute, walkingRoute);
      expect(
        rideArrivalGuidanceRoute(
          status: 'ACCEPTED',
          walkingRoute: walkingRoute,
        ),
        isEmpty,
      );
      expect(
        rideArrivalGuidanceRoute(status: 'ARRIVED', walkingRoute: const []),
        isEmpty,
      );
      expect(polylines.single.points, walkingRoute);
      expect(polylines.single.color, AppAppearance.mapArrivalGuidanceColor);
      expect(polylines.single.pattern.spacingFactor, 2);
    },
  );

  test(
    'arrival camera centers pickup at max zoom and respects manual move',
    () {
      const driverPosition = LatLng(-5.49, -47.39);
      const pickupPosition = LatLng(-5.5, -47.4);

      expect(
        rideTrackingCameraFollowPosition(
          status: 'ARRIVED',
          driverPosition: driverPosition,
          pickupPosition: pickupPosition,
          manuallyMoved: false,
        ),
        pickupPosition,
      );
      expect(rideTrackingCameraFollowZoom(status: 'ARRIVED'), homeMapMaxZoom);
      expect(
        rideTrackingCameraFollowPosition(
          status: 'ACCEPTED',
          driverPosition: driverPosition,
          pickupPosition: pickupPosition,
          manuallyMoved: false,
        ),
        driverPosition,
      );
      expect(
        rideTrackingCameraFollowZoom(status: 'ACCEPTED'),
        rideMapFollowZoom,
      );
      expect(
        rideTrackingCameraFollowPosition(
          status: 'ARRIVED',
          driverPosition: driverPosition,
          pickupPosition: pickupPosition,
          manuallyMoved: true,
        ),
        isNull,
      );
    },
  );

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

  testWidgets('maps can hide manual zoom controls when framing is automatic', (
    tester,
  ) async {
    final controller = MapController();

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 360,
          height: 480,
          child: OsmMap(
            controller: controller,
            initialCenter: const LatLng(-27.5, -48.5),
            pitch: 0,
            showTiles: false,
            showZoomControls: false,
          ),
        ),
      ),
    );

    expect(find.byTooltip('Aumentar zoom'), findsNothing);
    expect(find.byTooltip('Diminuir zoom'), findsNothing);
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

  test('ride routes use blue to pickup and purple for the passenger trip', () {
    const pickup = [LatLng(-5.5, -47.4), LatLng(-5.51, -47.41)];
    const passengerTrip = [LatLng(-5.51, -47.41), LatLng(-5.52, -47.42)];

    final routes = rideTrackingRoutePolylines(
      toPassenger: pickup,
      passengerTrip: passengerTrip,
    );

    expect(routes, hasLength(2));
    expect(routes[0].points, pickup);
    expect(routes[0].color, AppAppearance.mapTrackingRouteColor);
    expect(routes[1].points, passengerTrip);
    expect(routes[1].color, AppAppearance.mapPassengerTripRouteColor);
    expect(routes[0].color, const Color(0xFF2F6FE4));
    expect(routes[1].color, const Color(0xFF5A0DB5));
    for (final route in routes) {
      expect(route.strokeWidth, 10);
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

  test('completed ride route is gray while the remaining route stays blue', () {
    const completed = [LatLng(-5.5, -47.4), LatLng(-5.51, -47.41)];
    const remaining = [LatLng(-5.51, -47.41), LatLng(-5.52, -47.42)];

    final routes = rideTrackingRoutePolylines(
      toPassenger: remaining,
      passengerTrip: const [],
      completedRouteSegments: [completed],
    );

    expect(routes, hasLength(2));
    expect(routes[0].points, completed);
    expect(routes[0].color, AppAppearance.mapCompletedRouteColor);
    expect(routes[1].points, remaining);
    expect(routes[1].color, AppAppearance.mapTrackingRouteColor);
    expect(routes[0].strokeWidth, 10);
    expect(routes[1].strokeWidth, 10);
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

  testWidgets('vehicle marker stays on the route while interpolating', (
    tester,
  ) async {
    final controller = MapController();
    const route = [LatLng(0, 0), LatLng(0, 0.01)];

    Widget buildMap(LatLng position) => MaterialApp(
      home: SizedBox(
        height: 360,
        child: OsmMap(
          controller: controller,
          initialCenter: const LatLng(0, 0.005),
          showTiles: false,
          vehicleMarkers: [
            MapboxVehicleMarker(
              id: 'assigned-driver',
              position: position,
              assetPath: 'assets/map_markers/car.png',
              routePointsForSnapping: route,
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(buildMap(const LatLng(0.0001, 0.002)));
    await tester.pumpWidget(buildMap(const LatLng(0.0001, 0.008)));
    await tester.pump(const Duration(milliseconds: 550));

    final layer = tester.widget<MarkerLayer>(
      find.byKey(const Key('vehicle-marker-layer')),
    );
    expect(layer.markers.single.point.latitude, closeTo(0, 0.000001));
    expect(layer.markers.single.point.longitude, closeTo(0.005, 0.0001));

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

  testWidgets(
    'vehicle and camera reach a 1 Hz GPS fix at its sample interval',
    (tester) async {
      final controller = MapController();
      const start = LatLng(-5.5, -47.4);
      const target = LatLng(-5.5001, -47.4001);
      final startAt = DateTime.utc(2026, 12, 13, 12);
      final targetAt = startAt.add(const Duration(milliseconds: 1025));

      Widget buildMap(LatLng position, DateTime updatedAt) => MaterialApp(
        home: SizedBox(
          height: 360,
          child: OsmMap(
            controller: controller,
            initialCenter: start,
            initialZoom: 15,
            cameraFollowPosition: position,
            cameraFollowUpdatedAt: updatedAt,
            cameraFollowZoom: 15,
            pitch: 0,
            showTiles: false,
            vehicleMarkers: [
              MapboxVehicleMarker(
                id: 'assigned-driver',
                position: position,
                positionUpdatedAt: updatedAt,
                assetPath: 'assets/map_markers/car.png',
              ),
            ],
          ),
        ),
      );

      await tester.pumpWidget(buildMap(start, startAt));
      await tester.pumpWidget(buildMap(target, targetAt));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1025));

      final layer = tester.widget<MarkerLayer>(
        find.byKey(const Key('vehicle-marker-layer')),
      );
      expect(layer.markers.single.point, target);
      expect(controller.camera.center, target);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );

  testWidgets('camera retargets from its current point without jumping', (
    tester,
  ) async {
    final controller = MapController();
    const start = LatLng(-5.5, -47.4);
    const firstTarget = LatLng(-5.501, -47.401);
    const nextTarget = LatLng(-5.502, -47.402);
    final startAt = DateTime.utc(2026, 12, 13, 12);

    Widget buildMap(LatLng position, DateTime updatedAt) => MaterialApp(
      home: SizedBox(
        height: 360,
        child: OsmMap(
          controller: controller,
          initialCenter: start,
          initialZoom: 15,
          cameraFollowPosition: position,
          cameraFollowUpdatedAt: updatedAt,
          cameraFollowZoom: 15,
          pitch: 0,
          showTiles: false,
        ),
      ),
    );

    await tester.pumpWidget(buildMap(start, startAt));
    await tester.pumpWidget(
      buildMap(firstTarget, startAt.add(const Duration(seconds: 2))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final beforeRetarget = controller.camera.center;

    await tester.pumpWidget(
      buildMap(nextTarget, startAt.add(const Duration(seconds: 4))),
    );
    await tester.pump(const Duration(milliseconds: 16));
    final afterRetarget = controller.camera.center;

    expect(
      (afterRetarget.latitude - beforeRetarget.latitude).abs(),
      lessThan(0.00015),
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('vehicle and camera animate across sparse GPS updates', (
    tester,
  ) async {
    final controller = MapController();
    const start = LatLng(-5.5, -47.4);
    const firstTarget = LatLng(-5.501, -47.401);
    const secondTarget = LatLng(-5.502, -47.402);
    final startTime = DateTime.utc(2026, 12, 8, 12);
    final firstUpdateAt = startTime.add(const Duration(seconds: 5));
    final secondUpdateAt = startTime.add(const Duration(seconds: 8));

    Widget buildMap(LatLng position, DateTime updatedAt) => MaterialApp(
      home: SizedBox(
        height: 360,
        child: OsmMap(
          controller: controller,
          initialCenter: start,
          initialZoom: 15,
          cameraFollowPosition: position,
          cameraFollowUpdatedAt: updatedAt,
          cameraFollowZoom: 15,
          pitch: 0,
          showTiles: false,
          vehicleMarkers: [
            MapboxVehicleMarker(
              id: 'assigned-driver',
              position: position,
              assetPath: 'assets/map_markers/car.png',
              positionUpdatedAt: updatedAt,
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(buildMap(start, startTime));
    await tester.pumpWidget(buildMap(firstTarget, firstUpdateAt));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2500));

    var layer = tester.widget<MarkerLayer>(
      find.byKey(const Key('vehicle-marker-layer')),
    );
    expect(layer.markers.single.point.latitude, lessThan(start.latitude));
    expect(
      layer.markers.single.point.latitude,
      greaterThan(firstTarget.latitude),
    );
    expect(controller.camera.center.latitude, lessThan(start.latitude));
    expect(
      controller.camera.center.latitude,
      greaterThan(firstTarget.latitude),
    );

    await tester.pumpWidget(buildMap(secondTarget, secondUpdateAt));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    layer = tester.widget<MarkerLayer>(
      find.byKey(const Key('vehicle-marker-layer')),
    );
    expect(layer.markers.single.point, secondTarget);
    expect(controller.camera.center, secondTarget);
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

  testWidgets('camera holds orientation when follow heading is unavailable', (
    tester,
  ) async {
    final controller = MapController();
    const start = LatLng(-5.5, -47.4);
    const destination = LatLng(-5.51, -47.41);

    Widget buildMap(LatLng? followPosition) => MaterialApp(
      home: SizedBox(
        height: 360,
        child: OsmMap(
          controller: controller,
          initialCenter: start,
          initialZoom: 15,
          cameraFollowPosition: followPosition,
          cameraFollowHeading: null,
          inferCameraFollowHeadingFromMovement: false,
          cameraFollowZoom: 15.5,
        ),
      ),
    );

    await tester.pumpWidget(buildMap(start));
    await tester.pump();
    await tester.pumpWidget(buildMap(destination));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    expect(controller.camera.rotation, closeTo(0, 0.001));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets(
    'camera follow retargets rapid GPS updates from its current point',
    (tester) async {
      final controller = MapController();
      const start = LatLng(-5.5, -47.4);
      const firstTarget = LatLng(-5.501, -47.401);
      const latestTarget = LatLng(-5.502, -47.402);
      const followDuration = Duration(milliseconds: 300);

      Widget buildMap({LatLng? followPosition}) => MaterialApp(
        home: SizedBox(
          height: 360,
          child: OsmMap(
            controller: controller,
            initialCenter: start,
            initialZoom: 15,
            cameraFollowPosition: followPosition,
            cameraFollowZoom: 15,
            cameraFollowDuration: followDuration,
            pitch: 0,
          ),
        ),
      );

      await tester.pumpWidget(buildMap());
      await tester.pumpAndSettle();
      await tester.pumpWidget(buildMap(followPosition: firstTarget));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(buildMap(followPosition: latestTarget));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        controller.camera.center.latitude,
        closeTo(latestTarget.latitude, 1e-5),
      );
      expect(
        controller.camera.center.longitude,
        closeTo(latestTarget.longitude, 1e-5),
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );

  testWidgets(
    'continuous GPS interpolation lets camera rotation reach its target',
    (tester) async {
      final controller = MapController();
      const start = LatLng(-5.5, -47.4);
      const firstFix = LatLng(-5.501, -47.401);
      LatLng? followPosition;
      double? followHeading;

      Widget buildMap() => MaterialApp(
        home: SizedBox(
          height: 360,
          child: OsmMap(
            controller: controller,
            initialCenter: start,
            initialZoom: 15,
            cameraFollowPosition: followPosition,
            cameraFollowHeading: followHeading,
            cameraFollowZoom: 15,
            cameraFollowDuration: const Duration(milliseconds: 250),
            showTiles: false,
            pitch: 0,
          ),
        ),
      );

      await tester.pumpWidget(buildMap());
      await tester.pumpAndSettle();
      followPosition = firstFix;
      followHeading = 211;
      await tester.pumpWidget(buildMap());
      await tester.pump();
      for (var index = 1; index <= 60; index++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (index == 1) {
          expect(controller.camera.rotation, isNot(closeTo(0, 0.1)));
        }
        followPosition = LatLng(
          firstFix.latitude + index * 0.000001,
          firstFix.longitude,
        );
        await tester.pumpWidget(buildMap());
      }

      expect(
        controller.camera.rotation,
        closeTo(mapRotationForHeading(211), 0.1),
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );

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

  testWidgets('map follow places the vehicle 20% above the ride panel', (
    tester,
  ) async {
    final controller = MapController();
    const point = LatLng(-5.5, -47.4);
    const mapSize = Size(360, 600);
    const panelHeight = 84.0;
    const panelBottom = 16.0;
    final panelTop = mapSize.height - panelHeight - panelBottom;
    final targetY = panelTop * 0.8;
    final padding = mapCameraFollowPaddingForPanel(
      mapSize: mapSize,
      panelHeight: panelHeight,
      panelBottom: panelBottom,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: mapSize.width,
          height: mapSize.height,
          child: OsmMap(
            controller: controller,
            initialCenter: point,
            cameraFollowPosition: point,
            cameraFollowHeading: 42,
            cameraFollowPadding: padding,
            cameraFollowZoom: rideMapFollowZoom,
            cameraFollowDuration: Duration.zero,
            pitch: rideMapFollowPitch,
            showTiles: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cameraSize = controller.camera.nonRotatedSize;
    final markerPosition = controller.camera.latLngToScreenOffset(point);
    final matrix = mapPitchMatrix(
      pitch: rideMapFollowPitch,
      height: cameraSize.height,
    );
    final centeredY = markerPosition.dy - cameraSize.height / 2;
    final perspectiveW = centeredY * matrix.entry(3, 1) + matrix.entry(3, 3);
    final displayedY =
        (centeredY * matrix.entry(1, 1) + matrix.entry(1, 3)) / perspectiveW +
        cameraSize.height / 2;

    expect(markerPosition.dx, closeTo(cameraSize.width / 2, 1));
    expect(displayedY, closeTo(targetY, 1));

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('passenger follow places the vehicle 20% above the map bottom', (
    tester,
  ) async {
    final controller = MapController();
    const point = LatLng(-5.5, -47.4);
    const mapSize = Size(360, 600);
    final padding = mapCameraFollowPaddingForPanel(
      mapSize: mapSize,
      panelHeight: 0,
      panelBottom: 0,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: mapSize.width,
          height: mapSize.height,
          child: OsmMap(
            controller: controller,
            initialCenter: point,
            cameraFollowPosition: point,
            cameraFollowHeading: 42,
            cameraFollowPadding: padding,
            cameraFollowZoom: rideMapFollowZoom,
            cameraFollowDuration: Duration.zero,
            pitch: rideMapFollowPitch,
            showTiles: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cameraSize = controller.camera.nonRotatedSize;
    final markerPosition = controller.camera.latLngToScreenOffset(point);
    final matrix = mapPitchMatrix(
      pitch: rideMapFollowPitch,
      height: cameraSize.height,
    );
    final centeredY = markerPosition.dy - cameraSize.height / 2;
    final perspectiveW = centeredY * matrix.entry(3, 1) + matrix.entry(3, 3);
    final displayedY =
        (centeredY * matrix.entry(1, 1) + matrix.entry(1, 3)) / perspectiveW +
        cameraSize.height / 2;

    expect(displayedY, closeTo(mapSize.height * 0.8, 1));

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
