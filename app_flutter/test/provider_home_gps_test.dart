import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:flowai/screens/provider/provider_home.dart';
import 'package:flowai/widgets/osm_map.dart' show mapRotationForHeading;

void main() {
  test('driver GPS metrics panel is only shown on web in debug mode', () {
    expect(
      shouldShowDriverGpsMetricsPanel(
        isWeb: false,
        isDebugMode: true,
        hasActiveTrip: true,
        isGuidedNavigationVisible: false,
      ),
      isFalse,
    );
    expect(
      shouldShowDriverGpsMetricsPanel(
        isWeb: true,
        isDebugMode: true,
        hasActiveTrip: true,
        isGuidedNavigationVisible: false,
      ),
      isTrue,
    );
    expect(
      shouldShowDriverGpsMetricsPanel(
        isWeb: true,
        isDebugMode: false,
        hasActiveTrip: true,
        isGuidedNavigationVisible: false,
      ),
      isFalse,
    );
    expect(
      shouldShowDriverGpsMetricsPanel(
        isWeb: true,
        isDebugMode: true,
        hasActiveTrip: false,
        isGuidedNavigationVisible: false,
      ),
      isFalse,
    );
  });

  test('Android provider location sync is independent of availability', () {
    expect(
      shouldTrackProviderLocation(
        isAndroid: true,
        isAvailable: false,
        hasActiveTrip: false,
      ),
      isTrue,
    );
    expect(
      shouldTrackProviderLocation(
        isAndroid: false,
        isAvailable: false,
        hasActiveTrip: false,
      ),
      isFalse,
    );
    expect(
      shouldTrackProviderLocation(
        isAndroid: false,
        isAvailable: true,
        hasActiveTrip: false,
      ),
      isTrue,
    );
    expect(
      shouldTrackProviderLocation(
        isAndroid: false,
        isAvailable: false,
        hasActiveTrip: true,
      ),
      isTrue,
    );
  });

  test(
    'provider map follows online or active drivers until manually moved',
    () {
      expect(
        shouldFollowProviderMap(
          isAvailable: true,
          hasActiveTrip: false,
          manuallyMoved: false,
        ),
        isTrue,
      );
      expect(
        shouldFollowProviderMap(
          isAvailable: false,
          hasActiveTrip: true,
          manuallyMoved: false,
        ),
        isTrue,
      );
      expect(
        shouldFollowProviderMap(
          isAvailable: false,
          hasActiveTrip: false,
          manuallyMoved: false,
        ),
        isFalse,
      );
      expect(
        shouldFollowProviderMap(
          isAvailable: true,
          hasActiveTrip: false,
          manuallyMoved: true,
        ),
        isFalse,
      );
    },
  );

  test('driver camera aligns to route and preserves follow during a trip', () {
    const route = [LatLng(0, 0), LatLng(0, 0.01)];

    expect(
      driverCameraFollowHeading(
        position: const LatLng(0.0001, 0.005),
        route: route,
        gpsHeading: 0,
      ),
      closeTo(90, 0.01),
    );
    expect(
      driverCameraFollowHeading(
        position: null,
        route: const [],
        gpsHeading: 0,
        movementHeading: 270,
      ),
      270,
    );
    expect(
      driverCameraFollowHeading(
        position: const LatLng(0.0001, 0.005),
        route: route,
        gpsHeading: 90,
        simulatedHeading: 180,
      ),
      180,
    );
    expect(shouldPauseProviderMapFollowOnGesture(hasActiveTrip: true), isFalse);
  });

  test('provider radar follows phone compass only outside an active trip', () {
    const route = [LatLng(0, 0), LatLng(0, 0.01)];

    final radarHeading = providerRadarCameraHeading(
      hasActiveTrip: false,
      compassHeading: 90,
      position: const LatLng(0, 0),
      route: const [],
      gpsHeading: 180,
    );
    expect(radarHeading, 90);
    expect(mapRotationForHeading(radarHeading!), -90);

    expect(
      providerRadarCameraHeading(
        hasActiveTrip: true,
        compassHeading: 270,
        position: const LatLng(0.0001, 0.005),
        route: route,
        gpsHeading: 0,
      ),
      closeTo(90, 0.01),
    );
    expect(shouldPauseProviderMapFollowOnGesture(hasActiveTrip: false), isTrue);
  });

  test('simulated arrival reuses the held position only in debug', () {
    expect(
      shouldUseSimulatedGpsForArrival(
        isDebugMode: true,
        serviceId: 'ride-1',
        heldServiceId: 'ride-1',
      ),
      isTrue,
    );
    expect(
      shouldUseSimulatedGpsForArrival(
        isDebugMode: false,
        serviceId: 'ride-1',
        heldServiceId: 'ride-1',
      ),
      isFalse,
    );
    expect(
      shouldUseSimulatedGpsForArrival(
        isDebugMode: true,
        serviceId: 'ride-2',
        heldServiceId: 'ride-1',
      ),
      isFalse,
    );
  });

  test('explicit GPS refresh bypasses a completed simulation hold', () {
    expect(
      shouldSkipSimulatedGpsHold(
        serviceId: 'ride-1',
        heldServiceId: 'ride-1',
        forceRefresh: false,
      ),
      isTrue,
    );
    expect(
      shouldSkipSimulatedGpsHold(
        serviceId: 'ride-1',
        heldServiceId: 'ride-1',
        forceRefresh: true,
      ),
      isFalse,
    );
    expect(
      shouldSkipSimulatedGpsHold(
        serviceId: 'ride-2',
        heldServiceId: 'ride-1',
        forceRefresh: false,
      ),
      isFalse,
    );
  });
}
