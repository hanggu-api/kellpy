import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/constants/api_config.dart';
import 'package:flowai/models/promotion_artwork_design.dart';
import 'package:flowai/models/store.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/services/maps_service.dart';

class _InterceptingStoreClient extends http.BaseClient {
  _InterceptingStoreClient(this._handleRequest);

  final Future<http.StreamedResponse> Function(
    http.BaseRequest request,
    List<int> body,
  )
  _handleRequest;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().fold<List<int>>(
      [],
      (bytes, chunk) => bytes..addAll(chunk),
    );
    return _handleRequest(request, body);
  }
}

http.StreamedResponse _streamedResponse(int statusCode, [String body = '{}']) =>
    http.StreamedResponse(Stream.value(utf8.encode(body)), statusCode);

void main() {
  test(
    'searches nearby pharmacy products and parses prices and pagination',
    () async {
      http.Request? captured;
      final service = StoreService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'products': [
                {
                  'product': {
                    'id': 'medicine-1',
                    'name': 'Dipirona 500mg',
                    'description': 'Caixa com 10 comprimidos',
                    'priceCents': 1290,
                    'compareAtPriceCents': 1500,
                    'category': 'Medicamentos',
                  },
                  'store': {
                    'id': 'pharmacy-1',
                    'slug': 'farmacia-central',
                    'name': 'Farmácia Central',
                    'type': 'pharmacy',
                    'deliveryEnabled': true,
                    'location': {
                      'address': 'Rua das Flores, 10',
                      'city': 'Imperatriz',
                      'state': 'MA',
                      'phone': '9999999999',
                    },
                  },
                  'distanceKm': 1.2,
                },
              ],
              'hasMore': true,
              'nextOffset': 30,
            }),
            200,
          );
        }),
      );
      addTearDown(service.dispose);

      final page = await service.searchPharmacyProducts(
        query: 'Dipirona',
        lat: -5.52,
        lng: -47.48,
      );

      expect(captured?.method, 'GET');
      expect(captured?.url.path, '/api/v1/stores/pharmacy-products/search');
      expect(captured?.url.queryParameters['q'], 'Dipirona');
      expect(captured?.url.queryParameters['lat'], '-5.52');
      expect(page.products.single.product.priceCents, 1290);
      expect(page.products.single.product.compareAtPriceCents, 1500);
      expect(page.products.single.store.name, 'Farmácia Central');
      expect(page.products.single.store.deliveryEnabled, isTrue);
      expect(page.products.single.distanceKm, 1.2);
      expect(page.hasMore, isTrue);
      expect(page.nextOffset, 30);
    },
  );

  test('does not request pharmacy products for a short query', () async {
    var requested = false;
    final service = StoreService(
      client: MockClient((_) async {
        requested = true;
        return http.Response('{}', 200);
      }),
    );
    addTearDown(service.dispose);

    final page = await service.searchPharmacyProducts(
      query: 'a',
      lat: -5.52,
      lng: -47.48,
    );

    expect(requested, isFalse);
    expect(page.products, isEmpty);
    expect(page.hasMore, isFalse);
  });

  test('loads the signed-in customer delivery address preference', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'address': 'Rua das Flores, 10',
            'residenceType': 'APARTMENT',
            'complement': 'Bloco B, apartamento 12',
            'latitude': -5.52,
            'longitude': -47.48,
          }),
          200,
        );
      }),
      tokenProvider: () => 'client-token',
    );

    final savedAddress = await service.getClientStoreDeliveryAddress();

    expect(captured?.method, 'GET');
    expect(captured?.url.path, '/api/v1/client/store-delivery-address');
    expect(savedAddress?.address, 'Rua das Flores, 10');
    expect(savedAddress?.residenceType, 'APARTMENT');
    expect(savedAddress?.complement, 'Bloco B, apartamento 12');
    expect(savedAddress?.latitude, -5.52);
    service.dispose();
  });

  test('saves the signed-in customer delivery address preference', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'address': 'Rua das Flores, 10',
            'residenceType': 'HOUSE',
            'complement': null,
            'latitude': null,
            'longitude': null,
          }),
          200,
        );
      }),
    );

    final savedAddress = await service.saveClientStoreDeliveryAddress(
      address: ' Rua das Flores, 10 ',
      residenceType: 'HOUSE',
    );

    expect(captured?.method, 'PUT');
    expect(captured?.url.path, '/api/v1/client/store-delivery-address');
    expect(jsonDecode(captured!.body), {
      'address': 'Rua das Flores, 10',
      'residenceType': 'HOUSE',
      'complement': null,
      'latitude': null,
      'longitude': null,
    });
    expect(savedAddress.residenceType, 'HOUSE');
    service.dispose();
  });

  test(
    'uploads product media in sequential chunks and completes the session',
    () async {
      final requests = <http.BaseRequest>[];
      final ranges = <(int, int)>[];
      final chunks = <List<int>>[];
      final service = StoreService(
        client: _InterceptingStoreClient((request, body) async {
          requests.add(request);
          if (request.url.path.endsWith('/media/uploads')) {
            return _streamedResponse(
              201,
              jsonEncode({'sessionId': 'upload-1', 'partSizeBytes': 3}),
            );
          }
          if (request.url.path.contains('/parts/')) {
            chunks.add(body);
            return _streamedResponse(200);
          }
          if (request.url.path.endsWith('/complete')) {
            return _streamedResponse(
              201,
              jsonEncode({
                'id': 'media-1',
                'mediaType': 'VIDEO',
                'url': 'https://store.example.test/media-1',
                'contentType': 'video/mp4',
                'sizeBytes': 5,
                'durationMs': 12000,
                'position': 0,
              }),
            );
          }
          return _streamedResponse(200);
        }),
      );
      addTearDown(service.dispose);

      final media = await service.uploadManagedProductMedia(
        'store-1',
        'product-1',
        mediaType: 'VIDEO',
        contentType: 'video/mp4',
        sizeBytes: 5,
        openRead: (start, end) {
          ranges.add((start, end));
          return Stream.value(
            List.generate(end - start, (index) => start + index),
          );
        },
      );

      expect(ranges, [(0, 3), (3, 5)]);
      expect(chunks, [
        [0, 1, 2],
        [3, 4],
      ]);
      expect(requests.map((request) => request.method), [
        'POST',
        'PUT',
        'PUT',
        'POST',
      ]);
      expect(requests[1].url.path, endsWith('/parts/1'));
      expect(requests[2].url.path, endsWith('/parts/2'));
      expect(media.mediaType, 'VIDEO');
      expect(media.durationMs, 12000);
    },
  );

  test('cancels a product media upload when a chunk fails', () async {
    final requests = <http.BaseRequest>[];
    final service = StoreService(
      client: _InterceptingStoreClient((request, body) async {
        requests.add(request);
        if (request.url.path.endsWith('/media/uploads')) {
          return _streamedResponse(
            201,
            jsonEncode({'sessionId': 'upload-2', 'partSizeBytes': 3}),
          );
        }
        if (request.url.path.contains('/parts/')) {
          expect(body, [1, 1, 1]);
          return _streamedResponse(
            500,
            jsonEncode({'error': 'Falha ao receber trecho.'}),
          );
        }
        if (request.method == 'DELETE') {
          return _streamedResponse(200, jsonEncode({'cancelled': true}));
        }
        return _streamedResponse(200);
      }),
    );
    addTearDown(service.dispose);

    await expectLater(
      service.uploadManagedProductMedia(
        'store-1',
        'product-1',
        mediaType: 'IMAGE',
        contentType: 'image/jpeg',
        sizeBytes: 4,
        openRead: (start, end) => Stream.value(List.filled(end - start, 1)),
      ),
      throwsA(isA<http.ClientException>()),
    );

    expect(requests.last.method, 'DELETE');
    expect(requests.last.url.path, endsWith('/media/uploads/upload-2'));
  });

  test('parses a saved promotion artwork design', () {
    final promotion = StorePromotion.fromJson({
      'id': 'promotion-1',
      'productId': 'product-1',
      'productName': 'Hambúrguer',
      'name': 'Oferta da semana',
      'discountType': 'PERCENT',
      'discountValue': 19,
      'startsAt': '2026-11-12T00:00:00.000Z',
      'endsAt': '2026-11-19T00:00:00.000Z',
      'active': 1,
      'artworkTemplateId': 'product-first',
      'artworkBackgroundColor': '#EAF6EC',
      'artworkTextColor': '#164B35',
      'artworkAccentColor': '#00897B',
      'artworkDiscountColor': '#188038',
      'artworkButtonColor': '#ED2B5A',
      'artworkOfferColor': '#FFD54F',
    });

    expect(promotion.artworkTemplateId, 'product-first');
    expect(promotion.artworkBackgroundColor, '#EAF6EC');
    expect(promotion.artworkButtonColor, '#ED2B5A');
    expect(promotion.artworkOfferColor, '#FFD54F');
  });

  test('loads existing promotions with their saved artwork design', () async {
    final service = StoreService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode([
            {
              'id': 'promotion-1',
              'productId': 'product-1',
              'productName': 'Hambúrguer',
              'name': 'Oferta da semana',
              'discountType': 'PERCENT',
              'discountValue': 19,
              'startsAt': '2026-11-12T00:00:00.000Z',
              'endsAt': '2026-11-19T00:00:00.000Z',
              'active': true,
              'artworkTemplateId': 'product-first',
              'artworkBackgroundColor': '#EAF6EC',
              'artworkTextColor': '#164B35',
              'artworkAccentColor': '#00897B',
              'artworkDiscountColor': '#188038',
              'artworkButtonColor': '#ED2B5A',
              'artworkOfferColor': '#FFD54F',
            },
          ]),
          200,
        ),
      ),
    );

    final promotions = await service.getManagedPromotions('store-1');

    expect(promotions, hasLength(1));
    expect(promotions.single.name, 'Oferta da semana');
    expect(promotions.single.artworkTemplateId, 'product-first');
    expect(promotions.single.artworkBackgroundColor, '#EAF6EC');
    service.dispose();
  });

  test('loads promotion analytics for the selected period', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'period': '30d',
            'from': '2026-10-19',
            'to': '2026-11-17',
            'summary': {
              'views': 12,
              'clicks': 5,
              'orders': 2,
              'redemptions': 3,
              'revenueCents': 5100,
            },
            'promotions': [
              {
                'id': 'promotion-1',
                'name': 'Oferta da semana',
                'productId': 'product-1',
                'productName': 'Hambúrguer',
                'discountType': 'PERCENT',
                'discountValue': 15,
                'active': false,
                'archived': true,
                'views': 8,
                'clicks': 3,
                'orders': 1,
                'redemptions': 2,
                'revenueCents': 3400,
              },
            ],
          }),
          200,
        );
      }),
    );

    final analytics = await service.getStorePromotionAnalytics(
      'store-1',
      period: '30d',
    );

    expect(captured?.method, 'GET');
    expect(
      captured?.url.path,
      endsWith('/provider/stores/store-1/promotion-analytics'),
    );
    expect(captured?.url.queryParameters['period'], '30d');
    expect(analytics.period, '30d');
    expect(analytics.views, 12);
    expect(analytics.clicks, 5);
    expect(analytics.orders, 2);
    expect(analytics.redemptions, 3);
    expect(analytics.revenueCents, 5100);
    expect(analytics.promotions.single.archived, isTrue);
    expect(analytics.promotions.single.revenueCents, 3400);
    service.dispose();
  });

  test(
    'records a promotion interaction against the storefront endpoint',
    () async {
      http.Request? captured;
      final service = StoreService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({'recorded': true, 'deduplicated': false}),
            201,
          );
        }),
      );

      await service.recordPromotionEvent(
        slug: 'smille-foods',
        promotionId: 'promotion-1',
        eventType: 'VIEW',
      );

      expect(captured?.method, 'POST');
      expect(
        captured?.url.path,
        endsWith('/stores/smille-foods/promotions/promotion-1/events'),
      );
      expect(jsonDecode(captured!.body), {'eventType': 'VIEW'});
      service.dispose();
    },
  );

  test('saves a promotion artwork design to its promotion endpoint', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response('{}', 200);
      }),
    );

    await service.saveManagedPromotionArtworkDesign(
      'store-1',
      'promotion-1',
      const PromotionArtworkDesign(
        templateId: 'product-first',
        backgroundColor: '#EAF6EC',
      ),
    );

    expect(captured?.method, 'PATCH');
    expect(
      captured?.url.path,
      endsWith('/provider/stores/store-1/promotions/promotion-1/artwork'),
    );
    expect(jsonDecode(captured!.body), {
      'artworkTemplateId': 'product-first',
      'artworkBackgroundColor': '#EAF6EC',
      'artworkTextColor': '#111111',
      'artworkAccentColor': '#4B67CA',
      'artworkDiscountColor': '#188038',
      'artworkButtonColor': '#FF3D65',
      'artworkOfferColor': '#FFD54F',
    });
    service.dispose();
  });

  test(
    'parses real store rating summaries without inventing unrated scores',
    () {
      final rated = StoreData.fromJson({
        'id': 'store-rated',
        'ratingAvg': 4.7,
        'ratingCount': 3,
      });
      final unrated = StoreData.fromJson({
        'id': 'store-unrated',
        'ratingAvg': null,
        'ratingCount': 0,
      });

      expect(rated.ratingAvg, 4.7);
      expect(rated.ratingCount, 3);
      expect(unrated.ratingAvg, isNull);
      expect(unrated.ratingCount, 0);
    },
  );

  test('uses the brand default and parses managed professional summaries', () {
    final store = StoreData.fromJson({'id': 'store-1'});
    final service = StoreOffering.fromJson({
      'id': 'service-1',
      'name': 'Corte',
      'professionalId': 'professional-1',
      'professionalName': 'Ana',
      'professionalRole': 'Cabeleireira',
    });
    final slot = StoreAvailabilitySlot.fromJson({
      'id': 'slot-1',
      'date': '2026-11-12',
      'startTime': '09:00',
      'endTime': '09:30',
      'professionalId': 'professional-1',
      'professionalName': 'Ana',
      'professionalRole': 'Cabeleireira',
      'serviceId': 'service-1',
      'serviceName': 'Corte',
    });

    expect(store.brandColor, '#4B67CA');
    expect(service.professional?.name, 'Ana');
    expect(service.professional?.role, 'Cabeleireira');
    expect(slot.professional?.name, 'Ana');
    expect(slot.serviceName, 'Corte');
  });

  test('uploads a managed store logo and parses the updated store', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'id': 'store-1',
            'slug': 'smille-foods',
            'name': 'Smille Foods',
            'type': 'food',
            'logoImage':
                'https://api.example/api/v1/store-images/11111111-1111-4111-8111-111111111111',
            'address': 'Rua de Teste',
            'city': 'Imperatriz',
            'state': 'MA',
          }),
          201,
        );
      }),
    );
    addTearDown(service.dispose);
    final png = <int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

    final store = await service.uploadManagedStoreLogo(
      'store-1',
      bytes: png,
      contentType: 'image/png',
    );

    expect(captured?.method, 'PUT');
    expect(captured?.url.path, '/api/v1/provider/stores/store-1/logo-image');
    expect(captured?.headers['content-type'], 'image/png');
    expect(captured?.contentLength, png.length);
    expect(captured?.bodyBytes, png);
    expect(store.logoImage, contains('/store-images/'));
  });

  test('updates managed store address and catalog search settings', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'id': 'store-1',
            'slug': 'smille-foods',
            'name': 'Smille Foods',
            'type': 'food',
            'address': 'Avenida Central, 25',
            'city': 'Imperatriz',
            'state': 'MA',
            'searchHint': 'Buscar no catálogo',
            'searchFields': ['name', 'category'],
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    final store = await service.updateManagedStore('store-1', {
      'address': 'Avenida Central, 25',
      'searchHint': 'Buscar no catálogo',
      'searchFields': ['name', 'category'],
    });

    expect(captured?.method, 'PATCH');
    expect(captured?.url.path, '/api/v1/provider/stores/store-1');
    expect(jsonDecode(captured!.body), {
      'address': 'Avenida Central, 25',
      'searchHint': 'Buscar no catálogo',
      'searchFields': ['name', 'category'],
    });
    expect(store.location.address, 'Avenida Central, 25');
    expect(store.searchHint, 'Buscar no catálogo');
    expect(store.searchFields, ['name', 'category']);
  });

  test('uploads a managed product image with its product ID', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'id': 'product-1',
            'imageUrl':
                'https://api.example/api/v1/store-images/22222222-2222-4222-8222-222222222222',
          }),
          201,
        );
      }),
    );
    addTearDown(service.dispose);
    final png = <int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

    final imageUrl = await service.uploadManagedProductImage(
      'store-1',
      'product-1',
      bytes: png,
      contentType: 'image/png',
    );

    expect(captured?.method, 'PUT');
    expect(
      captured?.url.path,
      '/api/v1/provider/stores/store-1/products/product-1/image',
    );
    expect(captured?.headers['content-type'], 'image/png');
    expect(captured?.contentLength, png.length);
    expect(captured?.bodyBytes, png);
    expect(imageUrl, contains('/store-images/'));
  });

  test(
    'falls back to the last nearby store list when Cloudflare is offline',
    () async {
      SharedPreferences.setMockInitialValues({});
      var online = true;
      final service = StoreService(
        client: MockClient((request) async {
          if (!online) throw http.ClientException('offline', request.url);
          return http.Response(
            jsonEncode([
              {
                'id': 'store-1',
                'slug': 'mercado-central',
                'name': 'Mercado Central',
                'type': 'market',
                'ratingAvg': 4.5,
                'ratingCount': 2,
                'location': {'lat': -5.52, 'lng': -47.48, 'address': 'Centro'},
              },
            ]),
            200,
          );
        }),
      );

      final fresh = await service.searchNearbyStores(lat: -5.52, lng: -47.48);
      online = false;
      final cached = await service.searchNearbyStores(lat: -5.52, lng: -47.48);

      expect(fresh.isStale, isFalse);
      expect(cached.isStale, isTrue);
      expect(cached.stores.single.ratingAvg, 4.5);
      expect(cached.lastUpdatedAt, isNotNull);
      service.dispose();
    },
  );

  test('sends the selected business category to Cloudflare', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response('[]', 200);
      }),
    );

    await service.searchNearbyStores(type: 'pharmacy');

    expect(captured?.url.queryParameters['type'], 'pharmacy');
    expect(captured?.url.queryParameters['limit'], '50');
    service.dispose();
  });

  test(
    'loads paginated Explore places including inactive storefronts',
    () async {
      http.Request? captured;
      final service = StoreService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'places': [
                {
                  'id': 'place-1',
                  'slug': 'place-1',
                  'name': 'Farmácia do Centro',
                  'type': 'pharmacy',
                  'categoryName': 'Drugstore',
                  'status': 'inactive',
                  'location': {'address': 'Rua Central, 10'},
                },
              ],
              'hasMore': true,
              'nextOffset': 50,
            }),
            200,
          );
        }),
      );

      final page = await service.searchExplorePlaces(
        type: 'pharmacy',
        limit: 50,
        offset: 0,
      );

      expect(captured?.url.path, '/api/v1/places/explore');
      expect(captured?.url.queryParameters['type'], 'pharmacy');
      expect(captured?.url.queryParameters['limit'], '50');
      expect(captured?.url.queryParameters['offset'], '0');
      expect(page.stores.single.status, 'inactive');
      expect(page.stores.single.categoryName, 'Drugstore');
      expect(page.hasMore, isTrue);
      expect(page.nextOffset, 50);
      service.dispose();
    },
  );

  test(
    'submits a completed-order store review to the Cloudflare API',
    () async {
      http.Request? captured;
      final service = StoreService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'orderId': 'order-1',
              'storeId': 'store-1',
              'rating': 5,
              'comment': 'Ótimo atendimento',
            }),
            201,
          );
        }),
        tokenProvider: () => 'current-token',
      );

      await service.createCustomerStoreOrderReview(
        orderId: 'order-1',
        rating: 5,
        comment: 'Ótimo atendimento',
      );

      expect(captured?.method, 'POST');
      expect(captured?.url.path, '/api/v1/client/store-orders/order-1/review');
      expect(captured?.headers['authorization']?.startsWith('Bearer '), isTrue);
      expect(jsonDecode(captured!.body), {
        'rating': 5,
        'comment': 'Ótimo atendimento',
      });
      service.dispose();
    },
  );

  test('parses the review attached to a customer order', () {
    final order = CustomerStoreOrder.fromJson({
      'id': 'order-1',
      'status': 'COMPLETED',
      'reviewRating': 5,
      'reviewComment': 'Ótimo atendimento',
    });

    expect(order.reviewRating, 5);
    expect(order.reviewComment, 'Ótimo atendimento');
  });

  test('maps a backend store into a place prediction with its slug', () {
    final store = StoreData.fromJson({
      'id': 'store-123',
      'placeId': 'place-123',
      'slug': 'smille-foods',
      'name': 'Smille Foods',
      'type': 'food',
      'distanceKm': 2.5,
      'ratingAvg': 4.8,
      'openNow': true,
      'deliveryEnabled': true,
      'bookingEnabled': true,
      'heroImage': '/uploads/stores/smille.png',
      'location': {
        'lat': -5.52,
        'lng': -47.48,
        'address': 'Rua das Flores, 10',
        'city': 'Imperatriz',
        'state': 'MA',
      },
      'categories': [
        {'id': 'cat-1', 'name': 'Lanches', 'slug': 'lanches', 'order': 0},
      ],
    });

    final prediction = store.toPrediction();

    expect(prediction.placeId, 'place-123');
    expect(prediction.mainText, 'Smille Foods');
    expect(prediction.group, PlaceGroup.food);
    expect(prediction.distanceMeters, 2500);
    expect(prediction.openNow, isTrue);
    expect(prediction.meta?['rating'], 4.8);
    expect(prediction.location?.lat, -5.52);
    expect(prediction.meta?['storeSlug'], 'smille-foods');
    expect(prediction.meta?['storeImageUrl'], '/uploads/stores/smille.png');
    expect(prediction.meta?['deliveryEnabled'], isTrue);
    expect(prediction.meta?['bookingEnabled'], isTrue);
    expect(prediction.secondaryText, 'Rua das Flores, 10, Imperatriz, MA');
  });

  test('queries real stores and sends the current bearer token', () async {
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode([
          {
            'id': 'store-1',
            'slug': 'farmacia-central',
            'name': 'Farmácia Central',
            'type': 'pharmacy',
            'location': {
              'lat': -5.52,
              'lng': -47.48,
              'address': 'Centro',
              'city': 'Imperatriz',
              'state': 'MA',
            },
            'categories': [],
          },
        ]),
        200,
      );
    });
    final service = StoreService(
      client: client,
      tokenProvider: () => 'current-token',
    );

    final stores = await service.searchStores(
      query: 'Farmácia',
      lat: -5.52,
      lng: -47.48,
    );

    expect(stores.single.slug, 'farmacia-central');
    expect(captured?.url.path, '/api/v1/stores/search');
    expect(captured?.url.host, Uri.parse(ApiConfig.storeApiBaseUrl).host);
    expect(captured?.url.queryParameters['q'], 'Farmácia');
    expect(captured?.headers['authorization'], 'Bearer current-token');
    service.dispose();
  });

  test('loads and updates a delivery-driver vehicle profile', () async {
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'name': 'Entregador',
            'vehicleType': 'moto',
            'vehicleVerificationStatus': 'PENDING',
          }),
          200,
        );
      }),
      tokenProvider: () => 'courier-token',
    );

    final profile = await service.getDeliveryDriverProfile();
    await service.updateDeliveryDriverProfile({
      'vehicleType': 'moto',
      'vehicleBrand': 'Honda',
      'vehicleModel': 'CG',
      'vehicleColor': 'Preta',
      'vehicleYear': '2024',
      'vehiclePlate': 'ABC1234',
    });

    expect(profile['vehicleType'], 'moto');
    expect(requests.map((request) => request.url.path), [
      '/api/v1/delivery-driver/profile',
      '/api/v1/delivery-driver/profile',
    ]);
    expect(requests.last.method, 'PATCH');
    expect(jsonDecode(requests.last.body)['vehiclePlate'], 'ABC1234');
    service.dispose();
  });

  test(
    'loads confirmed delivery earnings for the requested local day',
    () async {
      http.Request? captured;
      final service = StoreService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({'confirmedCents': 3750, 'confirmedDeliveries': 2}),
            200,
          );
        }),
        tokenProvider: () => 'courier-token',
      );

      final earnings = await service.getDeliveryDriverEarnings(
        dayStart: DateTime.utc(2026, 11, 9, 3),
        dayEnd: DateTime.utc(2026, 11, 10, 3),
      );

      expect(earnings['confirmedCents'], 3750);
      expect(earnings['confirmedDeliveries'], 2);
      expect(captured?.method, 'GET');
      expect(captured?.url.path, '/api/v1/delivery-driver/earnings');
      expect(captured?.url.host, Uri.parse(ApiConfig.storeApiBaseUrl).host);
      expect(
        captured?.url.queryParameters['dayStart'],
        '2026-11-09T03:00:00.000Z',
      );
      expect(
        captured?.url.queryParameters['dayEnd'],
        '2026-11-10T03:00:00.000Z',
      );
      service.dispose();
    },
  );

  test('parses an automatically confirmed store appointment', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'id': 'appointment-1',
            'storeId': 'store-1',
            'status': 'CONFIRMED',
            'date': '2026-11-10',
            'startTime': '09:00',
            'endTime': '09:30',
          }),
          201,
        );
      }),
      tokenProvider: () => 'client-token',
    );
    addTearDown(service.dispose);

    final appointment = await service.requestStoreAppointment(
      slug: 'beauty-store',
      slotId: 'slot-1',
    );

    expect(captured?.method, 'POST');
    expect(captured?.url.path, '/api/v1/stores/beauty-store/appointments');
    expect(jsonDecode(captured!.body), {'slotId': 'slot-1'});
    expect(appointment.status, 'CONFIRMED');
  });

  test('creates an order through the Cloudflare backend', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'id': 'order-1',
            'status': 'PENDING',
            'totalCents': 2500,
            'deliveryMethod': 'PICKUP',
            'createdAt': '2026-11-07T12:00:00.000Z',
          }),
          201,
        );
      }),
      tokenProvider: () => 'current-token',
    );

    final receipt = await service.createOrder(
      slug: 'smille-foods',
      items: const [
        StoreOrderLineInput(
          productId: 'product-1',
          quantity: 2,
          optionIds: ['0:0:0:1'],
          notes: 'Sem cebola',
        ),
      ],
      deliveryMethod: 'PICKUP',
      idempotencyKey: 'checkout-12345678',
    );

    expect(captured?.method, 'POST');
    expect(captured?.url.host, Uri.parse(ApiConfig.storeApiBaseUrl).host);
    expect(captured?.url.path, '/api/v1/stores/smille-foods/orders');
    expect(captured?.headers['idempotency-key'], 'checkout-12345678');
    expect(captured?.headers['authorization']?.startsWith('Bearer '), isTrue);
    expect(jsonDecode(captured!.body), {
      'items': [
        {
          'productId': 'product-1',
          'quantity': 2,
          'optionIds': ['0:0:0:1'],
          'notes': 'Sem cebola',
        },
      ],
      'deliveryMethod': 'PICKUP',
    });
    expect(receipt.id, 'order-1');
    expect(receipt.totalCents, 2500);
    service.dispose();
  });

  test('preserves the server message when an order is rejected', () async {
    final service = StoreService(
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({'error': 'Esta loja está fechada. Abre em 2 horas.'}),
          409,
        );
      }),
    );
    addTearDown(service.dispose);

    await expectLater(
      service.createOrder(
        slug: 'smille-foods',
        items: const [StoreOrderLineInput(productId: 'product-1', quantity: 1)],
        deliveryMethod: 'PICKUP',
        idempotencyKey: 'checkout-closed',
      ),
      throwsA(
        isA<StoreApiException>()
            .having((error) => error.statusCode, 'statusCode', 409)
            .having(
              (error) => error.message,
              'message',
              'Esta loja está fechada. Abre em 2 horas.',
            ),
      ),
    );
  });

  test('checks whether a store has Pix enabled', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'pixAvailable': true,
            'pointAvailable': true,
            'paymentMethods': ['CASH_ON_DELIVERY', 'CARD_ON_DELIVERY', 'PIX'],
          }),
          200,
        );
      }),
    );

    expect(await service.isStorePixAvailable('smille-foods'), isTrue);
    final options = await service.getStorePaymentOptions('smille-foods');
    expect(options.pointAvailable, isTrue);
    expect(options.paymentMethods, contains('CARD_ON_DELIVERY'));
    expect(captured?.method, 'GET');
    expect(captured?.url.path, '/api/v1/stores/smille-foods/payment-options');
    service.dispose();
  });

  test('creates an order with the selected Pix payment method', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'id': 'order-1',
            'status': 'PENDING',
            'totalCents': 2500,
            'deliveryMethod': 'PICKUP',
            'paymentMethod': 'PIX',
            'paymentStatus': 'UNPAID',
          }),
          201,
        );
      }),
    );

    await service.createOrder(
      slug: 'smille-foods',
      items: const [StoreOrderLineInput(productId: 'product-1', quantity: 1)],
      deliveryMethod: 'PICKUP',
      paymentMethod: 'PIX',
      idempotencyKey: 'checkout-pix-1234',
    );

    expect(jsonDecode(captured!.body)['paymentMethod'], 'PIX');
    service.dispose();
  });

  test('sends the table QR context with a dining order', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'id': 'order-table-1',
            'status': 'PENDING',
            'totalCents': 2500,
            'deliveryMethod': 'PICKUP',
            'orderChannel': 'QR',
            'tableLabel': 'Mesa 1',
            'guestAccessToken': 'signed-guest-token',
          }),
          201,
        );
      }),
    );
    addTearDown(service.dispose);

    final receipt = await service.createOrder(
      slug: 'smille-foods',
      items: const [StoreOrderLineInput(productId: 'product-1', quantity: 1)],
      deliveryMethod: 'PICKUP',
      idempotencyKey: 'dining-table-1234',
      orderChannel: 'QR',
      tablePublicId: 'public-table-1',
    );

    expect(receipt.guestAccessToken, 'signed-guest-token');
    expect(captured!.headers.containsKey('Authorization'), isFalse);
    expect(jsonDecode(captured!.body), containsPair('orderChannel', 'QR'));
    expect(
      jsonDecode(captured!.body),
      containsPair('tablePublicId', 'public-table-1'),
    );
  });

  test('creates and refreshes the Pix payment status', () async {
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'id': 'order-1',
            'status': 'PENDING',
            'totalCents': 2500,
            'deliveryMethod': 'PICKUP',
            'paymentMethod': 'PIX',
            'paymentStatus': requests.length == 1 ? 'PENDING' : 'PAID',
            'pix': requests.length == 1
                ? {
                    'qrCode': 'pix-code',
                    'qrCodeBase64': 'cGl4',
                    'ticketUrl': 'https://mp.example/ticket',
                    'expiresAt': '2026-11-09T12:30:00.000Z',
                  }
                : null,
          }),
          200,
        );
      }),
    );

    final created = await service.createPixPayment(
      slug: 'smille-foods',
      orderId: 'order-1',
    );
    final updated = await service.getOrderPayment(
      slug: 'smille-foods',
      orderId: 'order-1',
    );

    expect(requests[0].method, 'POST');
    expect(requests[0].url.path, endsWith('/orders/order-1/payments/pix'));
    expect(requests[1].method, 'GET');
    expect(requests[1].url.path, endsWith('/orders/order-1/payment'));
    expect(created.pixQrCode, 'pix-code');
    expect(created.pixQrCodeBase64, 'cGl4');
    expect(updated.paymentStatus, 'PAID');
    service.dispose();
  });

  test('sends the guest token and Pix email without authentication', () async {
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'id': 'order-guest',
            'status': 'PENDING',
            'totalCents': 2500,
            'deliveryMethod': 'PICKUP',
            'paymentMethod': 'PIX',
            'paymentStatus': 'PENDING',
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    await service.createPixPayment(
      slug: 'smille-foods',
      orderId: 'order-guest',
      guestAccessToken: 'signed-guest-token',
      guestEmail: 'visitor@example.test',
    );
    await service.getOrderPayment(
      slug: 'smille-foods',
      orderId: 'order-guest',
      guestAccessToken: 'signed-guest-token',
    );

    expect(requests[0].headers['X-Dining-Guest-Token'], 'signed-guest-token');
    expect(jsonDecode(requests[0].body), {'email': 'visitor@example.test'});
    expect(requests[1].headers['X-Dining-Guest-Token'], 'signed-guest-token');
    expect(
      requests.every(
        (request) => !request.headers.containsKey('Authorization'),
      ),
      isTrue,
    );
  });

  test('requests a server-calculated store delivery quote', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'id': 'quote-1',
            'deliveryAddress': 'Rua das Flores, 12',
            'deliveryFeeCents': 250,
            'deliveryDistanceMeters': 4250,
            'deliveryDurationSeconds': 720,
            'expiresAt': '2026-11-09T12:10:00.000Z',
          }),
          200,
        );
      }),
    );

    final quote = await service.createDeliveryQuote(
      slug: 'smille-foods',
      deliveryAddress: ' Rua das Flores, 12 ',
      latitude: -5.51,
      longitude: -47.46,
    );

    expect(captured?.method, 'POST');
    expect(captured?.url.path, '/api/v1/stores/smille-foods/delivery-quotes');
    expect(jsonDecode(captured!.body), {
      'deliveryAddress': 'Rua das Flores, 12',
      'deliveryLat': -5.51,
      'deliveryLng': -47.46,
    });
    expect(quote.id, 'quote-1');
    expect(quote.deliveryFeeCents, 250);
    expect(quote.deliveryDistanceMeters, 4250);
    service.dispose();
  });

  test(
    'requests a GPS delivery estimate without a saved delivery address',
    () async {
      http.Request? captured;
      final service = StoreService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'deliveryFeeCents': 650,
              'deliveryDistanceMeters': 6200,
              'deliveryDurationSeconds': 901,
              'estimate': true,
            }),
            200,
          );
        }),
      );

      final estimate = await service.estimateDelivery(
        slug: 'smille-foods',
        latitude: -5.51,
        longitude: -47.46,
      );

      expect(captured?.method, 'POST');
      expect(captured?.url.path, '/api/v1/stores/smille-foods/delivery-quotes');
      expect(jsonDecode(captured!.body), {
        'preview': true,
        'deliveryLat': -5.51,
        'deliveryLng': -47.46,
      });
      expect(estimate.deliveryFeeCents, 650);
      expect(estimate.deliveryDurationSeconds, 901);
      service.dispose();
    },
  );

  test('loads catalog and availability from their store endpoints', () async {
    final requestedPaths = <String>[];
    final service = StoreService(
      client: MockClient((request) async {
        requestedPaths.add(request.url.path);
        if (request.url.path == '/api/v1/stores/smille-foods') {
          return http.Response(
            jsonEncode({
              'id': 'store-1',
              'slug': 'smille-foods',
              'name': 'Smille Foods',
              'type': 'food',
              'location': {'address': 'Centro'},
              'categories': [],
              'products': [],
              'services': [],
              'professionals': [],
              'availability': [],
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/catalog')) {
          return http.Response(
            jsonEncode({
              'storeId': 'store-1',
              'slug': 'smille-foods',
              'name': 'Smille Foods',
              'categories': [],
              'products': [
                {
                  'id': 'product-1',
                  'name': 'Hambúrguer',
                  'priceCents': 2500,
                  'category': 'Lanches',
                },
              ],
              'services': [],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'storeId': 'store-1',
            'date': '2026-11-05T00:00:00.000Z',
            'slots': [
              {
                'id': 'slot-1',
                'date': '2026-11-05T00:00:00.000Z',
                'startTime': '09:00',
                'endTime': '09:30',
                'status': 'AVAILABLE',
              },
            ],
          }),
          200,
        );
      }),
    );

    final store = await service.getStore('smille-foods');
    final catalog = await service.getCatalog('smille-foods');
    final slots = await service.getAvailability(
      'smille-foods',
      date: DateTime(2026, 11, 5),
    );

    expect(store.name, 'Smille Foods');
    expect(catalog.products.single.priceCents, 2500);
    expect(slots.single.startTime, '09:00');
    expect(requestedPaths, [
      '/api/v1/stores/smille-foods',
      '/api/v1/stores/smille-foods/catalog',
      '/api/v1/stores/smille-foods/availability',
    ]);
    service.dispose();
  });

  test(
    'loads only the customer order list and live delivery tracking',
    () async {
      final requests = <http.Request>[];
      final service = StoreService(
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/tracking')) {
            return http.Response(
              jsonEncode({
                'id': 'order-1',
                'status': 'OUT_FOR_DELIVERY',
                'deliveryMethod': 'DELIVERY',
                'deliveryAddress': 'Rua das Flores, 12',
                'totalCents': 3200,
                'deliveryFeeCents': 700,
                'paymentMethod': 'CASH_ON_DELIVERY',
                'paymentStatus': 'UNPAID',
                'canCancel': true,
                'createdAt': '2026-11-09T12:00:00.000Z',
                'notes': 'Sem cebola',
                'store': {
                  'name': 'Smille Foods',
                  'lat': -5.52,
                  'lng': -47.48,
                  'imageUrl': 'https://example.com/store.jpg',
                },
                'destination': {'lat': -5.53, 'lng': -47.49},
                'items': [
                  {
                    'productName': 'Hambúrguer',
                    'quantity': 2,
                    'unitPriceCents': 1250,
                    'description': 'Artesanal',
                    'imageUrl': 'https://example.com/burger.jpg',
                  },
                ],
                'courier': {
                  'name': 'Entregador Teste',
                  'lat': -5.525,
                  'lng': -47.485,
                  'locationUpdatedAt': '2026-11-09T12:21:00.000Z',
                },
                'chatPreviews': {
                  'store': {
                    'body': 'Seu pedido está sendo preparado.',
                    'senderName': 'Smille Foods',
                    'createdAt': '2026-11-09T12:20:00.000Z',
                  },
                  'courier': {
                    'body': 'Estou chegando.',
                    'senderName': 'Entregador Teste',
                    'createdAt': '2026-11-09T12:21:00.000Z',
                  },
                },
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode([
              {
                'id': 'order-1',
                'status': 'OUT_FOR_DELIVERY',
                'storeName': 'Smille Foods',
                'totalCents': 3200,
                'deliveryMethod': 'DELIVERY',
                'deliveryFeeCents': 700,
                'paymentMethod': 'CASH_ON_DELIVERY',
                'paymentStatus': 'UNPAID',
                'createdAt': '2026-11-09T12:00:00.000Z',
              },
            ]),
            200,
          );
        }),
        tokenProvider: () => 'client-token',
      );

      final orders = await service.getCustomerStoreOrders();
      final tracking = await service.getCustomerStoreOrderTracking('order-1');

      expect(orders.single.storeName, 'Smille Foods');
      expect(requests[0].url.path, '/api/v1/client/store-orders');
      expect(requests[0].headers['authorization'], 'Bearer client-token');
      expect(
        requests[1].url.path,
        '/api/v1/client/store-orders/order-1/tracking',
      );
      expect(tracking.courier?.lat, -5.525);
      expect(tracking.destination.lng, -47.49);
      expect(tracking.paymentMethod, 'CASH_ON_DELIVERY');
      expect(tracking.canCancel, isTrue);
      expect(tracking.items.single.productName, 'Hambúrguer');
      expect(tracking.items.single.imageUrl, 'https://example.com/burger.jpg');
      expect(tracking.store.imageUrl, 'https://example.com/store.jpg');
      expect(tracking.notes, 'Sem cebola');
      expect(
        tracking.storeChatPreview?.body,
        'Seu pedido está sendo preparado.',
      );
      expect(tracking.courierChatPreview?.senderName, 'Entregador Teste');
      service.dispose();
    },
  );

  test('loads and sends store order chat messages', () async {
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'canSend': true,
              'messages': [
                {
                  'id': 'message-1',
                  'channel': 'COURIER',
                  'senderUserId': 'client-1',
                  'senderRole': 'CLIENT',
                  'senderName': 'Cliente',
                  'body': 'Estou aguardando.',
                  'createdAt': '2026-11-09T12:21:00.000Z',
                  'mine': true,
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'id': 'message-2',
            'channel': 'COURIER',
            'senderUserId': 'courier-1',
            'senderRole': 'DELIVERY_DRIVER',
            'senderName': 'Entregador',
            'body': 'Chegando.',
            'createdAt': '2026-11-09T12:22:00.000Z',
            'mine': true,
          }),
          201,
        );
      }),
      tokenProvider: () => 'client-token',
    );

    final conversation = await service.getStoreOrderChatMessages(
      orderId: 'order-1',
      channel: 'COURIER',
    );
    final sent = await service.sendStoreOrderChatMessage(
      orderId: 'order-1',
      channel: 'courier',
      body: '  Chegando.  ',
    );

    expect(conversation.canSend, isTrue);
    expect(conversation.messages.single.body, 'Estou aguardando.');
    expect(conversation.messages.single.mine, isTrue);
    expect(
      requests[0].url.path,
      '/api/v1/store-orders/order-1/chat/courier/messages',
    );
    expect(requests[0].headers['authorization'], 'Bearer client-token');
    expect(requests[1].method, 'POST');
    expect(
      requests[1].url.path,
      '/api/v1/store-orders/order-1/chat/courier/messages',
    );
    expect(jsonDecode(requests[1].body), {'body': 'Chegando.'});
    expect(sent.senderName, 'Entregador');
    service.dispose();
  });

  test('requests cancellation for a customer store order', () async {
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'status': 'CANCELLATION_PENDING',
            'cancellationApprovalRequired': true,
            'paymentStatus': 'UNPAID',
          }),
          200,
        );
      }),
      tokenProvider: () => 'client-token',
    );

    final result = await service.cancelCustomerStoreOrder('order-1');

    expect(result.status, 'CANCELLATION_PENDING');
    expect(result.storeApprovalRequired, isTrue);
    expect(requests.single.method, 'POST');
    expect(
      requests.single.url.path,
      '/api/v1/client/store-orders/order-1/cancel',
    );
    expect(requests.single.headers['authorization'], 'Bearer client-token');
    service.dispose();
  });

  test('reads and starts a managed store Mercado Pago connection', () async {
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'configured': true,
              'connected': false,
              'connectedAt': null,
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'authorizationUrl':
                'https://auth.mercadopago.com.br/authorization?state=test',
          }),
          200,
        );
      }),
    );

    final status = await service.getManagedStoreMercadoPagoStatus('store-1');
    final authorizationUrl = await service.connectManagedStoreMercadoPago(
      'store-1',
    );

    expect(status.configured, isTrue);
    expect(status.connected, isFalse);
    expect(authorizationUrl.host, 'auth.mercadopago.com.br');
    expect(
      requests[0].url.path,
      endsWith('/provider/stores/store-1/mercadopago'),
    );
    expect(
      requests[1].url.path,
      endsWith('/provider/stores/store-1/mercadopago/connect'),
    );
    service.dispose();
  });

  test('manages the store-owned Mercado Pago Point connection', () async {
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET' &&
            request.url.path.endsWith('/mercadopago-point')) {
          return http.Response(
            jsonEncode({
              'configured': true,
              'connected': true,
              'connectedAt': null,
              'pointDeviceId': 'device-1',
              'pointReady': true,
              'applicationFeeCents': 50,
              'environment': 'production',
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/payment-accounts/me/connect')) {
          return http.Response(
            jsonEncode({
              'authorizationUrl':
                  'https://auth.mercadopago.com.br/authorization?state=point',
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.path.endsWith('/payment-accounts/me/terminals')) {
          return http.Response(
            jsonEncode({
              'selectedDeviceId': 'device-1',
              'devices': [
                {
                  'id': 'device-1',
                  'operatingMode': 'PDV',
                  'storeId': 'store-mp-1',
                  'externalPosId': 'caixa-principal',
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/point-payment')) {
          return http.Response(
            jsonEncode({
              'paymentStatus': 'PENDING',
              'amountCents': 2750,
              'applicationFeeCents': 50,
              'pointOrderId': 'point-order-1',
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    final status = await service.getManagedStoreMercadoPagoPointStatus(
      'store-1',
    );
    final authorizationUrl = await service.connectManagedStoreMercadoPagoPoint(
      'store-1',
    );
    final devices = await service.getManagedStoreMercadoPagoPointDevices(
      'store-1',
    );
    await service.selectManagedStoreMercadoPagoPointDevice(
      'store-1',
      'device-1',
    );
    final payment = await service.requestDeliveryDriverPointPayment(
      'assignment-1',
      pointTender: 'CREDIT',
    );

    expect(status.pointReady, isTrue);
    expect(status.applicationFeeCents, 50);
    expect(authorizationUrl.host, 'auth.mercadopago.com.br');
    expect(devices.selectedDeviceId, 'device-1');
    expect(devices.devices.single.externalPosId, 'caixa-principal');
    expect(payment['paymentStatus'], 'PENDING');
    expect(
      requests.map((request) => request.url.path),
      containsAll([
        '/api/v1/provider/stores/store-1/mercadopago-point',
        '/api/v1/payment-accounts/me/connect',
        '/api/v1/payment-accounts/me/terminals',
        '/api/v1/payment-accounts/me/terminals/select',
        '/api/v1/delivery-driver/deliveries/assignment-1/point-payment',
      ]),
    );
    expect(jsonDecode(requests[3].body), {'deviceId': 'device-1'});
    expect(jsonDecode(requests[4].body), {'pointTender': 'CREDIT'});
    service.dispose();
  });

  test(
    'manages seller stores, products, and order statuses via Cloudflare',
    () async {
      final requests = <http.Request>[];
      final service = StoreService(
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/provider/stores')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'store-1',
                  'slug': 'smille-foods',
                  'name': 'Smille Foods',
                  'type': 'food',
                  'status': 'active',
                  'address': 'Centro',
                  'city': 'Imperatriz',
                  'state': 'MA',
                  'deliveryEnabled': 1,
                  'deliveryFeeCents': 500,
                  'instagram': 'https://instagram.com/smille',
                },
              ]),
              200,
            );
          }
          if (request.url.path.endsWith('/products')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'product-1',
                  'name': 'Hambúrguer',
                  'priceCents': 2500,
                  'active': true,
                  'trackInventory': true,
                  'stockQuantity': 4,
                  'variants': [
                    {
                      'id': 'variant-1',
                      'name': 'Grande',
                      'priceCents': 3000,
                      'stockQuantity': 2,
                      'active': true,
                    },
                  ],
                },
              ]),
              200,
            );
          }
          if (request.url.path.endsWith('/orders')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'order-12345678',
                  'status': 'PENDING',
                  'totalCents': 3000,
                  'cancellationApprovalRequired': true,
                  'deliveryMethod': 'PICKUP',
                  'createdAt': '2026-11-07T12:00:00.000Z',
                  'customerName': 'Cliente',
                  'items': [
                    {
                      'productName': 'Hambúrguer',
                      'quantity': 1,
                      'unitPriceCents': 3000,
                      'variantName': 'Grande',
                    },
                  ],
                },
              ]),
              200,
            );
          }
          return http.Response(
            jsonEncode({'id': 'order-12345678', 'status': 'ACCEPTED'}),
            200,
          );
        }),
        tokenProvider: () => 'current-token',
      );

      final stores = await service.getManagedStores();
      final products = await service.getManagedProducts(stores.single.id);
      final orders = await service.getManagedOrders(stores.single.id);
      await service.updateManagedOrderStatus(
        stores.single.id,
        orders.single.id,
        'ACCEPTED',
      );
      await service.decideManagedOrderCancellation(
        stores.single.id,
        orders.single.id,
        approve: true,
      );
      await service.confirmManagedOrderPayment(
        stores.single.id,
        orders.single.id,
      );
      await service.saveManagedVariant(
        stores.single.id,
        products.single.id,
        values: {'name': 'Pequeno', 'priceCents': 2000, 'stockQuantity': 3},
      );
      await service.saveManagedVariant(
        stores.single.id,
        products.single.id,
        variantId: products.single.variants.single.id,
        values: {'name': 'Grande', 'stockQuantity': 2},
      );
      await service.deleteManagedVariant(
        stores.single.id,
        products.single.id,
        products.single.variants.single.id,
      );

      expect(stores.single.name, 'Smille Foods');
      expect(stores.single.deliveryFeeCents, 500);
      expect(stores.single.instagram, 'https://instagram.com/smille');
      expect(products.single.trackInventory, isTrue);
      expect(products.single.variants.single.name, 'Grande');
      expect(orders.single.customerName, 'Cliente');
      expect(orders.single.cancellationApprovalRequired, isTrue);
      expect(orders.single.items.single.variantName, 'Grande');
      expect(requests.map((request) => request.method), [
        'GET',
        'GET',
        'GET',
        'PATCH',
        'PATCH',
        'PATCH',
        'POST',
        'PATCH',
        'DELETE',
      ]);
      expect(requests[3].url.path, endsWith('/orders/order-12345678'));
      expect(jsonDecode(requests[3].body), {'status': 'ACCEPTED'});
      expect(
        requests[4].url.path,
        endsWith('/orders/order-12345678/cancellation'),
      );
      expect(jsonDecode(requests[4].body), {'decision': 'APPROVE'});
      expect(requests[5].url.path, endsWith('/orders/order-12345678/payment'));
      expect(requests[6].url.path, endsWith('/products/product-1/variants'));
      expect(
        requests[7].url.path,
        endsWith('/products/product-1/variants/variant-1'),
      );
      expect(
        requests[8].url.path,
        endsWith('/products/product-1/variants/variant-1'),
      );
      expect(
        requests.every(
          (request) =>
              request.headers['authorization'] == 'Bearer current-token',
        ),
        isTrue,
      );
      service.dispose();
    },
  );

  test('imports a Commons category image by page id', () async {
    http.Request? captured;
    final service = StoreService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({'imageUrl': 'https://cdn.example.test/category.webp'}),
          200,
        );
      }),
    );

    final imageUrl = await service.importManagedCategoryCommonsImage(
      'store-1',
      'category-1',
      pageId: 12345,
    );

    expect(imageUrl, 'https://cdn.example.test/category.webp');
    expect(captured?.method, 'POST');
    expect(
      captured?.url.path,
      endsWith('/provider/stores/store-1/categories/category-1/image'),
    );
    expect(jsonDecode(captured!.body), {'pageId': 12345});
    service.dispose();
  });

  test('supports the merchant onboarding catalog and Mapbox flow', () async {
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/catalog')) {
          return http.Response(
            jsonEncode({
              'categories': [
                {
                  'id': 'bricklayer',
                  'name': 'Pedreiro e reformas',
                  'groupName': 'Serviços residenciais',
                  'template': {
                    'capabilities': ['quotes', 'at_home'],
                    'questions': [],
                  },
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/places')) {
          return http.Response(
            jsonEncode({
              'suggestions': [
                {
                  'mapboxPlaceId': 'mapbox-place-123',
                  'name': 'Rua Principal, 10',
                  'address': 'Rua Principal, 10, Imperatriz - MA',
                },
              ],
            }),
            200,
          );
        }
        if (request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'id': 'request-1',
              'storeName': 'Reformas do João',
              'storeAddress': 'Rua Principal, 10',
              'storePhone': '999999999',
              'status': 'PENDING',
              'requestType': 'CREATE',
              'createdAt': '2026-11-28T00:00:00.000Z',
            }),
            201,
          );
        }
        return http.Response(
          jsonEncode({
            'place': {
              'mapboxPlaceId': 'mapbox-place-123',
              'name': 'Rua Principal, 10',
              'address': 'Rua Principal, 10, Imperatriz - MA',
              'latitude': -5.52,
              'longitude': -47.48,
            },
            'matches': [],
          }),
          200,
        );
      }),
      tokenProvider: () => 'merchant-token',
    );
    addTearDown(service.dispose);

    final categories = await service.getStoreOnboardingCatalog();
    final suggestions = await service.suggestStoreOnboardingPlaces(
      query: 'Rua Principal',
      sessionToken: 'session-token-123456',
    );
    final selectedPlace = await service.retrieveStoreOnboardingPlace(
      mapboxPlaceId: 'mapbox-place-123',
      sessionToken: 'session-token-123456',
    );
    final submitted = await service.submitManagedStoreOnboarding(
      storeName: 'Reformas do João',
      storeAddress: 'Rua Principal, 10',
      storePhone: '999999999',
      mapboxPlaceId: 'mapbox-place-123',
      latitude: -5.52,
      longitude: -47.48,
      businessCategoryId: 'bricklayer',
      capabilities: const ['quotes', 'at_home'],
      businessProfile: const {
        'attendance_modes': ['at_customer'],
        'service_radius_km': 25,
      },
      professionCodes: const [],
      sourcePlaceId: null,
      placeCity: 'Imperatriz',
      placeState: 'MA',
      placeNeighborhood: null,
      placePostcode: null,
      placeCategory: null,
    );

    expect(categories.single['id'], 'bricklayer');
    expect(suggestions.single['mapboxPlaceId'], 'mapbox-place-123');
    expect(selectedPlace['place'], isA<Map<String, dynamic>>());
    expect(submitted.requestType, 'CREATE');
    expect(requests.map((request) => request.url.path), [
      '/api/v1/provider/store-onboarding/catalog',
      '/api/v1/provider/store-onboarding/places',
      '/api/v1/provider/store-onboarding/places/mapbox-place-123',
      '/api/v1/provider/store-onboarding/requests',
    ]);
    expect(
      requests[1].url.queryParameters['sessionToken'],
      'session-token-123456',
    );
    expect(jsonDecode(requests.last.body)['businessCategoryId'], 'bricklayer');
    expect(jsonDecode(requests.last.body)['professionCodes'], isEmpty);
    expect(
      requests.every(
        (request) =>
            request.headers['authorization'] == 'Bearer merchant-token',
      ),
      isTrue,
    );
  });

  test('searches the client and provider CBO profession catalogs', () async {
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'professions': [
              {
                'code': '715210',
                'title': 'Pedreiro',
                'familyName': 'Trabalhadores de estruturas de alvenaria',
              },
            ],
          }),
          200,
        );
      }),
      tokenProvider: () => 'user-token',
    );
    addTearDown(service.dispose);

    final clientResults = await service.searchServiceProfessions(
      'pedreiro',
      provider: false,
    );
    final providerResults = await service.searchServiceProfessions(
      'pedreiro',
      provider: true,
    );

    expect(clientResults.single['code'], '715210');
    expect(providerResults.single['title'], 'Pedreiro');
    expect(requests.map((request) => request.url.path), [
      '/api/v1/client/service-professions',
      '/api/v1/provider/store-onboarding/professions',
    ]);
    expect(requests.first.url.queryParameters['q'], 'pedreiro');
  });

  test('searches service offerings and maps their profession', () async {
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'services': [
              {
                'id': 'refrigeracao-instalacao-split',
                'title': 'Instalação de ar-condicionado split',
                'professionCode': '911205',
                'professionTitle': 'Mecânico de refrigeração',
              },
            ],
          }),
          200,
        );
      }),
      tokenProvider: () => 'user-token',
    );
    addTearDown(service.dispose);

    final results = await service.searchServiceOfferings(
      'instalação de ar-condicionado',
    );

    expect(results.single['id'], 'refrigeracao-instalacao-split');
    expect(results.single['professionCode'], '911205');
    expect(requests.single.url.path, '/api/v1/client/service-offerings');
    expect(
      requests.single.url.queryParameters['q'],
      'instalação de ar-condicionado',
    );
  });

  test(
    'sends the selected service offering with a professional request',
    () async {
      late http.Request sentRequest;
      final service = StoreService(
        client: MockClient((request) async {
          sentRequest = request;
          return http.Response(
            jsonEncode({
              'id': 'service-request-1',
              'requestType': 'QUOTE',
              'status': 'OPEN',
              'createdAt': '2026-11-28T00:00:00.000Z',
            }),
            201,
          );
        }),
        tokenProvider: () => 'client-token',
      );
      addTearDown(service.dispose);

      await service.createStoreServiceRequest(
        requestType: 'QUOTE',
        businessCategoryId: 'service_professional',
        professionCode: '911205',
        serviceOfferingId: 'refrigeracao-instalacao-split',
        description: 'Preciso instalar um ar-condicionado split.',
        serviceAddress: 'Rua Principal, 10',
        serviceCity: 'Imperatriz',
        latitude: -5.52,
        longitude: -47.48,
      );

      expect(
        jsonDecode(sentRequest.body),
        containsPair('serviceOfferingId', 'refrigeracao-instalacao-split'),
      );
    },
  );

  test('uses the customer and provider service request API routes', () async {
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'id': 'service-request-1',
              'requestType': 'QUOTE',
              'status': 'OPEN',
              'providerCount': 1,
              'paymentRequired': false,
              'createdAt': '2026-11-28T00:00:00.000Z',
            }),
            201,
          );
        }
        return http.Response(
          jsonEncode([
            {
              'id': 'service-request-1',
              'requestType': 'QUOTE',
              'description': 'Consertar a torneira da cozinha.',
              'serviceAddress': 'Rua Principal, 10',
              'status': 'QUOTED',
              'createdAt': '2026-11-28T00:00:00.000Z',
              'businessCategoryId': 'plumber',
              'businessCategoryName': 'Encanador',
              'storeId': 'store-1',
              'storeName': 'Encanamento João',
              'quotedAmountCents': 15000,
              'offers': [
                {
                  'storeId': 'store-1',
                  'storeName': 'Encanamento João',
                  'status': 'SENT',
                  'quotedAmountCents': 15000,
                  'providerMessage': 'Inclui material.',
                },
              ],
            },
          ]),
          200,
        );
      }),
      tokenProvider: () => 'client-token',
    );
    addTearDown(service.dispose);

    final created = await service.createStoreServiceRequest(
      requestType: 'QUOTE',
      businessCategoryId: 'plumber',
      storeId: 'store-1',
      description: 'Consertar a torneira da cozinha.',
      serviceAddress: 'Rua Principal, 10',
      serviceCity: 'Imperatriz',
      latitude: -5.52,
      longitude: -47.48,
    );
    final listed = await service.getCustomerStoreServiceRequests();
    await service.selectCustomerStoreServiceOffer(
      requestId: created.id,
      storeId: 'store-1',
    );
    await service.getStoreServiceRequestMessages(
      requestId: created.id,
      storeId: 'store-1',
      provider: false,
    );
    await service.sendStoreServiceRequestMessage(
      requestId: created.id,
      storeId: 'store-1',
      message: 'Você tem disponibilidade amanhã?',
      provider: false,
    );
    await service.cancelCustomerStoreServiceRequest(created.id);
    final providerRequests = await service.getManagedStoreServiceRequests(
      'store-1',
    );
    await service.respondToStoreServiceRequest(
      storeId: 'store-1',
      requestId: created.id,
      decision: 'QUOTE',
      quotedAmountCents: 15000,
    );

    expect(created.id, 'service-request-1');
    expect(created.status, 'OPEN');
    expect(listed.single.quotedAmountCents, 15000);
    expect(listed.single.offers.single.providerMessage, 'Inclui material.');
    expect(listed.single.businessCategoryName, 'Encanador');
    expect(providerRequests.single.id, 'service-request-1');
    expect(requests.map((request) => request.url.path), [
      '/api/v1/client/store-service-requests',
      '/api/v1/client/store-service-requests',
      '/api/v1/client/store-service-requests/service-request-1/offers/store-1/select',
      '/api/v1/client/store-service-requests/service-request-1/offers/store-1/messages',
      '/api/v1/client/store-service-requests/service-request-1/offers/store-1/messages',
      '/api/v1/client/store-service-requests/service-request-1/cancel',
      '/api/v1/provider/stores/store-1/service-requests',
      '/api/v1/provider/stores/store-1/service-requests/'
          'service-request-1/respond',
    ]);
    expect(
      jsonDecode(requests.first.body),
      containsPair('requestType', 'QUOTE'),
    );
    expect(
      jsonDecode(requests.first.body),
      containsPair('serviceCity', 'Imperatriz'),
    );
  });
}
