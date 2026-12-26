import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/screens/client/client_explore_screen.dart';
import 'package:flowai/models/store.dart';
import 'package:flowai/models/user_model.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/providers/location_provider.dart';
import 'package:flowai/providers/service_provider.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/widgets/osm_map.dart';
import 'package:flowai/widgets/remote_asset_image.dart';

class _ClientAuthProvider extends AuthProvider {
  @override
  User? get user => User(
    id: 'client-1',
    name: 'Cliente',
    role: 'CLIENT',
    active: true,
    createdAt: DateTime(2026),
  );
}

void main() {
  testWidgets('fixed food discovery requests only restaurant profiles', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'places': [
              {
                'id': 'restaurant-1',
                'slug': 'smille-foods',
                'name': 'Restaurante Smille Foods',
                'type': 'food',
                'distanceKm': 1.2,
                'deliveryEnabled': true,
                'location': {
                  'lat': -5.52,
                  'lng': -47.48,
                  'address': 'Centro',
                  'city': 'Imperatriz',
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

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClientStoreDiscoverySection(
            lat: -5.52,
            lng: -47.48,
            expanded: true,
            includeAllPlaces: true,
            onlyStoreType: 'food',
            storeService: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      requests.any(
        (request) =>
            request.url.path == '/api/v1/places/explore' &&
            request.url.queryParameters['type'] == 'food',
      ),
      isTrue,
    );
    expect(find.text('Restaurante Smille Foods'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('store-discovery-card-restaurant-1')),
      findsOneWidget,
    );
    expect(find.text('Buscar restaurante, prato ou bebida'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('client-explore-category-scroll')),
      findsNothing,
    );
    expect(find.text('Pratos para descobrir'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps home services paused for 2s after scrolling', (
    tester,
  ) async {
    final places = List.generate(
      20,
      (index) => {
        'id': 'scroll-store-$index',
        'slug': 'scroll-store-$index',
        'name': 'Loja $index',
        'type': 'market',
        'location': {'lat': -5.52, 'lng': -47.48, 'address': 'Centro'},
      },
    );
    final service = StoreService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'places': places,
            'hasMore': false,
            'nextOffset': places.length,
          }),
          200,
        ),
      ),
    );
    addTearDown(service.dispose);
    final homeScrollController = ScrollController();
    addTearDown(homeScrollController.dispose);
    final activityChanges = <bool>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClientStoreDiscoverySection(
            lat: -5.52,
            lng: -47.48,
            includeAllPlaces: true,
            storeService: service,
            homeMapHeader: const SizedBox(height: 180),
            homeScrollController: homeScrollController,
            onHomeScrollActivityChanged: activityChanges.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    homeScrollController.jumpTo(80);
    await tester.pump();

    expect(activityChanges, [true]);
    await tester.pump(const Duration(milliseconds: 199));
    expect(activityChanges, [true]);
    await tester.pump(const Duration(milliseconds: 1));
    expect(activityChanges, [true]);
    await tester.pump(const Duration(milliseconds: 1799));
    expect(activityChanges, [true]);
    await tester.pump(const Duration(milliseconds: 1));
    expect(activityChanges, [true, false]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('hides the open indicator when no business hours are known', (
    tester,
  ) async {
    final stores = [
      StoreData.fromJson({
        'id': 'unknown-list',
        'name': 'Loja sem horário',
        'type': 'generic',
        'status': 'active',
        'openNow': true,
        'location': {'lat': -5.52, 'lng': -47.48},
      }),
      StoreData.fromJson({
        'id': 'unknown-grid',
        'name': 'Mercado sem horário',
        'type': 'generic',
        'status': 'active',
        'openNow': true,
        'location': {'lat': -5.52, 'lng': -47.48},
      }),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              StoreDiscoveryCard(store: stores[0]),
              SizedBox(
                height: 210,
                child: StoreDiscoveryCard(store: stores[1], homeList: false),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final statusDots = find.byWidgetPredicate((widget) {
      if (widget is! Container || widget.decoration is! BoxDecoration) {
        return false;
      }
      final decoration = widget.decoration! as BoxDecoration;
      return decoration.shape == BoxShape.circle &&
          (decoration.color == const Color(0xFF1DB56A) ||
              decoration.color == const Color(0xFFE53935));
    });

    expect(statusDots, findsNothing);
    expect(find.text('Aberta'), findsNothing);
    expect(find.text('Fechada'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uses the saved schedule for the circular status indicators', (
    tester,
  ) async {
    final stores = [
      StoreData.fromJson({
        'id': 'fuma-list',
        'name': 'Fuma Foods',
        'type': 'food',
        'status': 'active',
        'openingHours': ['Mo-Su 00:00-00:00'],
        'openNow': false,
        'location': {'lat': -5.52, 'lng': -47.48},
      }),
      StoreData.fromJson({
        'id': 'fuma-grid',
        'name': 'Fuma Foods',
        'type': 'food',
        'status': 'active',
        'openingHours': ['Mo-Su 00:00-00:00'],
        'openNow': false,
        'location': {'lat': -5.52, 'lng': -47.48},
      }),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              StoreDiscoveryCard(
                store: stores[0],
                now: DateTime(2026, 10, 20, 12, 22),
              ),
              SizedBox(
                height: 210,
                child: StoreDiscoveryCard(
                  store: stores[1],
                  homeList: false,
                  now: DateTime(2026, 10, 20, 12, 22),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final greenDots = find.byWidgetPredicate((widget) {
      if (widget is! Container || widget.decoration is! BoxDecoration) {
        return false;
      }
      final decoration = widget.decoration! as BoxDecoration;
      return decoration.shape == BoxShape.circle &&
          decoration.color == const Color(0xFF1DB56A);
    });
    final redDots = find.byWidgetPredicate((widget) {
      if (widget is! Container || widget.decoration is! BoxDecoration) {
        return false;
      }
      final decoration = widget.decoration! as BoxDecoration;
      return decoration.shape == BoxShape.circle &&
          decoration.color == const Color(0xFFE53935);
    });

    expect(greenDots, findsNWidgets(2));
    expect(redDots, findsNothing);
    expect(find.text('Aberta'), findsNWidgets(2));
    expect(find.text('Fechada'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('restaurant card taps and details open that restaurant feed', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final service = StoreService(
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'places': [
              {
                'id': 'restaurant-1',
                'slug': 'smille-foods',
                'name': 'Restaurante Smille Foods',
                'type': 'food',
                'location': {'lat': -5.52, 'lng': -47.48},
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
      initialLocation: '/client/food',
      routes: [
        GoRoute(
          path: '/client/food',
          builder: (_, _) => Scaffold(
            body: ClientStoreDiscoverySection(
              lat: -5.52,
              lng: -47.48,
              expanded: true,
              includeAllPlaces: true,
              onlyStoreType: 'food',
              storeService: service,
            ),
          ),
        ),
        GoRoute(
          path: '/client/food-feed/:placeId',
          builder: (_, state) =>
              Scaffold(body: Text('Feed ${state.pathParameters['placeId']}')),
        ),
        GoRoute(
          path: '/loja/:slug',
          builder: (_, _) => const Scaffold(body: Text('Storefront')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Restaurante Smille Foods'));
    await tester.pumpAndSettle();
    expect(find.text('Feed restaurant-1'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ver detalhes'));
    await tester.tap(find.text('Ver detalhes'));
    await tester.pumpAndSettle();
    expect(find.text('Feed restaurant-1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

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

    final smilleImage = tester.widget<RemoteAssetImage>(
      find.byKey(const ValueKey('assets/icon/icone2/smille.webp')),
    );
    final vittaImage = tester.widget<RemoteAssetImage>(
      find.byKey(const ValueKey('assets/icon/icone2/vittafarma.webp')),
    );
    expect(smilleImage.assetPath, 'assets/icon/icone2/smille.webp');
    expect(vittaImage.assetPath, 'assets/icon/icone2/vittafarma.webp');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'uses the beauty category cover when a compact card has no photo',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final service = StoreService(
        client: MockClient((_) async {
          return http.Response(
            jsonEncode([
              {
                'id': 'beauty-salon-1',
                'slug': 'salao-do-bairro',
                'name': 'Salão do Bairro',
                'type': 'beauty_salon',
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

      final image = tester.widget<RemoteAssetImage>(
        find.byKey(const ValueKey('store-category-photo-Beleza e estética')),
      );
      expect(image.assetPath, 'assets/capa/sala_beleza.webp');
    },
  );

  testWidgets('places home actions between categories and nearby places', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final service = StoreService(
      client: MockClient((_) async => http.Response(jsonEncode([]), 200)),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClientStoreDiscoverySection(
            storeService: service,
            afterCategoryCards: const SizedBox(
              key: ValueKey('home-quick-actions'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final categories = tester.getRect(find.text('Explore por categorias'));
    final actions = tester.getRect(
      find.byKey(const ValueKey('home-quick-actions')),
    );
    final nearby = tester.getRect(find.text('Descubra perto de você'));
    expect(actions.top, greaterThan(categories.bottom));
    expect(actions.top, lessThan(nearby.top));
  });

  testWidgets('pins the same search and category bar while scrolling', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final pageController = ScrollController();
    addTearDown(pageController.dispose);
    final service = StoreService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({'places': [], 'hasMore': false, 'nextOffset': 0}),
          200,
        ),
      ),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            controller: pageController,
            child: Column(
              children: [
                const SizedBox(height: 240),
                ClientStoreDiscoverySection(
                  includeAllPlaces: true,
                  storeService: service,
                  homeScrollController: pageController,
                ),
                const SizedBox(height: 600),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final stickyMenu = find.byKey(
      const ValueKey('client-home-sticky-category-menu'),
    );
    expect(stickyMenu, findsNothing);
    pageController.jumpTo(280);
    await tester.pumpAndSettle();

    expect(stickyMenu, findsOneWidget);
    expect(
      find.descendant(
        of: stickyMenu,
        matching: find.byKey(
          const ValueKey('client-home-sticky-search-button'),
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: stickyMenu, matching: find.text('Todos')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: stickyMenu,
        matching: find.byIcon(Icons.grid_view_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: stickyMenu, matching: find.text('Farmácias')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('client-home-sticky-search-button')),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: stickyMenu,
        matching: find.byKey(const ValueKey('client-explore-search-field')),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('client-home-sticky-search-button')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('client-explore-close-search')));
    await tester.pumpAndSettle();

    pageController.jumpTo(0);
    await tester.pumpAndSettle();
    expect(stickyMenu, findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('client-home-category-cards')),
        matching: find.byType(Icon),
      ),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('deduplicates repeated store IDs before building cards', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final service = StoreService(
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'places': [
              {
                'id': 'repeated-store',
                'slug': 'repeated-store',
                'name': 'Loja repetida',
                'type': 'market',
                'location': {'address': 'Centro'},
              },
              {
                'id': 'repeated-store',
                'slug': 'repeated-store',
                'name': 'Loja repetida',
                'type': 'market',
                'location': {'address': 'Centro'},
              },
            ],
            'hasMore': false,
            'nextOffset': 2,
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

    expect(
      find.byKey(const ValueKey('store-discovery-card-repeated-store')),
      findsOneWidget,
    );
    expect(find.text('Loja repetida'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('handles a Home scroll controller attached to multiple views', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final pageController = ScrollController();
    addTearDown(pageController.dispose);
    final service = StoreService(
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({'places': <Object>[], 'hasMore': false, 'nextOffset': 0}),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  controller: pageController,
                  child: Column(
                    children: [
                      ClientStoreDiscoverySection(
                        includeAllPlaces: true,
                        storeService: service,
                        homeScrollController: pageController,
                      ),
                      const SizedBox(height: 800),
                    ],
                  ),
                ),
              ),
              SizedBox(
                height: 100,
                child: SingleChildScrollView(
                  controller: pageController,
                  child: const SizedBox(height: 300),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(pageController.positions.length, 2);
    pageController.positions.first.jumpTo(5);
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('loads more category cards as the page scrolls', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final pageController = ScrollController();
    addTearDown(pageController.dispose);
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        final offset =
            int.tryParse(request.url.queryParameters['offset'] ?? '') ?? 0;
        final isBeauty = request.url.queryParameters['type'] == 'beauty';
        final limit =
            int.tryParse(request.url.queryParameters['limit'] ?? '') ?? 50;
        final places = isBeauty
            ? List.generate(
                (100 - offset).clamp(0, limit),
                (index) => {
                  'id': 'beauty-${offset + index}',
                  'slug': 'beauty-${offset + index}',
                  'name': 'Salão ${offset + index}',
                  'type': 'beauty',
                  'location': {'address': 'Centro'},
                },
              )
            : const [];
        final nextOffset = isBeauty ? offset + places.length : 0;
        return http.Response(
          jsonEncode({
            'places': places,
            'hasMore': isBeauty && nextOffset < 100,
            'nextOffset': nextOffset,
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            controller: pageController,
            child: ClientStoreDiscoverySection(
              includeAllPlaces: true,
              storeService: service,
              homeScrollController: pageController,
              afterCategoryCards: const SizedBox(
                key: ValueKey('home-quick-actions'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beleza e estética'));
    await tester.pumpAndSettle();

    expect(requests.last.url.queryParameters['type'], 'beauty');
    expect(requests.last.url.queryParameters['limit'], '50');
    expect(requests, hasLength(2));
    expect(find.byKey(const ValueKey('home-quick-actions')), findsNothing);
    expect(find.text('Descubra perto de você'), findsNothing);
    expect(find.text('Carregar mais locais'), findsNothing);
    final cards = List.generate(
      100,
      (index) => find.byKey(ValueKey('store-discovery-card-beauty-$index')),
    );

    final firstCard = tester.getRect(cards[0]);
    final secondCard = tester.getRect(cards[1]);
    expect(firstCard.left, closeTo(secondCard.left, 0.1));
    expect(firstCard.width, closeTo(secondCard.width, 0.1));
    expect(firstCard.bottom, lessThan(secondCard.top));

    pageController.jumpTo(pageController.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('client-home-sticky-category-menu')),
      findsOneWidget,
    );
    expect(requests.last.url.queryParameters['offset'], '50');
    expect(requests.last.url.queryParameters['limit'], '50');
    expect(cards.last, findsOneWidget);

    pageController.jumpTo(pageController.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(requests.last.url.queryParameters['offset'], '50');
    expect(find.text('Carregar mais locais'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the visible store anchored after category filtering', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final pageController = ScrollController();
    addTearDown(pageController.dispose);
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        final isPharmacy = request.url.queryParameters['type'] == 'pharmacy';
        final places = isPharmacy
            ? [
                for (var index = 0; index < 6; index++)
                  {
                    'id': 'filtered-$index',
                    'slug': 'filtered-$index',
                    'name': 'Farmácia filtrada $index',
                    'type': 'pharmacy',
                    'location': {'address': 'Centro'},
                  },
                {
                  'id': 'anchor-store',
                  'slug': 'anchor-store',
                  'name': 'Farmácia âncora',
                  'type': 'pharmacy',
                  'location': {'address': 'Centro'},
                },
                for (var index = 6; index < 11; index++)
                  {
                    'id': 'filtered-$index',
                    'slug': 'filtered-$index',
                    'name': 'Farmácia filtrada $index',
                    'type': 'pharmacy',
                    'location': {'address': 'Centro'},
                  },
              ]
            : [
                for (var index = 0; index < 12; index++)
                  {
                    'id': index == 3 ? 'anchor-store' : 'general-$index',
                    'slug': 'general-$index',
                    'name': index == 3
                        ? 'Farmácia âncora'
                        : 'Local geral $index',
                    'type': index == 3 ? 'pharmacy' : 'market',
                    'location': {'address': 'Centro'},
                  },
              ];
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
          body: SingleChildScrollView(
            controller: pageController,
            child: Column(
              children: [
                const SizedBox(height: 240),
                ClientStoreDiscoverySection(
                  includeAllPlaces: true,
                  storeService: service,
                  homeScrollController: pageController,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final anchorCard = find.byKey(
      const ValueKey('store-discovery-card-anchor-store'),
    );
    final initialAnchor = tester.getRect(anchorCard);
    pageController.jumpTo(pageController.offset + initialAnchor.top - 1);
    await tester.pumpAndSettle();
    expect(tester.getRect(anchorCard).top, closeTo(1, 1));
    expect(
      tester
          .getRect(find.byKey(const ValueKey('store-discovery-card-general-2')))
          .bottom,
      lessThan(0),
    );
    expect(
      find.byKey(const ValueKey('client-home-sticky-pharmacy')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('client-home-sticky-pharmacy')));
    await tester.pumpAndSettle();

    expect(requests.last.url.queryParameters['type'], 'pharmacy');
    expect(find.text('Farmácia filtrada 0'), findsOneWidget);
    expect(anchorCard, findsOneWidget);
    expect(tester.getRect(anchorCard).top, closeTo(1, 1));
    expect(tester.getRect(anchorCard).bottom, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('loads more unfiltered Home places as the page scrolls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final pageController = ScrollController();
    addTearDown(pageController.dispose);
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        final offset =
            int.tryParse(request.url.queryParameters['offset'] ?? '') ?? 0;
        final limit =
            int.tryParse(request.url.queryParameters['limit'] ?? '') ?? 50;
        final places = List.generate(
          (100 - offset).clamp(0, limit),
          (index) => {
            'id': 'general-${offset + index}',
            'slug': 'general-${offset + index}',
            'name': 'Local geral ${offset + index}',
            'type': 'market',
            'location': {'address': 'Centro'},
          },
        );
        final nextOffset = offset + places.length;
        return http.Response(
          jsonEncode({
            'places': places,
            'hasMore': nextOffset < 100,
            'nextOffset': nextOffset,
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
            homeMapHeader: const SizedBox(height: 240),
            includeAllPlaces: true,
            showExploreFiltersInHome: true,
            storeService: service,
            homeScrollController: pageController,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(requests.first.url.queryParameters['type'], isNull);
    expect(requests.first.url.queryParameters['limit'], '50');
    expect(requests, hasLength(1));
    expect(
      find.byKey(const ValueKey('home-discovery-store-list')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<CustomScrollView>(find.byType(CustomScrollView).first)
          .physics,
      isA<BouncingScrollPhysics>(),
    );
    expect(find.text('Descubra perto de você'), findsNothing);
    expect(find.text('Buscar'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('client-explore-category-scroll')),
      findsOneWidget,
    );
    expect(find.text('Explore por categorias'), findsOneWidget);
    expect(find.text('Local geral 0'), findsOneWidget);
    expect(find.text('Local geral 50'), findsNothing);
    final firstStore = tester.getRect(
      find.byKey(const ValueKey('store-discovery-card-general-0')),
    );
    final firstStoreFinder = find.byKey(
      const ValueKey('store-discovery-card-general-0'),
    );
    final secondStore = tester.getRect(
      find.byKey(const ValueKey('store-discovery-card-general-1')),
    );
    expect(firstStore.left, closeTo(secondStore.left, 0.1));
    expect(firstStore.bottom, lessThan(secondStore.top));
    expect(firstStore.height, greaterThan(110));
    final firstImage = tester.getSize(
      find
          .descendant(
            of: find.byKey(const ValueKey('store-discovery-card-general-0')),
            matching: find.byType(Image),
          )
          .first,
    );
    expect(firstImage.width, 96);
    expect(firstImage.height, 96);
    final categoryImage = tester.widget<RemoteAssetImage>(
      find
          .descendant(
            of: firstStoreFinder,
            matching: find.byType(RemoteAssetImage),
          )
          .first,
    );
    expect(categoryImage.cacheWidth, lessThanOrEqualTo(144));
    expect(
      find.descendant(
        of: firstStoreFinder,
        matching: find.byType(OutlinedButton),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: firstStoreFinder,
        matching: find.byType(FilledButton),
      ),
      findsNothing,
    );
    final detailsAction = tester.widget<TextButton>(
      find
          .ancestor(
            of: find.descendant(
              of: firstStoreFinder,
              matching: find.text('Ver detalhes'),
            ),
            matching: find.byType(TextButton),
          )
          .first,
    );
    expect(
      detailsAction.style?.textStyle?.resolve({})?.fontSize,
      AppAppearance.fontSizeBody,
    );
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: firstStoreFinder,
              matching: find.byIcon(Icons.info_outline_rounded),
            ),
          )
          .size,
      AppAppearance.layoutSize22,
    );
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: firstStoreFinder,
              matching: find.byIcon(Icons.directions_car_filled_rounded),
            ),
          )
          .size,
      AppAppearance.layoutSize22,
    );

    final offsetBeforeDrag = pageController.offset;
    await tester.drag(firstStoreFinder, const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(pageController.offset, greaterThan(offsetBeforeDrag));

    pageController.jumpTo(pageController.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(requests.last.url.queryParameters['offset'], '50');
    expect(requests.last.url.queryParameters['limit'], '50');
    expect(find.text('Local geral 50'), findsOneWidget);
    expect(find.text('Local geral 99'), findsNothing);

    pageController.jumpTo(pageController.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    expect(find.text('Local geral 0'), findsNothing);
    expect(find.text('Local geral 99'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the expanded map centered on the passenger location', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final service = StoreService(
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({'places': const [], 'hasMore': false, 'nextOffset': 0}),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    Widget buildSection({double? lat, double? lng}) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: 800,
          child: ClientStoreDiscoverySection(
            lat: lat,
            lng: lng,
            expanded: true,
            includeAllPlaces: true,
            storeService: service,
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildSection());
    await tester.pumpAndSettle();
    await tester.pumpWidget(buildSection(lat: -5.52, lng: -47.49));
    await tester.pumpAndSettle();

    final map = tester.widget<OsmMap>(find.byType(OsmMap));
    expect(map.fitPoints, isEmpty);
    expect(map.myLocation, const LatLng(-5.52, -47.49));
    expect(map.controller.camera.center.latitude, closeTo(-5.52, 0.0001));
    expect(map.controller.camera.center.longitude, closeTo(-47.49, 0.0001));
  });

  testWidgets('shows Explore establishments as blue map dots', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final service = StoreService(
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'places': [
              {
                'id': 'map-store',
                'slug': 'map-store',
                'name': 'Loja no mapa',
                'type': 'market',
                'location': {'lat': -5.52, 'lng': -47.49, 'address': 'Centro'},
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

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 800,
            child: ClientStoreDiscoverySection(
              expanded: true,
              includeAllPlaces: true,
              storeService: service,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final map = tester.widget<OsmMap>(find.byType(OsmMap));
    expect(map.markers, hasLength(1));
    final marker = map.markers.single;
    expect(marker.width, AppAppearance.layoutSize16);
    expect(marker.height, AppAppearance.layoutSize16);
    final semantics = marker.child as Semantics;
    expect(semantics.properties.label, 'Estabelecimento');
    final dot = semantics.child as Container;
    final decoration = dot.decoration! as BoxDecoration;
    expect(decoration.color, AppAppearance.mapArrivalGuidanceColor);
    expect(decoration.shape, BoxShape.circle);
    expect(
      find.descendant(
        of: find.byType(OsmMap),
        matching: find.byIcon(Icons.storefront_rounded),
      ),
      findsNothing,
    );
  });

  testWidgets('filters home cards by category in a single column', (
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
    final firstRect = tester.getRect(firstCard);
    final secondRect = tester.getRect(secondCard);
    expect(firstRect.left, closeTo(secondRect.left, 0.1));
    expect(firstRect.width, closeTo(secondRect.width, 0.1));
    expect(firstRect.bottom, lessThan(secondRect.top));
    final firstDetails = find.descendant(
      of: firstCard,
      matching: find.text('Ver detalhes'),
    );
    final secondDetails = find.descendant(
      of: secondCard,
      matching: find.text('Ver detalhes'),
    );
    expect(firstDetails, findsOneWidget);
    expect(secondDetails, findsOneWidget);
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

  testWidgets(
    'keeps search fixed while categories scroll and searches stores',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final requests = <http.Request>[];
      final service = StoreService(
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/api/v1/places/explore') {
            return http.Response(
              jsonEncode({
                'places': const [],
                'hasMore': false,
                'nextOffset': 0,
              }),
              200,
            );
          }
          if (request.url.path == '/api/v1/stores/search') {
            return http.Response(
              jsonEncode([
                {
                  'id': 'search-market',
                  'slug': 'mercado-central',
                  'name': 'Mercado Central',
                  'type': 'market',
                  'location': {'address': 'Centro'},
                },
              ]),
              200,
            );
          }
          throw StateError('Unexpected store request: ${request.url}');
        }),
      );
      addTearDown(service.dispose);

      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                height: 780,
                child: ClientStoreDiscoverySection(
                  expanded: true,
                  includeAllPlaces: true,
                  storeService: service,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final searchButton = find.byKey(
        const ValueKey('client-explore-search-button'),
      );
      await tester.drag(
        find.byKey(const ValueKey('client-explore-category-scroll')),
        const Offset(-240, 0),
      );
      await tester.pumpAndSettle();
      expect(searchButton, findsOneWidget);
      expect(find.text('Todos'), findsNothing);

      await tester.tap(searchButton);
      final searchField = find.byKey(
        const ValueKey('client-explore-search-field'),
      );
      await tester.pump();
      expect(find.byType(Dialog), findsNothing);
      expect(searchField, findsOneWidget);
      expect(
        find.byKey(const ValueKey('client-explore-category-scroll')),
        findsNothing,
      );
      final previousSearchCount = requests
          .where((request) => request.url.path == '/api/v1/stores/search')
          .length;
      await tester.enterText(searchField, 'Mercado Central');
      await tester.pump(const Duration(milliseconds: 349));
      expect(
        requests.where(
          (request) => request.url.path == '/api/v1/stores/search',
        ),
        hasLength(previousSearchCount),
      );
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();

      final searchRequests = requests
          .where((request) => request.url.path == '/api/v1/stores/search')
          .toList();
      expect(searchRequests, hasLength(previousSearchCount + 1));
      expect(searchRequests.last.url.queryParameters['q'], 'Mercado Central');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('client-explore-store-results')),
          matching: find.text('Mercado Central'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('searches restaurants, dishes, and drinks in food explore', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/api/v1/places/explore') {
          return http.Response(
            jsonEncode({'places': const [], 'hasMore': false, 'nextOffset': 0}),
            200,
          );
        }
        if (request.url.path == '/api/v1/stores/search') {
          return http.Response(
            jsonEncode([
              {
                'id': 'food-store',
                'slug': 'cantina-do-centro',
                'name': 'Cantina do Centro',
                'type': 'food',
                'location': {'lat': -5.52, 'lng': -47.48, 'address': 'Centro'},
              },
            ]),
            200,
          );
        }
        if (request.url.path == '/api/v1/stores/food-products/search') {
          return http.Response(
            jsonEncode({
              'products': [
                {
                  'product': {
                    'id': 'dish-1',
                    'name': 'Pizza de Calabresa',
                    'priceCents': 4200,
                    'category': 'Pizzas',
                  },
                  'store': {
                    'id': 'food-store',
                    'slug': 'cantina-do-centro',
                    'name': 'Cantina do Centro',
                    'type': 'food',
                    'location': {
                      'lat': -5.52,
                      'lng': -47.48,
                      'address': 'Centro',
                    },
                  },
                  'distanceKm': 0.4,
                },
              ],
              'hasMore': false,
              'nextOffset': 1,
            }),
            200,
          );
        }
        throw StateError('Unexpected store request: ${request.url}');
      }),
    );
    addTearDown(service.dispose);

    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              height: 780,
              child: ClientStoreDiscoverySection(
                lat: -5.52,
                lng: -47.48,
                expanded: true,
                includeAllPlaces: true,
                onlyStoreType: 'food',
                storeService: service,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('client-explore-search-button')),
    );
    await tester.pump();
    final searchField = find.byKey(
      const ValueKey('client-explore-search-field'),
    );
    final searchInput = find.descendant(
      of: searchField,
      matching: find.byType(TextField),
    );
    expect(
      tester.widget<ClientUniversalSearchField>(searchField).hintText,
      'Buscar restaurante, prato ou bebida',
    );

    await tester.enterText(searchInput, 'calabresa');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(
      requests.any(
        (request) =>
            request.url.path == '/api/v1/stores/search' &&
            request.url.queryParameters['q'] == 'calabresa' &&
            request.url.queryParameters['type'] == 'food',
      ),
      isTrue,
    );
    expect(
      requests.any(
        (request) =>
            request.url.path == '/api/v1/stores/food-products/search' &&
            request.url.queryParameters['q'] == 'calabresa',
      ),
      isTrue,
    );
    expect(find.text('Pratos e bebidas'), findsOneWidget);
    expect(find.text('Pizza de Calabresa'), findsOneWidget);
    expect(find.text('Restaurantes'), findsOneWidget);
    expect(find.text('Cantina do Centro'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'shows an AI search suggestion without replacing the typed query',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final requests = <http.Request>[];
      final service = StoreService(
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/api/v1/places/explore') {
            return http.Response(
              jsonEncode({
                'places': const [],
                'hasMore': false,
                'nextOffset': 0,
              }),
              200,
            );
          }
          if (request.url.path == '/api/v1/stores/search') {
            return http.Response(jsonEncode(const []), 200);
          }
          if (request.url.path == '/api/v1/stores/food-products/search') {
            return http.Response(
              jsonEncode({
                'products': const [],
                'hasMore': false,
                'nextOffset': 0,
                'suggestedQuery': 'Smille Foods',
              }),
              200,
            );
          }
          throw StateError('Unexpected store request: ${request.url}');
        }),
      );
      addTearDown(service.dispose);

      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 780,
              child: ClientStoreDiscoverySection(
                lat: -5.52,
                lng: -47.48,
                expanded: true,
                includeAllPlaces: true,
                onlyStoreType: 'food',
                storeService: service,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('client-explore-search-button')),
      );
      await tester.pump();

      final searchField = find.byKey(
        const ValueKey('client-explore-search-field'),
      );
      final searchInput = find.descendant(
        of: searchField,
        matching: find.byType(TextField),
      );
      await tester.enterText(searchInput, 'smolle');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(
        tester.widget<ClientUniversalSearchField>(searchField).controller!.text,
        'smolle',
      );
      expect(find.text('Você quis dizer “Smille Foods”?'), findsOneWidget);

      await tester.tap(find.text('Você quis dizer “Smille Foods”?'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ClientUniversalSearchField>(searchField).controller!.text,
        'Smille Foods',
      );
      expect(
        requests.any(
          (request) =>
              request.url.path == '/api/v1/stores/food-products/search' &&
              request.url.queryParameters['q'] == 'Smille Foods',
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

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
          'status': 'active',
          'openingHours': ['Mo-Su 00:00-00:00'],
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
    expect(find.text('Aberta'), findsNWidgets(2));
    await tester.tap(find.text('Farmácias'));
    await tester.pumpAndSettle();
    expect(requests.last.url.queryParameters['type'], 'pharmacy');
    expect(find.byTooltip('Favoritos indisponíveis'), findsNothing);
    expect(find.text('Perfil loja-central'), findsNothing);
    await tester.tap(find.text('Ver todas'));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/client/explore');
    expect(find.byType(ClientExploreScreen), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Farmácias'));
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
    final auth = _ClientAuthProvider();
    addTearDown(auth.dispose);
    final rideService = ServiceProvider(
      () => 'test-token',
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({'amount': 12.5, 'distanceM': 2400, 'durationS': 300}),
          200,
        );
      }),
    );
    addTearDown(rideService.dispose);
    final location = LocationProvider(
      currentPositionFetcher: () async => _position(-5.53, -47.49),
      permissionFetcher: () async => LocationPermission.whileInUse,
    );
    addTearDown(location.dispose);
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<ServiceProvider>.value(value: rideService),
          ChangeNotifierProvider<LocationProvider>.value(value: location),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    final requestRide = find.text('Ir até lá');
    await tester.ensureVisible(requestRide);
    await tester.tap(requestRide);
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

  testWidgets('keeps bottom navigation fixed while scrolling the store list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = StoreService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'places': List.generate(
              16,
              (index) => {
                'id': 'store-$index',
                'slug': 'store-$index',
                'name': 'Loja $index',
                'type': 'food',
                'location': {'address': 'Centro'},
              },
            ),
            'hasMore': false,
            'nextOffset': 16,
          }),
          200,
        ),
      ),
    );
    addTearDown(service.dispose);

    final location = _NoopLocationProvider();
    addTearDown(location.dispose);
    final router = GoRouter(
      initialLocation: '/client/explore',
      routes: [
        GoRoute(
          path: '/client/explore',
          builder: (_, _) => ClientExploreScreen(storeService: service),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<LocationProvider>.value(
        value: location,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    ChoiceChip pharmacyCategory() => tester.widget<ChoiceChip>(
      find
          .ancestor(
            of: find.text('Farmácias'),
            matching: find.byType(ChoiceChip),
          )
          .first,
    );

    expect(pharmacyCategory().avatar, isA<Icon>());
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).height, 76);

    final results = find.byKey(const ValueKey('client-explore-store-results'));
    final gesture = await tester.startGesture(tester.getCenter(results));
    await gesture.moveBy(const Offset(0, -180));
    await tester.pump();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).height, 76);
    expect(pharmacyCategory().avatar, isNull);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).height, 76);
    expect(find.text('Início'), findsOneWidget);

    await tester.drag(results, const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(pharmacyCategory().avatar, isA<Icon>());
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).height, 76);
    expect(tester.takeException(), isNull);
  });
}

class _NoopLocationProvider extends LocationProvider {
  @override
  Future<void> startMonitoring() async {}

  @override
  Future<void> stopMonitoring() async {}
}

Position _position(double latitude, double longitude) => Position(
  latitude: latitude,
  longitude: longitude,
  timestamp: DateTime.utc(2026, 11, 29),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);
