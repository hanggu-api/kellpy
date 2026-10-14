import 'dart:convert';

import 'package:flowai/constants/api_config.dart';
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
    'returns structured address components from reverse geocoding',
    () async {
      final service = MapsService(
        tokenProvider: () => 'test-token',
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/geo/reverse');
          expect(request.url.queryParameters, {
            'lat': '$originLat',
            'lng': '$originLng',
          });
          return http.Response(
            jsonEncode({
              'address': 'Avenida Bernardo Sayão, 245 - Centro, 65900-000',
              'provider': 'mapbox',
              'components': {
                'street': 'Avenida Bernardo Sayão',
                'number': '245',
                'city': 'Imperatriz',
                'state': 'MA',
                'postalCode': '65900000',
              },
            }),
            200,
          );
        }),
      );
      addTearDown(service.dispose);

      final address = await service.reverseGeocodeDetails(originLat, originLng);

      expect(address, isNotNull);
      expect(address!.street, 'Avenida Bernardo Sayão');
      expect(address.number, '245');
      expect(address.city, 'Imperatriz');
      expect(address.state, 'MA');
      expect(address.postalCode, '65900000');
    },
  );

  test('loads a place menu and parses its items and image paths', () async {
    final service = MapsService(
      tokenProvider: () => 'test-token',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/geo/places/menu');
        expect(request.url.queryParameters, {
          'placeId': 'catalog:place:place-1',
          'name': 'Restaurante de teste',
          'lat': '$originLat',
          'lng': '$originLng',
        });
        expect(request.headers['Authorization'], 'Bearer test-token');
        return http.Response(
          jsonEncode({
            'placeKey': 'catalog:place:place-1',
            'sourceLabel': 'Cardápio atualizado em 10/10/2026',
            'itemCount': 1,
            'categories': [
              {
                'name': 'Lanches',
                'items': [
                  {
                    'name': 'X-tudo',
                    'description': 'Pão, carne e queijo',
                    'price': 'R\$ 25,00',
                    'priceOriginal': 'R\$ 30,00',
                    'imageUrl': '/geo/places/menu/photo/x-tudo.jpg',
                  },
                ],
              },
            ],
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    final menu = await service.getPlaceMenu(
      placeId: 'catalog:place:place-1',
      name: 'Restaurante de teste',
      lat: originLat,
      lng: originLng,
    );

    expect(menu, isNotNull);
    expect(menu!.sourceLabel, 'Cardápio atualizado em 10/10/2026');
    expect(menu.itemCount, 1);
    expect(
      menu.categories.single.items.single.description,
      'Pão, carne e queijo',
    );
    expect(
      menu.categories.single.items.single.imageUrl,
      '/geo/places/menu/photo/x-tudo.jpg',
    );
  });

  test('uses the saved establishment photo as the profile cover', () async {
    final service = MapsService(
      tokenProvider: () => 'test-token',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/geo/places/profile');
        return http.Response(
          jsonEncode({
            'placeId': 'osm:restaurant-1',
            'name': 'Restaurante Smille Foods',
            'address': '',
            'social': {},
            'source': 'local',
            'profileImageUrl':
                '/geo/places/menu/photo/smille_foods_profile.png',
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    final profile = await service.getPlaceProfile(
      placeId: 'osm:restaurant-1',
      name: 'Restaurante Smille Foods',
    );

    expect(
      profile?.coverUrl,
      '${ApiConfig.baseUrl}/geo/places/menu/photo/smille_foods_profile.png',
    );
  });

  test(
    'surfaces place menu API failures for the screen to offer retry',
    () async {
      final service = MapsService(
        tokenProvider: () => 'test-token',
        client: MockClient((_) async => http.Response('{}', 503)),
      );
      addTearDown(service.dispose);

      await expectLater(
        service.getPlaceMenu(placeId: 'catalog:place:place-1'),
        throwsStateError,
      );
    },
  );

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
