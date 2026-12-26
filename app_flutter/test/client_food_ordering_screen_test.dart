import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/constants/api_config.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/providers/location_provider.dart';
import 'package:flowai/services/dish_illustration_service.dart';
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/screens/client/client_food_ordering_screen.dart';
import 'package:flowai/screens/client/pharmacy_screen.dart';
import 'package:flowai/widgets/fresh_buyer_storefront_widgets.dart'
    show FreshBuyerProductCard, StorefrontProductImage;
import 'package:flowai/widgets/skeleton.dart';
import 'package:flowai/widgets/store_discovery_list_card.dart';

void main() {
  testWidgets('opens the selected restaurant social feed', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final location = LocationProvider(
      currentPositionFetcher: () async => _position(-5.52, -47.48),
    );
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/api/v1/client/food-feed') {
        return http.Response(
          jsonEncode({'items': [], 'hasMore': false, 'nextOffset': 0}),
          200,
        );
      }
      if (request.url.path == '/api/v1/places/explore') {
        return http.Response(
          jsonEncode({'places': [], 'hasMore': false, 'nextOffset': 0}),
          200,
        );
      }
      if (request.url.path == '/api/v1/stores/search') {
        return http.Response(
          jsonEncode([
            {
              'id': 'store-1',
              'slug': 'smille-foods',
              'name': 'Smille Foods',
              'type': 'food',
              'distanceKm': 2.5,
              'deliveryEnabled': false,
              'location': {
                'address': 'Rua das Flores, 10',
                'city': 'Imperatriz',
                'state': 'MA',
              },
              'categories': [
                {'id': 'cat-1', 'name': 'Lanches', 'slug': 'lanches'},
              ],
            },
          ]),
          200,
        );
      }
      if (request.url.path == '/api/v1/stores/food-products/search') {
        return http.Response(
          jsonEncode({'products': [], 'hasMore': false, 'nextOffset': 0}),
          200,
        );
      }
      if (request.url.path == '/api/v1/stores/smille-foods') {
        return http.Response(
          jsonEncode({
            'id': 'store-1',
            'slug': 'smille-foods',
            'name': 'Smille Foods',
            'type': 'food',
            'location': {'address': 'Rua das Flores, 10'},
            'categories': [
              {'id': 'cat-1', 'name': 'Lanches', 'slug': 'lanches'},
            ],
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/stores/smille-foods/catalog') {
        return http.Response(
          jsonEncode({
            'storeId': 'store-1',
            'slug': 'smille-foods',
            'name': 'Smille Foods',
            'categories': [
              {'id': 'cat-1', 'name': 'Lanches', 'slug': 'lanches'},
            ],
            'products': [
              {
                'id': 'burger-1',
                'name': 'X-tudo',
                'description': 'Pão, carne e queijo',
                'priceCents': 2500,
                'categoryId': 'cat-1',
                'category': 'Lanches',
              },
            ],
            'services': [],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
          child: ChangeNotifierProvider(
            create: (_) => StoreCart(),
            child: MaterialApp(
              home: ClientFoodOrderingScreen(locationProvider: location),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('perto.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('food-social-search')));
      await tester.pumpAndSettle();
      expect(
        requests.map((request) => request.url.path),
        contains('/api/v1/stores/search'),
      );
      expect(
        requests
            .where((request) => request.url.path == '/api/v1/stores/search')
            .map((request) => request.url.queryParameters)
            .first['lat'],
        '-5.52',
      );
      expect(find.text('Pedir comida'), findsOneWidget);
      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/stores/search' &&
              request.url.queryParameters['type'] == 'food' &&
              request.url.host == Uri.parse(ApiConfig.storeApiBaseUrl).host,
        ),
        isTrue,
      );
      final initialSearch = requests.firstWhere(
        (request) => request.url.path == '/api/v1/stores/search',
      );
      expect(initialSearch.url.queryParameters['lat'], '-5.52');
      expect(initialSearch.url.queryParameters['lng'], '-47.48');

      await tester.enterText(find.byType(TextField), 'Smille Foods');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Restaurantes encontrados'), findsOneWidget);
      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/stores/search' &&
              request.url.queryParameters['q'] == 'Smille Foods',
        ),
        isTrue,
      );

      final restaurantName = find.descendant(
        of: find.byType(StoreDiscoveryListCard),
        matching: find.text('Smille Foods'),
      );
      await tester.scrollUntilVisible(
        restaurantName,
        350,
        scrollable: find.byType(Scrollable).first,
      );
      expect(restaurantName, findsOneWidget);
      expect(find.textContaining('2,5 km'), findsOneWidget);
      expect(find.byType(StoreDiscoveryListCard), findsOneWidget);
      await tester.tap(restaurantName);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/client/food-feed' &&
              request.url.queryParameters['placeId'] == 'store-1',
        ),
        isTrue,
      );
      expect(
        find.byKey(const ValueKey('restaurant-profile-name')),
        findsOneWidget,
      );
      expect(find.text('Pratos, vídeos e novidades'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => client);
    location.dispose();
    client.close();
  });

  testWidgets('finds dishes by text and opens the selected dish', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/api/v1/client/food-feed') {
        return http.Response(
          jsonEncode({'items': [], 'hasMore': false, 'nextOffset': 0}),
          200,
        );
      }
      if (request.url.path == '/api/v1/stores/search') {
        return http.Response('[]', 200);
      }
      if (request.url.path == '/api/v1/stores/food-products/search') {
        return http.Response(
          jsonEncode({
            'products': [
              {
                'product': {
                  'id': 'burger-1',
                  'name': 'X-tudo',
                  'description': 'Pão, carne e queijo',
                  'priceCents': 2500,
                  'category': 'Lanches',
                },
                'store': {
                  'id': 'store-1',
                  'slug': 'smille-foods',
                  'name': 'Smille Foods',
                  'type': 'food',
                  'deliveryEnabled': true,
                  'location': {
                    'address': 'Rua das Flores, 10',
                    'city': 'Imperatriz',
                    'state': 'MA',
                  },
                },
                'distanceKm': 2.5,
              },
            ],
            'hasMore': false,
            'nextOffset': 1,
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/stores/smille-foods/catalog') {
        return http.Response(
          jsonEncode({
            'storeId': 'store-1',
            'slug': 'smille-foods',
            'name': 'Smille Foods',
            'categories': [
              {'id': 'cat-1', 'name': 'Lanches', 'slug': 'lanches'},
            ],
            'products': [
              {
                'id': 'burger-1',
                'name': 'X-tudo',
                'description': 'Pão, carne e queijo',
                'priceCents': 2500,
                'categoryId': 'cat-1',
                'category': 'Lanches',
              },
            ],
            'services': [],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    final location = LocationProvider(
      currentPositionFetcher: () async => _position(-5.52, -47.48),
    );
    addTearDown(location.dispose);
    final illustrationClient = MockClient(
      (_) async => http.Response(jsonEncode({'images': []}), 200),
    );
    final illustrationService = DishIllustrationService(
      client: illustrationClient,
    );
    addTearDown(illustrationClient.close);

    await http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
          child: MaterialApp(
            home: ClientFoodOrderingScreen(
              locationProvider: location,
              illustrationService: illustrationService,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('food-social-search')));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate((widget) => widget is SegmentedButton<dynamic>),
        findsNothing,
      );
      expect(find.text('Buscar restaurante ou prato'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'X-tudo');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('X-tudo'), findsNWidgets(2));
      expect(find.textContaining('Smille Foods'), findsOneWidget);
      expect(find.text('R\$ 25,00'), findsOneWidget);
      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/stores/food-products/search' &&
              request.url.queryParameters['q'] == 'X-tudo' &&
              request.url.queryParameters['type'] == null,
        ),
        isTrue,
      );
      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/stores/search' &&
              request.url.queryParameters['q'] == 'X-tudo' &&
              request.url.queryParameters['type'] == 'food',
        ),
        isTrue,
      );

      expect(find.byType(FreshBuyerProductCard), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Ver prato'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Ver prato'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/stores/smille-foods/catalog',
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => client);
    client.close();
  });

  testWidgets('searches nearby medicine offers and adds one to the cart', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/api/v1/stores/search') {
        return http.Response('[]', 200);
      }
      if (request.url.path == '/api/v1/stores/pharmacy-products/search') {
        return http.Response(
          jsonEncode({
            'products': [
              {
                'product': {
                  'id': 'dipirona-1',
                  'name': 'Dipirona 500mg',
                  'description': 'Caixa com 10 comprimidos',
                  'priceCents': 1290,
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
            'hasMore': false,
            'nextOffset': 1,
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    final cart = StoreCart();
    addTearDown(cart.dispose);
    final illustrationClient = MockClient(
      (_) async => http.Response(jsonEncode({'images': []}), 200),
    );
    final illustrationService = DishIllustrationService(
      client: illustrationClient,
    );
    addTearDown(illustrationClient.close);
    final location = LocationProvider(
      currentPositionFetcher: () async => throw Exception('GPS indisponível'),
    );
    addTearDown(location.dispose);

    await http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
          child: ChangeNotifierProvider.value(
            value: cart,
            child: MaterialApp(
              home: PharmacyScreen(
                locationProvider: location,
                illustrationService: illustrationService,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pedir remédio'), findsWidgets);
      await tester.enterText(find.byType(TextField), 'Dipirona');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('Dipirona 500mg'), findsOneWidget);
      expect(find.textContaining('Farmácia Central'), findsOneWidget);
      expect(find.text('R\$ 12,90'), findsOneWidget);
      expect(find.byType(FreshBuyerProductCard), findsOneWidget);
      expect(find.byType(StorefrontProductImage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('category-fallback-pharmacy')),
        findsOneWidget,
      );
      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/stores/pharmacy-products/search' &&
              request.url.queryParameters['q'] == 'Dipirona' &&
              request.url.host == Uri.parse(ApiConfig.storeApiBaseUrl).host,
        ),
        isTrue,
      );

      await tester.ensureVisible(find.byTooltip('Adicionar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Adicionar'));
      await tester.pumpAndSettle();
      expect(cart.itemCount, 1);
      expect(find.text('Medicamento adicionado à cesta.'), findsOneWidget);
      expect(find.text('Ver sacola · 1 item'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, () => client);
    client.close();
  });

  testWidgets('shows nearby pharmacies before a medicine search', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/api/v1/stores/search') {
        return http.Response(
          jsonEncode([
            {
              'id': 'pharmacy-1',
              'slug': 'teste-farmacia-centro',
              'name': 'TESTE - Farma Centro',
              'type': 'pharmacy',
              'status': 'active',
              'distanceKm': 1.2,
              'location': {
                'address': 'Ponto fictício de teste - Centro',
                'neighborhood': 'Centro',
                'city': 'Imperatriz',
                'state': 'MA',
              },
            },
          ]),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    final location = LocationProvider(
      currentPositionFetcher: () async => throw Exception('GPS indisponível'),
    );
    addTearDown(location.dispose);
    final cart = StoreCart();
    addTearDown(cart.dispose);

    await http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
          child: ChangeNotifierProvider.value(
            value: cart,
            child: MaterialApp(
              home: PharmacyScreen(locationProvider: location),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Farmácias próximas'), findsOneWidget);
      expect(find.text('Medicamentos e farmácias'), findsOneWidget);
      expect(
        Theme.of(
          tester.element(find.text('Farmácias próximas')),
        ).colorScheme.primary,
        AppAppearance.freshBuyerPharmacyAction,
      );
      expect(find.text('TESTE - Farma Centro'), findsOneWidget);
      expect(find.textContaining('1,2 km'), findsOneWidget);
      expect(find.textContaining('Centro • Imperatriz'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('store-discovery-card-pharmacy-1')).first,
        findsOneWidget,
      );
      final request = requests.singleWhere(
        (request) => request.url.path == '/api/v1/stores/search',
      );
      expect(request.url.queryParameters['type'], 'pharmacy');
      expect(request.url.queryParameters['radiusKm'], '20.0');
      expect(request.url.queryParameters['lat'], '-5.5266');
      expect(tester.takeException(), isNull);
    }, () => client);
    client.close();
  });

  testWidgets('keeps empty results hidden until pharmacy searches finish', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final nearbyResponse = Completer<http.Response>();
    final productResponse = Completer<http.Response>();
    final client = MockClient((request) {
      if (request.url.path == '/api/v1/stores/search') {
        return nearbyResponse.future;
      }
      if (request.url.path == '/api/v1/stores/pharmacy-products/search') {
        return productResponse.future;
      }
      return Future.value(http.Response('{}', 404));
    });
    final location = LocationProvider(
      currentPositionFetcher: () async => throw Exception('GPS indisponível'),
    );
    addTearDown(location.dispose);
    addTearDown(client.close);
    final cart = StoreCart();
    addTearDown(cart.dispose);

    await http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
          child: ChangeNotifierProvider.value(
            value: cart,
            child: MaterialApp(
              home: PharmacyScreen(locationProvider: location),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(StoreListingCardSkeleton), findsNWidgets(2));
      expect(
        find.text(
          'Nenhuma farmácia encontrada em até 20 km da sua localização.',
        ),
        findsNothing,
      );

      nearbyResponse.complete(http.Response('[]', 200));
      await tester.pumpAndSettle();
      expect(find.text('Farmácias próximas'), findsNothing);
      expect(
        find.text(
          'Nenhuma farmácia encontrada em até 20 km da sua localização.',
        ),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField), 'Dipirona');
      await tester.pump();
      expect(find.byType(ProductCardSkeleton), findsNWidgets(2));
      expect(
        find.text('Nenhum medicamento encontrado em farmácias próximas.'),
        findsNothing,
      );

      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      productResponse.complete(
        http.Response(
          jsonEncode({'products': [], 'hasMore': false, 'nextOffset': 0}),
          200,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        find.text('Nenhum medicamento encontrado em farmácias próximas.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }, () => client);
  });

  testWidgets('refreshes medicine results after moving to another area', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/api/v1/stores/search') {
        return http.Response('[]', 200);
      }
      if (request.url.path == '/api/v1/stores/pharmacy-products/search') {
        return http.Response(
          jsonEncode({'products': [], 'hasMore': false, 'nextOffset': 0}),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    final cart = StoreCart();
    addTearDown(cart.dispose);
    var position = _position(-5.5266, -47.4777);
    final location = LocationProvider(
      currentPositionFetcher: () async => position,
      permissionFetcher: () async => LocationPermission.whileInUse,
    );
    addTearDown(location.dispose);

    await http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
          child: ChangeNotifierProvider.value(
            value: cart,
            child: MaterialApp(
              home: PharmacyScreen(locationProvider: location),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Dipirona');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(
        requests
            .where(
              (request) =>
                  request.url.path == '/api/v1/stores/pharmacy-products/search',
            )
            .length,
        1,
      );
      expect(requests.last.url.queryParameters['lat'], '-5.5266');

      position = _position(-5.54, -47.48);
      await location.getCurrentPosition();
      await tester.pumpAndSettle();

      expect(
        requests
            .where(
              (request) =>
                  request.url.path == '/api/v1/stores/pharmacy-products/search',
            )
            .length,
        2,
      );
      expect(requests.last.url.queryParameters['lat'], '-5.54');
    }, () => client);
    client.close();
  });
}

Position _position(double latitude, double longitude) => Position(
  latitude: latitude,
  longitude: longitude,
  timestamp: DateTime.utc(2026, 11, 15),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);
