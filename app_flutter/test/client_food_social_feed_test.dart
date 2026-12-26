import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/providers/location_provider.dart';
import 'package:flowai/models/store.dart';
import 'package:flowai/screens/client/client_food_social_feed_screen.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/widgets/backend_storefront_page.dart';
import 'package:flowai/widgets/fresh_buyer_storefront_widgets.dart';
import 'package:flowai/widgets/storefront_pages.dart';

void main() {
  testWidgets('loads dish posts and keeps photo galleries manual', (
    tester,
  ) async {
    _setTestSize(tester);
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/client/food-feed')) {
          return http.Response(jsonEncode(_feedResponse()), 200);
        }
        if (request.url.path.endsWith('/places/explore')) {
          return http.Response(
            jsonEncode({
              'places': [
                {
                  'id': 'nearby-store',
                  'slug': 'cantina-do-bairro',
                  'name': 'Cantina do Bairro',
                  'type': 'food',
                  'location': {'city': 'Imperatriz', 'state': 'MA'},
                },
              ],
              'hasMore': false,
              'nextOffset': 1,
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );
    addTearDown(service.dispose);
    final location = LocationProvider(
      currentPositionFetcher: () async => _position(),
    );
    addTearDown(location.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ClientFoodSocialFeedScreen(
            storeService: service,
            locationProvider: location,
          ),
        ),
      ),
    );
    await _pumpUntilRequests(tester, requests, (pending) {
      final paths = pending.map((request) => request.url.path);
      return paths.any((path) => path.endsWith('/client/food-feed')) &&
          paths.any((path) => path.endsWith('/places/explore'));
    });

    expect(find.text('Smash da casa'), findsOneWidget);
    expect(find.text('Smille Foods'), findsWidgets);
    expect(find.text('Cantina do Bairro'), findsOneWidget);
    expect(find.text('Destaques'), findsOneWidget);
    expect(find.text('4,9'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    final feedRequest = requests.firstWhere(
      (request) => request.url.path.endsWith('/client/food-feed'),
    );
    final restaurantRequest = requests.firstWhere(
      (request) => request.url.path.endsWith('/places/explore'),
    );
    expect(feedRequest.url.queryParameters['lat'], '-5.52');
    expect(restaurantRequest.url.queryParameters['type'], 'food');

    await tester.pump(const Duration(seconds: 4));
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('food-social-gallery-product-1')),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('returns to the restaurant food feed from dish details', (
    tester,
  ) async {
    _setTestSize(tester);
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/client/food-feed')) {
          return http.Response(jsonEncode(_feedResponse()), 200);
        }
        if (request.url.path.endsWith('/stores/smille-foods/catalog')) {
          final catalog = _restaurantCatalogResponse();
          (catalog['products'] as List).first['id'] = 'product-1';
          return http.Response(jsonEncode(catalog), 200);
        }
        return http.Response('{}', 404);
      }),
    );
    addTearDown(service.dispose);
    final location = LocationProvider(
      currentPositionFetcher: () async => _position(),
    );
    addTearDown(location.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ClientFoodSocialFeedScreen(
            restaurantPlaceId: 'store-1',
            restaurantName: 'Smille Foods',
            restaurantStore: StoreData.fromJson({
              'id': 'store-1',
              'slug': 'smille-foods',
              'name': 'Smille Foods',
              'type': 'food',
              'location': {'city': 'Imperatriz', 'state': 'MA'},
            }),
            storeService: service,
            locationProvider: location,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final openDishButton = find.text('Ver prato e opções');
    await tester.drag(
      find.byKey(const ValueKey('food-social-feed-scroll')),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    await tester.tap(openDishButton);
    await tester.pumpAndSettle();
    expect(find.byType(StoreProductPage), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(StoreProductPage),
        matching: find.byTooltip('Voltar'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ClientFoodSocialFeedScreen), findsOneWidget);
    expect(find.byType(BackendStorefrontPage), findsNothing);
    expect(find.text('Ver prato e opções'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens a searched dish over the restaurant food feed', (
    tester,
  ) async {
    _setTestSize(tester);
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/client/food-feed')) {
          return http.Response(jsonEncode(_feedResponse()), 200);
        }
        if (request.url.path.endsWith('/stores/smille-foods/catalog')) {
          final catalog = _restaurantCatalogResponse();
          (catalog['products'] as List).first['id'] = 'product-1';
          return http.Response(jsonEncode(catalog), 200);
        }
        return http.Response('{}', 404);
      }),
    );
    addTearDown(service.dispose);
    final location = LocationProvider(
      currentPositionFetcher: () async => _position(),
    );
    addTearDown(location.dispose);
    final restaurant = StoreData.fromJson({
      'id': 'store-1',
      'slug': 'smille-foods',
      'name': 'Smille Foods',
      'type': 'food',
      'location': {'city': 'Imperatriz', 'state': 'MA'},
    });

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ClientFoodSocialFeedScreen(
                      restaurantPlaceId: restaurant.id,
                      restaurantName: restaurant.name,
                      restaurantStore: restaurant,
                      initialProductId: 'product-1',
                      storeService: service,
                      locationProvider: location,
                    ),
                  ),
                ),
                child: const Text('Open searched dish'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open searched dish'));
    await tester.pumpAndSettle();

    expect(find.byType(StoreProductPage), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(StoreProductPage),
        matching: find.byTooltip('Voltar'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ClientFoodSocialFeedScreen), findsOneWidget);
    expect(find.byType(BackendStorefrontPage), findsNothing);
    expect(find.text('Ver prato e opções'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens the restaurant feed from a nearby story', (tester) async {
    _setTestSize(tester);
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/client/food-feed')) {
          return http.Response(jsonEncode(_feedResponse()), 200);
        }
        if (request.url.path.endsWith('/places/explore')) {
          return http.Response(
            jsonEncode({
              'places': [
                {
                  'id': 'nearby-store',
                  'slug': 'cantina-do-bairro',
                  'name': 'Cantina do Bairro',
                  'type': 'food',
                  'location': {'city': 'Imperatriz', 'state': 'MA'},
                },
              ],
              'hasMore': false,
              'nextOffset': 1,
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/stores/cantina-do-bairro/catalog')) {
          return http.Response(
            jsonEncode({
              'storeId': 'nearby-store',
              'slug': 'cantina-do-bairro',
              'name': 'Cantina do Bairro',
              'categories': [],
              'products': [],
              'services': [],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );
    addTearDown(service.dispose);
    final location = LocationProvider(
      currentPositionFetcher: () async => _position(),
    );
    addTearDown(location.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ClientFoodSocialFeedScreen(
            storeService: service,
            locationProvider: location,
          ),
        ),
      ),
    );
    await _pumpUntilRequests(tester, requests, (pending) {
      final paths = pending.map((request) => request.url.path);
      return paths.any((path) => path.endsWith('/client/food-feed')) &&
          paths.any((path) => path.endsWith('/places/explore'));
    });

    await tester.tap(
      find.byKey(const ValueKey('restaurant-story-nearby-store')),
    );
    await _pumpUntilRequests(
      tester,
      requests,
      (pending) => pending.any(
        (request) =>
            request.url.path.endsWith('/client/food-feed') &&
            request.url.queryParameters['placeId'] == 'nearby-store',
      ),
    );

    final restaurantFeedRequest = requests.firstWhere(
      (request) =>
          request.url.path.endsWith('/client/food-feed') &&
          request.url.queryParameters['placeId'] == 'nearby-store',
    );
    expect(
      restaurantFeedRequest.url.queryParameters['placeId'],
      'nearby-store',
    );
    expect(find.text('Cantina do Bairro'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('loads and labels the selected restaurant feed', (tester) async {
    _setTestSize(tester);
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/client/food-feed')) {
          final feed = _feedResponse();
          final items = (feed['items'] as List)
              .map((item) => Map<String, dynamic>.from(item as Map))
              .toList();
          items.add(_secondFeedItem());
          feed['items'] = items;
          return http.Response(jsonEncode(feed), 200);
        }
        if (request.url.path.endsWith('/stores/smille-foods/catalog')) {
          final catalog = _restaurantCatalogResponse();
          (catalog['categories'] as List).add({
            'id': 'category-2',
            'name': 'Pizzas',
            'slug': 'pizzas',
            'order': 1,
            'active': true,
          });
          return http.Response(jsonEncode(catalog), 200);
        }
        return http.Response('{}', 404);
      }),
    );
    addTearDown(service.dispose);
    final location = LocationProvider(
      currentPositionFetcher: () async => _position(),
    );
    addTearDown(location.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ClientFoodSocialFeedScreen(
            restaurantPlaceId: 'place-1',
            restaurantName: 'Smille Foods',
            restaurantStore: StoreData.fromJson({
              'id': 'place-1',
              'slug': 'smille-foods',
              'name': 'Smille Foods',
              'type': 'food',
              'location': {
                'address':
                    'Rodovia Pedro Neiva de Santana 220, Imperatriz - MA, '
                    '65914-730, Brasil',
                'neighborhood': 'Vila Redenção',
                'city': 'Imperatriz',
                'state': 'MA',
              },
            }),
            storeService: service,
            locationProvider: location,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final feedRequest = requests.firstWhere(
      (request) => request.url.path.endsWith('/client/food-feed'),
    );
    expect(feedRequest.url.queryParameters['placeId'], 'place-1');
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Smille Foods'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Pratos, vídeos e novidades'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('restaurant-profile-cover')),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('restaurant-profile-logo')),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
    final profileLogoImage = tester.widget<Image>(
      find.descendant(
        of: find.byKey(const ValueKey('restaurant-profile-logo')),
        matching: find.byType(Image),
      ),
    );
    final postAvatarImage = tester.widget<Image>(
      find.descendant(
        of: find.byKey(const ValueKey('food-social-store-avatar-store-1')),
        matching: find.byType(Image),
      ),
    );
    final profileImageProvider = profileLogoImage.image;
    final postImageProvider = postAvatarImage.image;
    expect(_networkImageUrl(profileImageProvider), isNotNull);
    expect(
      _networkImageUrl(postImageProvider),
      _networkImageUrl(profileImageProvider),
    );
    expect(
      find.byKey(const ValueKey('restaurant-profile-categories')),
      findsOneWidget,
    );
    expect(find.text('Hambúrgueres'), findsOneWidget);
    final categoryCarousel = tester.widget<FreshBuyerCategoryCarousel>(
      find.byKey(const ValueKey('restaurant-profile-categories')),
    );
    final burgerCategory = categoryCarousel.categories.singleWhere(
      (category) => category.value == 'hamburgueres',
    );
    expect(
      burgerCategory.imageUrls,
      contains('https://images.example/category-hamburgueres.jpg'),
    );
    expect(
      find.text('Rodovia Pedro Neiva de Santana, 220 - Vila Redenção'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    final feedScroll = find.byKey(const ValueKey('food-social-feed-scroll'));
    final feedScrollable = find
        .descendant(of: feedScroll, matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('food-social-post-product-2')),
      240,
      scrollable: feedScrollable,
    );
    expect(
      find.byKey(const ValueKey('food-social-post-product-2')),
      findsOneWidget,
    );
    await tester.drag(feedScroll, const Offset(0, 1600));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hambúrgueres'));
    await tester.pumpAndSettle();
    expect(
      requests.any(
        (request) =>
            request.url.path.endsWith('/stores/smille-foods/catalog') &&
            request.url.queryParameters['category'] == 'hamburgueres',
      ),
      isFalse,
    );
    expect(find.byType(BackendStorefrontPage), findsNothing);
    final selectedCategory = tester.widget<FreshBuyerCategoryCarousel>(
      find.byKey(const ValueKey('restaurant-profile-categories')),
    );
    expect(selectedCategory.selected, 'hamburgueres');
    await tester.drag(feedScroll, const Offset(0, -1800));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('food-social-post-product-2')),
      findsNothing,
    );
  });

  testWidgets('searches only dishes in the selected restaurant feed', (
    tester,
  ) async {
    _setTestSize(tester);
    final feedRequests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/client/food-feed')) {
          feedRequests.add(request);
          return http.Response(jsonEncode(_feedResponse()), 200);
        }
        if (request.url.path.endsWith('/stores/smille-foods/catalog')) {
          final catalog = _restaurantCatalogResponse();
          (catalog['products'] as List).first['id'] = 'product-1';
          return http.Response(jsonEncode(catalog), 200);
        }
        return http.Response('{}', 404);
      }),
    );
    addTearDown(service.dispose);
    final location = LocationProvider(
      currentPositionFetcher: () async => _position(),
    );
    addTearDown(location.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ClientFoodSocialFeedScreen(
            restaurantPlaceId: 'store-1',
            restaurantName: 'Smille Foods',
            restaurantStore: StoreData.fromJson({
              'id': 'store-1',
              'slug': 'smille-foods',
              'name': 'Smille Foods',
              'type': 'food',
              'location': {'city': 'Imperatriz', 'state': 'MA'},
            }),
            storeService: service,
            locationProvider: location,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final searchButton = find.byKey(const ValueKey('food-social-search'));
    expect(searchButton, findsOneWidget);
    expect(
      tester.widget<IconButton>(searchButton).tooltip,
      'Buscar pratos deste restaurante',
    );
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: searchButton,
              matching: find.byIcon(Icons.search_rounded),
            ),
          )
          .size,
      28,
    );
    expect(find.byKey(const ValueKey('restaurant-dish-search')), findsNothing);
    await tester.tap(searchButton);
    await tester.pumpAndSettle();

    final searchField = find.byKey(const ValueKey('restaurant-dish-search'));
    expect(searchField, findsOneWidget);
    expect(
      find.descendant(of: find.byType(AppBar), matching: searchField),
      findsOneWidget,
    );
    final searchInput = tester.widget<TextField>(searchField);
    expect(searchInput.decoration?.hintText, 'Buscar pratos deste restaurante');
    expect(
      find.descendant(
        of: searchField,
        matching: find.byIcon(Icons.search_rounded),
      ),
      findsOneWidget,
    );
    await tester.enterText(searchField, 'pizza');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('food-social-post-product-1')),
      findsNothing,
    );
    expect(
      find.text('Nenhum prato encontrado neste restaurante.'),
      findsOneWidget,
    );

    await tester.enterText(searchField, 'smash');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('food-social-post-product-1')),
      findsOneWidget,
    );
    expect(feedRequests.single.url.queryParameters['placeId'], 'store-1');

    await tester.tap(searchButton);
    await tester.pumpAndSettle();
    expect(searchField, findsNothing);
    expect(
      find.byKey(const ValueKey('food-social-post-product-1')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows restaurant profile while its feed has no posts', (
    tester,
  ) async {
    _setTestSize(tester);
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/client/food-feed')) {
          return http.Response(
            jsonEncode({'items': [], 'hasMore': false, 'nextOffset': 0}),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );
    addTearDown(service.dispose);
    var locationLookups = 0;
    final location = LocationProvider(
      currentPositionFetcher: () async {
        locationLookups++;
        return _position();
      },
    );
    addTearDown(location.dispose);
    final restaurant = StoreData.fromJson({
      'id': 'place-1',
      'slug': 'smille-foods',
      'name': 'Smille Foods',
      'type': 'food',
      'categoryName': 'Hamburgueria',
      'description': 'Hambúrgueres artesanais feitos na hora.',
      'ratingAvg': 4.7,
      'ratingCount': 38,
      'deliveryEnabled': true,
      'pickupEnabled': true,
      'openingHours': ['24/7'],
      'location': {
        'address': 'Rua das Flores, 120',
        'city': 'Imperatriz',
        'state': 'MA',
      },
    });

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ClientFoodSocialFeedScreen(
            restaurantPlaceId: restaurant.id,
            restaurantName: restaurant.name,
            restaurantStore: restaurant,
            storeService: service,
            locationProvider: location,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('restaurant-profile-name')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('restaurant-profile-description')),
      findsOneWidget,
    );
    expect(find.text('4,7'), findsOneWidget);
    expect(find.text('38'), findsOneWidget);
    expect(find.text('avaliações'), findsOneWidget);
    expect(find.text('Entrega'), findsOneWidget);
    expect(find.text('Retirada'), findsOneWidget);
    expect(find.text('Aberto'), findsOneWidget);
    expect(
      find.text('Este restaurante ainda não publicou pratos'),
      findsOneWidget,
    );
    expect(locationLookups, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('likes a dish through the Cloudflare API', (tester) async {
    _setTestSize(tester);
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/client/food-feed')) {
          return http.Response(jsonEncode(_feedResponse()), 200);
        }
        if (request.url.path.endsWith('/food-products/product-1/like')) {
          return http.Response(
            jsonEncode({'productId': 'product-1', 'liked': true}),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );
    addTearDown(service.dispose);
    final location = LocationProvider(
      currentPositionFetcher: () async => _position(),
    );
    addTearDown(location.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ClientFoodSocialFeedScreen(
            storeService: service,
            locationProvider: location,
          ),
        ),
      ),
    );
    await _pumpUntilRequests(
      tester,
      requests,
      (pending) => pending.any(
        (request) => request.url.path.endsWith('/client/food-feed'),
      ),
    );

    final likeButton = find.byKey(const ValueKey('food-social-like-product-1'));
    await tester.drag(
      find.byKey(const ValueKey('food-social-feed-scroll')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(likeButton);
    await tester.tap(likeButton);
    await tester.pumpAndSettle();

    expect(
      requests.any(
        (request) =>
            request.method == 'PUT' &&
            request.url.path.endsWith('/food-products/product-1/like'),
      ),
      isTrue,
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('food-social-like-count-product-1')),
          )
          .data,
      '5',
    );
  });

  testWidgets(
    'lets visitors read comments but asks them to sign in to interact',
    (tester) async {
      _setTestSize(tester);
      final requests = <http.Request>[];
      final service = StoreService(
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/client/food-feed')) {
            return http.Response(jsonEncode(_feedResponse()), 200);
          }
          if (request.url.path.endsWith('/food-products/product-1/comments') &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'comments': [
                  {
                    'id': 'comment-1',
                    'productId': 'product-1',
                    'comment': 'Muito gostoso!',
                    'authorName': 'Marina',
                    'likeCount': 2,
                    'likedByMe': false,
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );
      addTearDown(service.dispose);
      final location = LocationProvider(
        currentPositionFetcher: () async => _position(),
      );
      addTearDown(location.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
          child: MaterialApp(
            home: ClientFoodSocialFeedScreen(
              restaurantPlaceId: 'store-1',
              restaurantName: 'Smille Foods',
              restaurantStore: StoreData.fromJson({
                'id': 'store-1',
                'slug': 'smille-foods',
                'name': 'Smille Foods',
                'type': 'food',
                'location': {'city': 'Imperatriz', 'state': 'MA'},
              }),
              storeService: service,
              locationProvider: location,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final commentButton = find.byKey(
        const ValueKey('food-social-comments-product-1'),
      );
      await tester.drag(
        find.byKey(const ValueKey('food-social-feed-scroll')),
        const Offset(0, -600),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(commentButton);
      await tester.tap(commentButton);
      await tester.pumpAndSettle();
      expect(find.text('Comentários'), findsOneWidget);
      expect(find.text('Muito gostoso!'), findsOneWidget);
      expect(
        find.text('Entre para comentar, responder ou apoiar.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Enviar comentário'), findsNothing);
      expect(
        requests.any(
          (request) =>
              request.method == 'POST' &&
              request.url.path.endsWith('/food-products/product-1/comments'),
        ),
        isFalse,
      );
    },
  );

  testWidgets('opens the existing food search from the social feed', (
    tester,
  ) async {
    _setTestSize(tester);
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/client/food-feed')) {
          return http.Response(jsonEncode(_feedResponse()), 200);
        }
        if (request.url.path.endsWith('/stores/search') ||
            request.url.path.endsWith('/places/explore')) {
          final store = {
            'id': 'store-1',
            'slug': 'smille-foods',
            'name': 'Smille Foods',
            'type': 'food',
            'location': {'address': 'Centro'},
            'categories': [
              {'id': 'category-1', 'name': 'Lanches', 'slug': 'lanches'},
            ],
          };
          if (request.url.path.endsWith('/places/explore')) {
            return http.Response(
              jsonEncode({
                'places': [store],
                'hasMore': false,
                'nextOffset': 1,
              }),
              200,
            );
          }
          return http.Response(jsonEncode([store]), 200);
        }
        return http.Response('{}', 404);
      }),
    );
    addTearDown(service.dispose);
    final location = LocationProvider(
      currentPositionFetcher: () async => _position(),
    );
    addTearDown(location.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ClientFoodSocialFeedScreen(
            storeService: service,
            locationProvider: location,
          ),
        ),
      ),
    );
    await _pumpUntilRequests(tester, requests, (pending) {
      final paths = pending.map((request) => request.url.path);
      return paths.any((path) => path.endsWith('/client/food-feed')) &&
          paths.any((path) => path.endsWith('/places/explore'));
    });

    await tester.tap(find.byKey(const ValueKey('food-social-search')));
    await _pumpUntilRequests(
      tester,
      requests,
      (pending) =>
          pending.any((request) => request.url.path.endsWith('/stores/search')),
    );

    expect(find.text('Pedir comida'), findsOneWidget);
    expect(find.text('Lanches'), findsOneWidget);
  });
}

