import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/screens/client/client_explore_screen.dart';
import 'package:flowai/models/store.dart';
import 'package:flowai/providers/location_provider.dart';
import 'package:flowai/services/store_service.dart';

void main() {
  testWidgets('uses the supplied Smille and Vitta Farma store images', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final service = StoreService(
      client: MockClient((_) async {
        return http.Response(
          jsonEncode([
            {
              'id': 'smille',
              'slug': 'restaurant-smille-01',
              'name': 'Restaurante Smille Foods',
              'type': 'food',
              'heroImage': '/uploads/stores/smille.png',
              'location': {'address': 'Centro'},
            },
            {
              'id': 'vitta-farma',
              'slug': 'pharmacy-01',
              'name': 'VITTA FARMA POPULAR - FARMÁCIA 24HS',
              'type': 'pharmacy',
              'heroImage': '/uploads/stores/vitta.png',
              'location': {'address': 'Centro'},
            },
          ]),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClientStoreDiscoverySection(storeService: service),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final smilleImage = tester.widget<Image>(
      find.byKey(const ValueKey('assets/icon/smille')),
    );
    final vittaImage = tester.widget<Image>(
      find.byKey(const ValueKey('assets/icon/vittafarma')),
    );
    expect(smilleImage.image, isA<AssetImage>());
    expect((smilleImage.image as AssetImage).assetName, 'assets/icon/smille');
    expect(vittaImage.image, isA<AssetImage>());
    expect(
      (vittaImage.image as AssetImage).assetName,
      'assets/icon/vittafarma',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('filters home cards by category and aligns their bottoms', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        final pharmacyStores = [
          {
            'id': 'pharmacy-1',
            'slug': 'farmacia-centro',
            'name': 'Farmácia Centro',
            'type': 'pharmacy',
            'location': {'address': 'Centro'},
          },
          {
            'id': 'pharmacy-2',
            'slug': 'farmacia-vila',
            'name': 'Farmácia da Vila',
            'type': 'pharmacy',
            'ratingAvg': 4.8,
            'ratingCount': 12,
            'location': {'address': 'Vila Nova'},
          },
        ];
        return http.Response(
          jsonEncode(
            request.url.queryParameters['type'] == 'pharmacy'
                ? pharmacyStores
                : [
                    {
                      'id': 'market-1',
                      'slug': 'mercado-central',
                      'name': 'Mercado Central',
                      'type': 'market',
                      'location': {'address': 'Centro'},
                    },
                  ],
          ),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClientStoreDiscoverySection(storeService: service),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mercado Central'), findsOneWidget);

    await tester.tap(find.text('Farmácias'));
    await tester.pumpAndSettle();

    expect(requests.last.url.queryParameters['type'], 'pharmacy');
    expect(find.text('Farmácia Centro'), findsOneWidget);
    expect(find.text('Farmácia da Vila'), findsOneWidget);
    expect(find.text('Mercado Central'), findsNothing);

    final firstCard = find.byKey(
      const ValueKey('store-discovery-card-pharmacy-1'),
    );
    final secondCard = find.byKey(
      const ValueKey('store-discovery-card-pharmacy-2'),
    );
    expect(tester.getRect(firstCard).height, tester.getRect(secondCard).height);
    final firstDetails = find.descendant(
      of: firstCard,
      matching: find.byType(OutlinedButton),
    );
    final secondDetails = find.descendant(
      of: secondCard,
      matching: find.byType(OutlinedButton),
    );
    final firstRideButton = find.descendant(
      of: firstCard,
      matching: find.byType(FilledButton),
    );
    final secondRideButton = find.descendant(
      of: secondCard,
      matching: find.byType(FilledButton),
    );
    expect(
      tester.getRect(firstDetails).bottom,
      tester.getRect(secondDetails).bottom,
    );
    expect(
      tester.getRect(firstRideButton).bottom,
      tester.getRect(secondRideButton).bottom,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('includes inactive places from the selected home category', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        final places = request.url.queryParameters['type'] == 'pet'
            ? [
                {
                  'id': 'inactive-petshop',
                  'slug': 'pet-shop-do-bairro',
                  'name': 'Pet Shop do Bairro',
                  'type': 'pet',
                  'status': 'inactive',
                  'distanceKm': 2.4,
                  'location': {'address': 'Centro'},
                },
              ]
            : const [];
        return http.Response(
          jsonEncode({
            'places': places,
            'hasMore': false,
            'nextOffset': places.length,
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClientStoreDiscoverySection(
            includeAllPlaces: true,
            storeService: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pet Shops'));
    await tester.pumpAndSettle();

    expect(requests.last.url.path, '/api/v1/places/explore');
    expect(requests.last.url.queryParameters['type'], 'pet');
    expect(find.text('Pet Shop do Bairro'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('filters the listing by beauty and aesthetics', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({'places': const [], 'hasMore': false, 'nextOffset': 0}),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClientStoreDiscoverySection(
            includeAllPlaces: true,
            storeService: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beleza e estética'));
    await tester.pumpAndSettle();

    expect(requests.last.url.path, '/api/v1/places/explore');
    expect(requests.last.url.queryParameters['type'], 'beauty');
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders Cloudflare stores and opens the store profile', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        final store = {
          'id': 'store-1',
          'slug': 'loja-central',
          'name': 'Loja Central',
          'type': 'market',
          'ratingAvg': 4.8,
          'ratingCount': 12,
          'deliveryEnabled': true,
          'location': {
            'address': 'Centro',
            'city': 'Imperatriz',
            'state': 'MA',
          },
        };
        final otherStore = {
          ...store,
          'id': 'store-2',
          'slug': 'outra-loja',
          'name': 'Outra Loja',
        };
        return http.Response(
          jsonEncode(
            request.url.path == '/api/v1/places/explore'
                ? {
                    'places': [store, otherStore],
                    'hasMore': false,
                    'nextOffset': 2,
                  }
                : [store, otherStore],
          ),
          200,
        );
      }),
    );
    StoreData? requestedRideTo;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: ClientStoreDiscoverySection(
              storeService: service,
              onRequestRide: (store) => requestedRideTo = store,
            ),
          ),
        ),
        GoRoute(
          path: '/client/explore',
          builder: (_, _) => ClientExploreScreen(storeService: service),
        ),
        GoRoute(
          path: '/loja/:slug',
          builder: (_, state) {
            final store = state.extra as StoreData?;
            return Scaffold(
              body: Text(
                'Perfil ${store?.name ?? state.pathParameters['slug']}',
              ),
            );
          },
        ),
      ],
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => LocationProvider(),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Explore por categorias'), findsOneWidget);
    expect(find.text('Descubra perto de você'), findsOneWidget);
    expect(find.text('Loja Central'), findsOneWidget);
    expect(find.text('4,8 (12 avaliações)'), findsNWidgets(2));
    expect(find.text('Ativo'), findsNWidgets(2));
    await tester.tap(find.text('Farmácias'));
    await tester.pumpAndSettle();
    expect(requests.last.url.queryParameters['type'], 'pharmacy');
    await tester.tap(find.byTooltip('Favoritos indisponíveis').first);
    await tester.pump();
    expect(
      find.text('Favoritos de estabelecimentos ainda não estão disponíveis.'),
      findsOneWidget,
    );
    expect(find.text('Perfil loja-central'), findsNothing);
    await tester.tap(find.text('Ver todas'));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/client/explore');
    expect(find.byType(ClientExploreScreen), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver mais'));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/client/explore');
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ir até lá').first);
    expect(requestedRideTo?.slug, 'loja-central');
    await tester.tap(find.text('Loja Central'));
    await tester.pumpAndSettle();
    expect(find.text('Perfil Loja Central'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    final otherStoreCard = find.text('Outra Loja');
    await tester.ensureVisible(otherStoreCard);
    await tester.tap(otherStoreCard);
    await tester.pumpAndSettle();
    expect(find.text('Perfil Outra Loja'), findsOneWidget);

    router.dispose();
  });

  testWidgets('requests a ride to an Explore store with its full address', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final service = StoreService(
      client: MockClient((request) async {
        return http.Response(
          jsonEncode({
            'places': [
              {
                'id': 'place-1',
                'slug': 'loja-central',
                'name': 'Loja Central',
                'type': 'market',
                'status': 'inactive',
                'location': {
                  'lat': -5.526,
                  'lng': -47.478,
                  'address': 'Avenida Pedro Neiva de Santana',
                  'neighborhood': 'Centro',
                  'city': 'Imperatriz',
                  'state': 'MA',
                },
              },
            ],
            'hasMore': false,
            'nextOffset': 1,
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);
    final router = GoRouter(
      initialLocation: '/client/explore',
      routes: [
        GoRoute(
          path: '/client/explore',
          builder: (_, _) => ClientExploreScreen(storeService: service),
        ),
        GoRoute(
          path: '/client/home',
          builder: (_, state) => Scaffold(
            body: Text(state.uri.queryParameters['rideAddress'] ?? ''),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => LocationProvider(),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('request-ride-place-1')));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, '/client/home');
    expect(router.state.uri.queryParameters['rideRequest'], 'carro');
    expect(router.state.uri.queryParameters['rideLat'], '-5.526');
    expect(router.state.uri.queryParameters['rideLng'], '-47.478');
    expect(
      router.state.uri.queryParameters['rideAddress'],
      'Loja Central, Avenida Pedro Neiva de Santana, Centro, Imperatriz, MA',
    );
    expect(
      find.text(
        'Loja Central, Avenida Pedro Neiva de Santana, Centro, Imperatriz, MA',
      ),
      findsOneWidget,
    );

    router.dispose();
  });

  testWidgets('reloads stores when location changes during initial loading', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final initialResponse = Completer<http.Response>();
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.queryParameters.containsKey('lat')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'nearby-store',
                'slug': 'loja-proxima',
                'name': 'Loja próxima',
                'type': 'market',
                'location': {'address': 'Centro'},
              },
            ]),
            200,
          );
        }
        return initialResponse.future;
      }),
    );
    addTearDown(service.dispose);

    double? latitude;
    late VoidCallback updateLocation;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => StatefulBuilder(
            builder: (context, setState) {
              updateLocation = () => setState(() => latitude = -5.5);
              return Scaffold(
                body: ClientStoreDiscoverySection(
                  lat: latitude,
                  lng: latitude == null ? null : -47.4,
                  storeService: service,
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(requests, hasLength(1));

    updateLocation();
    await tester.pump();
    await tester.pumpAndSettle();

    expect(requests, hasLength(2));
    expect(requests.last.url.queryParameters['lat'], '-5.5');
    expect(find.text('Loja próxima'), findsOneWidget);

    initialResponse.complete(
      http.Response(
        jsonEncode([
          {
            'id': 'old-store',
            'slug': 'loja-antiga',
            'name': 'Loja da busca anterior',
            'type': 'market',
            'location': {'address': 'Outro bairro'},
          },
        ]),
        200,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Loja próxima'), findsOneWidget);
    expect(find.text('Loja da busca anterior'), findsNothing);
  });

  testWidgets('refreshes nearby stores after meaningful movement', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('[]', 200);
      }),
    );
    addTearDown(service.dispose);

    var latitude = -5.5;
    late StateSetter updateLocation;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            updateLocation = setState;
            return Scaffold(
              body: ClientStoreDiscoverySection(
                lat: latitude,
                lng: -47.4,
                storeService: service,
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));

    updateLocation(() => latitude = -5.501);
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));

    updateLocation(() => latitude = -5.506);
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    expect(requests.last.url.queryParameters['lat'], '-5.506');
  });
}
