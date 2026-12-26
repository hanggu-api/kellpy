import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flowai/models/store.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/providers/service_provider.dart';
import 'package:flowai/screens/client/client_explore_screen.dart';
import 'package:flowai/screens/client/client_home.dart';
import 'package:flowai/services/dish_illustration_service.dart';
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/fresh_buyer_storefront_widgets.dart';
import 'package:flowai/widgets/store_product_search_card.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('long product titles do not overflow the horizontal card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(481, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final illustrations = DishIllustrationService(
      client: MockClient((_) async => http.Response('{"images":[]}', 200)),
    );
    addTearDown(illustrations.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: ListView.separated(
              itemCount: 8,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) => StoreProductSearchCard(
                key: ValueKey('long-title-$index'),
                product: StoreProduct(
                  id: 'long-title-$index',
                  name: 'Batata frita com queijo e bacon artesanal da casa',
                  priceCents: 1390,
                ),
                store: const StoreData(
                  id: 'store-1',
                  slug: 'store-1',
                  name: 'Restaurante',
                  type: 'food',
                  location: StoreLocation(lat: null, lng: null, address: ''),
                ),
                distanceKm: 0.9,
                actionLabel: 'Adicionar à sacola',
                onTap: () {},
                onAction: () {},
                horizontal: true,
                illustrationService: illustrations,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byKey(const ValueKey('long-title-0'))).height,
      AppAppearance.layoutSize160,
    );
    expect(
      tester.getSize(find.byType(StorefrontProductImage).first),
      const Size(AppAppearance.layoutSize112, AppAppearance.layoutSize112),
    );
    final cardMaterial = tester.widget<Material>(
      find
          .descendant(
            of: find.byKey(const ValueKey('long-title-0')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(cardMaterial.elevation, 0);
    expect(cardMaterial.borderRadius, isNull);
    final title = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('long-title-0')),
        matching: find.text(
          'Batata frita com queijo e bacon artesanal da casa',
        ),
      ),
    );
    expect(title.style?.fontSize, AppAppearance.fontSizeSmall);
    expect(title.maxLines, 1);
    expect(title.overflow, TextOverflow.ellipsis);
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('delegates the category Buscar action to the Home search', (
    tester,
  ) async {
    var requested = false;
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/places/explore')) {
          return http.Response(
            jsonEncode({
              'places': <Object>[],
              'hasMore': false,
              'nextOffset': 0,
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClientStoreDiscoverySection(
            lat: -5.54,
            lng: -47.46,
            expanded: true,
            includeAllPlaces: true,
            storeService: service,
            onUniversalSearchRequested: () => requested = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('client-explore-search-button')),
    );
    await tester.pump();

    expect(requested, isTrue);
    expect(
      find.byKey(const ValueKey('client-explore-search-field')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'opens universal search inside Home and keeps the bottom navigation',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const productName = 'Batata frita com queijo e bacon artesanal da casa';

      final geolocator = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = _LocationAvailablePlatform();
      addTearDown(() => GeolocatorPlatform.instance = geolocator);

      final auth = AuthProvider();
      addTearDown(auth.dispose);
      final router = GoRouter(
        initialLocation: '/client/home',
        routes: [
          GoRoute(
            path: '/client/home',
            builder: (context, state) {
              final rideRequest = state.uri.queryParameters['rideRequest'];
              return ClientHomeScreen(
                showMapTiles: false,
                openTransportRequest:
                    rideRequest == 'carro' || rideRequest == 'moto',
                initialRideCategory: rideRequest,
              );
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await http.runWithClient(
        () async {
          final service = ServiceProvider(
            () => auth.token,
            client: http.Client(),
          );
          final cart = StoreCart();
          addTearDown(service.dispose);
          addTearDown(cart.dispose);
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AuthProvider>.value(value: auth),
                ChangeNotifierProvider<ServiceProvider>.value(value: service),
                ChangeNotifierProvider<StoreCart>.value(value: cart),
              ],
              child: MaterialApp.router(routerConfig: router),
            ),
          );

          await _pumpUntilFound(
            tester,
            find.byKey(const ValueKey('client-home-search')),
          );
          expect(
            tester.widget(find.byKey(const ValueKey('client-home-search'))),
            isA<ClientUniversalSearchField>(),
          );
          final logicalScreenWidth =
              tester.view.physicalSize.width / tester.view.devicePixelRatio;
          expect(
            tester
                .getSize(find.byKey(const ValueKey('client-home-search')))
                .width,
            closeTo(logicalScreenWidth - 4, 0.1),
          );
          expect(find.byType(NavigationBar), findsOneWidget);
          expect(
            find.byKey(const ValueKey('client-map-control-overlay')),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const ValueKey('client-home-search')));
          await tester.pump();

          expect(
            find.byKey(const ValueKey('client-home-universal-search-panel')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('client-home-universal-search-field')),
            findsOneWidget,
          );
          expect(
            tester.widget(
              find.byKey(const ValueKey('client-home-universal-search-field')),
            ),
            isA<ClientUniversalSearchField>(),
          );
          expect(
            find.byKey(const ValueKey('client-explore-category-menu')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('client-map-control-overlay')),
            findsNothing,
          );
          expect(find.byType(NavigationBar), findsOneWidget);
          expect(router.state.uri.path, '/client/home');
          expect(router.state.uri.queryParameters, isEmpty);

          await tester.enterText(
            find.byKey(const ValueKey('client-home-universal-search-field')),
            'batata',
          );
          await tester.pump(const Duration(milliseconds: 400));
          await _pumpUntilFound(tester, find.text(productName));
          expect(find.text('Itens de cardápio'), findsOneWidget);
          expect(find.text(productName), findsOneWidget);
          expect(tester.takeException(), isNull);
          expect(find.text('TESTE - Frango Crocante'), findsOneWidget);
          expect(find.text('R\$ 18,00'), findsOneWidget);
          expect(
            tester.widget<Text>(find.text('R\$ 18,00')).style?.color,
            AppAppearance.positive,
          );
          expect(find.text('Ver detalhes'), findsNWidgets(2));
          expect(find.text('Entrega'), findsOneWidget);
          expect(find.text('Retirada'), findsOneWidget);
          final deliveryRow = find.ancestor(
            of: find.text('Entrega'),
            matching: find.byType(Row),
          );
          final deliveryIcon = tester.widget<Image>(
            find.descendant(
              of: deliveryRow.first,
              matching: find.byType(Image),
            ),
          );
          expect(
            (deliveryIcon.image as AssetImage).assetName,
            'assets/icon/icone2/entrega-de-alimentos.webp',
          );
          final deliveryLabel = tester.widget<Text>(find.text('Entrega'));
          expect(deliveryLabel.style?.fontSize, AppAppearance.fontSizeBody);
          expect(find.byType(StorefrontProductImage), findsNWidgets(2));
          expect(
            find.descendant(
              of: find.byKey(
                const ValueKey('client-explore-universal-results'),
              ),
              matching: find.byType(Divider),
            ),
            findsOneWidget,
          );
          final addToCartButton = find.byKey(
            const ValueKey('add-search-product-batata-1'),
          );
          final addToCartImage = tester.widget<Image>(
            find.descendant(of: addToCartButton, matching: find.byType(Image)),
          );
          expect(
            (addToCartImage.image as AssetImage).assetName,
            'assets/icon/icone2/sacolas-de-compras.webp',
          );
          expect(addToCartImage.width, AppAppearance.layoutSize34);
          expect(addToCartImage.height, AppAppearance.layoutSize34);
          expect(
            find.descendant(
              of: addToCartButton,
              matching: find.text('Adicionar'),
            ),
            findsOneWidget,
          );
          final addToCartAction = tester.widget<TextButton>(addToCartButton);
          expect(tester.getSize(addToCartButton).height, 48);
          expect(
            addToCartAction.style?.backgroundColor?.resolve(const {}),
            isNull,
          );
          expect(
            addToCartAction.style?.foregroundColor?.resolve(const {}),
            AppAppearance.paletteBlack,
          );
          final storeName = tester.widget<Text>(
            find.text('TESTE - Frango Crocante'),
          );
          expect(storeName.style?.color, AppAppearance.appRed);
          await tester.tap(
            find.byKey(const ValueKey('add-search-product-batata-1')),
          );
          await tester.pump();
          expect(cart.itemCount, 1);
          expect(
            find.text('$productName adicionado à sacola.'),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('client-global-cart-action')),
            findsOneWidget,
          );
          expect(find.text('Ver sacola · 1 item'), findsOneWidget);
          cart.clear();
          await tester.pump();
          expect(find.byType(NavigationBar), findsOneWidget);

          await tester.tap(
            find.byKey(const ValueKey('client-explore-close-search')),
          );
          await tester.pump();
          expect(
            find.byKey(const ValueKey('client-home-universal-search-panel')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('client-home-search')),
            findsOneWidget,
          );
          expect(find.byType(NavigationBar), findsOneWidget);

          final firstHomePlace = find.text('Local da Home 0');
          await _pumpUntilFound(tester, firstHomePlace);
          expect(firstHomePlace, findsOneWidget);
          expect(
            find.byKey(const ValueKey('client-explore-search-button')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('client-explore-category-scroll')),
            findsOneWidget,
          );
          await Scrollable.ensureVisible(
            tester.element(firstHomePlace),
            alignment: 0.7,
          );
          await tester.pumpAndSettle();
          final firstHomePlaceTop = tester.getTopLeft(firstHomePlace).dy;
          await tester.dragFrom(
            tester.getCenter(firstHomePlace),
            const Offset(0, -220),
          );
          await tester.pumpAndSettle();
          expect(
            tester.getTopLeft(firstHomePlace).dy,
            lessThan(firstHomePlaceTop),
          );

          final navigationBar = tester.widget<NavigationBar>(
            find.byType(NavigationBar),
          );
          navigationBar.onDestinationSelected?.call(2);
          await tester.pumpAndSettle();
          expect(router.state.uri.queryParameters['rideRequest'], 'carro');
          expect(find.text('Destino da corrida'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('client-home-universal-search-panel')),
            findsNothing,
          );

          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/layout/home')) {
            return http.Response(
              jsonEncode({
                'key': 'client_home',
                'title': 'Início',
                'version': 1,
                'source': 'db',
                'blocks': [],
                'document': _homeDocument,
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/services')) {
            return http.Response('[]', 200);
          }
          if (request.url.path.endsWith('/services/pricing-config')) {
            return http.Response(
              jsonEncode({
                'availablePaymentMethods': ['CASH'],
              }),
              200,
            );
          }
          if (request.url.path.endsWith(
            '/payments/mercadopago-card/availability',
          )) {
            return http.Response(
              jsonEncode({'available': false, 'cardSaved': false}),
              200,
            );
          }
          if (request.url.path.endsWith('/places/explore')) {
            return http.Response(
              jsonEncode({
                'places': [
                  for (var index = 0; index < 12; index++)
                    {
                      'id': 'home-place-$index',
                      'slug': 'home-place-$index',
                      'name': 'Local da Home $index',
                      'type': 'market',
                      'location': {
                        'lat': -5.54,
                        'lng': -47.46,
                        'address': 'Imperatriz - MA',
                      },
                    },
                ],
                'hasMore': false,
                'nextOffset': 12,
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/stores/search')) {
            return http.Response('[]', 200);
          }
          if (request.url.path.endsWith('/service-marketplace/professionals')) {
            return http.Response(
              jsonEncode({'professionals': <Object>[]}),
              200,
            );
          }
          if (request.url.path.endsWith('/stores/food-products/search')) {
            return http.Response(
              jsonEncode({
                'products': [
                  {
                    'product': {
                      'id': 'batata-1',
                      'name': productName,
                      'priceCents': 1800,
                      'category': 'Porções',
                    },
                    'store': {
                      'id': 'frango-crocante',
                      'slug': 'teste-frango-crocante',
                      'name': 'TESTE - Frango Crocante',
                      'type': 'food',
                      'deliveryEnabled': true,
                      'pickupEnabled': true,
                      'location': {
                        'lat': -5.54,
                        'lng': -47.46,
                        'address': 'Imperatriz - MA',
                      },
                    },
                    'distanceKm': 0.4,
                  },
                  {
                    'product': {
                      'id': 'batata-2',
                      'name': 'Batata Frita Palito',
                      'priceCents': 2800,
                      'category': 'Porções',
                    },
                    'store': {
                      'id': 'frango-crocante-2',
                      'slug': 'teste-frango-crocante-2',
                      'name': 'TESTE - Outro Local',
                      'type': 'food',
                      'location': {
                        'lat': -5.54,
                        'lng': -47.46,
                        'address': 'Imperatriz - MA',
                      },
                    },
                    'distanceKm': 0.6,
                  },
                ],
                'hasMore': false,
                'nextOffset': 1,
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/stores/pharmacy-products/search')) {
            return http.Response(
              jsonEncode({
                'products': <Object>[],
                'hasMore': false,
                'nextOffset': 0,
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
      );
    },
  );
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 40; attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
}

final _homeDocument = <String, dynamic>{
  'type': 'stack',
  'props': {'fit': 'expand'},
  'children': [
    {
      'type': 'scroll_view',
      'children': [
        {
          'type': 'column',
          'children': [
            for (final slot in [
              'map',
              'destination',
              'destination_search',
              'route_summary',
              'ride_options',
              'payment_selector',
              'ride_preferences',
              'ride_actions',
              'destination_panel',
              'notifications',
            ])
              {
                'type': 'native_slot',
                'props': {'name': slot},
              },
          ],
        },
      ],
    },
    {
      'type': 'positioned',
      'props': {'left': 0, 'right': 0, 'bottom': 0},
      'children': [
        {
          'type': 'native_slot',
          'props': {'name': 'bottom_navigation'},
        },
      ],
    },
  ],
};

class _LocationAvailablePlatform extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async => null;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async => Position(
    longitude: -47.46,
    latitude: -5.54,
    timestamp: DateTime.utc(2026, 12, 3),
    accuracy: 1,
    altitude: 0,
    altitudeAccuracy: 1,
    heading: 0,
    headingAccuracy: 1,
    speed: 0,
    speedAccuracy: 1,
  );
}
