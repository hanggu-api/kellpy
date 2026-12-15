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
import 'package:flowai/models/home_layout.dart';
import 'package:flowai/models/user_model.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/providers/service_provider.dart';
import 'package:flowai/screens/client/client_home.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/payment_method_info.dart';
import 'package:flowai/widgets/remote_asset_image.dart';
import 'package:flowai/widgets/screen_layout_body.dart';
import 'package:flowai/widgets/destination_card_widgets.dart';
import 'package:flowai/widgets/map_with_dynamic_panel.dart';
import 'package:flowai/widgets/osm_map.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('cash and other payment methods use their matching icon assets', () {
    expect(
      PaymentMethodInfo.iconAssetPathFor('CASH'),
      'assets/icon/icone2/016-dinheiro.webp',
    );
    expect(
      PaymentMethodInfo.iconAssetPathFor('PIX'),
      'assets/icon/icone2/017-pagamento.webp',
    );
  });

  testWidgets(
    'ride request renders vehicle cards and quiet preference from the remote document',
    (tester) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final geolocator = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = _LocationUnavailablePlatform();
      addTearDown(() => GeolocatorPlatform.instance = geolocator);

      final auth = AuthProvider();
      addTearDown(auth.dispose);

      final staleLayout = HomeLayout(
        key: 'client_home',
        title: 'Home do passageiro',
        version: 3,
        source: 'db',
        blocks: [
          LayoutBlock(
            id: 'legacy-ride-options',
            type: 'ride_options',
            order: 10,
            props: {
              'options': [
                {
                  'key': 'legacy',
                  'label': 'Opção antiga',
                  'icon': 'directions_car',
                  'color': '#111111',
                },
              ],
            },
            visibleWhen: const {},
          ),
        ],
      );
      final homeDocument = {
        'type': 'stack',
        'props': {'fit': 'expand'},
        'children': [
          {
            'type': 'scroll_view',
            'children': [
              {
                'type': 'column',
                'children': [
                  {
                    'type': 'text',
                    'props': {'text': 'Layout remoto da Home'},
                  },
                  {
                    'type': 'native_slot',
                    'props': {'name': 'map'},
                  },
                  {
                    'type': 'native_slot',
                    'props': {'name': 'destination'},
                    'visibleWhen': {'hasDestination': false},
                  },
                  {
                    'type': 'native_slot',
                    'props': {'name': 'destination_search'},
                    'visibleWhen': {'destinationSearchOpen': true},
                  },
                  {
                    'type': 'native_slot',
                    'props': {'name': 'route_summary'},
                    'visibleWhen': {'hasDestination': true},
                  },
                  {
                    'type': 'native_slot',
                    'props': {'name': 'ride_options'},
                    'visibleWhen': {'hasDestination': true},
                  },
                  {
                    'type': 'native_slot',
                    'props': {'name': 'payment_selector'},
                    'visibleWhen': {'hasDestination': true},
                  },
                  {
                    'type': 'native_slot',
                    'props': {'name': 'ride_preferences'},
                    'visibleWhen': {
                      'hasDestination': true,
                      'editingLocations': false,
                    },
                  },
                  {
                    'type': 'native_slot',
                    'props': {'name': 'ride_actions'},
                    'visibleWhen': {'hasDestination': true},
                  },
                  {
                    'type': 'native_slot',
                    'props': {'name': 'destination_panel'},
                    'visibleWhen': {'destinationPanelOpen': true},
                  },
                  {
                    'type': 'native_slot',
                    'props': {'name': 'notifications'},
                    'visibleWhen': {'showBottomNavigation': true},
                  },
                  {
                    'type': 'native_slot',
                    'props': {'name': 'bottom_navigation'},
                    'visibleWhen': {'showBottomNavigation': true},
                  },
                ],
              },
            ],
          },
        ],
      };
      Map<String, dynamic>? submittedRidePayload;
      final createdRide = {
        'id': 'created-ride-id',
        'clientId': 'test-passenger',
        'title': 'Corrida VeloDireto',
        'category': 'carro',
        'originLat': -5.54,
        'originLng': -47.46,
        'originAddress': 'Rua de origem',
        'destLat': -5.53,
        'destLng': -47.47,
        'destAddress': 'Rua de destino',
        'paymentMethod': 'CASH',
        'status': 'PENDING',
        'createdAt': '2026-11-18T00:00:00.000Z',
        'updatedAt': '2026-11-18T00:00:00.000Z',
      };
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/client/home',
            builder: (context, state) {
              final rideRequest = state.uri.queryParameters['rideRequest'];
              final rideLat = double.tryParse(
                state.uri.queryParameters['rideLat'] ?? '',
              );
              final rideLng = double.tryParse(
                state.uri.queryParameters['rideLng'] ?? '',
              );
              final rideAddress =
                  state.uri.queryParameters['rideAddress'] ??
                  state.uri.queryParameters['rideName'];
              return ClientHomeScreen(
                openTransportRequest:
                    rideRequest == 'carro' || rideRequest == 'moto',
                initialRideCategory: rideRequest,
                showMapTiles: false,
                initialDestination: rideLat == null || rideLng == null
                    ? null
                    : PlaceLocation(
                        lat: rideLat,
                        lng: rideLng,
                        formattedAddress: rideAddress ?? 'Rua de destino',
                      ),
              );
            },
          ),
        ],
        initialLocation:
            '/client/home?rideRequest=carro&rideLat=-5.53&rideLng=-47.47&rideAddress=Rua de destino',
      );
      addTearDown(router.dispose);

      await http.runWithClient(
        () async {
          final service = ServiceProvider(
            () => auth.token,
            client: http.Client(),
          );
          addTearDown(service.dispose);
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AuthProvider>.value(value: auth),
                ChangeNotifierProvider<ServiceProvider>.value(value: service),
              ],
              child: MaterialApp.router(routerConfig: router),
            ),
          );
          for (var attempt = 0; attempt < 20; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (find
                .byKey(const ValueKey('ride-option-carro'))
                .evaluate()
                .isNotEmpty) {
              break;
            }
          }

          expect(
            find.byKey(const ValueKey('ride-option-carro')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('ride-option-moto')),
            findsOneWidget,
          );
          expect(find.text('Rua de destino'), findsWidgets);
          expect(find.text('Layout remoto da Home'), findsOneWidget);
          final rideRequestLayout = find.byKey(
            const ValueKey('client-ride-request-layout'),
          );
          expect(rideRequestLayout, findsOneWidget);
          final rideRequestLayoutRect = tester.getRect(rideRequestLayout);
          expect(
            rideRequestLayoutRect.bottom,
            closeTo(
              tester.view.physicalSize.height / tester.view.devicePixelRatio,
              1,
            ),
          );
          expect(
            tester
                .getSize(
                  find.byKey(const ValueKey('client-map-control-overlay')),
                )
                .height,
            greaterThan(minimumRideMapViewportHeight),
          );
          expect(find.text('Opção antiga'), findsNothing);
          final mapOverlay = find.byKey(
            const ValueKey('client-map-control-overlay'),
          );
          for (final tooltip in const ['Aumentar zoom', 'Diminuir zoom']) {
            expect(
              find.descendant(
                of: mapOverlay,
                matching: find.byTooltip(tooltip),
              ),
              findsOneWidget,
            );
          }

          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          await tester.pump();

          router.go('/client/home?rideRequest=carro');
          for (var attempt = 0; attempt < 20; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (find.text('Destino da corrida').evaluate().isNotEmpty) break;
          }
          expect(find.text('Destino da corrida'), findsOneWidget);
          expect(find.text('Pedir carro'), findsOneWidget);
          final bottomNavigation = find.byKey(
            const ValueKey('client-home-bottom-navigation-visible'),
          );
          expect(bottomNavigation, findsOneWidget);
          expect(tester.getSize(bottomNavigation).height, greaterThan(0));
          expect(
            tester.getRect(bottomNavigation).bottom,
            lessThanOrEqualTo(
              tester.view.physicalSize.height / tester.view.devicePixelRatio,
            ),
          );
          tester.view.viewInsets = const FakeViewPadding(bottom: 320);
          await tester.pump();
          expect(tester.takeException(), isNull);
          tester.view.resetViewInsets();
          await tester.pump();

          router.go(
            '/client/home?rideRequest=carro&rideLat=-5.54&rideLng=-47.48&rideAddress=Rua Nova',
          );
          for (var attempt = 0; attempt < 20; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (find.text('Confirme sua viagem').evaluate().isNotEmpty) break;
          }
          expect(find.text('Rua Nova'), findsWidgets);
          expect(find.text('Confirme sua viagem'), findsOneWidget);

          await tester.tap(find.byKey(const ValueKey('ride-option-carro')));
          await tester.pump();
          for (var attempt = 0; attempt < 20; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (find.text('PIX').evaluate().isNotEmpty) break;
          }
          expect(find.text('PIX'), findsOneWidget);
          expect(
            find.text('Escolha na maquininha após embarcar'),
            findsOneWidget,
          );
          expect(find.text('Forma de pagamento'), findsNothing);
          final paymentChangeButton = find.descendant(
            of: find.byKey(const ValueKey('ride-payment-selector')),
            matching: find.text('Trocar'),
          );
          expect(paymentChangeButton, findsOneWidget);
          await tester.ensureVisible(paymentChangeButton);
          await tester.tap(paymentChangeButton);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('payment-method-sheet')),
            findsOneWidget,
          );
          final debitOption = find.byKey(
            const ValueKey('payment-method-POINT_DEBIT'),
          );
          expect(debitOption, findsOneWidget);
          await tester.tap(debitOption);
          await tester.pumpAndSettle();
          expect(find.text('Débito'), findsOneWidget);
          expect(paymentChangeButton, findsOneWidget);

          final quietPreference = find.byKey(
            const ValueKey('quiet-ride-preference'),
          );
          expect(quietPreference, findsOneWidget);
          expect(tester.widget<SwitchListTile>(quietPreference).value, isFalse);
          await tester.tap(quietPreference);
          await tester.pump();
          expect(tester.widget<SwitchListTile>(quietPreference).value, isTrue);

          router.go('/client/home');
          for (var attempt = 0; attempt < 20; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (find
                .byKey(const ValueKey('client-home-notifications-button'))
                .evaluate()
                .isNotEmpty) {
              break;
            }
          }
          final notifications = find.byKey(
            const ValueKey('client-home-notifications-button'),
          );
          expect(notifications, findsOneWidget);
          for (final key in const [
            ValueKey('client-home-ride-action'),
            ValueKey('client-home-explore-action'),
          ]) {
            final actionCard = find.byKey(key);
            expect(actionCard, findsOneWidget);
            expect(
              find.descendant(of: actionCard, matching: find.byType(Icon)),
              findsNothing,
            );
            expect(
              find.ancestor(
                of: actionCard,
                matching: find.byWidgetPredicate(
                  (widget) =>
                      widget is Material &&
                      widget.color == AppAppearance.neutralSurface,
                ),
              ),
              findsOneWidget,
            );
          }
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('client-map-control-overlay')),
              matching: notifications,
            ),
            findsOneWidget,
          );

          GeolocatorPlatform.instance = _LocationAvailablePlatform();
          router.go(
            '/client/home?rideRequest=carro&rideLat=-5.54&rideLng=-47.48&rideAddress=Rua Nova',
          );
          final carOption = find.byKey(const ValueKey('ride-option-carro'));
          final requestButton = find.text('Procurar motorista de carro');
          for (var attempt = 0; attempt < 30; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (carOption.evaluate().isNotEmpty &&
                requestButton.evaluate().isNotEmpty) {
              break;
            }
          }
          expect(carOption, findsOneWidget);
          expect(requestButton, findsOneWidget);
          await tester.tap(carOption);
          await tester.pump();
          await tester.ensureVisible(requestButton);
          await tester.tap(requestButton);
          for (var attempt = 0; attempt < 50; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (submittedRidePayload != null) break;
          }
          expect(submittedRidePayload?['fareQuoteToken'], 'signed-fare-quote');
          expect(find.text('Confirme o valor da corrida'), findsNothing);
          expect(find.text('Confirmar valor'), findsNothing);

          await tester.pump(const Duration(seconds: 1));
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/layout/home')) {
            return http.Response(
              jsonEncode({
                'key': staleLayout.key,
                'title': staleLayout.title,
                'version': staleLayout.version,
                'source': staleLayout.source,
                'document': homeDocument,
                'blocks': staleLayout.blocks
                    .map(
                      (block) => {
                        'id': block.id,
                        'type': block.type,
                        'order': block.order,
                        'props': block.props,
                        'visibleWhen': block.visibleWhen,
                      },
                    )
                    .toList(),
              }),
              200,
            );
          }

          if (request.method == 'POST' &&
              request.url.path.endsWith('/services/quote')) {
            return http.Response(
              jsonEncode({
                'fareQuoteToken': 'signed-fare-quote',
                'baseFare': 11.73,
                'amount': 11.73,
              }),
              200,
            );
          }
          if (request.method == 'POST' &&
              request.url.path.endsWith('/services')) {
            submittedRidePayload =
                jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(jsonEncode(createdRide), 201);
          }
          if (request.method == 'GET' &&
              request.url.path.endsWith('/services/created-ride-id')) {
            return http.Response(jsonEncode(createdRide), 200);
          }

          if (request.method == 'GET' &&
              request.url.path.endsWith('/services')) {
            return http.Response('{}', 503);
          }
          if (request.url.path.endsWith('/services')) {
            return http.Response('[]', 200);
          }
          if (request.url.path.endsWith('/services/pricing-config')) {
            return http.Response(
              jsonEncode({
                'availablePaymentMethods': ['CASH', 'MERCADOPAGO_POINT'],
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
          return http.Response('{}', 200);
        }),
      );
    },
  );

  testWidgets('keeps bottom navigation fixed while scrolling', (tester) async {
    final geolocator = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = _LocationUnavailablePlatform();
    addTearDown(() => GeolocatorPlatform.instance = geolocator);

    final auth = AuthProvider();
    addTearDown(auth.dispose);
    final homeDocument = {
      'type': 'stack',
      'props': {'fit': 'expand'},
      'children': [
        {
          'type': 'scroll_view',
          'children': [
            {
              'type': 'column',
              'children': [
                {
                  'type': 'native_slot',
                  'props': {'name': 'map'},
                  'visibleWhen': {'hasDestination': true},
                },
                {
                  'type': 'native_slot',
                  'props': {'name': 'destination'},
                  'visibleWhen': {'hasDestination': false},
                },
                for (final entry in {
                  'destination_search': {'destinationSearchOpen': true},
                  'route_summary': {'hasDestination': true},
                  'ride_options': {'hasDestination': true},
                  'payment_selector': {'hasDestination': true},
                  'ride_preferences': {
                    'hasDestination': true,
                    'editingLocations': false,
                  },
                  'ride_actions': {'hasDestination': true},
                  'destination_panel': {'destinationPanelOpen': true},
                  'notifications': {'showBottomNavigation': true},
                }.entries)
                  {
                    'type': 'native_slot',
                    'props': {'name': entry.key},
                    'visibleWhen': entry.value,
                  },
                {
                  'type': 'spacer',
                  'props': {'height': 1200},
                },
              ],
            },
          ],
        },
        {
          'type': 'positioned',
          'props': {'left': 0, 'right': 0, 'bottom': 0},
          'visibleWhen': {'showBottomNavigation': true},
          'children': [
            {
              'type': 'native_slot',
              'props': {'name': 'bottom_navigation'},
            },
          ],
        },
      ],
    };
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/client/home',
          builder: (_, _) => const ClientHomeScreen(showMapTiles: false),
        ),
      ],
      initialLocation: '/client/home',
    );
    addTearDown(router.dispose);

    await http.runWithClient(
      () async {
        final service = ServiceProvider(
          () => auth.token,
          client: http.Client(),
        );
        addTearDown(service.dispose);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<ServiceProvider>.value(value: service),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        for (var attempt = 0; attempt < 30; attempt++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (find.byType(NavigationBar).evaluate().isNotEmpty) break;
        }

        expect(find.byType(NavigationBar), findsOneWidget);
        final navigationKey = find.byKey(
          const ValueKey('client-home-bottom-navigation-visible'),
        );
        final initialNavigationSize = tester.getSize(navigationKey);
        final gesture = await tester.startGesture(const Offset(400, 400));
        await gesture.moveBy(const Offset(0, -120));
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(tester.getSize(navigationKey), initialNavigationSize);

        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.getSize(navigationKey), initialNavigationSize);
        final navigationBar = tester.widget<NavigationBar>(
          find.byType(NavigationBar),
        );
        expect(navigationBar.height, AppAppearance.layoutSize76);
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
              'document': homeDocument,
              'blocks': [],
            }),
            200,
          );
        }
        return http.Response('[]', 200);
      }),
    );
  });

  testWidgets(
    'selecting a destination place card loads ride options without layout errors',
    (tester) async {
      final previousGeolocator = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = _LocationAvailablePlatform();
      addTearDown(() => GeolocatorPlatform.instance = previousGeolocator);

      final auth = _AuthenticatedAuthProvider();
      addTearDown(auth.dispose);
      var detailsRequests = 0;
      final homeDocument = {
        'type': 'stack',
        'props': {'fit': 'expand'},
        'children': [
          {
            'type': 'scroll_view',
            'children': [
              {
                'type': 'column',
                'children': [
                  for (final slot in const [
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
                      'visibleWhen': switch (slot) {
                        'destination' => {'destinationSearchOpen': false},
                        'destination_search' => {'destinationSearchOpen': true},
                        'route_summary' ||
                        'ride_options' ||
                        'payment_selector' ||
                        'ride_actions' => {'hasDestination': true},
                        'ride_preferences' => {
                          'hasDestination': true,
                          'editingLocations': false,
                        },
                        'destination_panel' => {'destinationPanelOpen': true},
                        'notifications' => {'showBottomNavigation': true},
                        _ => const {},
                      },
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
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/client/home',
            builder: (_, state) => ClientHomeScreen(
              openTransportRequest:
                  state.uri.queryParameters['rideRequest'] == 'carro',
              showMapTiles: false,
            ),
          ),
        ],
        initialLocation: '/client/home?rideRequest=carro',
      );
      addTearDown(router.dispose);

      await http.runWithClient(
        () async {
          final service = ServiceProvider(
            () => auth.token,
            userIdProvider: () => auth.user?.id,
            client: http.Client(),
          );
          addTearDown(service.dispose);
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AuthProvider>.value(value: auth),
                ChangeNotifierProvider<ServiceProvider>.value(value: service),
              ],
              child: MaterialApp.router(routerConfig: router),
            ),
          );

          final originField = find.descendant(
            of: find.byKey(const ValueKey('client-origin-search-field')),
            matching: find.byType(TextField),
          );
          final searchField = find.descendant(
            of: find.byKey(const ValueKey('client-destination-search-field')),
            matching: find.byType(TextField),
          );
          for (var attempt = 0; attempt < 30; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (searchField.evaluate().isNotEmpty &&
                originField.evaluate().isNotEmpty &&
                (tester
                        .widget<TextField>(originField)
                        .controller
                        ?.text
                        .trim()
                        .isNotEmpty ??
                    false)) {
              break;
            }
          }
          expect(find.text('Destino da corrida'), findsOneWidget);
          expect(find.text('Origem da viagem'), findsOneWidget);
          expect(originField, findsOneWidget);
          expect(
            tester.widget<TextField>(originField).controller?.text.trim(),
            isNotEmpty,
          );

          await tester.enterText(searchField, 'IFMA');
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text('IFMA - Campus Imperatriz'), findsOneWidget);
          final addressSubtitle = find.textContaining('Avenida Newton Bello');
          expect(addressSubtitle, findsOneWidget);
          expect(find.textContaining('65906-335'), findsNothing);
          expect(
            tester.widget<Text>(addressSubtitle).style?.fontSize,
            AppAppearance.fontSizeBody,
          );
          expect(find.byType(DestinationBadge), findsNothing);
          expect(
            find.byIcon(Icons.directions_car_filled_rounded),
            findsOneWidget,
          );
          expect(find.byIcon(Icons.two_wheeler_rounded), findsOneWidget);
          expect(find.text('Ver detalhes'), findsNothing);
          final placeIcon = find.byIcon(Icons.location_on_rounded);
          expect(placeIcon, findsOneWidget);

          tester.view.viewInsets = const FakeViewPadding(bottom: 280);
          await tester.pump();
          await tester.ensureVisible(placeIcon);
          await tester.pump();
          await tester.tap(placeIcon);

          for (var attempt = 0; attempt < 30; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (find
                .byKey(const ValueKey('ride-option-carro'))
                .evaluate()
                .isNotEmpty) {
              break;
            }
          }

          expect(find.text('Confirme sua viagem'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('ride-option-carro')),
            findsOneWidget,
          );
          expect(detailsRequests, 0);
          expect(tester.takeException(), isNull);
          tester.view.resetViewInsets();
          await tester.pump(const Duration(milliseconds: 100));

          await tester.ensureVisible(find.text('Cancelar viagem'));
          await tester.tap(find.text('Cancelar viagem'));
          await tester.pump();

          expect(router.state.uri.path, '/client/home');
          expect(router.state.uri.queryParameters, isEmpty);
          expect(
            tester
                .widget<NavigationBar>(find.byType(NavigationBar).first)
                .selectedIndex,
            0,
          );
          final requestCarTab = find.descendant(
            of: find.byType(NavigationBar).first,
            matching: find.text('Pedir carro'),
          );
          expect(requestCarTab, findsOneWidget);
          await tester.tap(requestCarTab);
          for (var attempt = 0; attempt < 30; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (find.text('Destino da corrida').evaluate().isNotEmpty) break;
          }
          expect(find.text('Destino da corrida'), findsOneWidget);

          final reopenedOriginField = find.descendant(
            of: find.byKey(const ValueKey('client-origin-search-field')),
            matching: find.byType(TextField),
          );
          tester.view.physicalSize = const Size(393, 852);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          tester.view.viewInsets = const FakeViewPadding(bottom: 320);
          await tester.pump();
          await tester.enterText(reopenedOriginField, 'beira');
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text('DESTINOS SUGERIDOS'), findsOneWidget);
          expect(find.text('Rua Beira Rio 0'), findsOneWidget);
          expect(tester.takeException(), isNull);
          tester.view.resetViewInsets();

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
                'document': homeDocument,
                'blocks': [],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/geo/places/autocomplete')) {
            final query = request.url.queryParameters['input']?.toLowerCase();
            if (query == 'beira') {
              return http.Response(
                jsonEncode({
                  'predictions': [
                    for (var index = 0; index < 8; index++)
                      {
                        'place_id': 'mapbox:address:beira-$index',
                        'description': 'Rua Beira Rio $index, Imperatriz',
                        'structured_formatting': {
                          'main_text': 'Rua Beira Rio $index',
                          'secondary_text': 'Imperatriz, Maranhão',
                        },
                        'meta': {
                          'kind': 'address',
                          'lat': -5.53,
                          'lng': -47.47,
                        },
                      },
                  ],
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'provider': 'catalog',
                'predictions': [
                  {
                    'place_id': 'catalog:place:ifma',
                    'description':
                        'IFMA - Campus Imperatriz, Avenida Newton Bello, Imperatriz',
                    'structured_formatting': {
                      'main_text': 'IFMA - Campus Imperatriz',
                      'secondary_text':
                          'Avenida Newton Bello - S/N - Vila Maria, 65906-335',
                    },
                    'distance_meters': 4900,
                    'types': ['educational_institution'],
                    'meta': {
                      'kind': 'place',
                      'lat': -5.4910513,
                      'lng': -47.495646,
                    },
                  },
                ],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/geo/places/details')) {
            detailsRequests++;
            return http.Response(
              jsonEncode({
                'lat': -5.4910513,
                'lng': -47.495646,
                'address': 'IFMA - Campus Imperatriz, Avenida Newton Bello',
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/geo/reverse')) {
            return http.Response(
              jsonEncode({'address': 'Rua Eldorado, Imperatriz'}),
              200,
            );
          }
          if (request.url.path.endsWith('/geo/directions')) {
            return http.Response(
              jsonEncode({
                'points': [
                  {'lat': -5.54, 'lng': -47.46},
                  {'lat': -5.4910513, 'lng': -47.495646},
                ],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/services/pricing-config')) {
            return http.Response(
              jsonEncode({
                'availablePaymentMethods': ['CASH'],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/services/quote')) {
            return http.Response(
              jsonEncode({
                'fareQuoteToken': 'test-quote',
                'amount': 19.26,
                'baseFare': 19.26,
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/stores/search')) {
            return http.Response('[]', 200);
          }
          return http.Response('[]', 200);
        }),
      );
    },
  );

  testWidgets(
    'nearby drivers are not polled after opening destination search',
    (tester) async {
      final previousGeolocator = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = _LocationAvailablePlatform();
      addTearDown(() => GeolocatorPlatform.instance = previousGeolocator);

      final auth = _AuthenticatedAuthProvider();
      addTearDown(auth.dispose);
      var nearbyRequests = 0;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/client/home',
            builder: (_, state) {
              final rideRequest = state.uri.queryParameters['rideRequest'];
              return ClientHomeScreen(
                openTransportRequest: rideRequest == 'carro',
                initialRideCategory: rideRequest,
                showMapTiles: false,
              );
            },
          ),
        ],
        initialLocation: '/client/home',
      );
      addTearDown(router.dispose);

      await http.runWithClient(
        () async {
          final service = ServiceProvider(
            () => auth.token,
            userIdProvider: () => auth.user?.id,
            client: http.Client(),
          );
          addTearDown(service.dispose);
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AuthProvider>.value(value: auth),
                ChangeNotifierProvider<ServiceProvider>.value(value: service),
              ],
              child: MaterialApp.router(routerConfig: router),
            ),
          );

          for (
            var attempt = 0;
            attempt < 40 && nearbyRequests == 0;
            attempt++
          ) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(nearbyRequests, greaterThan(0));
          final requestsBeforeSearch = nearbyRequests;

          final rideAction = find.byKey(
            const ValueKey('client-home-ride-action'),
          );
          await tester.ensureVisible(rideAction);
          await tester.tap(rideAction);
          for (var attempt = 0; attempt < 30; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (find.text('Destino da corrida').evaluate().isNotEmpty) break;
          }
          expect(find.text('Destino da corrida'), findsOneWidget);

          await tester.pump(const Duration(seconds: 16));
          expect(nearbyRequests, requestsBeforeSearch);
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
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/geo/providers/nearby')) {
            nearbyRequests++;
            return http.Response('[]', 200);
          }
          if (request.url.path.endsWith('/geo/reverse')) {
            return http.Response(jsonEncode({'address': 'Rua de origem'}), 200);
          }
          if (request.url.path.endsWith('/client/store-orders')) {
            return http.Response('[]', 200);
          }
          return http.Response('[]', 200);
        }),
      );
    },
  );

  testWidgets(
    'startup recovery gates location, layout, and active-ride requests',
    (tester) async {
      final previousGeolocator = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = _LocationAvailablePlatform();
      addTearDown(() => GeolocatorPlatform.instance = previousGeolocator);
      SharedPreferences.setMockInitialValues({
        'active_service_id_test-passenger': 'active-ride-id',
      });

      final auth = _AuthenticatedAuthProvider();
      addTearDown(auth.dispose);
      final recovery = Completer<void>();
      var layoutRequests = 0;
      var activeRideRequests = 0;
      var reverseGeocodeRequests = 0;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/client/home',
            builder: (_, _) => ClientHomeScreen(
              startupRecovery: recovery.future,
              showMapTiles: false,
            ),
          ),
        ],
        initialLocation: '/client/home',
      );
      addTearDown(router.dispose);

      await http.runWithClient(
        () async {
          final service = ServiceProvider(
            () => auth.token,
            userIdProvider: () => auth.user?.id,
            client: http.Client(),
          );
          addTearDown(service.dispose);
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AuthProvider>.value(value: auth),
                ChangeNotifierProvider<ServiceProvider>.value(value: service),
              ],
              child: MaterialApp.router(routerConfig: router),
            ),
          );
          await tester.pump();

          expect(layoutRequests, 0);
          expect(activeRideRequests, 0);
          expect(reverseGeocodeRequests, 0);

          recovery.complete();
          for (var attempt = 0; attempt < 40; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (layoutRequests > 0 &&
                activeRideRequests > 0 &&
                reverseGeocodeRequests > 0) {
              break;
            }
          }

          expect(layoutRequests, greaterThan(0));
          expect(activeRideRequests, greaterThan(0));
          expect(reverseGeocodeRequests, greaterThan(0));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/layout/home')) {
            layoutRequests++;
            return http.Response(
              jsonEncode({
                'key': 'client_home',
                'title': 'Início',
                'version': 1,
                'source': 'db',
                'blocks': [],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/services/active-ride-id')) {
            activeRideRequests++;
            return http.Response('{}', 404);
          }
          if (request.url.path.endsWith('/geo/reverse')) {
            reverseGeocodeRequests++;
            return http.Response(jsonEncode({'address': 'Rua de origem'}), 200);
          }
          if (request.url.path.endsWith('/geo/providers/nearby')) {
            return http.Response('[]', 200);
          }
          return http.Response('[]', 200);
        }),
      );
    },
  );

  testWidgets('legacy tracking layouts render the native tracking fallback', (
    tester,
  ) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: ScreenLayoutBody(
              screenKey: 'client_ride_status',
              tokenProvider: () => 'test-token',
              requireDatabaseLayout: false,
              useChildForLegacyLayout: true,
              child: const Text('native tracking fallback'),
            ),
          ),
        );
        for (var attempt = 0; attempt < 20; attempt++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (find.text('native tracking fallback').evaluate().isNotEmpty) {
            break;
          }
        }

        expect(find.text('native tracking fallback'), findsOneWidget);
        expect(find.text('legacy remote block'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((_) async {
        return http.Response(
          jsonEncode({
            'key': 'client_ride_status',
            'title': 'Acompanhar corrida',
            'version': 1,
            'source': 'db',
            'blocks': [
              {
                'id': 'legacy-status',
                'type': 'text_block',
                'order': 1,
                'props': {'text': 'legacy remote block'},
                'visibleWhen': {},
              },
            ],
          }),
          200,
        );
      }),
    );
  });

  testWidgets(
    'restored active ride keeps its adaptive layout despite SDUI proportions',
    (tester) async {
      final geolocator = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = _LocationUnavailablePlatform();
      addTearDown(() => GeolocatorPlatform.instance = geolocator);

      final auth = _AuthenticatedAuthProvider();
      addTearDown(auth.dispose);
      final trackingLayoutResponse = Completer<http.Response>();
      final ride = {
        'id': 'active-ride-id',
        'clientId': 'test-passenger',
        'title': 'Corrida VeloDireto',
        'category': 'carro',
        'originLat': -5.53,
        'originLng': -47.47,
        'originAddress': 'Rua de origem',
        'destLat': -5.52,
        'destLng': -47.45,
        'destAddress': 'Rua de destino',
        'paymentMethod': 'CASH',
        'suggestedPrice': 8.0,
        'status': 'PENDING',
        'notifiedDrivers': [
          {
            'id': 'notified-driver-1',
            'name': 'Motorista teste',
            'vehicleType': 'carro',
            'vehicleModel': 'Onix',
            'vehicleColor': 'Azul',
          },
        ],
        'createdAt': '2026-11-17T00:00:00.000Z',
        'updatedAt': '2026-11-17T00:00:00.000Z',
      };
      final requestedPaths = <String>[];
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/client/home',
            builder: (context, state) =>
                const ClientHomeScreen(showMapTiles: false),
          ),
          GoRoute(
            path: '/client/ride-radar/:id',
            builder: (_, state) =>
                Scaffold(body: Text('Radar ${state.pathParameters['id']}')),
          ),
        ],
        initialLocation: '/client/home',
      );
      addTearDown(router.dispose);

      SharedPreferences.setMockInitialValues({
        'active_service_id_test-passenger': 'active-ride-id',
      });

      await http.runWithClient(
        () async {
          final service = ServiceProvider(
            () => auth.token,
            userIdProvider: () => auth.user?.id,
            client: http.Client(),
          );
          addTearDown(service.dispose);

          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AuthProvider>.value(value: auth),
                ChangeNotifierProvider<ServiceProvider>.value(value: service),
              ],
              child: MaterialApp.router(routerConfig: router),
            ),
          );

          for (var attempt = 0; attempt < 30; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (find.text('MOTORISTA NOTIFICADO').evaluate().isNotEmpty) {
              break;
            }
          }

          expect(find.text('SUA VIAGEM'), findsNothing);
          expect(find.text('MOTORISTA NOTIFICADO'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('ride-gps-diagnostics-panel')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('client-home-find-driver-ar')),
            findsNothing,
          );
          expect(find.text('Motorista teste'), findsOneWidget);
          expect(
            requestedPaths.where((path) => path.endsWith('/services')),
            isEmpty,
          );
          expect(
            requestedPaths.any(
              (path) => path.endsWith('/services/active-ride-id'),
            ),
            isTrue,
          );
          expect(find.text('Notificando motoristas'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('client-ride-progress-card')),
            findsNothing,
          );
          expect(find.text('Forma de pagamento'), findsNothing);
          expect(find.text('Dinheiro'), findsOneWidget);
          expect(
            find.descendant(
              of: find.byKey(
                const ValueKey('tracking-estimate-payment-label-row'),
              ),
              matching: find.text('Dinheiro'),
            ),
            findsOneWidget,
          );
          expect(find.text('Preço estimado'), findsNothing);
          expect(find.textContaining('Valor  R\$ 8,00'), findsOneWidget);
          final paymentIcon = find.byKey(
            const ValueKey('tracking-estimate-payment-icon'),
          );
          expect(paymentIcon, findsOneWidget);
          final paymentImage = tester.widget<RemoteAssetImage>(paymentIcon);
          expect(
            paymentImage.assetPath,
            'assets/icon/icone2/016-dinheiro.webp',
          );
          expect(paymentImage.width, 32);
          final paymentLabel = find.text('Dinheiro');
          expect(tester.widget<Text>(paymentLabel).style?.fontSize, 12);
          final iconRect = tester.getRect(paymentIcon);
          final labelRect = tester.getRect(paymentLabel);
          expect(labelRect.left, greaterThanOrEqualTo(iconRect.right));
          expect(labelRect.left - iconRect.right, lessThanOrEqualTo(8));
          expect(find.text('Layout antigo sem painel'), findsNothing);

          trackingLayoutResponse.complete(
            http.Response(
              jsonEncode({
                'key': 'client_ride_status',
                'title': 'Acompanhar corrida',
                'version': 3,
                'source': 'db',
                'blocks': [],
                'document': {
                  'type': 'stack',
                  'props': {'fit': 'expand'},
                  'children': [
                    {
                      'type': 'positioned',
                      'props': {'fill': true},
                      'visibleWhen': {'trackingChatOpen': false},
                      'children': [
                        {
                          'type': 'column',
                          'children': [
                            {
                              'type': 'expanded',
                              'props': {'flex': 3},
                              'children': [
                                {
                                  'type': 'native_slot',
                                  'props': {'name': 'ride_map'},
                                },
                              ],
                            },
                            {
                              'type': 'expanded',
                              'props': {'flex': 7},
                              'children': [
                                {
                                  'type': 'scroll_view',
                                  'children': [
                                    {
                                      'type': 'column',
                                      'children': [
                                        {
                                          'type': 'text',
                                          'props': {
                                            'text': 'Painel remoto ativo',
                                          },
                                        },
                                        {
                                          'type': 'native_slot',
                                          'props': {
                                            'name': 'ride_pickup_photo',
                                          },
                                          'visibleWhen': {
                                            'pickupPhotoVisible': true,
                                          },
                                        },
                                        {
                                          'type': 'native_slot',
                                          'props': {
                                            'name': 'ride_status_panel',
                                          },
                                        },
                                      ],
                                    },
                                  ],
                                },
                              ],
                            },
                          ],
                        },
                      ],
                    },
                    {
                      'type': 'positioned',
                      'props': {'fill': true},
                      'visibleWhen': {'trackingChatOpen': true},
                      'children': [
                        {
                          'type': 'native_slot',
                          'props': {'name': 'ride_chat'},
                        },
                      ],
                    },
                  ],
                },
              }),
              200,
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('client-ride-tracking-layout')),
            findsOneWidget,
          );
          expect(find.text('Painel remoto ativo'), findsNothing);
          expect(find.text('SUA VIAGEM'), findsNothing);

          final staleDriverLocationUpdatedAt = DateTime.now().toUtc().subtract(
            const Duration(minutes: 2),
          );
          ride
            ..['status'] = 'ACCEPTED'
            ..['assignedDriver'] = {
              'id': 'assigned-driver-id',
              'name': 'Motorista designado',
              'vehicleType': 'carro',
              'lat': -5.5301,
              'lng': -47.47,
              'heading': 123.0,
              'speedKmh': 25.0,
              'locationUpdatedAt': staleDriverLocationUpdatedAt
                  .toIso8601String(),
            };
          for (var attempt = 0; attempt < 240; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (find.byType(OsmMap).evaluate().isNotEmpty &&
                tester
                        .widget<OsmMap>(find.byType(OsmMap).first)
                        .cameraFollowPosition ==
                    const LatLng(-5.5301, -47.47)) {
              break;
            }
          }

          final mapFinder = find.byType(OsmMap);
          expect(mapFinder, findsOneWidget);
          expect(
            find.byKey(const ValueKey('ride-gps-diagnostics-panel')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('passenger-compass-follow-control')),
            findsNothing,
          );
          var trackingMap = tester.widget<OsmMap>(mapFinder);
          expect(
            trackingMap.cameraFollowPosition,
            const LatLng(-5.5301, -47.47),
          );
          expect(trackingMap.cameraFollowHeading, 123);
          expect(trackingMap.inferCameraFollowHeadingFromMovement, isFalse);
          expect(
            trackingMap.cameraFollowUpdatedAt,
            staleDriverLocationUpdatedAt,
          );
          expect(trackingMap.cameraFollowZoom, rideMapFollowZoom);
          expect(trackingMap.pitch, rideMapFollowPitch);
          expect(trackingMap.routeColor, AppAppearance.mapTrackingRouteColor);
          expect(trackingMap.routeStrokeWidth, 10);
          expect(
            trackingMap.cameraFollowPadding,
            mapCameraFollowPaddingForPanel(
              mapSize: tester.getSize(mapFinder),
              panelHeight: 0,
              panelBottom: 0,
            ),
          );
          final assignedDriverMarker = trackingMap.vehicleMarkers.singleWhere(
            (marker) => marker.id == 'assigned-driver',
          );
          expect(assignedDriverMarker.keepUpright, isTrue);
          expect(
            assignedDriverMarker.positionUpdatedAt,
            staleDriverLocationUpdatedAt,
          );

          final liveLocationUpdatedAt = staleDriverLocationUpdatedAt.add(
            const Duration(seconds: 5),
          );
          service.updateDriverLocationLocally(
            'active-ride-id',
            -5.5302,
            -47.4701,
            heading: 150,
            speedKmh: 33,
            locationUpdatedAt: liveLocationUpdatedAt,
          );
          await tester.pump();
          trackingMap = tester.widget<OsmMap>(mapFinder);
          expect(
            trackingMap.cameraFollowPosition,
            const LatLng(-5.5302, -47.4701),
          );
          expect(trackingMap.cameraFollowHeading, 150);
          expect(trackingMap.cameraFollowUpdatedAt, liveLocationUpdatedAt);
          final updatedDriverMarker = trackingMap.vehicleMarkers.singleWhere(
            (marker) => marker.id == 'assigned-driver',
          );
          expect(updatedDriverMarker.heading, 150);
          expect(updatedDriverMarker.positionUpdatedAt, liveLocationUpdatedAt);

          trackingMap.onUserInteraction?.call();
          await tester.pump();
          expect(tester.widget<OsmMap>(mapFinder).cameraFollowPosition, isNull);
          final recenterButton = find.text('Voltar a acompanhar o motorista');
          expect(recenterButton, findsOneWidget);
          await tester.tap(recenterButton);
          await tester.pump();
          trackingMap = tester.widget<OsmMap>(mapFinder);
          expect(
            trackingMap.cameraFollowPosition,
            const LatLng(-5.5302, -47.4701),
          );

          ride['status'] = 'CANCELLED';
          await tester.pump(const Duration(seconds: 20));
          await tester.pump();
          expect(find.text('SUA VIAGEM'), findsNothing);
          expect(
            find.byKey(const ValueKey('tracking-estimate-payment-label-row')),
            findsNothing,
          );

          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          requestedPaths.add(request.url.path);
          if (request.url.path.endsWith('/services')) {
            return http.Response(jsonEncode([ride]), 200);
          }
          if (request.url.path.endsWith('/services/active-ride-id')) {
            return http.Response(jsonEncode(ride), 200);
          }
          if (request.url.path.endsWith('/layout/home')) {
            return http.Response(
              jsonEncode({
                'key': 'CLIENT',
                'title': 'Home',
                'version': 1,
                'source': 'none',
                'blocks': [],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/layout/screen')) {
            return trackingLayoutResponse.future;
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
          return http.Response('{}', 200);
        }),
      );
    },
  );

  testWidgets(
    'assigned driver card shows profile and vehicle details and opens photo',
    (tester) async {
      tester.view.physicalSize = const Size(400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final geolocator = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = _LocationUnavailablePlatform();
      addTearDown(() => GeolocatorPlatform.instance = geolocator);

      final auth = _AuthenticatedAuthProvider();
      addTearDown(auth.dispose);
      final ride = {
        'id': 'active-ride-id',
        'clientId': 'test-passenger',
        'title': 'Corrida VeloDireto',
        'category': 'carro',
        'originLat': -5.53,
        'originLng': -47.47,
        'originAddress': 'Rua de origem',
        'destLat': -5.52,
        'destLng': -47.45,
        'destAddress': 'Rua de destino',
        'paymentMethod': 'CASH',
        'suggestedPrice': 11.5,
        'status': 'ACCEPTED',
        'assignedDriver': {
          'id': 'assigned-driver-id',
          'name': 'Motorista teste',
          'vehicleType': 'carro',
          'vehicleBrand': 'Volkswagen',
          'vehicleColor': 'Vermelho',
          'vehicleModel': 'Polo',
          'vehiclePlate': 'AER32R4',
          'avatarUrl': null,
          'ratingAvg': 4.9,
          'ratingCount': 12,
          'lat': -5.5301,
          'lng': -47.47,
          'locationUpdatedAt': DateTime.now().toUtc().toIso8601String(),
        },
        'createdAt': '2026-11-17T00:00:00.000Z',
        'updatedAt': '2026-11-17T00:00:00.000Z',
      };
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/client/home',
            builder: (_, _) => const ClientHomeScreen(showMapTiles: false),
          ),
          GoRoute(
            path: '/client/ride-radar/:id',
            builder: (_, state) =>
                Scaffold(body: Text('Radar ${state.pathParameters['id']}')),
          ),
        ],
        initialLocation: '/client/home',
      );
      addTearDown(router.dispose);

      SharedPreferences.setMockInitialValues({
        'active_service_id_test-passenger': 'active-ride-id',
      });

      await http.runWithClient(
        () async {
          final service = ServiceProvider(
            () => auth.token,
            userIdProvider: () => auth.user?.id,
            client: http.Client(),
          );
          addTearDown(service.dispose);

          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AuthProvider>.value(value: auth),
                ChangeNotifierProvider<ServiceProvider>.value(value: service),
              ],
              child: MaterialApp.router(routerConfig: router),
            ),
          );

          for (var attempt = 0; attempt < 40; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (find
                .byKey(const ValueKey('tracking-driver-photo'))
                .evaluate()
                .isNotEmpty) {
              break;
            }
          }

          expect(find.text('Motorista a caminho'), findsOneWidget);
          expect(find.text('SUA VIAGEM'), findsNothing);
          expect(
            find.byKey(const ValueKey('client-home-find-driver-ar')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('tracking-driver-photo')),
            findsOneWidget,
          );
          expect(find.text('Motorista teste'), findsOneWidget);
          expect(find.text('4,9'), findsOneWidget);
          final driverNameRect = tester.getRect(
            find.byKey(const ValueKey('tracking-driver-name')),
          );
          final driverRatingRect = tester.getRect(
            find.byKey(const ValueKey('tracking-driver-rating')),
          );
          expect(
            driverRatingRect.top,
            greaterThanOrEqualTo(driverNameRect.bottom),
          );
          expect(
            tester
                .widget<Text>(
                  find.byKey(const ValueKey('tracking-driver-name')),
                )
                .textAlign,
            TextAlign.start,
          );
          expect(
            tester
                .widget<Icon>(
                  find.byKey(const ValueKey('tracking-driver-brand-icon')),
                )
                .icon,
            Icons.directions_car_filled_rounded,
          );
          expect(find.text('Polo'), findsOneWidget);
          expect(
            tester
                .widget<Text>(
                  find.byKey(const ValueKey('tracking-driver-model')),
                )
                .textAlign,
            TextAlign.start,
          );
          expect(find.text('Vermelho'), findsOneWidget);
          expect(
            tester
                .widget<Text>(
                  find.descendant(
                    of: find.byKey(const ValueKey('tracking-driver-color')),
                    matching: find.byType(Text),
                  ),
                )
                .style
                ?.color,
            AppAppearance.deliveryDecline,
          );
          expect(find.text('AER32R4'), findsOneWidget);
          final vehicleDetailsRect = tester.getRect(
            find.byKey(const ValueKey('tracking-driver-vehicle-details')),
          );
          final plateRect = tester.getRect(find.text('AER32R4'));
          expect(
            plateRect.top,
            greaterThanOrEqualTo(vehicleDetailsRect.bottom),
          );
          expect(find.text('Conversar com Motorista teste'), findsOneWidget);
          final chatIcon = find.byKey(
            const ValueKey('tracking-driver-chat-icon'),
          );
          expect(chatIcon, findsOneWidget);
          expect(
            tester
                .widget<Semantics>(
                  find.byKey(const ValueKey('tracking-driver-chat')),
                )
                .properties
                .button,
            isTrue,
          );
          final chatIconRect = tester.getRect(chatIcon);
          final chatLabelRect = tester.getRect(
            find.text('Conversar com Motorista teste'),
          );
          expect(chatLabelRect.top, greaterThanOrEqualTo(chatIconRect.bottom));
          expect(chatIconRect.left, greaterThan(plateRect.right));
          expect(find.text('Mensagem do motorista'), findsNothing);
          expect(find.text('Responder'), findsNothing);
          final locationPhotoArea = find.byKey(
            const ValueKey('ride-location-photo-area'),
          );
          expect(locationPhotoArea, findsOneWidget);
          final locationPhotoAreaSize = tester.getSize(locationPhotoArea);
          expect(
            locationPhotoAreaSize.height,
            closeTo(locationPhotoAreaSize.width * 9 / 16, 0.01),
          );
          final photo = find.byKey(const ValueKey('tracking-driver-photo'));
          final photoSize = tester.getSize(photo);
          final cardContentSize = tester.getSize(
            find.byKey(const ValueKey('tracking-driver-card-content')),
          );
          expect(photoSize.height, greaterThan(56));
          expect(photoSize.height, closeTo(cardContentSize.height, 0.01));
          final photoImage = tester.widget<Image>(
            find.descendant(of: photo, matching: find.byType(Image)),
          );
          expect(photoImage.image, isA<AssetImage>());
          await tester.ensureVisible(photo);
          await tester.tap(photo);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byType(Dialog), findsOneWidget);
          expect(find.byType(InteractiveViewer), findsOneWidget);
          expect(find.byTooltip('Fechar foto'), findsOneWidget);

          await tester.tap(find.byTooltip('Fechar foto'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byType(Dialog), findsNothing);

          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/services')) {
            return http.Response(jsonEncode([ride]), 200);
          }
          if (request.url.path.endsWith('/services/active-ride-id')) {
            return http.Response(jsonEncode(ride), 200);
          }
          if (request.url.path.endsWith('/layout/home')) {
            return http.Response(
              jsonEncode({
                'key': 'CLIENT',
                'title': 'Home',
                'version': 1,
                'source': 'none',
                'blocks': [],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/layout/screen')) {
            return http.Response(
              jsonEncode({
                'key': 'client_ride_status',
                'title': 'Tracking',
                'version': 3,
                'source': 'none',
                'blocks': [],
              }),
              200,
            );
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
          return http.Response('{}', 200);
        }),
      );
    },
  );
}

class _AuthenticatedAuthProvider extends AuthProvider {
  @override
  User? get user => User(
    id: 'test-passenger',
    name: 'Passageiro de teste',
    role: 'CLIENT',
    active: true,
    createdAt: DateTime.utc(2026, 11, 17),
  );

  @override
  String? get token => 'test-token';
}

class _LocationUnavailablePlatform extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => false;
}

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
    timestamp: DateTime.utc(2026, 11, 18),
    accuracy: 1,
    altitude: 0,
    altitudeAccuracy: 1,
    heading: 0,
    headingAccuracy: 1,
    speed: 0,
    speedAccuracy: 1,
  );
}