Future<void> _pumpUntilRequests(
  WidgetTester tester,
  List<http.Request> requests,
  bool Function(List<http.Request>) condition,
) async {
  for (var attempt = 0; attempt < 50 && !condition(requests); attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(
    condition(requests),
    isTrue,
    reason:
        'Observed API requests: '
        '${requests.map((request) => request.url.path).join(', ')}',
  );
  await tester.pumpAndSettle();
}

void _setTestSize(WidgetTester tester) {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(393, 852);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

String? _networkImageUrl(ImageProvider<Object> provider) {
  if (provider is CachedNetworkImageProvider) return provider.url;
  if (provider case ResizeImage(imageProvider: final imageProvider)) {
    return _networkImageUrl(imageProvider);
  }
  return provider is NetworkImage ? provider.url : null;
}

Position _position() => Position(
  latitude: -5.52,
  longitude: -47.48,
  timestamp: DateTime.utc(2026, 11, 25),
  accuracy: 1,
  altitude: 0,
  altitudeAccuracy: 1,
  heading: 0,
  headingAccuracy: 1,
  speed: 0,
  speedAccuracy: 1,
);

Map<String, dynamic> _feedResponse() => {
  'items': [
    {
      'product': {
        'id': 'product-1',
        'name': 'Smash da casa',
        'description': 'Hambúrguer artesanal',
        'categoryId': 'category-1',
        'category': 'Hambúrgueres',
        'priceCents': 2890,
        'imageUrl': null,
        'ratingAvg': 4.9,
        'ratingCount': 12,
        'media': [
          {
            'id': 'media-1',
            'mediaType': 'IMAGE',
            'url': 'https://images.example/food-1.jpg',
            'position': 0,
          },
          {
            'id': 'media-2',
            'mediaType': 'IMAGE',
            'url': 'https://images.example/food-2.jpg',
            'position': 1,
          },
        ],
      },
      'store': {
        'id': 'store-1',
        'slug': 'smille-foods',
        'name': 'Smille Foods',
        'type': 'food',
        'deliveryEnabled': true,
        'location': {
          'lat': -5.52,
          'lng': -47.48,
          'address': 'Centro',
          'city': 'Imperatriz',
          'state': 'MA',
        },
      },
      'distanceKm': 2.5,
      'likeCount': 4,
      'commentCount': 2,
      'likedByMe': false,
    },
  ],
  'hasMore': false,
  'nextOffset': 1,
};

Map<String, dynamic> _secondFeedItem() => {
  'product': {
    'id': 'product-2',
    'name': 'Pizza da casa',
    'description': 'Pizza artesanal',
    'priceCents': 3590,
    'categoryId': 'category-2',
    'category': 'Pizzas',
    'media': [],
  },
  'store': {
    'id': 'store-1',
    'slug': 'smille-foods',
    'name': 'Smille Foods',
    'type': 'food',
    'deliveryEnabled': true,
    'location': {
      'lat': -5.52,
      'lng': -47.48,
      'address': 'Centro',
      'city': 'Imperatriz',
      'state': 'MA',
    },
  },
  'distanceKm': 2.5,
  'likeCount': 0,
  'commentCount': 0,
  'likedByMe': false,
};

Map<String, dynamic> _restaurantCatalogResponse() => {
  'storeId': 'store-1',
  'slug': 'smille-foods',
  'name': 'Smille Foods',
  'categories': [
    {
      'id': 'category-1',
      'name': 'Hambúrgueres',
      'slug': 'hamburgueres',
      'order': 0,
      'active': true,
    },
  ],
  'products': [
    {
      'id': 'category-product-1',
      'categoryId': 'category-1',
      'category': 'Hambúrgueres',
      'name': 'Smash da casa',
      'priceCents': 2890,
      'imageUrl': 'https://images.example/category-hamburgueres.jpg',
    },
  ],
  'services': [],
};
