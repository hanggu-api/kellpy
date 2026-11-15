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
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/screens/client/client_food_ordering_screen.dart';
import 'package:flowai/screens/client/pharmacy_screen.dart';

void main() {
  testWidgets('lists Cloudflare food stores and opens their catalog', (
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
            child: const MaterialApp(home: ClientFoodOrderingScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pedir comida'), findsOneWidget);
      expect(find.text('Smille Foods'), findsOneWidget);
      expect(find.text('2,5 km'), findsOneWidget);
      expect(find.text('Ver cardápio'), findsOneWidget);
      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/stores/search' &&
              request.url.queryParameters['type'] == 'food' &&
              request.url.host == Uri.parse(ApiConfig.storeApiBaseUrl).host,
        ),
        isTrue,
      );

      await tester.ensureVisible(find.text('Smille Foods'));
      await tester.tap(find.text('Smille Foods').first);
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
      await tester.scrollUntilVisible(
        find.text('X-tudo'),
        400,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('X-tudo'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 4));
    }, () => client);
    client.close();
  });

  testWidgets('searches nearby medicine offers and adds one to the cart', (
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
              home: PharmacyScreen(locationProvider: location),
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
      expect(find.text('Farmácia Central'), findsOneWidget);
      expect(find.text('R\$ 12,90'), findsOneWidget);
      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/stores/pharmacy-products/search' &&
              request.url.queryParameters['q'] == 'Dipirona' &&
              request.url.host == Uri.parse(ApiConfig.storeApiBaseUrl).host,
        ),
        isTrue,
      );

      await tester.tap(find.text('Adicionar'));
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
      expect(find.text('TESTE - Farma Centro'), findsOneWidget);
      expect(find.text('1,2 km • Centro • Imperatriz'), findsOneWidget);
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
