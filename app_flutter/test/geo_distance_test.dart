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

  test('holds the previous heading when GPS accuracy is too poor', () {
    expect(
      smoothReliableHeading(
        currentHeading: 90,
        reportedHeading: 240,
        accuracyMeters: 100,
        speedMetersPerSecond: 66,
      ),
      90,
    );
    expect(
      smoothReliableHeading(
        currentHeading: null,
        reportedHeading: 240,
        accuracyMeters: 100,
        speedMetersPerSecond: 66,
      ),
      isNull,
    );
  });

  test('smooths reliable headings over the shortest arc across north', () {
    expect(
      smoothReliableHeading(
        currentHeading: 350,
        reportedHeading: 10,
        accuracyMeters: 5,
        speedMetersPerSecond: 5,
      ),
      closeTo(355, 0.001),
    );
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

  test(
    'matches a nearby GPS fix to the route and returns its travel heading',
    () {
      const route = [LatLng(0, 0), LatLng(0, 0.01)];
      const position = LatLng(0.0001, 0.005);

      final match = matchLocationToRoute(position, route);

      expect(match, isNotNull);
      expect(match!.point.latitude, closeTo(0, 0.000001));
      expect(match.point.longitude, closeTo(0.005, 0.000001));
      expect(match.heading, closeTo(90, 0.01));
    },
  );

  test('does not snap GPS fixes that are too far from the route', () {
    const route = [LatLng(0, 0), LatLng(0, 0.01)];

    expect(matchLocationToRoute(const LatLng(0.001, 0.005), route), isNull);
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
