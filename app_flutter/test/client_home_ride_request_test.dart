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
import 'package:flowai/widgets/screen_layout_body.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('cash and other payment methods use their matching icon assets', () {
    expect(
      PaymentMethodInfo.iconAssetPathFor('CASH'),
      'assets/icon/016-dinheiro.webp',
    );
    expect(
      PaymentMethodInfo.iconAssetPathFor('PIX'),
      'assets/icon/017-pagamento.webp',
    );
  });

  testWidgets(
    'ride request renders vehicle cards and quiet preference from the remote document',
    (tester) async {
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
                'visibleWhen': {'hasDestination': false},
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
      };
      Map<String, dynamic>? submittedRidePayload;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/client/home',
            builder: (context, state) {
              final rideRequest = state.uri.queryParameters['rideRequest'];
              return ClientHomeScreen(
                openTransportRequest:
                    rideRequest == 'carro' || rideRequest == 'moto',
                initialRideCategory: rideRequest,
                initialDestination: rideRequest == null
                    ? null
                    : const PlaceLocation(
                        lat: -5.53,
                        lng: -47.47,
                        formattedAddress: 'Rua de destino',
                      ),
              );
            },
          ),
        ],
        initialLocation: '/client/home?rideRequest=carro',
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
          expect(find.text('Layout remoto da Home'), findsOneWidget);
          expect(find.text('Opção antiga'), findsNothing);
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
          await tester.tap(paymentChangeButton);
          await tester.pumpAndSettle();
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
          router.go('/client/home?rideRequest=carro');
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
            return http.Response(
              jsonEncode({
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
              }),
              201,
            );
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
    'restored active ride falls back immediately and then uses its SDUI layout',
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
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/client/home',
            builder: (context, state) => const ClientHomeScreen(),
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

          expect(find.text('SUA VIAGEM'), findsOneWidget);
          expect(find.text('MOTORISTA NOTIFICADO'), findsOneWidget);
          expect(find.text('Motorista teste'), findsOneWidget);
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
          expect(
            tester.widget<Image>(paymentIcon).image,
            isA<AssetImage>().having(
              (image) => image.assetName,
              'assetName',
              'assets/icon/016-dinheiro.webp',
            ),
          );
          expect(tester.widget<Image>(paymentIcon).width, 32);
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
          for (var attempt = 0; attempt < 20; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (find.text('Painel remoto ativo').evaluate().isNotEmpty) {
              break;
            }
          }
          expect(find.text('Painel remoto ativo'), findsOneWidget);
          expect(find.text('SUA VIAGEM'), findsOneWidget);

          ride['status'] = 'CANCELLED';
          for (var attempt = 0; attempt < 50; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (find.text('SUA VIAGEM').evaluate().isEmpty) break;
          }
          expect(find.text('SUA VIAGEM'), findsNothing);
          expect(
            find.byKey(const ValueKey('tracking-estimate-payment-label-row')),
            findsNothing,
          );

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
