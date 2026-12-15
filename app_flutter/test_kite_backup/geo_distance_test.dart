import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:flowai/utils/geo_distance.dart';

void main() {
  test('calculates short distances between GPS coordinates in meters', () {
    final distance = distanceBetweenMeters(
      const LatLng(0, 0),
      const LatLng(0, 0.001),
    );

    expect(distance, closeTo(111.2, 0.2));
  });

  test('sums route segments to calculate remaining route distance', () {
    final distance = distanceAlongRouteMeters(const [
      LatLng(0, 0),
      LatLng(0, 0.01),
      LatLng(0, 0.02),
    ]);

    expect(distance, closeTo(2223.9, 1));
  });

  test('returns no route distance when there is no usable segment', () {
    expect(distanceAlongRouteMeters(const [LatLng(0, 0)]), isNull);
    expect(
      distanceAlongRouteMeters(const [LatLng(0, 0), LatLng(0, 0)]),
      isNull,
    );
  });

  test('trims completed route segments from the nearest current position', () {
    const route = [LatLng(0, 0), LatLng(0, 0.01), LatLng(0, 0.02)];
    const position = LatLng(0, 0.011);

    expect(trimRouteFromPosition(route, position), [
      position,
      route[1],
      route[2],
    ]);
  });

  test(
    'does not duplicate a route point when the vehicle is already on it',
    () {
      const route = [LatLng(0, 0), LatLng(0, 0.01), LatLng(0, 0.02)];

      expect(trimRouteFromPosition(route, const LatLng(0, 0.01005)), [
        route[1],
        route[2],
      ]);
    },
  );

  test('checks whether a coordinate is inside a distance radius', () {
    expect(
      isWithinDistanceMeters(const LatLng(0, 0), const LatLng(0, 0.0025), 300),
      isTrue,
    );
    expect(
      isWithinDistanceMeters(const LatLng(0, 0), const LatLng(0, 0.003), 300),
      isFalse,
    );
  });

  test('formats distances in meters and kilometers', () {
    expect(formatDistanceMeters(185), '185 m · 0,185 km');
    expect(formatDistanceMeters(999), '999 m · 0,999 km');
    expect(formatDistanceMeters(1250), '1,3 km');
    expect(formatDistanceMeters(1000), '1,0 km');
  });
}
