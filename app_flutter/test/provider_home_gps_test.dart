import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:flowai/screens/provider/provider_home.dart';

void main() {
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
    expect(shouldPauseProviderMapFollowOnGesture(hasActiveTrip: false), isTrue);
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
