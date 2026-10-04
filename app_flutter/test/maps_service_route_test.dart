import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/maps_service.dart';

void main() {
  const originLat = -5.5266;
  const originLng = -47.4777;
  const destinationLat = -5.5296;
  const destinationLng = -47.4757;

  test('drops route geometry that wanders thousands of kilometers', () async {
    final service = MapsService(
      tokenProvider: () => 'test-token',
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'points': [
              {'lat': originLat, 'lng': originLng},
              {'lat': 35.0, 'lng': 45.0},
              {'lat': destinationLat, 'lng': destinationLng},
            ],
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    final points = await service.getRoute(
      originLat: originLat,
      originLng: originLng,
      destLat: destinationLat,
      destLng: destinationLng,
    );

    expect(points, isEmpty);
  });

  test(
    'keeps a short route whose endpoints match the selected addresses',
    () async {
      final service = MapsService(
        tokenProvider: () => 'test-token',
        client: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'points': [
                {'lat': originLat, 'lng': originLng},
                {'lat': -5.5281, 'lng': -47.4767},
                {'lat': destinationLat, 'lng': destinationLng},
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(service.dispose);

      final points = await service.getRoute(
        originLat: originLat,
        originLng: originLng,
        destLat: destinationLat,
        destLng: destinationLng,
      );

      expect(points, hasLength(3));
      expect(points.first.lat, originLat);
      expect(points.last.lng, destinationLng);
    },
  );

  test('drops encoded route geometry with a mismatched precision', () async {
    final encoded = _encodePolyline([
      const MapPoint(originLat, originLng),
      const MapPoint(-5.5281, -47.4767),
      const MapPoint(destinationLat, destinationLng),
    ], precision: 1e6);
    final service = MapsService(
      tokenProvider: () => 'test-token',
      client: MockClient((_) async {
        return http.Response(jsonEncode({'encoded': encoded}), 200);
      }),
    );
    addTearDown(service.dispose);

    final points = await service.getRoute(
      originLat: originLat,
      originLng: originLng,
      destLat: destinationLat,
      destLng: destinationLng,
    );

    expect(points, isEmpty);
  });
}

String _encodePolyline(List<MapPoint> points, {required double precision}) {
  final encoded = StringBuffer();
  var previousLatitude = 0;
  var previousLongitude = 0;

  void encodeDelta(int delta) {
    var value = delta < 0 ? ~(delta << 1) : delta << 1;
    while (value >= 0x20) {
      encoded.writeCharCode(((value & 0x1f) | 0x20) + 63);
      value >>= 5;
    }
    encoded.writeCharCode(value + 63);
  }

  for (final point in points) {
    final latitude = (point.lat * precision).round();
    final longitude = (point.lng * precision).round();
    encodeDelta(latitude - previousLatitude);
    encodeDelta(longitude - previousLongitude);
    previousLatitude = latitude;
    previousLongitude = longitude;
  }

  return encoded.toString();
}
