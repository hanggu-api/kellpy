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

  test('parses D1 menu image variants and keeps the medium fallback', () {
    const variants = {
      'thumb': 'https://images.example/item_thumb.webp',
      'small': 'https://images.example/item_small.webp',
      'medium': 'https://images.example/item_medium.webp',
      'large': 'https://images.example/item_large.webp',
      'thumb_2x': 'https://images.example/item_thumb_2x.webp',
      'small_2x': 'https://images.example/item_small_2x.webp',
      'medium_2x': 'https://images.example/item_medium_2x.webp',
      'large_2x': 'https://images.example/item_large_2x.webp',
    };
    final item = PlaceMenuItemData.fromJson({
      'name': 'Creme',
      'price': r'R$ 15,00',
      'imageUrl': variants['medium'],
      'imageVariants': variants,
    });

    expect(item.imageUrl, variants['medium']);
    expect(item.imageUrlForVariant('thumb'), variants['thumb']);
    expect(item.imageUrlForVariant('large_2x'), variants['large_2x']);
    expect(item.imageUrlForVariant('missing'), variants['medium']);

    final legacyItem = PlaceMenuItemData.fromJson({
      'name': 'Creme antigo',
      'price': r'R$ 15,00',
      'imageUrl': '/legacy-image.jpg',
    });
    expect(legacyItem.imageUrlForVariant('thumb'), '/legacy-image.jpg');
  });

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

  test('requests a pedestrian route for pickup guidance', () async {
    final service = MapsService(
      tokenProvider: () => 'test-token',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/geo/directions');
        expect(request.url.queryParameters, {
          'originLat': '$originLat',
          'originLng': '$originLng',
          'destLat': '$destinationLat',
          'destLng': '$destinationLng',
          'profile': 'walking',
        });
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
      profile: MapRouteProfile.walking,
    );

    expect(points, hasLength(3));
    expect(points.first.lat, originLat);
    expect(points.last.lng, destinationLng);
  });

  test('returns route geometry and metrics for pedestrian guidance', () async {
    final service = MapsService(
      tokenProvider: () => 'test-token',
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'distanceM': 2400,
            'durationS': 1300,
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

    final route = await service.getRouteDetails(
      originLat: originLat,
      originLng: originLng,
      destLat: destinationLat,
      destLng: destinationLng,
      profile: MapRouteProfile.walking,
    );

    expect(route?.points, hasLength(3));
    expect(route?.distanceMeters, 2400);
    expect(route?.durationSeconds, 1300);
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

  test(
    'sends the requested establishment offset and parses pagination',
    () async {
      final service = MapsService(
        tokenProvider: () => 'test-token',
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/geo/places/autocomplete');
          expect(
            request.url.origin,
            Uri.parse(ApiConfig.autocompleteBaseUrl).origin,
          );
          expect(request.url.queryParameters['placeOffset'], '10');
          return http.Response(
            jsonEncode({
              'predictions': [
                {
                  'place_id': 'catalog:place:11',
                  'description': 'Estabelecimento 11',
                  'meta': {'kind': 'place'},
                },
              ],
              'pagination': {'placeOffset': 10, 'hasMorePlaces': true},
            }),
            200,
          );
        }),
      );
      addTearDown(service.dispose);

      final results = await service.searchPlaces(
        'restaurante',
        placeOffset: 10,
      );

      expect(results, hasLength(1));
      expect(service.lastPlaceOffset, 10);
      expect(service.lastPlaceCount, 1);
      expect(service.lastHasMorePlaces, isTrue);
    },
  );

  test('failed autocomplete page clears stale pagination metadata', () async {
    var statusCode = 200;
    final service = MapsService(
      tokenProvider: () => 'test-token',
      client: MockClient((_) async {
        if (statusCode != 200) return http.Response('{}', statusCode);
        return http.Response(
          jsonEncode({
            'predictions': [
              {
                'place_id': 'catalog:place:1',
                'description': 'Estabelecimento 1',
                'meta': {'kind': 'place'},
              },
            ],
            'pagination': {'placeOffset': 0, 'hasMorePlaces': true},
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    await service.searchPlaces('restaurante');
    expect(service.lastHasMorePlaces, isTrue);
    statusCode = 503;
    await service.searchPlaces('restaurante', placeOffset: 1);

    expect(service.lastHasMorePlaces, isFalse);
    expect(service.lastPlaceOffset, 1);
    expect(service.lastPlaceCount, 0);
  });

  test('exposes an expired-session error for failed autocomplete', () async {
    final service = MapsService(
      tokenProvider: () => 'test-token',
      client: MockClient((_) async => http.Response('{}', 401)),
    );
    addTearDown(service.dispose);

    final results = await service.searchPlaces('restaurante');

    expect(results, isEmpty);
    expect(
      service.lastSearchError,
      'Sua sessão expirou. Entre novamente para buscar endereços.',
    );
  });

  test(
    'exposes a temporary service error for unavailable autocomplete',
    () async {
      final service = MapsService(
        tokenProvider: () => 'test-token',
        client: MockClient((_) async => http.Response('{}', 503)),
      );
      addTearDown(service.dispose);

      final results = await service.searchPlaces('restaurante');

      expect(results, isEmpty);
      expect(
        service.lastSearchError,
        'A busca de endereços está temporariamente indisponível. Tente novamente.',
      );
    },
  );

  test('loads a place menu and parses its items and image paths', () async {
    final service = MapsService(
      tokenProvider: () => 'test-token',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/geo/places/menu');
        expect(request.url.origin, Uri.parse(ApiConfig.edgeApiBaseUrl).origin);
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
                    'productKey': '0:0',
                    'name': 'X-tudo',
                    'description': 'Pão, carne e queijo',
                    'price': 'R\$ 25,00',
                    'priceCents': 2500,
                    'priceOriginal': 'R\$ 30,00',
                    'imageUrl':
                        'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/x-tudo_medium.webp',
                    'optionGroups': [
                      {
                        'id': '0:0:0',
                        'name': 'Adicionais',
                        'required': false,
                        'maxSelections': 1,
                        'options': [
                          {'id': '0:0:0:0', 'name': 'Bacon', 'priceCents': 300},
                        ],
                      },
                    ],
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
    expect(menu.categories.single.items.single.productKey, '0:0');
    expect(menu.categories.single.items.single.priceCents, 2500);
    expect(
      menu.categories.single.items.single.description,
      'Pão, carne e queijo',
    );
    expect(
      menu
          .categories
          .single
          .items
          .single
          .optionGroups
          .single
          .options
          .single
          .priceCents,
      300,
    );
    expect(
      menu.categories.single.items.single.imageUrl,
      'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/x-tudo_medium.webp',
    );
  });

  test('uses the saved establishment photo as the profile cover', () async {
    final service = MapsService(
      tokenProvider: () => 'test-token',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/geo/places/profile');
        expect(request.url.origin, Uri.parse(ApiConfig.edgeApiBaseUrl).origin);
        return http.Response(
          jsonEncode({
            'placeId': 'osm:restaurant-1',
            'name': 'Restaurante Smille Foods',
            'address': '',
            'social': {},
            'source': 'local',
            'profileImageUrl':
                'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/smille_foods_profile_medium.webp',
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
      'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/smille_foods_profile_medium.webp',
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

  test(
    'loads an establishment page by its public slug without a session',
    () async {
      final service = MapsService(
        client: MockClient((request) async {
          expect(
            request.url.path,
            '/api/v1/geo/places/public-links/smille-foods',
          );
          expect(request.url.origin, Uri.parse(ApiConfig.baseUrl).origin);
          return http.Response(
            jsonEncode({
              'slug': 'smille-foods',
              'placeId': 'place-123',
              'name': 'Smille Foods',
              'address': 'Imperatriz, MA',
              'group': 'food',
              'category': 'Restaurante',
              'types': ['restaurant'],
              'lat': originLat,
              'lng': originLng,
            }),
            200,
          );
        }),
      );
      addTearDown(service.dispose);

      final link = await service.getPublicPlaceLink('smille-foods');

      expect(link, isNotNull);
      expect(link!.toPrediction().group, PlaceGroup.food);
      expect(link.toPrediction().location?.lat, originLat);
    },
  );

  test('loads the public menu through the registered slug', () async {
    final service = MapsService(
      client: MockClient((request) async {
        expect(
          request.url.path,
          '/api/v1/geo/places/public-links/smille-foods/menu',
        );
        expect(request.url.origin, Uri.parse(ApiConfig.baseUrl).origin);
        return http.Response(
          jsonEncode({
            'placeKey': 'place-123',
            'source': 'catalog',
            'sourceLabel': 'Cardápio',
            'categories': [],
            'itemCount': 0,
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    final menu = await service.getPlaceMenu(
      placeId: 'place-123',
      publicSlug: 'smille-foods',
    );

    expect(menu?.placeKey, 'place-123');
    expect(menu?.categories, isEmpty);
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
